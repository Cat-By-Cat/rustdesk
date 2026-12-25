use base::config::keys;
use hbb_common::{config::Config, log};
use std::sync::Mutex;

lazy_static::lazy_static! {
    static ref ACTIVE_MUTE_STATE: Mutex<Option<bool>> = Mutex::new(None);
}

pub fn is_auto_mute_enabled() -> bool {
    Config::get_option(keys::OPTION_PRIVACY_MODE_MUTE_AUDIO) != "N"
}

pub fn mute_if_enabled() {
    if !is_auto_mute_enabled() {
        return;
    }
    let mut state = ACTIVE_MUTE_STATE.lock().unwrap();
    if state.is_some() {
        return;
    }
    match platform_mute() {
        Ok(was_muted) => {
            *state = Some(was_muted);
        }
        Err(e) => {
            log::warn!("Privacy mode auto-mute failed: {}", e);
        }
    }
}

pub fn restore() {
    let saved = ACTIVE_MUTE_STATE.lock().unwrap().take();
    if let Some(was_muted) = saved {
        if let Err(e) = platform_restore(was_muted) {
            log::warn!("Privacy mode audio restore failed: {}", e);
        }
    }
}

#[cfg(target_os = "macos")]
fn platform_mute() -> Result<bool, String> {
    extern "C" {
        fn MacPrivacyMuteOutput() -> bool;
    }
    let ok = unsafe { MacPrivacyMuteOutput() };
    if ok {
        Ok(false)
    } else {
        Err("CoreAudio mute returned false".to_owned())
    }
}

#[cfg(target_os = "macos")]
fn platform_restore(_was_muted: bool) -> Result<(), String> {
    extern "C" {
        fn MacPrivacyRestoreOutput();
    }
    unsafe { MacPrivacyRestoreOutput() };
    Ok(())
}

#[cfg(target_os = "windows")]
fn platform_mute() -> Result<bool, String> {
    win_audio::set_default_render_mute(true)
}

#[cfg(target_os = "windows")]
fn platform_restore(was_muted: bool) -> Result<(), String> {
    if !was_muted {
        win_audio::set_default_render_mute(false)?;
    }
    Ok(())
}

#[cfg(not(any(target_os = "windows", target_os = "macos")))]
fn platform_mute() -> Result<bool, String> {
    Ok(false)
}

#[cfg(not(any(target_os = "windows", target_os = "macos")))]
fn platform_restore(_was_muted: bool) -> Result<(), String> {
    Ok(())
}

#[cfg(target_os = "windows")]
mod win_audio {
    use std::{ffi::c_void, ptr::null_mut};

    type HRESULT = i32;
    const S_OK: HRESULT = 0;
    const S_FALSE: HRESULT = 1;
    const RPC_E_CHANGED_MODE: HRESULT = 0x8001_0106u32 as i32;
    const COINIT_MULTITHREADED: u32 = 0x0;
    const CLSCTX_ALL: u32 = 0x17;
    const E_RENDER: u32 = 0;
    const E_CONSOLE: u32 = 0;

    #[repr(C)]
    struct Guid {
        data1: u32,
        data2: u16,
        data3: u16,
        data4: [u8; 8],
    }

    const CLSID_MM_DEVICE_ENUMERATOR: Guid = Guid {
        data1: 0xBCDE_0395,
        data2: 0xE52F,
        data3: 0x467C,
        data4: [0x8E, 0x3D, 0xC4, 0x57, 0x92, 0x91, 0x69, 0x2E],
    };
    const IID_IMM_DEVICE_ENUMERATOR: Guid = Guid {
        data1: 0xA956_64D2,
        data2: 0x9614,
        data3: 0x4F35,
        data4: [0xA7, 0x46, 0xDE, 0x8D, 0xB6, 0x36, 0x17, 0xE6],
    };
    const IID_I_AUDIO_ENDPOINT_VOLUME: Guid = Guid {
        data1: 0x5CDF_2C82,
        data2: 0x841E,
        data3: 0x4546,
        data4: [0x97, 0x22, 0x0C, 0xF7, 0x40, 0x78, 0x22, 0x9A],
    };

    #[link(name = "ole32")]
    extern "system" {
        fn CoInitializeEx(pv_reserved: *mut c_void, dw_co_init: u32) -> HRESULT;
        fn CoUninitialize();
        fn CoCreateInstance(
            rclsid: *const Guid,
            p_unk_outer: *mut c_void,
            dw_cls_context: u32,
            riid: *const Guid,
            ppv: *mut *mut c_void,
        ) -> HRESULT;
    }

    unsafe fn release_com(ptr: *mut c_void) {
        if !ptr.is_null() {
            let vtbl = *(ptr as *const *const *const c_void);
            let release_fn: extern "system" fn(*mut c_void) -> u32 =
                std::mem::transmute(*vtbl.add(2));
            release_fn(ptr);
        }
    }

    /// Sets the default render endpoint mute state and returns the previous mute state.
    pub fn set_default_render_mute(mute: bool) -> Result<bool, String> {
        unsafe {
            let hr_init = CoInitializeEx(null_mut(), COINIT_MULTITHREADED);
            let should_uninit = hr_init == S_OK || hr_init == S_FALSE;
            if !should_uninit && hr_init != RPC_E_CHANGED_MODE {
                return Err(format!("CoInitializeEx failed: 0x{:08x}", hr_init as u32));
            }

            let res = (|| -> Result<bool, String> {
                let mut enumerator: *mut c_void = null_mut();
                let hr = CoCreateInstance(
                    &CLSID_MM_DEVICE_ENUMERATOR,
                    null_mut(),
                    CLSCTX_ALL,
                    &IID_IMM_DEVICE_ENUMERATOR,
                    &mut enumerator,
                );
                if hr < 0 || enumerator.is_null() {
                    return Err(format!(
                        "CoCreateInstance(MMDeviceEnumerator) failed: 0x{:08x}",
                        hr as u32
                    ));
                }

                let mut device: *mut c_void = null_mut();
                let enum_vtbl = *(enumerator as *const *const *const c_void);
                let get_default: extern "system" fn(
                    *mut c_void,
                    u32,
                    u32,
                    *mut *mut c_void,
                ) -> HRESULT = std::mem::transmute(*enum_vtbl.add(4));
                let hr = get_default(enumerator, E_RENDER, E_CONSOLE, &mut device);
                release_com(enumerator);
                if hr < 0 || device.is_null() {
                    return Err(format!(
                        "GetDefaultAudioEndpoint failed: 0x{:08x}",
                        hr as u32
                    ));
                }

                let mut ep_vol: *mut c_void = null_mut();
                let dev_vtbl = *(device as *const *const *const c_void);
                let activate: extern "system" fn(
                    *mut c_void,
                    *const Guid,
                    u32,
                    *mut c_void,
                    *mut *mut c_void,
                ) -> HRESULT = std::mem::transmute(*dev_vtbl.add(3));
                let hr = activate(
                    device,
                    &IID_I_AUDIO_ENDPOINT_VOLUME,
                    CLSCTX_ALL,
                    null_mut(),
                    &mut ep_vol,
                );
                release_com(device);
                if hr < 0 || ep_vol.is_null() {
                    return Err(format!(
                        "IMMDevice::Activate(IAudioEndpointVolume) failed: 0x{:08x}",
                        hr as u32
                    ));
                }

                let vol_vtbl = *(ep_vol as *const *const *const c_void);
                let get_mute: extern "system" fn(*mut c_void, *mut i32) -> HRESULT =
                    std::mem::transmute(*vol_vtbl.add(15));
                let set_mute: extern "system" fn(*mut c_void, i32, *const Guid) -> HRESULT =
                    std::mem::transmute(*vol_vtbl.add(14));

                let mut prev_muted: i32 = 0;
                let hr_get = get_mute(ep_vol, &mut prev_muted);
                let was_muted = hr_get >= 0 && prev_muted != 0;

                let target = if mute { 1 } else { 0 };
                let hr_set = set_mute(ep_vol, target, std::ptr::null());
                release_com(ep_vol);
                if hr_set < 0 {
                    return Err(format!("SetMute failed: 0x{:08x}", hr_set as u32));
                }
                Ok(was_muted)
            })();

            if should_uninit {
                CoUninitialize();
            }
            res
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn restore_without_mute_is_noop() {
        *ACTIVE_MUTE_STATE.lock().unwrap() = None;
        restore();
        assert!(ACTIVE_MUTE_STATE.lock().unwrap().is_none());
    }
}
