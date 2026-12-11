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
}
