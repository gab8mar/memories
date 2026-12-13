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
            let v = blur_raw[idx + c] as f32 * m + sharp_raw[idx + c] as f32 * inv;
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
    let dilate_r = (w.min(h) / 300).clamp(2, 5) as i32;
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
    let margin = hole_w.max(hole_h).clamp(48, 120);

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

    const MAX_WORK_DIM: usize = 512;
    let max_side = roi_w.max(roi_h);
    let filled_roi_rgb = if max_side > MAX_WORK_DIM {
        let scale = MAX_WORK_DIM as f32 / max_side as f32;
        let work_w = ((roi_w as f32 * scale).round() as usize).max(16);
        let work_h = ((roi_h as f32 * scale).round() as usize).max(16);
        let (work_rgb, work_mask) = downsample_roi(&roi_rgb, &roi_mask, roi_w, roi_h, work_w, work_h);
        let filled_work = inpaint_criminisi(&work_rgb, &work_mask, work_w, work_h);
        upsample_rgb_bilinear(&filled_work, work_w, work_h, roi_w, roi_h)
    } else {
        inpaint_criminisi(&roi_rgb, &roi_mask, roi_w, roi_h)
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

fn inpaint_criminisi(rgb: &[f32], mask: &[bool], w: usize, h: usize) -> Vec<f32> {
    const PR: isize = 4; // 9x9 patch
    let mut work_rgb = rgb.to_vec();
    let total = w * h;
    if total == 0 || w <= (PR as usize * 2 + 2) || h <= (PR as usize * 2 + 2) {
        harmonic_diffusion(&mut work_rgb, mask, w, h, 60);
        return work_rgb;
    }

    let orig_known: Vec<bool> = mask.iter().map(|&m| !m).collect();
    let mut filled = orig_known.clone();
    let mut confidence: Vec<f32> = filled.iter().map(|&f| if f { 1.0 } else { 0.0 }).collect();

    let min_c = PR as usize;
    let max_x = w - 1 - PR as usize;
    let max_y = h - 1 - PR as usize;

    let mut valid_src = vec![false; total];
    let mut valid_list: Vec<(usize, usize)> = Vec::new();
    for y in min_c..=max_y {
        for x in min_c..=max_x {
            let mut ok = true;
            'src_check: for dy in -PR..=PR {
                let sy = (y as isize + dy) as usize;
                for dx in -PR..=PR {
                    let sx = (x as isize + dx) as usize;
                    if !orig_known[sy * w + sx] {
                        ok = false;
                        break 'src_check;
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
        harmonic_diffusion(&mut work_rgb, mask, w, h, 60);
        return work_rgb;
    }

    let luma_at = |buf: &[f32], x: usize, y: usize| -> f32 {
        let idx = (y * w + x) * 3;
        0.299 * buf[idx] + 0.587 * buf[idx + 1] + 0.114 * buf[idx + 2]
    };

    let mut front: Vec<(usize, usize)> = Vec::new();
    let max_iters = total + 16;

    for _iter in 0..max_iters {
        front.clear();
        for y in 0..h {
            for x in 0..w {
                let idx = y * w + x;
                if filled[idx] {
                    continue;
                }
                let has_filled_neighbor = (x > 0 && filled[idx - 1])
                    || (x + 1 < w && filled[idx + 1])
                    || (y > 0 && filled[idx - w])
                    || (y + 1 < h && filled[idx + w]);
                if has_filled_neighbor {
                    front.push((x, y));
                }
            }
        }

        if front.is_empty() {
            break;
        }

        let mut best_p = front[0];
        let mut best_prio = -1.0f32;
        let mut best_conf = 0.0f32;

        for &(px, py) in &front {
            let mut conf_sum = 0.0f32;
            let mut patch_area = 0.0f32;
            for dy in -PR..=PR {
                let yy = py as isize + dy;
                if yy < 0 || yy >= h as isize {
                    continue;
                }
                for dx in -PR..=PR {
                    let xx = px as isize + dx;
                    if xx < 0 || xx >= w as isize {
                        continue;
                    }
                    patch_area += 1.0;
                    let nidx = yy as usize * w + xx as usize;
                    if filled[nidx] {
                        conf_sum += confidence[nidx];
                    }
                }
            }
            let c_term = if patch_area > 0.0 {
                conf_sum / patch_area
            } else {
                0.0
            };

            // Boundary normal from Sobel gradient of `filled` indicator.
            let sample_f = |sx: isize, sy: isize| -> f32 {
                let cx = sx.clamp(0, w as isize - 1) as usize;
                let cy = sy.clamp(0, h as isize - 1) as usize;
                if filled[cy * w + cx] { 1.0 } else { 0.0 }
            };
            let px_i = px as isize;
            let py_i = py as isize;
            let nx_raw = (sample_f(px_i + 1, py_i - 1)
                + 2.0 * sample_f(px_i + 1, py_i)
                + sample_f(px_i + 1, py_i + 1))
                - (sample_f(px_i - 1, py_i - 1)
                    + 2.0 * sample_f(px_i - 1, py_i)
                    + sample_f(px_i - 1, py_i + 1));
            let ny_raw = (sample_f(px_i - 1, py_i + 1)
                + 2.0 * sample_f(px_i, py_i + 1)
                + sample_f(px_i + 1, py_i + 1))
                - (sample_f(px_i - 1, py_i - 1)
                    + 2.0 * sample_f(px_i, py_i - 1)
                    + sample_f(px_i + 1, py_i - 1));
            let n_len = (nx_raw * nx_raw + ny_raw * ny_raw).sqrt();
            let (nx, ny) = if n_len > 1e-5 {
                (nx_raw / n_len, ny_raw / n_len)
            } else {
                (0.0, 0.0)
            };

            // Max luminance gradient among filled pixels in 3x3 neighborhood.
            let mut max_grad_sq = -1.0f32;
            let mut iso_x = 0.0f32;
            let mut iso_y = 0.0f32;
            for oy in -1isize..=1 {
                let yy = py_i + oy;
                if yy < 1 || yy >= h as isize - 1 {
                    continue;
                }
                for ox in -1isize..=1 {
                    let xx = px_i + ox;
                    if xx < 1 || xx >= w as isize - 1 {
                        continue;
                    }
                    let xu = xx as usize;
                    let yu = yy as usize;
                    if !filled[yu * w + xu] {
                        continue;
                    }
                    if !(filled[yu * w + (xu - 1)]
                        && filled[yu * w + (xu + 1)]
                        && filled[(yu - 1) * w + xu]
                        && filled[(yu + 1) * w + xu])
                    {
                        continue;
                    }
                    let gx = 0.5 * (luma_at(&work_rgb, xu + 1, yu) - luma_at(&work_rgb, xu - 1, yu));
                    let gy = 0.5 * (luma_at(&work_rgb, xu, yu + 1) - luma_at(&work_rgb, xu, yu - 1));
                    let g_sq = gx * gx + gy * gy;
                    if g_sq > max_grad_sq {
                        max_grad_sq = g_sq;
                        // Isophote vector is perpendicular to gradient: (-gy, gx).
                        iso_x = -gy;
                        iso_y = gx;
                    }
                }
            }

            let d_term = ((iso_x * nx + iso_y * ny).abs() / 255.0) + 0.05;
            let prio = c_term * d_term;
            if prio > best_prio {
                best_prio = prio;
                best_p = (px, py);
                best_conf = c_term;
            }
        }

        let (px, py) = best_p;
        let eval_candidate = |qx: usize, qy: usize| -> f32 {
            let mut ssd = 0.0f32;
            let mut count = 0.0f32;
            for dy in -PR..=PR {
                let ty = py as isize + dy;
                if ty < 0 || ty >= h as isize {
                    continue;
                }
                let sy = (qy as isize + dy) as usize;
                for dx in -PR..=PR {
                    let tx = px as isize + dx;
                    if tx < 0 || tx >= w as isize {
                        continue;
                    }
                    let tidx = ty as usize * w + tx as usize;
                    if !filled[tidx] {
                        continue;
                    }
                    let sx = (qx as isize + dx) as usize;
                    let sidx = (sy * w + sx) * 3;
                    let d0 = work_rgb[tidx * 3] - work_rgb[sidx];
                    let d1 = work_rgb[tidx * 3 + 1] - work_rgb[sidx + 1];
                    let d2 = work_rgb[tidx * 3 + 2] - work_rgb[sidx + 2];
                    ssd += d0 * d0 + d1 * d1 + d2 * d2;
                    count += 1.0;
                }
            }
            let mean_ssd = if count > 0.0 { ssd / count } else { 1e9 };
            let dx_dist = qx as f32 - px as f32;
            let dy_dist = qy as f32 - py as f32;
            mean_ssd + 0.08 * (dx_dist * dx_dist + dy_dist * dy_dist)
        };

        let mut best_q = valid_list[0];
        let mut best_cost = f32::INFINITY;
        let mut found_local = false;

        let win_x0 = px.saturating_sub(56).max(min_c);
        let win_x1 = (px + 56).min(max_x);
        let win_y0 = py.saturating_sub(56).max(min_c);
        let win_y1 = (py + 56).min(max_y);

        let mut qy = win_y0;
        while qy <= win_y1 {
            let mut qx = win_x0;
            while qx <= win_x1 {
                if valid_src[qy * w + qx] {
                    found_local = true;
                    let cost = eval_candidate(qx, qy);
                    if cost < best_cost {
                        best_cost = cost;
                        best_q = (qx, qy);
                    }
                }
                qx += 2;
            }
            qy += 2;
        }

        if !found_local {
            let mut gy = min_c;
            while gy <= max_y {
                let mut gx = min_c;
                while gx <= max_x {
                    if valid_src[gy * w + gx] {
                        let cost = eval_candidate(gx, gy);
                        if cost < best_cost {
                            best_cost = cost;
                            best_q = (gx, gy);
                        }
                    }
                    gx += 2;
                }
                gy += 2;
            }
        }

        if best_cost.is_infinite() {
            for &(gx, gy) in &valid_list {
                let cost = eval_candidate(gx, gy);
                if cost < best_cost {
                    best_cost = cost;
                    best_q = (gx, gy);
                }
            }
        }

        // Refine around best_q at stride 1.
        let (rx0, ry0) = best_q;
        let ref_x0 = rx0.saturating_sub(2).max(min_c);
        let ref_x1 = (rx0 + 2).min(max_x);
        let ref_y0 = ry0.saturating_sub(2).max(min_c);
        let ref_y1 = (ry0 + 2).min(max_y);
        for sy in ref_y0..=ref_y1 {
            for sx in ref_x0..=ref_x1 {
                if valid_src[sy * w + sx] {
                    let cost = eval_candidate(sx, sy);
                    if cost < best_cost {
                        best_cost = cost;
                        best_q = (sx, sy);
                    }
                }
            }
        }

        // Gentle 25% clamped color-mean adjustment over overlap pixels.
        let (qx, qy) = best_q;
        let mut overlap_diff = [0.0f32; 3];
        let mut overlap_count = 0.0f32;
        for dy in -PR..=PR {
            let ty = py as isize + dy;
            if ty < 0 || ty >= h as isize {
                continue;
            }
            let sy = (qy as isize + dy) as usize;
            for dx in -PR..=PR {
                let tx = px as isize + dx;
                if tx < 0 || tx >= w as isize {
                    continue;
                }
                let tidx = ty as usize * w + tx as usize;
                if !filled[tidx] {
                    continue;
                }
                let sx = (qx as isize + dx) as usize;
                let sidx = (sy * w + sx) * 3;
                overlap_diff[0] += work_rgb[tidx * 3] - work_rgb[sidx];
                overlap_diff[1] += work_rgb[tidx * 3 + 1] - work_rgb[sidx + 1];
                overlap_diff[2] += work_rgb[tidx * 3 + 2] - work_rgb[sidx + 2];
                overlap_count += 1.0;
            }
        }

        let shift = if overlap_count > 0.0 {
            [
                (overlap_diff[0] / overlap_count * 0.25).clamp(-18.0, 18.0),
                (overlap_diff[1] / overlap_count * 0.25).clamp(-18.0, 18.0),
                (overlap_diff[2] / overlap_count * 0.25).clamp(-18.0, 18.0),
            ]
        } else {
            [0.0; 3]
        };

        for dy in -PR..=PR {
            let ty = py as isize + dy;
            if ty < 0 || ty >= h as isize {
                continue;
            }
            let sy = (qy as isize + dy) as usize;
            for dx in -PR..=PR {
                let tx = px as isize + dx;
                if tx < 0 || tx >= w as isize {
                    continue;
                }
                let tidx = ty as usize * w + tx as usize;
                if filled[tidx] {
                    continue;
                }
                let sx = (qx as isize + dx) as usize;
                let sidx = (sy * w + sx) * 3;
                work_rgb[tidx * 3] = (work_rgb[sidx] + shift[0]).clamp(0.0, 255.0);
                work_rgb[tidx * 3 + 1] = (work_rgb[sidx + 1] + shift[1]).clamp(0.0, 255.0);
                work_rgb[tidx * 3 + 2] = (work_rgb[sidx + 2] + shift[2]).clamp(0.0, 255.0);
                filled[tidx] = true;
                confidence[tidx] = best_conf;
            }
        }
    }

    work_rgb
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
    fn selective_blur_blurs_masked_center_and_keeps_background_sharp() {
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
        // Masked center pixel (60, 60) vs (62, 60) should be heavily blurred toward mid-gray.
        let c0 = out.get_pixel(60, 60).0[0] as i32;
        let c1 = out.get_pixel(62, 60).0[0] as i32;
        assert!(
            (c0 - c1).abs() < 25,
            "expected blurred masked center, got c0={c0}, c1={c1}"
        );

        // Unmasked corner background (10, 10) vs (12, 10) should remain sharp.
        let b0 = out.get_pixel(10, 10).0[0] as i32;
        let b1 = out.get_pixel(12, 10).0[0] as i32;
        assert!(
            (b0 - b1).abs() > 150,
            "expected sharp unmasked background, got b0={b0}, b1={b1}"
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
