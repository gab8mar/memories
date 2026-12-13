use std::fs::File;
use std::io::BufWriter;
use std::path::Path;

use image::codecs::jpeg::JpegEncoder;
use image::{imageops, DynamicImage, ImageFormat, Rgba, RgbaImage};

#[derive(Debug, Clone)]
pub struct EditParams {
    pub brightness: f32,
    pub contrast: f32,
    pub exposure: f32,
    pub sharpness: f32,
    pub rotation_quarters: i32,
    pub straighten_degrees: f32,
    pub crop_x: f32,
    pub crop_y: f32,
    pub crop_w: f32,
    pub crop_h: f32,
    pub quality: u8,
}

#[derive(Debug, Clone)]
pub struct MaskStroke {
    /// Flat normalized [0.0..1.0] coordinates in raw image space: [x0, y0, x1, y1, ...]
    pub points: Vec<f32>,
    /// Brush radius as a fraction of min(width, height).
    pub radius: f32,
}

#[flutter_rust_bridge::frb(sync)]
pub fn engine_version() -> String {
    "memories-engine 0.1.0".into()
}

pub fn process_and_export_image(
    input_path: String,
    output_path: String,
    params: EditParams,
) -> Result<String, String> {
    let img = image::open(&input_path)
        .map_err(|e| format!("Failed to open image '{input_path}': {e}"))?;

    let mut rgba = apply_rotation_quarters(img, params.rotation_quarters).to_rgba8();

    if params.straighten_degrees.abs() > 0.05 {
        rgba = rotate_bilinear(&rgba, params.straighten_degrees);
    }

    rgba = apply_crop(
        rgba,
        params.crop_x,
        params.crop_y,
        params.crop_w,
        params.crop_h,
    );

    if params.sharpness > 0.01 {
        rgba = apply_unsharp(&rgba, params.sharpness);
    }

    if params.brightness.abs() > 0.001
        || params.contrast.abs() > 0.001
        || params.exposure.abs() > 0.001
    {
        apply_tone_adjustments(
            &mut rgba,
            params.brightness,
            params.contrast,
            params.exposure,
        );
    }

    save_output(&rgba, &output_path, params.quality)?;
    Ok(output_path)
}

pub fn apply_selective_blur(
    input_path: String,
    output_path: String,
    strokes: Vec<MaskStroke>,
    blur_radius: f32,
    quality: u8,
) -> Result<String, String> {
    let rgba = image::open(&input_path)
        .map_err(|e| format!("Failed to open image '{input_path}': {e}"))?
        .to_rgba8();
    let (w, h) = rgba.dimensions();
    if w == 0 || h == 0 {
        save_output(&rgba, &output_path, quality)?;
        return Ok(output_path);
    }

    let raw_mask = rasterize_mask(w, h, &strokes);
    let min_dim = w.min(h) as f32;
    let feather_r = (min_dim * 0.015).round().clamp(3.0, 24.0) as usize;
    let feathered = box_blur_mask(&raw_mask, w as usize, h as usize, feather_r);
    let effective_r = (blur_radius * (min_dim / 1000.0)).round().clamp(2.0, 60.0) as usize;
    let blurred = box_blur_rgba(&rgba, effective_r);

    let mut out = RgbaImage::new(w, h);
    let sharp_raw = rgba.as_raw();
    let blur_raw = blurred.as_raw();
    let out_raw = out.as_mut();

    for i in 0..(w as usize * h as usize) {
        let m = feathered[i].clamp(0.0, 1.0);
        let inv = 1.0 - m;
        let idx = i * 4;
        for c in 0..3 {
            let v = sharp_raw[idx + c] as f32 * m + blur_raw[idx + c] as f32 * inv;
            out_raw[idx + c] = v.round().clamp(0.0, 255.0) as u8;
        }
        out_raw[idx + 3] = sharp_raw[idx + 3];
    }

    save_output(&out, &output_path, quality)?;
    Ok(output_path)
}

pub fn remove_object_inpaint(
    input_path: String,
    output_path: String,
    strokes: Vec<MaskStroke>,
    quality: u8,
) -> Result<String, String> {
    let mut rgba = image::open(&input_path)
        .map_err(|e| format!("Failed to open image '{input_path}': {e}"))?
        .to_rgba8();
    let (w, h) = rgba.dimensions();
    if w == 0 || h == 0 {
        save_output(&rgba, &output_path, quality)?;
        return Ok(output_path);
    }

    let raw_mask = rasterize_mask(w, h, &strokes);
    let dilate_r = (w.min(h) / 250).clamp(2, 6) as i32;
    let binary = dilate_binary_mask(&raw_mask, w as usize, h as usize, dilate_r);

    let mut min_x = w as usize;
    let mut min_y = h as usize;
    let mut max_x = 0usize;
    let mut max_y = 0usize;
    let mut any_masked = false;

    for y in 0..h as usize {
        for x in 0..w as usize {
            if binary[y * w as usize + x] {
                any_masked = true;
                if x < min_x {
                    min_x = x;
                }
                if x > max_x {
                    max_x = x;
                }
                if y < min_y {
                    min_y = y;
                }
                if y > max_y {
                    max_y = y;
                }
            }
        }
    }

    if !any_masked {
        save_output(&rgba, &output_path, quality)?;
        return Ok(output_path);
    }

    let hole_w = max_x - min_x + 1;
    let hole_h = max_y - min_y + 1;
    let margin = hole_w.max(hole_h).max(64).min(240);

    let roi_x0 = min_x.saturating_sub(margin);
    let roi_y0 = min_y.saturating_sub(margin);
    let roi_x1 = (max_x + margin).min(w as usize - 1);
    let roi_y1 = (max_y + margin).min(h as usize - 1);
    let roi_w = roi_x1 - roi_x0 + 1;
    let roi_h = roi_y1 - roi_y0 + 1;

    let mut roi_rgb = vec![0.0f32; roi_w * roi_h * 3];
    let mut roi_mask = vec![false; roi_w * roi_h];
    for ry in 0..roi_h {
        for rx in 0..roi_w {
            let gx = roi_x0 + rx;
            let gy = roi_y0 + ry;
            let px = rgba.get_pixel(gx as u32, gy as u32).0;
            let dst_idx = ry * roi_w + rx;
            roi_rgb[dst_idx * 3] = px[0] as f32;
            roi_rgb[dst_idx * 3 + 1] = px[1] as f32;
            roi_rgb[dst_idx * 3 + 2] = px[2] as f32;
            roi_mask[dst_idx] = binary[gy * w as usize + gx];
        }
    }

    const MAX_WORK_DIM: usize = 768;
    let max_side = roi_w.max(roi_h);
    let filled_roi_rgb = if max_side > MAX_WORK_DIM {
        let scale = MAX_WORK_DIM as f32 / max_side as f32;
        let work_w = ((roi_w as f32 * scale).round() as usize).max(16);
        let work_h = ((roi_h as f32 * scale).round() as usize).max(16);
        let (work_rgb, work_mask) = downsample_roi(&roi_rgb, &roi_mask, roi_w, roi_h, work_w, work_h);
        let filled_work = inpaint_multiscale(&work_rgb, &work_mask, work_w, work_h);
        upsample_rgb_bilinear(&filled_work, work_w, work_h, roi_w, roi_h)
    } else {
        inpaint_multiscale(&roi_rgb, &roi_mask, roi_w, roi_h)
    };

    // Feather only the boundary of the dilated mask inside the ROI for seamless blending.
    let mask_f32: Vec<f32> = roi_mask.iter().map(|&m| if m { 1.0 } else { 0.0 }).collect();
    let feathered_hole = box_blur_mask(&mask_f32, roi_w, roi_h, 2);

    for ry in 0..roi_h {
        for rx in 0..roi_w {
            let idx = ry * roi_w + rx;
            let alpha = if roi_mask[idx] {
                1.0
            } else {
                feathered_hole[idx]
            };
            if alpha <= 0.001 {
                continue;
            }
            let gx = (roi_x0 + rx) as u32;
            let gy = (roi_y0 + ry) as u32;
            let orig = rgba.get_pixel(gx, gy).0;
            let mut out_px = [0u8; 4];
            for c in 0..3 {
                let v = filled_roi_rgb[idx * 3 + c] * alpha + orig[c] as f32 * (1.0 - alpha);
                out_px[c] = v.round().clamp(0.0, 255.0) as u8;
            }
            out_px[3] = orig[3];
            rgba.put_pixel(gx, gy, Rgba(out_px));
        }
    }

    save_output(&rgba, &output_path, quality)?;
    Ok(output_path)
}

fn rasterize_mask(w: u32, h: u32, strokes: &[MaskStroke]) -> Vec<f32> {
    let mut mask = vec![0.0f32; (w * h) as usize];
    if w == 0 || h == 0 {
        return mask;
    }
    let wf = w as f32;
    let hf = h as f32;
    let min_dim = wf.min(hf);

    for stroke in strokes {
        if stroke.points.len() < 2 {
            continue;
        }
        let r_px = (stroke.radius * min_dim).max(2.0);
        let pair_count = stroke.points.len() / 2;

        if pair_count == 1 {
            let cx = stroke.points[0].clamp(0.0, 1.0) * wf;
            let cy = stroke.points[1].clamp(0.0, 1.0) * hf;
            paint_capsule_segment(&mut mask, w as usize, h as usize, cx, cy, cx, cy, r_px);
        } else {
            for i in 0..(pair_count - 1) {
                let x0 = stroke.points[i * 2].clamp(0.0, 1.0) * wf;
                let y0 = stroke.points[i * 2 + 1].clamp(0.0, 1.0) * hf;
                let x1 = stroke.points[(i + 1) * 2].clamp(0.0, 1.0) * wf;
                let y1 = stroke.points[(i + 1) * 2 + 1].clamp(0.0, 1.0) * hf;
                paint_capsule_segment(&mut mask, w as usize, h as usize, x0, y0, x1, y1, r_px);
            }
        }
    }
    mask
}

#[allow(clippy::too_many_arguments)]
fn paint_capsule_segment(
    mask: &mut [f32],
    w: usize,
    h: usize,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    r: f32,
) {
    let pad = r + 1.5;
    let min_x = ((x0.min(x1) - pad).floor().max(0.0)) as usize;
    let max_x = ((x0.max(x1) + pad).ceil().min((w - 1) as f32)) as usize;
    let min_y = ((y0.min(y1) - pad).floor().max(0.0)) as usize;
    let max_y = ((y0.max(y1) + pad).ceil().min((h - 1) as f32)) as usize;

    let vx = x1 - x0;
    let vy = y1 - y0;
    let len_sq = vx * vx + vy * vy;
    let outer = r + 0.75;
    let outer_sq = outer * outer;

    for py in min_y..=max_y {
        let fy = py as f32 + 0.5;
        for px in min_x..=max_x {
            let fx = px as f32 + 0.5;
            let t = if len_sq > 1e-6 {
                (((fx - x0) * vx + (fy - y0) * vy) / len_sq).clamp(0.0, 1.0)
            } else {
                0.0
            };
            let proj_x = x0 + t * vx;
            let proj_y = y0 + t * vy;
            let dx = fx - proj_x;
            let dy = fy - proj_y;
            let dist_sq = dx * dx + dy * dy;
            if dist_sq <= outer_sq {
                let dist = dist_sq.sqrt();
                let coverage = (r + 0.5 - dist).clamp(0.0, 1.0);
                let idx = py * w + px;
                if coverage > mask[idx] {
                    mask[idx] = coverage;
                }
            }
        }
    }
}

fn dilate_binary_mask(raw_mask: &[f32], w: usize, h: usize, radius: i32) -> Vec<bool> {
    let mut out = vec![false; w * h];
    let mut horiz = vec![false; w * h];

    for y in 0..h {
        let row = y * w;
        for x in 0..w {
            let x0 = (x as i32 - radius).max(0) as usize;
            let x1 = (x as i32 + radius).min(w as i32 - 1) as usize;
            let mut hit = false;
            for sx in x0..=x1 {
                if raw_mask[row + sx] > 0.45 {
                    hit = true;
                    break;
                }
            }
            horiz[row + x] = hit;
        }
    }

    for y in 0..h {
        let y0 = (y as i32 - radius).max(0) as usize;
        let y1 = (y as i32 + radius).min(h as i32 - 1) as usize;
        for x in 0..w {
            let mut hit = false;
            for sy in y0..=y1 {
                if horiz[sy * w + x] {
                    hit = true;
                    break;
                }
            }
            out[y * w + x] = hit;
        }
    }
    out
}

fn box_blur_rgba(src: &RgbaImage, radius: usize) -> RgbaImage {
    let (w_u32, h_u32) = src.dimensions();
    let w = w_u32 as usize;
    let h = h_u32 as usize;
    if w == 0 || h == 0 || radius == 0 {
        return src.clone();
    }

    let mut cur = vec![0.0f32; w * h * 3];
    let raw = src.as_raw();
    for i in 0..(w * h) {
        cur[i * 3] = raw[i * 4] as f32;
        cur[i * 3 + 1] = raw[i * 4 + 1] as f32;
        cur[i * 3 + 2] = raw[i * 4 + 2] as f32;
    }
    let mut tmp = vec![0.0f32; w * h * 3];

    for _ in 0..3 {
        box_blur_rgb_horiz(&cur, &mut tmp, w, h, radius);
        box_blur_rgb_vert(&tmp, &mut cur, w, h, radius);
    }

    let mut out = RgbaImage::new(w_u32, h_u32);
    let out_raw = out.as_mut();
    for i in 0..(w * h) {
        out_raw[i * 4] = cur[i * 3].round().clamp(0.0, 255.0) as u8;
        out_raw[i * 4 + 1] = cur[i * 3 + 1].round().clamp(0.0, 255.0) as u8;
        out_raw[i * 4 + 2] = cur[i * 3 + 2].round().clamp(0.0, 255.0) as u8;
        out_raw[i * 4 + 3] = raw[i * 4 + 3];
    }
    out
}

fn box_blur_rgb_horiz(src: &[f32], dst: &mut [f32], w: usize, h: usize, radius: usize) {
    let r = radius as isize;
    let win = (2 * radius + 1) as f32;
    for y in 0..h {
        let row = y * w;
        let mut s0 = 0.0f32;
        let mut s1 = 0.0f32;
        let mut s2 = 0.0f32;
        for k in -r..=r {
            let sx = k.clamp(0, w as isize - 1) as usize;
            let idx = (row + sx) * 3;
            s0 += src[idx];
            s1 += src[idx + 1];
            s2 += src[idx + 2];
        }
        for x in 0..w {
            let d_idx = (row + x) * 3;
            dst[d_idx] = s0 / win;
            dst[d_idx + 1] = s1 / win;
            dst[d_idx + 2] = s2 / win;

            let add_x = (x as isize + r + 1).clamp(0, w as isize - 1) as usize;
            let rem_x = (x as isize - r).clamp(0, w as isize - 1) as usize;
            let a_idx = (row + add_x) * 3;
            let r_idx = (row + rem_x) * 3;
            s0 += src[a_idx] - src[r_idx];
            s1 += src[a_idx + 1] - src[r_idx + 1];
            s2 += src[a_idx + 2] - src[r_idx + 2];
        }
    }
}

fn box_blur_rgb_vert(src: &[f32], dst: &mut [f32], w: usize, h: usize, radius: usize) {
    let r = radius as isize;
    let win = (2 * radius + 1) as f32;
    for x in 0..w {
        let mut s0 = 0.0f32;
        let mut s1 = 0.0f32;
        let mut s2 = 0.0f32;
        for k in -r..=r {
            let sy = k.clamp(0, h as isize - 1) as usize;
            let idx = (sy * w + x) * 3;
            s0 += src[idx];
            s1 += src[idx + 1];
            s2 += src[idx + 2];
        }
        for y in 0..h {
            let d_idx = (y * w + x) * 3;
            dst[d_idx] = s0 / win;
            dst[d_idx + 1] = s1 / win;
            dst[d_idx + 2] = s2 / win;

            let add_y = (y as isize + r + 1).clamp(0, h as isize - 1) as usize;
            let rem_y = (y as isize - r).clamp(0, h as isize - 1) as usize;
            let a_idx = (add_y * w + x) * 3;
            let r_idx = (rem_y * w + x) * 3;
            s0 += src[a_idx] - src[r_idx];
            s1 += src[a_idx + 1] - src[r_idx + 1];
            s2 += src[a_idx + 2] - src[r_idx + 2];
        }
    }
}

fn box_blur_mask(mask: &[f32], w: usize, h: usize, radius: usize) -> Vec<f32> {
    if w == 0 || h == 0 || radius == 0 {
        return mask.to_vec();
    }
    let mut cur = mask.to_vec();
    let mut tmp = vec![0.0f32; w * h];
    let r = radius as isize;
    let win = (2 * radius + 1) as f32;

    for _ in 0..2 {
        for y in 0..h {
            let row = y * w;
            let mut sum = 0.0f32;
            for k in -r..=r {
                let sx = k.clamp(0, w as isize - 1) as usize;
                sum += cur[row + sx];
            }
            for x in 0..w {
                tmp[row + x] = sum / win;
                let add_x = (x as isize + r + 1).clamp(0, w as isize - 1) as usize;
                let rem_x = (x as isize - r).clamp(0, w as isize - 1) as usize;
                sum += cur[row + add_x] - cur[row + rem_x];
            }
        }
        for x in 0..w {
            let mut sum = 0.0f32;
            for k in -r..=r {
                let sy = k.clamp(0, h as isize - 1) as usize;
                sum += tmp[sy * w + x];
            }
            for y in 0..h {
                cur[y * w + x] = sum / win;
                let add_y = (y as isize + r + 1).clamp(0, h as isize - 1) as usize;
                let rem_y = (y as isize - r).clamp(0, h as isize - 1) as usize;
                sum += tmp[add_y * w + x] - tmp[rem_y * w + x];
            }
        }
    }
    cur
}

fn downsample_roi(
    rgb: &[f32],
    mask: &[bool],
    sw: usize,
    sh: usize,
    dw: usize,
    dh: usize,
) -> (Vec<f32>, Vec<bool>) {
    let mut out_rgb = vec![0.0f32; dw * dh * 3];
    let mut out_mask = vec![false; dw * dh];
    let sx_scale = sw as f32 / dw as f32;
    let sy_scale = sh as f32 / dh as f32;

    for dy in 0..dh {
        let y0 = ((dy as f32 * sy_scale).floor() as usize).min(sh - 1);
        let y1 = (((dy + 1) as f32 * sy_scale).ceil() as usize).clamp(y0 + 1, sh);
        for dx in 0..dw {
            let x0 = ((dx as f32 * sx_scale).floor() as usize).min(sw - 1);
            let x1 = (((dx + 1) as f32 * sx_scale).ceil() as usize).clamp(x0 + 1, sw);

            let mut sum = [0.0f32; 3];
            let mut unmasked_sum = [0.0f32; 3];
            let mut total_count = 0usize;
            let mut masked_count = 0usize;
            let mut unmasked_count = 0usize;

            for sy in y0..y1 {
                for sx in x0..x1 {
                    let sidx = sy * sw + sx;
                    total_count += 1;
                    sum[0] += rgb[sidx * 3];
                    sum[1] += rgb[sidx * 3 + 1];
                    sum[2] += rgb[sidx * 3 + 2];
                    if mask[sidx] {
                        masked_count += 1;
                    } else {
                        unmasked_count += 1;
                        unmasked_sum[0] += rgb[sidx * 3];
                        unmasked_sum[1] += rgb[sidx * 3 + 1];
                        unmasked_sum[2] += rgb[sidx * 3 + 2];
                    }
                }
            }

            let didx = dy * dw + dx;
            let is_masked = masked_count * 2 >= total_count;
            out_mask[didx] = is_masked;
            if !is_masked && unmasked_count > 0 {
                let d = unmasked_count as f32;
                out_rgb[didx * 3] = unmasked_sum[0] / d;
                out_rgb[didx * 3 + 1] = unmasked_sum[1] / d;
                out_rgb[didx * 3 + 2] = unmasked_sum[2] / d;
            } else {
                let d = total_count.max(1) as f32;
                out_rgb[didx * 3] = sum[0] / d;
                out_rgb[didx * 3 + 1] = sum[1] / d;
                out_rgb[didx * 3 + 2] = sum[2] / d;
            }
        }
    }
    (out_rgb, out_mask)
}

fn upsample_rgb_bilinear(src: &[f32], sw: usize, sh: usize, dw: usize, dh: usize) -> Vec<f32> {
    let mut out = vec![0.0f32; dw * dh * 3];
    for dy in 0..dh {
        let sy = if dh > 1 {
            (dy as f32 / (dh - 1) as f32) * (sh - 1) as f32
        } else {
            0.0
        };
        let y0 = (sy.floor() as usize).min(sh - 1);
        let y1 = (y0 + 1).min(sh - 1);
        let fy = sy - y0 as f32;
        for dx in 0..dw {
            let sx = if dw > 1 {
                (dx as f32 / (dw - 1) as f32) * (sw - 1) as f32
            } else {
                0.0
            };
            let x0 = (sx.floor() as usize).min(sw - 1);
            let x1 = (x0 + 1).min(sw - 1);
            let fx = sx - x0 as f32;

            let i00 = (y0 * sw + x0) * 3;
            let i10 = (y0 * sw + x1) * 3;
            let i01 = (y1 * sw + x0) * 3;
            let i11 = (y1 * sw + x1) * 3;
            let didx = (dy * dw + dx) * 3;
            for c in 0..3 {
                let top = src[i00 + c] * (1.0 - fx) + src[i10 + c] * fx;
                let bot = src[i01 + c] * (1.0 - fx) + src[i11 + c] * fx;
                out[didx + c] = top * (1.0 - fy) + bot * fy;
            }
        }
    }
    out
}

fn hole_max_dimension(mask: &[bool], w: usize, h: usize) -> usize {
    let mut min_x = w;
    let mut min_y = h;
    let mut max_x = 0usize;
    let mut max_y = 0usize;
    let mut any = false;
    for y in 0..h {
        for x in 0..w {
            if mask[y * w + x] {
                any = true;
                min_x = min_x.min(x);
                max_x = max_x.max(x);
                min_y = min_y.min(y);
                max_y = max_y.max(y);
            }
        }
    }
    if !any {
        0
    } else {
        (max_x - min_x + 1).max(max_y - min_y + 1)
    }
}

struct PyramidLevel {
    w: usize,
    h: usize,
    rgb: Vec<f32>,
    mask: Vec<bool>,
}

fn inpaint_multiscale(rgb: &[f32], mask: &[bool], w: usize, h: usize) -> Vec<f32> {
    let mut levels = vec![PyramidLevel {
        w,
        h,
        rgb: rgb.to_vec(),
        mask: mask.to_vec(),
    }];

    while levels.len() < 6 {
        let prev = levels.last().unwrap();
        let hole_dim = hole_max_dimension(&prev.mask, prev.w, prev.h);
        if hole_dim <= 20 || prev.w.min(prev.h) <= 32 {
            break;
        }
        let nw = (prev.w / 2).max(16);
        let nh = (prev.h / 2).max(16);
        let (nrgb, nmask) = downsample_roi(&prev.rgb, &prev.mask, prev.w, prev.h, nw, nh);
        if hole_max_dimension(&nmask, nw, nh) == 0 {
            break;
        }
        levels.push(PyramidLevel {
            w: nw,
            h: nh,
            rgb: nrgb,
            mask: nmask,
        });
    }

    let coarsest_idx = levels.len() - 1;
    for idx in (0..=coarsest_idx).rev() {
        if idx == coarsest_idx {
            let level = &mut levels[idx];
            harmonic_diffusion(&mut level.rgb, &level.mask, level.w, level.h, 80);
        } else {
            let upsampled = {
                let coarser = &levels[idx + 1];
                upsample_rgb_bilinear(
                    &coarser.rgb,
                    coarser.w,
                    coarser.h,
                    levels[idx].w,
                    levels[idx].h,
                )
            };
            let level = &mut levels[idx];
            for i in 0..(level.w * level.h) {
                if level.mask[i] {
                    level.rgb[i * 3] = upsampled[i * 3];
                    level.rgb[i * 3 + 1] = upsampled[i * 3 + 1];
                    level.rgb[i * 3 + 2] = upsampled[i * 3 + 2];
                }
            }
        }

        let level = &mut levels[idx];
        let em_passes = if idx == 0 { 1 } else { 2 };
        patchmatch_refine(&mut level.rgb, &level.mask, level.w, level.h, em_passes);
    }

    levels.into_iter().next().unwrap().rgb
}

fn harmonic_diffusion(rgb: &mut [f32], mask: &[bool], w: usize, h: usize, iterations: usize) {
    // Initialize masked pixels to mean of unmasked pixels first.
    let mut sum = [0.0f32; 3];
    let mut count = 0usize;
    for i in 0..(w * h) {
        if !mask[i] {
            sum[0] += rgb[i * 3];
            sum[1] += rgb[i * 3 + 1];
            sum[2] += rgb[i * 3 + 2];
            count += 1;
        }
    }
    if count == 0 {
        return;
    }
    let avg = [
        sum[0] / count as f32,
        sum[1] / count as f32,
        sum[2] / count as f32,
    ];
    for i in 0..(w * h) {
        if mask[i] {
            rgb[i * 3] = avg[0];
            rgb[i * 3 + 1] = avg[1];
            rgb[i * 3 + 2] = avg[2];
        }
    }

    let omega = 1.5f32;
    for _ in 0..iterations {
        for y in 0..h {
            for x in 0..w {
                let idx = y * w + x;
                if !mask[idx] {
                    continue;
                }
                let mut nsum = [0.0f32; 3];
                let mut ncount = 0.0f32;
                if x > 0 {
                    let ni = idx - 1;
                    nsum[0] += rgb[ni * 3];
                    nsum[1] += rgb[ni * 3 + 1];
                    nsum[2] += rgb[ni * 3 + 2];
                    ncount += 1.0;
                }
                if x + 1 < w {
                    let ni = idx + 1;
                    nsum[0] += rgb[ni * 3];
                    nsum[1] += rgb[ni * 3 + 1];
                    nsum[2] += rgb[ni * 3 + 2];
                    ncount += 1.0;
                }
                if y > 0 {
                    let ni = idx - w;
                    nsum[0] += rgb[ni * 3];
                    nsum[1] += rgb[ni * 3 + 1];
                    nsum[2] += rgb[ni * 3 + 2];
                    ncount += 1.0;
                }
                if y + 1 < h {
                    let ni = idx + w;
                    nsum[0] += rgb[ni * 3];
                    nsum[1] += rgb[ni * 3 + 1];
                    nsum[2] += rgb[ni * 3 + 2];
                    ncount += 1.0;
                }
                if ncount > 0.0 {
                    for c in 0..3 {
                        let target = nsum[c] / ncount;
                        rgb[idx * 3 + c] =
                            (rgb[idx * 3 + c] * (1.0 - omega) + target * omega).clamp(0.0, 255.0);
                    }
                }
            }
        }
    }
}

struct XorShift64(u64);

impl XorShift64 {
    fn next_u64(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x
    }

    fn gen_range(&mut self, low: isize, high_exclusive: isize) -> isize {
        if high_exclusive <= low {
            return low;
        }
        let span = (high_exclusive - low) as u64;
        low + (self.next_u64() % span) as isize
    }
}

fn patchmatch_refine(rgb: &mut [f32], mask: &[bool], w: usize, h: usize, em_passes: usize) {
    const PR: isize = 3; // 7x7 patch
    if w <= (PR as usize * 2 + 1) || h <= (PR as usize * 2 + 1) {
        return;
    }

    let min_c = PR as usize;
    let max_x = w - 1 - PR as usize;
    let max_y = h - 1 - PR as usize;

    let mut valid_src = vec![false; w * h];
    let mut valid_list: Vec<(usize, usize)> = Vec::new();
    for y in min_c..=max_y {
        for x in min_c..=max_x {
            let mut ok = true;
            'patch_check: for dy in -PR..=PR {
                let sy = (y as isize + dy) as usize;
                for dx in -PR..=PR {
                    let sx = (x as isize + dx) as usize;
                    if mask[sy * w + sx] {
                        ok = false;
                        break 'patch_check;
                    }
                }
            }
            if ok {
                valid_src[y * w + x] = true;
                valid_list.push((x, y));
            }
        }
    }

    if valid_list.is_empty() {
        harmonic_diffusion(rgb, mask, w, h, 40);
        return;
    }

    let mut need_nnf = vec![false; w * h];
    let mut active_coords: Vec<(usize, usize)> = Vec::new();
    for y in min_c..=max_y {
        for x in min_c..=max_x {
            let mut overlaps_mask = false;
            'overlap_check: for dy in -PR..=PR {
                let py = (y as isize + dy) as usize;
                for dx in -PR..=PR {
                    let px = (x as isize + dx) as usize;
                    if mask[py * w + px] {
                        overlaps_mask = true;
                        break 'overlap_check;
                    }
                }
            }
            if overlaps_mask {
                need_nnf[y * w + x] = true;
                active_coords.push((x, y));
            }
        }
    }

    if active_coords.is_empty() {
        return;
    }

    let mut rng = XorShift64(0x9E37_79B9_7F4A_7C15 ^ ((w as u64) << 16) ^ (h as u64));
    let mut nnf_x = vec![0usize; w * h];
    let mut nnf_y = vec![0usize; w * h];
    let mut nnf_cost = vec![f32::INFINITY; w * h];

    for &(x, y) in &active_coords {
        let idx = y * w + x;
        let pick = (rng.next_u64() as usize) % valid_list.len();
        let (sx, sy) = valid_list[pick];
        nnf_x[idx] = sx;
        nnf_y[idx] = sy;
    }

    for _pass in 0..em_passes {
        for &(x, y) in &active_coords {
            let idx = y * w + x;
            nnf_cost[idx] = patch_ssd(rgb, w, x, y, nnf_x[idx], nnf_y[idx], PR);
        }

        for iter in 0..4 {
            let forward = iter % 2 == 0;
            let iter_range: Box<dyn Iterator<Item = (usize, usize)>> = if forward {
                Box::new(active_coords.iter().copied())
            } else {
                Box::new(active_coords.iter().rev().copied())
            };

            for (x, y) in iter_range {
                let idx = y * w + x;
                let mut best_x = nnf_x[idx];
                let mut best_y = nnf_y[idx];
                let mut best_cost = nnf_cost[idx];

                let step: isize = if forward { -1 } else { 1 };

                // Neighbor in X
                let nx = x as isize + step;
                if nx >= min_c as isize && nx <= max_x as isize {
                    let nidx = y * w + nx as usize;
                    if need_nnf[nidx] {
                        let cand_x = nnf_x[nidx] as isize - step;
                        let cand_y = nnf_y[nidx] as isize;
                        if cand_x >= min_c as isize
                            && cand_x <= max_x as isize
                            && cand_y >= min_c as isize
                            && cand_y <= max_y as isize
                        {
                            let cx = cand_x as usize;
                            let cy = cand_y as usize;
                            if valid_src[cy * w + cx] {
                                let c = patch_ssd(rgb, w, x, y, cx, cy, PR);
                                if c < best_cost {
                                    best_cost = c;
                                    best_x = cx;
                                    best_y = cy;
                                }
                            }
                        }
                    }
                }

                // Neighbor in Y
                let ny = y as isize + step;
                if ny >= min_c as isize && ny <= max_y as isize {
                    let nidx = ny as usize * w + x;
                    if need_nnf[nidx] {
                        let cand_x = nnf_x[nidx] as isize;
                        let cand_y = nnf_y[nidx] as isize - step;
                        if cand_x >= min_c as isize
                            && cand_x <= max_x as isize
                            && cand_y >= min_c as isize
                            && cand_y <= max_y as isize
                        {
                            let cx = cand_x as usize;
                            let cy = cand_y as usize;
                            if valid_src[cy * w + cx] {
                                let c = patch_ssd(rgb, w, x, y, cx, cy, PR);
                                if c < best_cost {
                                    best_cost = c;
                                    best_x = cx;
                                    best_y = cy;
                                }
                            }
                        }
                    }
                }

                // Random search with exponentially shrinking radius.
                let mut radius = w.max(h) as isize;
                while radius >= 1 {
                    let lo_x = (best_x as isize - radius).max(min_c as isize);
                    let hi_x = (best_x as isize + radius).min(max_x as isize);
                    let lo_y = (best_y as isize - radius).max(min_c as isize);
                    let hi_y = (best_y as isize + radius).min(max_y as isize);

                    let cx = rng.gen_range(lo_x, hi_x + 1) as usize;
                    let cy = rng.gen_range(lo_y, hi_y + 1) as usize;
                    if valid_src[cy * w + cx] {
                        let c = patch_ssd(rgb, w, x, y, cx, cy, PR);
                        if c < best_cost {
                            best_cost = c;
                            best_x = cx;
                            best_y = cy;
                        }
                    }
                    radius /= 2;
                }

                // Also probe one guaranteed valid random source patch in case local windows miss.
                let pick = (rng.next_u64() as usize) % valid_list.len();
                let (rx, ry) = valid_list[pick];
                let rc = patch_ssd(rgb, w, x, y, rx, ry, PR);
                if rc < best_cost {
                    best_cost = rc;
                    best_x = rx;
                    best_y = ry;
                }

                nnf_x[idx] = best_x;
                nnf_y[idx] = best_y;
                nnf_cost[idx] = best_cost;
            }
        }

        // Weighted patch voting into masked pixels.
        let mut accum = vec![0.0f32; w * h * 3];
        let mut weights = vec![0.0f32; w * h];

        for &(px, py) in &active_coords {
            let pidx = py * w + px;
            let sx = nnf_x[pidx];
            let sy = nnf_y[pidx];
            let patch_w = 1.0 / (1.0 + nnf_cost[pidx] / 2500.0);

            for dy in -PR..=PR {
                let ty = (py as isize + dy) as usize;
                let src_y = (sy as isize + dy) as usize;
                for dx in -PR..=PR {
                    let tx = (px as isize + dx) as usize;
                    let tidx = ty * w + tx;
                    if !mask[tidx] {
                        continue;
                    }
                    let src_x = (sx as isize + dx) as usize;
                    let sidx = (src_y * w + src_x) * 3;
                    accum[tidx * 3] += rgb[sidx] * patch_w;
                    accum[tidx * 3 + 1] += rgb[sidx + 1] * patch_w;
                    accum[tidx * 3 + 2] += rgb[sidx + 2] * patch_w;
                    weights[tidx] += patch_w;
                }
            }
        }

        for i in 0..(w * h) {
            if mask[i] && weights[i] > 1e-6 {
                let w_inv = 1.0 / weights[i];
                rgb[i * 3] = (accum[i * 3] * w_inv).clamp(0.0, 255.0);
                rgb[i * 3 + 1] = (accum[i * 3 + 1] * w_inv).clamp(0.0, 255.0);
                rgb[i * 3 + 2] = (accum[i * 3 + 2] * w_inv).clamp(0.0, 255.0);
            }
        }
    }
}

#[inline]
fn patch_ssd(
    rgb: &[f32],
    w: usize,
    ax: usize,
    ay: usize,
    bx: usize,
    by: usize,
    pr: isize,
) -> f32 {
    let mut ssd = 0.0f32;
    for dy in -pr..=pr {
        let ay_row = ((ay as isize + dy) as usize) * w;
        let by_row = ((by as isize + dy) as usize) * w;
        for dx in -pr..=pr {
            let a_idx = (ay_row + (ax as isize + dx) as usize) * 3;
            let b_idx = (by_row + (bx as isize + dx) as usize) * 3;
            let d0 = rgb[a_idx] - rgb[b_idx];
            let d1 = rgb[a_idx + 1] - rgb[b_idx + 1];
            let d2 = rgb[a_idx + 2] - rgb[b_idx + 2];
            ssd += d0 * d0 + d1 * d1 + d2 * d2;
        }
    }
    ssd
}

fn apply_rotation_quarters(img: DynamicImage, quarters: i32) -> DynamicImage {
    match quarters.rem_euclid(4) {
        1 => img.rotate90(),
        2 => img.rotate180(),
        3 => img.rotate270(),
        _ => img,
    }
}

fn apply_crop(
    rgba: RgbaImage,
    crop_x: f32,
    crop_y: f32,
    crop_w: f32,
    crop_h: f32,
) -> RgbaImage {
    let (w, h) = rgba.dimensions();
    if w == 0 || h == 0 {
        return rgba;
    }

    let nx = crop_x.clamp(0.0, 0.99);
    let ny = crop_y.clamp(0.0, 0.99);
    let nw = crop_w.clamp(0.01, 1.0 - nx);
    let nh = crop_h.clamp(0.01, 1.0 - ny);

    if nx <= 0.001 && ny <= 0.001 && nw >= 0.999 && nh >= 0.999 {
        return rgba;
    }

    let px = ((nx * w as f32).round() as u32).min(w - 1);
    let py = ((ny * h as f32).round() as u32).min(h - 1);
    let pw = ((nw * w as f32).round() as u32).clamp(1, w - px);
    let ph = ((nh * h as f32).round() as u32).clamp(1, h - py);

    imageops::crop_imm(&rgba, px, py, pw, ph).to_image()
}

fn rotate_bilinear(src: &RgbaImage, degrees: f32) -> RgbaImage {
    let (w, h) = src.dimensions();
    if w == 0 || h == 0 {
        return src.clone();
    }
    let rad = -degrees.to_radians();
    let cos_a = rad.cos();
    let sin_a = rad.sin();
    let cx = (w as f32 - 1.0) * 0.5;
    let cy = (h as f32 - 1.0) * 0.5;

    let mut dst = RgbaImage::new(w, h);
    for y in 0..h {
        let dy = y as f32 - cy;
        for x in 0..w {
            let dx = x as f32 - cx;
            let sx = dx * cos_a - dy * sin_a + cx;
            let sy = dx * sin_a + dy * cos_a + cy;

            if sx >= 0.0 && sx <= (w - 1) as f32 && sy >= 0.0 && sy <= (h - 1) as f32 {
                let x0 = sx.floor() as u32;
                let y0 = sy.floor() as u32;
                let x1 = (x0 + 1).min(w - 1);
                let y1 = (y0 + 1).min(h - 1);
                let fx = sx - x0 as f32;
                let fy = sy - y0 as f32;

                let p00 = src.get_pixel(x0, y0).0;
                let p10 = src.get_pixel(x1, y0).0;
                let p01 = src.get_pixel(x0, y1).0;
                let p11 = src.get_pixel(x1, y1).0;

                let mut out = [0u8; 4];
                for c in 0..4 {
                    let top = p00[c] as f32 * (1.0 - fx) + p10[c] as f32 * fx;
                    let bot = p01[c] as f32 * (1.0 - fx) + p11[c] as f32 * fx;
                    let val = top * (1.0 - fy) + bot * fy;
                    out[c] = val.round().clamp(0.0, 255.0) as u8;
                }
                dst.put_pixel(x, y, Rgba(out));
            } else {
                dst.put_pixel(x, y, Rgba([0, 0, 0, 255]));
            }
        }
    }
    dst
}

fn apply_unsharp(rgba: &RgbaImage, sharpness: f32) -> RgbaImage {
    let blurred = imageops::blur(rgba, 1.0);
    let amount = sharpness.clamp(0.0, 1.0) * 1.4;
    let (w, h) = rgba.dimensions();
    let mut out = rgba.clone();

    for y in 0..h {
        for x in 0..w {
            let orig = rgba.get_pixel(x, y).0;
            let blur = blurred.get_pixel(x, y).0;
            let mut px = [0u8; 4];
            for c in 0..3 {
                let o = orig[c] as f32;
                let b = blur[c] as f32;
                px[c] = (o + (o - b) * amount).round().clamp(0.0, 255.0) as u8;
            }
            px[3] = orig[3];
            out.put_pixel(x, y, Rgba(px));
        }
    }
    out
}

fn apply_tone_adjustments(
    rgba: &mut RgbaImage,
    brightness: f32,
    contrast: f32,
    exposure: f32,
) {
    let exp_mult = 2.0_f32.powf(exposure);
    let bright_offset = brightness * 0.35;
    let contrast_scale = 1.0 + contrast;

    for pixel in rgba.pixels_mut() {
        for c in 0..3 {
            let mut v = pixel.0[c] as f32 / 255.0;
            v *= exp_mult;
            v += bright_offset;
            v = (v - 0.5) * contrast_scale + 0.5;
            pixel.0[c] = (v * 255.0).round().clamp(0.0, 255.0) as u8;
        }
    }
}

fn save_output(rgba: &RgbaImage, output_path: &str, quality: u8) -> Result<(), String> {
    let path = Path::new(output_path);
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)
            .map_err(|e| format!("Failed to create output dir: {e}"))?;
    }

    let ext = path
        .extension()
        .and_then(|e| e.to_str())
        .map(|s| s.to_ascii_lowercase())
        .unwrap_or_else(|| "jpg".to_string());

    if ext == "png" {
        DynamicImage::ImageRgba8(rgba.clone())
            .save_with_format(path, ImageFormat::Png)
            .map_err(|e| format!("Failed to encode PNG: {e}"))
    } else {
        let rgb = DynamicImage::ImageRgba8(rgba.clone()).to_rgb8();
        let file = File::create(path)
            .map_err(|e| format!("Failed to create output file '{output_path}': {e}"))?;
        let mut writer = BufWriter::new(file);
        let mut encoder = JpegEncoder::new_with_quality(&mut writer, quality.clamp(50, 100));
        encoder
            .encode_image(&rgb)
            .map_err(|e| format!("Failed to encode JPEG: {e}"))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn returns_engine_version() {
        assert_eq!(engine_version(), "memories-engine 0.1.0");
    }

    #[test]
    fn processes_rotates_crops_and_exports_jpeg() {
        let dir = std::env::temp_dir().join("memories_rust_test");
        std::fs::create_dir_all(&dir).unwrap();
        let in_path = dir.join("input.png");
        let out_path = dir.join("output.jpg");

        let mut img = RgbaImage::new(40, 20);
        for (x, y, px) in img.enumerate_pixels_mut() {
            *px = Rgba([(x * 6) as u8, (y * 12) as u8, 128, 255]);
        }
        img.save(&in_path).unwrap();

        let params = EditParams {
            brightness: 0.1,
            contrast: 0.15,
            exposure: 0.2,
            sharpness: 0.5,
            rotation_quarters: 1, // 40x20 -> 20x40
            straighten_degrees: 0.0,
            crop_x: 0.0,
            crop_y: 0.0,
            crop_w: 0.5, // 20 -> 10
            crop_h: 0.5, // 40 -> 20
            quality: 92,
        };

        let result = process_and_export_image(
            in_path.to_string_lossy().into_owned(),
            out_path.to_string_lossy().into_owned(),
            params,
        );
        assert!(result.is_ok(), "unexpected error: {:?}", result);
        assert!(out_path.exists());

        let exported = image::open(&out_path).unwrap();
        assert_eq!(exported.width(), 10);
        assert_eq!(exported.height(), 20);

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn selective_blur_keeps_masked_center_sharp_and_blurs_background() {
        let dir = Path::new(r"E:\Memories\rust\target\test_tmp\selective_blur");
        std::fs::create_dir_all(dir).unwrap();
        let in_path = dir.join("input.png");
        let out_path = dir.join("output.png");

        // High-frequency checkerboard across entire 120x120 image.
        let mut img = RgbaImage::new(120, 120);
        for (x, y, px) in img.enumerate_pixels_mut() {
            let v = if ((x / 2) + (y / 2)) % 2 == 0 { 240 } else { 20 };
            *px = Rgba([v, v, v, 255]);
        }
        img.save(&in_path).unwrap();

        let strokes = vec![MaskStroke {
            points: vec![0.5, 0.5],
            radius: 0.2,
        }];

        let res = apply_selective_blur(
            in_path.to_string_lossy().into_owned(),
            out_path.to_string_lossy().into_owned(),
            strokes,
            40.0,
            95,
        );
        assert!(res.is_ok(), "unexpected error: {:?}", res);

        let out = image::open(&out_path).unwrap().to_rgba8();
        // Center pixel (60, 60) should retain strong contrast vs (62, 60).
        let c0 = out.get_pixel(60, 60).0[0] as i32;
        let c1 = out.get_pixel(62, 60).0[0] as i32;
        assert!(
            (c0 - c1).abs() > 150,
            "expected sharp center, got c0={c0}, c1={c1}"
        );

        // Far corner background (10, 10) vs (12, 10) should be heavily blurred toward mid-gray.
        let b0 = out.get_pixel(10, 10).0[0] as i32;
        let b1 = out.get_pixel(12, 10).0[0] as i32;
        assert!(
            (b0 - b1).abs() < 25,
            "expected blurred background, got b0={b0}, b1={b1}"
        );

        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn remove_object_inpaint_fills_red_dot_on_uniform_background() {
        let dir = Path::new(r"E:\Memories\rust\target\test_tmp\inpaint");
        std::fs::create_dir_all(dir).unwrap();
        let in_path = dir.join("input.png");
        let out_path = dir.join("output.png");

        // Uniform sky-blue background with a bright red square object in the center.
        let mut img = RgbaImage::new(100, 100);
        for (x, y, px) in img.enumerate_pixels_mut() {
            if (44..=56).contains(&x) && (44..=56).contains(&y) {
                *px = Rgba([240, 20, 20, 255]);
            } else {
                *px = Rgba([70, 150, 220, 255]);
            }
        }
        img.save(&in_path).unwrap();

        let strokes = vec![MaskStroke {
            points: vec![0.45, 0.5, 0.55, 0.5],
            radius: 0.08,
        }];

        let res = remove_object_inpaint(
            in_path.to_string_lossy().into_owned(),
            out_path.to_string_lossy().into_owned(),
            strokes,
            95,
        );
        assert!(res.is_ok(), "unexpected error: {:?}", res);

        let out = image::open(&out_path).unwrap().to_rgba8();
        let center = out.get_pixel(50, 50).0;
        assert!(
            center[2] > center[0] + 80,
            "expected red dot replaced by blue background, got {:?}",
            center
        );

        let _ = std::fs::remove_dir_all(dir);
    }
}
