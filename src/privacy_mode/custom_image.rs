use base::config::keys;
use hbb_common::config::Config;
use image::{imageops::FilterType, RgbaImage};
use std::path::Path;

pub const FIT_COVER: &str = "cover";
pub const FIT_CONTAIN: &str = "contain";

pub fn normalize_fit_mode(mode: &str) -> &'static str {
    if mode.eq_ignore_ascii_case(FIT_CONTAIN) {
        FIT_CONTAIN
    } else {
        FIT_COVER
    }
}

pub fn configured_custom_image() -> Option<(String, &'static str)> {
    let raw_path = Config::get_option(keys::OPTION_PRIVACY_MODE_CUSTOM_IMAGE);
    let trimmed = raw_path.trim();
    if trimmed.is_empty() || !Path::new(trimmed).is_file() {
        return None;
    }
    let fit = normalize_fit_mode(&Config::get_option(keys::OPTION_PRIVACY_MODE_IMAGE_FIT));
    Some((trimmed.to_owned(), fit))
}

/// Renders `src` into a tightly packed top-down BGRA buffer of size `dst_w * dst_h * 4`.
pub fn render_image_to_bgra(
    src: &RgbaImage,
    dst_w: u32,
    dst_h: u32,
    fit_mode: &str,
) -> Vec<u8> {
    let dst_w = dst_w.max(1);
    let dst_h = dst_h.max(1);
    let mut out = vec![0u8; (dst_w as usize) * (dst_h as usize) * 4];
    // Initialize alpha channel to opaque black (B=0, G=0, R=0, A=255).
    for px in out.chunks_exact_mut(4) {
        px[3] = 255;
    }
    let (src_w, src_h) = src.dimensions();
    if src_w == 0 || src_h == 0 {
        return out;
    }

    let scale_x = dst_w as f64 / src_w as f64;
    let scale_y = dst_h as f64 / src_h as f64;
    let is_contain = normalize_fit_mode(fit_mode) == FIT_CONTAIN;
    let scale = if is_contain {
        scale_x.min(scale_y)
    } else {
        scale_x.max(scale_y)
    };

    let scaled_w = ((src_w as f64 * scale).round() as u32).max(1);
    let scaled_h = ((src_h as f64 * scale).round() as u32).max(1);
    let resized = image::imageops::resize(src, scaled_w, scaled_h, FilterType::Triangle);

    let (src_off_x, dst_off_x, copy_w) = if scaled_w >= dst_w {
        ((scaled_w - dst_w) / 2, 0u32, dst_w)
    } else {
        (0u32, (dst_w - scaled_w) / 2, scaled_w)
    };
    let (src_off_y, dst_off_y, copy_h) = if scaled_h >= dst_h {
        ((scaled_h - dst_h) / 2, 0u32, dst_h)
    } else {
        (0u32, (dst_h - scaled_h) / 2, scaled_h)
    };

    let raw = resized.as_raw();
    for y in 0..copy_h {
        let sy = (src_off_y + y) as usize;
        let dy = (dst_off_y + y) as usize;
        for x in 0..copy_w {
            let sx = (src_off_x + x) as usize;
            let dx = (dst_off_x + x) as usize;
            let si = (sy * scaled_w as usize + sx) * 4;
            let di = (dy * dst_w as usize + dx) * 4;
            out[di] = raw[si + 2];     // B
            out[di + 1] = raw[si + 1]; // G
            out[di + 2] = raw[si];     // R
            out[di + 3] = 255;         // A
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::Rgba;

    #[test]
    fn render_contain_letterboxes_and_converts_bgra() {
        // 4x2 pure red image rendered into 4x4 with contain -> rows 0 & 3 black, rows 1 & 2 red.
        let src = RgbaImage::from_pixel(4, 2, Rgba([220, 40, 20, 255]));
        let buf = render_image_to_bgra(&src, 4, 4, FIT_CONTAIN);
        assert_eq!(buf.len(), 4 * 4 * 4);
        // Top row (y=0) is black letterbox
        assert_eq!(&buf[0..4], &[0, 0, 0, 255]);
        // Center row (y=1) is BGRA(20, 40, 220, 255)
        let row1 = 4 * 4;
        assert_eq!(&buf[row1..row1 + 4], &[20, 40, 220, 255]);
    }

    #[test]
    fn render_cover_fills_entire_destination() {
        let src = RgbaImage::from_pixel(4, 2, Rgba([10, 120, 240, 255]));
        let buf = render_image_to_bgra(&src, 4, 4, FIT_COVER);
        assert_eq!(buf.len(), 4 * 4 * 4);
        assert_eq!(&buf[0..4], &[240, 120, 10, 255]);
        let last = buf.len() - 4;
        assert_eq!(&buf[last..], &[240, 120, 10, 255]);
    }
}
