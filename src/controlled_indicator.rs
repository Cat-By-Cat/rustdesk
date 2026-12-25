use std::sync::Mutex;

lazy_static::lazy_static! {
    static ref LAST_LABEL: Mutex<Option<String>> = Mutex::new(None);
}

fn format_peer_id(id: &str) -> String {
    let trimmed = id.trim();
    if trimmed.len() >= 6 && trimmed.chars().all(|c| c.is_ascii_digit()) {
        let mut out = String::with_capacity(trimmed.len() + trimmed.len() / 3);
        let first_group = trimmed.len() % 3;
        let mut idx = 0;
        if first_group > 0 {
            out.push_str(&trimmed[..first_group]);
            idx = first_group;
        }
        while idx < trimmed.len() {
            if !out.is_empty() {
                out.push(' ');
            }
            out.push_str(&trimmed[idx..idx + 3]);
            idx += 3;
        }
        out
    } else {
        trimmed.to_owned()
    }
}

pub fn format_indicator_label(clients: &[(i32, String, String)]) -> Option<String> {
    if clients.is_empty() {
        return None;
    }
    let (_, name, peer_id) = &clients[0];
    let name = name.trim();
    let formatted_id = format_peer_id(peer_id);
    if clients.len() == 1 {
        if !name.is_empty() && name != peer_id.trim() {
            Some(format!("正在被远程控制 · {name} ({formatted_id})"))
        } else if !formatted_id.is_empty() {
            Some(format!("正在被远程控制 · {formatted_id}"))
        } else {
            Some("正在被远程控制".to_owned())
        }
    } else {
        let lead = if !name.is_empty() {
            name.to_owned()
        } else {
            formatted_id
        };
        if lead.is_empty() {
            Some(format!("正在被 {} 台设备远程控制", clients.len()))
        } else {
            Some(format!("正在被 {} 台设备远程控制 · {} 等", clients.len(), lead))
        }
    }
}

pub fn sync_controlled_clients(clients: &[(i32, String, String)]) {
    let next_label = format_indicator_label(clients);
    {
        let mut guard = LAST_LABEL.lock().unwrap();
        if *guard == next_label {
            return;
        }
        *guard = next_label.clone();
    }
    apply_platform_indicator(next_label);
}

#[cfg(target_os = "macos")]
fn apply_platform_indicator(label: Option<String>) {
    use std::ffi::CString;
    extern "C" {
        fn MacSetControlledIndicator(active: bool, label: *const std::os::raw::c_char);
    }
    match label {
        Some(text) => {
            if let Ok(cstr) = CString::new(text) {
                unsafe { MacSetControlledIndicator(true, cstr.as_ptr()) };
            }
        }
        None => {
            unsafe { MacSetControlledIndicator(false, std::ptr::null()) };
        }
    }
}

#[cfg(target_os = "windows")]
fn apply_platform_indicator(label: Option<String>) {
    win_impl::update(label);
}

#[cfg(not(any(target_os = "windows", target_os = "macos")))]
fn apply_platform_indicator(_label: Option<String>) {}

#[cfg(target_os = "windows")]
mod win_impl {
    use hbb_common::log;
    use std::{
        mem::size_of,
        ptr::{null, null_mut},
        sync::{
            atomic::{AtomicU32, Ordering},
            Mutex,
        },
    };
    use winapi::{
        shared::{
            minwindef::{BOOL, DWORD, FALSE, HINSTANCE, LPARAM, LRESULT, TRUE, UINT, WPARAM},
            windef::{COLORREF, HBRUSH, HDC, HFONT, HGDIOBJ, HMONITOR, HWND, RECT},
        },
        um::{
            libloaderapi::GetModuleHandleW,
            processthreadsapi::GetCurrentThreadId,
            winuser::*,
        },
    };

    const WDA_EXCLUDEFROMCAPTURE: DWORD = 0x0000_0011;
    const WM_UPDATE_INDICATOR: UINT = WM_APP + 21;
    const TIMER_KEEP_TOPMOST: usize = 1;
    const BORDER_THICKNESS: i32 = 6;
    const BANNER_WIDTH: i32 = 420;
    const BANNER_HEIGHT: i32 = 34;
    const TRANSPARENT_BK: i32 = 1;
    const FW_SEMIBOLD_W: i32 = 600;
    const DEFAULT_CHARSET_W: DWORD = 1;
    const CLEARTYPE_QUALITY_W: DWORD = 5;

    const BORDER_CLASS: &str = "RustDeskControlledBorderClass";
    const BANNER_CLASS: &str = "RustDeskControlledBannerClass";

    #[link(name = "user32")]
    extern "system" {
        fn SetWindowDisplayAffinity(hwnd: HWND, dwAffinity: DWORD) -> BOOL;
    }

    #[link(name = "gdi32")]
    extern "system" {
        fn CreateSolidBrush(color: COLORREF) -> HBRUSH;
        fn DeleteObject(ho: HGDIOBJ) -> BOOL;
        fn SelectObject(hdc: HDC, h: HGDIOBJ) -> HGDIOBJ;
        fn SetBkMode(hdc: HDC, mode: i32) -> i32;
        fn SetTextColor(hdc: HDC, color: COLORREF) -> COLORREF;
        fn CreateFontW(
            c_height: i32,
            c_width: i32,
            c_escapement: i32,
            c_orientation: i32,
            c_weight: i32,
            b_italic: DWORD,
            b_underline: DWORD,
            b_strike_out: DWORD,
            i_char_set: DWORD,
            i_out_precision: DWORD,
            i_clip_precision: DWORD,
            i_quality: DWORD,
            i_pitch_and_family: DWORD,
            psz_face_name: *const u16,
        ) -> HFONT;
    }

    #[inline]
    const fn rgb(r: u8, g: u8, b: u8) -> COLORREF {
        (r as u32) | ((g as u32) << 8) | ((b as u32) << 16)
    }

    fn to_wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(std::iter::once(0)).collect()
    }

    lazy_static::lazy_static! {
        static ref TARGET_LABEL: Mutex<Option<String>> = Mutex::new(None);
    }
    static WORKER_THREAD_ID: AtomicU32 = AtomicU32::new(0);

    pub fn update(label: Option<String>) {
        *TARGET_LABEL.lock().unwrap() = label;
        let tid = WORKER_THREAD_ID.load(Ordering::Acquire);
        if tid != 0 {
            unsafe {
                PostThreadMessageW(tid, WM_UPDATE_INDICATOR, 0, 0);
            }
            return;
        }
        if TARGET_LABEL.lock().unwrap().is_none() {
            return;
        }
        let (tx, rx) = std::sync::mpsc::channel::<u32>();
        if let Err(e) = std::thread::Builder::new()
            .name("controlled-indicator".to_owned())
            .spawn(move || run_worker(tx))
        {
            log::warn!("Failed to spawn controlled indicator thread: {}", e);
            return;
        }
        if let Ok(tid) = rx.recv() {
            WORKER_THREAD_ID.store(tid, Ordering::Release);
            unsafe {
                PostThreadMessageW(tid, WM_UPDATE_INDICATOR, 0, 0);
            }
        }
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

    fn destroy_all(windows: &mut Vec<HWND>) {
        for hwnd in windows.drain(..) {
            unsafe {
                KillTimer(hwnd, TIMER_KEEP_TOPMOST);
                DestroyWindow(hwnd);
            }
        }
    }

    unsafe fn create_strip(
        hinst: HINSTANCE,
        class_name: &[u16],
        x: i32,
        y: i32,
        w: i32,
        h: i32,
        alpha: u8,
    ) -> Option<HWND> {
        let ex_style = WS_EX_TOPMOST
            | WS_EX_TOOLWINDOW
            | WS_EX_LAYERED
            | WS_EX_TRANSPARENT
            | WS_EX_NOACTIVATE;
        let hwnd = CreateWindowExW(
            ex_style,
            class_name.as_ptr(),
            null(),
            WS_POPUP | WS_VISIBLE,
            x,
            y,
            w,
            h,
            null_mut(),
            null_mut(),
            hinst,
            null_mut(),
        );
        if hwnd.is_null() {
            return None;
        }
        SetLayeredWindowAttributes(hwnd, 0, alpha, LWA_ALPHA);
        let _ = SetWindowDisplayAffinity(hwnd, WDA_EXCLUDEFROMCAPTURE);
        ShowWindow(hwnd, SW_SHOWNOACTIVATE);
        Some(hwnd)
    }

    unsafe fn rebuild_windows(
        hinst: HINSTANCE,
        border_class: &[u16],
        banner_class: &[u16],
        windows: &mut Vec<HWND>,
        label: &Option<String>,
    ) {
        destroy_all(windows);
        if label.is_none() {
            return;
        }
        for rc in enum_monitors() {
            let w = rc.right - rc.left;
            let h = rc.bottom - rc.top;
            if w <= 0 || h <= 0 {
                continue;
            }
            let t = BORDER_THICKNESS.min(w / 4).min(h / 4).max(2);
            for (x, y, sw, sh) in [
                (rc.left, rc.top, w, t),
                (rc.left, rc.bottom - t, w, t),
                (rc.left, rc.top + t, t, (h - 2 * t).max(1)),
                (rc.right - t, rc.top + t, t, (h - 2 * t).max(1)),
            ] {
                if let Some(hwnd) = create_strip(hinst, border_class, x, y, sw, sh, 232) {
                    windows.push(hwnd);
                }
            }
            let bw = BANNER_WIDTH.min(w - 2 * t).max(180);
            let bx = rc.left + (w - bw) / 2;
            let by = rc.top + t;
            if let Some(hwnd) = create_strip(hinst, banner_class, bx, by, bw, BANNER_HEIGHT, 242) {
                InvalidateRect(hwnd, null(), TRUE);
                windows.push(hwnd);
            }
        }
        if let Some(&first) = windows.first() {
            SetTimer(first, TIMER_KEEP_TOPMOST, 1000, None);
        }
    }

    unsafe extern "system" fn border_wnd_proc(
        hwnd: HWND,
        msg: UINT,
        wparam: WPARAM,
        lparam: LPARAM,
    ) -> LRESULT {
        match msg {
            WM_PAINT => {
                let mut ps: PAINTSTRUCT = std::mem::zeroed();
                let hdc = BeginPaint(hwnd, &mut ps);
                let mut rc: RECT = std::mem::zeroed();
                GetClientRect(hwnd, &mut rc);
                let brush = CreateSolidBrush(rgb(229, 57, 53));
                FillRect(hdc, &rc, brush);
                DeleteObject(brush as _);
                EndPaint(hwnd, &ps);
                0
            }
            WM_DISPLAYCHANGE => {
                PostThreadMessageW(GetCurrentThreadId(), WM_UPDATE_INDICATOR, 0, 0);
                0
            }
            WM_NCHITTEST => HTTRANSPARENT,
            WM_MOUSEACTIVATE => MA_NOACTIVATE as LRESULT,
            _ => DefWindowProcW(hwnd, msg, wparam, lparam),
        }
    }

    unsafe extern "system" fn banner_wnd_proc(
        hwnd: HWND,
        msg: UINT,
        wparam: WPARAM,
        lparam: LPARAM,
    ) -> LRESULT {
        match msg {
            WM_PAINT => {
                let mut ps: PAINTSTRUCT = std::mem::zeroed();
                let hdc = BeginPaint(hwnd, &mut ps);
                let mut rc: RECT = std::mem::zeroed();
                GetClientRect(hwnd, &mut rc);
                let brush = CreateSolidBrush(rgb(211, 47, 47));
                FillRect(hdc, &rc, brush);
                DeleteObject(brush as _);

                let text = TARGET_LABEL
                    .lock()
                    .unwrap()
                    .clone()
                    .unwrap_or_else(|| "正在被远程控制".to_owned());
                let wide = to_wide(&text);
                let face = to_wide("Microsoft YaHei UI");
                let font = CreateFontW(
                    -16,
                    0,
                    0,
                    0,
                    FW_SEMIBOLD_W,
                    0,
                    0,
                    0,
                    DEFAULT_CHARSET_W,
                    0,
                    0,
                    CLEARTYPE_QUALITY_W,
                    0,
                    face.as_ptr(),
                );
                let old_font = if !font.is_null() {
                    SelectObject(hdc, font as _)
                } else {
                    null_mut()
                };
                SetBkMode(hdc, TRANSPARENT_BK);
                SetTextColor(hdc, rgb(255, 255, 255));
                let mut text_rc = rc;
                text_rc.left += 10;
                text_rc.right -= 10;
                DrawTextW(
                    hdc,
                    wide.as_ptr(),
                    (wide.len().saturating_sub(1)) as i32,
                    &mut text_rc,
                    DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS,
                );
                if !old_font.is_null() {
                    SelectObject(hdc, old_font);
                }
                if !font.is_null() {
                    DeleteObject(font as _);
                }
                EndPaint(hwnd, &ps);
                0
            }
            WM_DISPLAYCHANGE => {
                PostThreadMessageW(GetCurrentThreadId(), WM_UPDATE_INDICATOR, 0, 0);
                0
            }
            WM_NCHITTEST => HTTRANSPARENT,
            WM_MOUSEACTIVATE => MA_NOACTIVATE as LRESULT,
            _ => DefWindowProcW(hwnd, msg, wparam, lparam),
        }
    }

    fn run_worker(ready_tx: std::sync::mpsc::Sender<u32>) {
        unsafe {
            let hinst = GetModuleHandleW(null());
            let border_class = to_wide(BORDER_CLASS);
            let banner_class = to_wide(BANNER_CLASS);

            let mut wc_border: WNDCLASSEXW = std::mem::zeroed();
            wc_border.cbSize = size_of::<WNDCLASSEXW>() as UINT;
            wc_border.lpfnWndProc = Some(border_wnd_proc);
            wc_border.hInstance = hinst;
            wc_border.lpszClassName = border_class.as_ptr();
            RegisterClassExW(&wc_border);

            let mut wc_banner: WNDCLASSEXW = std::mem::zeroed();
            wc_banner.cbSize = size_of::<WNDCLASSEXW>() as UINT;
            wc_banner.lpfnWndProc = Some(banner_wnd_proc);
            wc_banner.hInstance = hinst;
            wc_banner.lpszClassName = banner_class.as_ptr();
            RegisterClassExW(&wc_banner);

            let mut msg: MSG = std::mem::zeroed();
            PeekMessageW(&mut msg, null_mut(), WM_USER, WM_USER, PM_NOREMOVE);
            let _ = ready_tx.send(GetCurrentThreadId());

            let mut windows: Vec<HWND> = Vec::new();
            while GetMessageW(&mut msg, null_mut(), 0, 0) > 0 {
                if msg.message == WM_UPDATE_INDICATOR || msg.message == WM_DISPLAYCHANGE {
                    let label = TARGET_LABEL.lock().unwrap().clone();
                    rebuild_windows(hinst, &border_class, &banner_class, &mut windows, &label);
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
            destroy_all(&mut windows);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn formats_indicator_labels() {
        assert_eq!(format_indicator_label(&[]), None);
        assert_eq!(
            format_indicator_label(&[(1, "Office-PC".into(), "987654321".into())]).as_deref(),
            Some("正在被远程控制 · Office-PC (987 654 321)")
        );
        assert_eq!(
            format_indicator_label(&[(1, "".into(), "123456789".into())]).as_deref(),
            Some("正在被远程控制 · 123 456 789")
        );
        assert_eq!(
            format_indicator_label(&[
                (1, "Office-PC".into(), "987654321".into()),
                (2, "Laptop".into(), "123456789".into()),
            ])
            .as_deref(),
            Some("正在被 2 台设备远程控制 · Office-PC 等")
        );
    }
}
