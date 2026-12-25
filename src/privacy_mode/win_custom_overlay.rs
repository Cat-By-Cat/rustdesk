use super::custom_image::{configured_custom_image, render_image_to_bgra};
use hbb_common::log;
use image::RgbaImage;
use std::{
    collections::HashMap,
    mem::size_of,
    ptr::{null, null_mut},
    sync::Mutex,
};
use winapi::{
    shared::{
        minwindef::{BOOL, DWORD, FALSE, LPARAM, LRESULT, TRUE, UINT, WPARAM},
        windef::{HDC, HMONITOR, HWND, RECT},
    },
    um::{libloaderapi::GetModuleHandleW, winuser::*},
};

pub const CUSTOM_PRIVACY_WINDOW_CLASS: &str = "RustDeskCustomPrivacyWindowClass";
pub const CUSTOM_PRIVACY_WINDOW_NAME: &str = "RustDeskCustomPrivacyWindow";

const WDA_EXCLUDEFROMCAPTURE: DWORD = 0x0000_0011;
const WM_REBUILD_MONITORS: UINT = WM_APP + 22;
const TIMER_KEEP_TOPMOST: usize = 1;
const BI_RGB_W: DWORD = 0;
const DIB_RGB_COLORS_W: UINT = 0;

#[repr(C)]
struct BitmapInfoHeader {
    bi_size: DWORD,
    bi_width: i32,
    bi_height: i32,
    bi_planes: u16,
    bi_bit_count: u16,
    bi_compression: DWORD,
    bi_size_image: DWORD,
    bi_x_pels_per_meter: i32,
    bi_y_pels_per_meter: i32,
    bi_clr_used: DWORD,
    bi_clr_important: DWORD,
}

#[repr(C)]
struct BitmapInfo {
    bmi_header: BitmapInfoHeader,
    bmi_colors: [DWORD; 1],
}

#[link(name = "user32")]
extern "system" {
    fn SetWindowDisplayAffinity(hwnd: HWND, dwAffinity: DWORD) -> BOOL;
}

#[link(name = "gdi32")]
extern "system" {
    fn SetDIBitsToDevice(
        hdc: HDC,
        x_dest: i32,
        y_dest: i32,
        w: DWORD,
        h: DWORD,
        x_src: i32,
        y_src: i32,
        start_scan: UINT,
        c_lines: UINT,
        lpv_bits: *const std::ffi::c_void,
        lpbmi: *const BitmapInfo,
        color_use: UINT,
    ) -> i32;
}

struct WindowBuffer {
    width: i32,
    height: i32,
    bgra: Vec<u8>,
}

lazy_static::lazy_static! {
    static ref WINDOW_BUFFERS: Mutex<HashMap<usize, WindowBuffer>> = Mutex::new(HashMap::new());
}

fn to_wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(std::iter::once(0)).collect()
}

fn enum_monitors() -> Vec<RECT> {
    unsafe extern "system" fn proc(
        hmon: HMONITOR,
        _hdc: HDC,
        _rc: *mut RECT,
        lparam: LPARAM,
    ) -> BOOL {
        let rects = &mut *(lparam as *mut Vec<RECT>);
        let mut info: MONITORINFO = std::mem::zeroed();
        info.cbSize = size_of::<MONITORINFO>() as DWORD;
        if GetMonitorInfoW(hmon, &mut info) != FALSE {
            rects.push(info.rcMonitor);
        }
        TRUE
    }
    let mut rects = Vec::new();
    unsafe {
        EnumDisplayMonitors(
            null_mut(),
            null(),
            Some(proc),
            &mut rects as *mut Vec<RECT> as LPARAM,
        );
    }
    rects
}

unsafe extern "system" fn wnd_proc(
    hwnd: HWND,
    msg: UINT,
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    match msg {
        WM_PAINT => {
            let mut ps: PAINTSTRUCT = std::mem::zeroed();
            let hdc = BeginPaint(hwnd, &mut ps);
            if let Some(buf) = WINDOW_BUFFERS.lock().unwrap().get(&(hwnd as usize)) {
                let bmi = BitmapInfo {
                    bmi_header: BitmapInfoHeader {
                        bi_size: size_of::<BitmapInfoHeader>() as DWORD,
                        bi_width: buf.width,
                        bi_height: -buf.height,
                        bi_planes: 1,
                        bi_bit_count: 32,
                        bi_compression: BI_RGB_W,
                        bi_size_image: 0,
                        bi_x_pels_per_meter: 0,
                        bi_y_pels_per_meter: 0,
                        bi_clr_used: 0,
                        bi_clr_important: 0,
                    },
                    bmi_colors: [0],
                };
                SetDIBitsToDevice(
                    hdc,
                    0,
                    0,
                    buf.width as DWORD,
                    buf.height as DWORD,
                    0,
                    0,
                    0,
                    buf.height as UINT,
                    buf.bgra.as_ptr() as *const std::ffi::c_void,
                    &bmi,
                    DIB_RGB_COLORS_W,
                );
            }
            EndPaint(hwnd, &ps);
            0
        }
        WM_ERASEBKGND => 1,
        WM_MOUSEACTIVATE => MA_NOACTIVATE as LRESULT,
        WM_DISPLAYCHANGE => {
            PostMessageW(hwnd, WM_REBUILD_MONITORS, 0, 0);
            0
        }
        WM_CLOSE => {
            PostQuitMessage(0);
            0
        }
        _ => DefWindowProcW(hwnd, msg, wparam, lparam),
    }
}

fn destroy_windows(windows: &mut Vec<HWND>) {
    let mut map = WINDOW_BUFFERS.lock().unwrap();
    for hwnd in windows.drain(..) {
        map.remove(&(hwnd as usize));
        unsafe {
            KillTimer(hwnd, TIMER_KEEP_TOPMOST);
            DestroyWindow(hwnd);
        }
    }
}

unsafe fn create_monitor_windows(
    hinst: winapi::shared::minwindef::HINSTANCE,
    class_name: &[u16],
    window_name: &[u16],
    src: &RgbaImage,
    fit_mode: &str,
    windows: &mut Vec<HWND>,
) -> bool {
    destroy_windows(windows);
    let monitors = enum_monitors();
    if monitors.is_empty() {
        return false;
    }
    for rc in monitors {
        let w = rc.right - rc.left;
        let h = rc.bottom - rc.top;
        if w <= 0 || h <= 0 {
            continue;
        }
        let bgra = render_image_to_bgra(src, w as u32, h as u32, fit_mode);
        let hwnd = CreateWindowExW(
            WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
            class_name.as_ptr(),
            window_name.as_ptr(),
            WS_POPUP | WS_VISIBLE,
            rc.left,
            rc.top,
            w,
            h,
            null_mut(),
            null_mut(),
            hinst,
            null_mut(),
        );
        if hwnd.is_null() {
            destroy_windows(windows);
            return false;
        }
        if SetWindowDisplayAffinity(hwnd, WDA_EXCLUDEFROMCAPTURE) == FALSE {
            log::error!(
                "Custom privacy overlay: SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE) failed"
            );
            DestroyWindow(hwnd);
            destroy_windows(windows);
            return false;
        }
        WINDOW_BUFFERS.lock().unwrap().insert(
            hwnd as usize,
            WindowBuffer {
                width: w,
                height: h,
                bgra,
            },
        );
        ShowWindow(hwnd, SW_SHOWNOACTIVATE);
        InvalidateRect(hwnd, null(), TRUE);
        windows.push(hwnd);
    }
    if let Some(&first) = windows.first() {
        SetTimer(first, TIMER_KEEP_TOPMOST, 500, None);
    }
    !windows.is_empty()
}

pub fn run() {
    let Some((image_path, fit_mode)) = configured_custom_image() else {
        log::warn!("Custom privacy overlay: no valid custom image configured");
        return;
    };
    let src = match image::open(&image_path) {
        Ok(img) => img.to_rgba8(),
        Err(e) => {
            log::error!(
                "Custom privacy overlay: failed to load image {}: {}",
                image_path,
                e
            );
            return;
        }
    };

    unsafe {
        let hinst = GetModuleHandleW(null());
        let class_name = to_wide(CUSTOM_PRIVACY_WINDOW_CLASS);
        let window_name = to_wide(CUSTOM_PRIVACY_WINDOW_NAME);

        let mut wc: WNDCLASSEXW = std::mem::zeroed();
        wc.cbSize = size_of::<WNDCLASSEXW>() as UINT;
        wc.lpfnWndProc = Some(wnd_proc);
        wc.hInstance = hinst;
        wc.lpszClassName = class_name.as_ptr();
        RegisterClassExW(&wc);

        let mut windows = Vec::new();
        if !create_monitor_windows(hinst, &class_name, &window_name, &src, fit_mode, &mut windows) {
            return;
        }

        let mut msg: MSG = std::mem::zeroed();
        while GetMessageW(&mut msg, null_mut(), 0, 0) > 0 {
            if msg.message == WM_DISPLAYCHANGE || msg.message == WM_REBUILD_MONITORS {
                if !create_monitor_windows(
                    hinst,
                    &class_name,
                    &window_name,
                    &src,
                    fit_mode,
                    &mut windows,
                ) {
                    break;
                }
                continue;
            }
            if msg.message == WM_TIMER && msg.wParam == TIMER_KEEP_TOPMOST {
                for &hwnd in &windows {
                    SetWindowPos(
                        hwnd,
                        HWND_TOPMOST,
                        0,
                        0,
                        0,
                        0,
                        SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE,
                    );
                }
                continue;
            }
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        destroy_windows(&mut windows);
    }
}
