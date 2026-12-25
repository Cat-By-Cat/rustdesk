use std::ptr;

use block::{Block, ConcreteBlock};
use hbb_common::libc::c_void;
use std::sync::{Arc, Mutex};

use super::config::Config;
use super::display::Display;
use super::ffi::*;
use super::frame::Frame;

pub struct Capturer {
    sc_capturer: *mut c_void,
    sc_ctx: *mut c_void,
    stream: CGDisplayStreamRef,
    queue: DispatchQueue,

    width: usize,
    height: usize,
    format: PixelFormat,
    display: Display,
    stopped: Arc<Mutex<bool>>,
}

extern "C" fn sc_frame_callback(ctx: *mut c_void, surface: IOSurfaceRef) {
    if ctx.is_null() || surface.is_null() {
        return;
    }
    unsafe {
        let cb = &*(ctx as *const Box<dyn Fn(Frame) + 'static>);
        cb(Frame::new(surface));
    }
}

impl Capturer {
    pub fn new<F: Fn(Frame) + 'static>(
        display: Display,
        width: usize,
        height: usize,
        format: PixelFormat,
        config: Config,
        handler: F,
    ) -> Result<Capturer, CGError> {
        let stopped = Arc::new(Mutex::new(false));
        let mut fallback_handler: Option<Box<dyn Fn(Frame) + 'static>> = None;

        if format == PixelFormat::Argb8888 {
            let boxed: Box<Box<dyn Fn(Frame) + 'static>> = Box::new(Box::new(handler));
            let raw_ctx = Box::into_raw(boxed) as *mut c_void;
            let sc_capturer = unsafe {
                MacSCCapturerCreate(
                    display.id(),
                    width,
                    height,
                    config.cursor,
                    config.queue_length,
                    sc_frame_callback,
                    raw_ctx,
                )
            };
            if !sc_capturer.is_null() {
                return Ok(Capturer {
                    sc_capturer,
                    sc_ctx: raw_ctx,
                    stream: ptr::null_mut(),
                    queue: ptr::null_mut(),
                    width,
                    height,
                    format,
                    display,
                    stopped,
                });
            }
            let recovered = unsafe { Box::from_raw(raw_ctx as *mut Box<dyn Fn(Frame) + 'static>) };
            fallback_handler = Some(*recovered);
        } else {
            fallback_handler = Some(Box::new(handler));
        }

        let handler_fn = fallback_handler.unwrap();
        let cloned_stopped = stopped.clone();
        let handler: FrameAvailableHandler = ConcreteBlock::new(move |status, _, surface, _| {
            use self::CGDisplayStreamFrameStatus::*;
            if status == Stopped {
                let mut lock = cloned_stopped.lock().unwrap();
                *lock = true;
                return;
            }
            if status == FrameComplete {
                handler_fn(unsafe { Frame::new(surface) });
            }
        })
        .copy();

        let queue = unsafe {
            dispatch_queue_create(
                b"quadrupleslap.scrap\0".as_ptr() as *const i8,
                ptr::null_mut(),
            )
        };

        let stream = unsafe {
            let config = config.build();
            let stream = CGDisplayStreamCreateWithDispatchQueue(
                display.id(),
                width,
                height,
                format,
                config,
                queue,
                &*handler as *const Block<_, _> as *const c_void,
            );
            CFRelease(config);
            stream
        };

        match unsafe { CGDisplayStreamStart(stream) } {
            CGError::Success => Ok(Capturer {
                sc_capturer: ptr::null_mut(),
                sc_ctx: ptr::null_mut(),
                stream,
                queue,
                width,
                height,
                format,
                display,
                stopped,
            }),
            x => Err(x),
        }
    }

    pub fn width(&self) -> usize {
        self.width
    }
    pub fn height(&self) -> usize {
        self.height
    }
    pub fn format(&self) -> PixelFormat {
        self.format
    }
    pub fn display(&self) -> Display {
        self.display
    }
}

impl Drop for Capturer {
    fn drop(&mut self) {
        unsafe {
            if !self.sc_capturer.is_null() {
                MacSCCapturerDestroy(self.sc_capturer);
                self.sc_capturer = ptr::null_mut();
                if !self.sc_ctx.is_null() {
                    let _ = Box::from_raw(self.sc_ctx as *mut Box<dyn Fn(Frame) + 'static>);
                    self.sc_ctx = ptr::null_mut();
                }
                return;
            }
            let _ = CGDisplayStreamStop(self.stream);
            loop {
                if *self.stopped.lock().unwrap() {
                    break;
                }
                std::thread::sleep(std::time::Duration::from_millis(30));
            }
            CFRelease(self.stream);
            dispatch_release(self.queue);
        }
    }
}
