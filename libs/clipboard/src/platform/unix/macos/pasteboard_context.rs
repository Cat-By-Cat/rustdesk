use super::{
    item_data_provider::create_pasteboard_file_url_provider,
    paste_observer::PasteObserver,
    paste_task::{FileContentsResponse, PasteTask},
};
use crate::{
    platform::unix::{
        filetype::FileDescription, FILECONTENTS_FORMAT_NAME, FILEDESCRIPTORW_FORMAT_NAME,
    },
    send_data, ClipboardFile, CliprdrError, CliprdrServiceContext, ProgressPercent,
};
use hbb_common::{allow_err, bail, log, ResultType};
use objc2::{msg_send_id, rc::autoreleasepool, rc::Id, runtime::ProtocolObject, ClassType};
use objc2_app_kit::{NSPasteboard, NSPasteboardContentsOptions, NSPasteboardTypeFileURL};
use objc2_foundation::{NSArray, NSString};
use std::{
    io,
    path::{Path, PathBuf},
    sync::{
        mpsc::{channel, Receiver, RecvTimeoutError, Sender},
        Arc, Mutex,
    },
    thread,
    time::Duration,
};

lazy_static::lazy_static! {
    static ref PASTE_OBSERVER_INFO: Arc<Mutex<Option<PasteObserverInfo>>> = Default::default();
}

pub const TEMP_FILE_PREFIX: &str = ".rustdesk_";
pub const MATERIALIZED_CLIP_DIR: &str = "rustdesk_clip";
const AUTO_MATERIALIZE_MAX_BYTES: u64 = 100 * 1024 * 1024;
const MAX_RETAINED_STAGED_DIRS: usize = 20;

// The paste observer watches the whole disk for the placeholder's name. Other accounts can list
// `/tmp`; they can neither list this per-user folder nor get its FSEvents, so they cannot learn the
// name and create a same-named file that would pick where the pasted files go.
pub(super) fn placeholder_dir() -> io::Result<String> {
    let mut buf = [0 as libc::c_char; libc::PATH_MAX as usize];
    let n = unsafe { libc::confstr(libc::_CS_DARWIN_USER_TEMP_DIR, buf.as_mut_ptr(), buf.len()) };
    if n == 0 || n > buf.len() {
        return Err(io::Error::new(
            io::ErrorKind::Other,
            "no per-user temporary folder",
        ));
    }
    let dir = unsafe { std::ffi::CStr::from_ptr(buf.as_ptr()) };
    Ok(dir.to_string_lossy().trim_end_matches('/').to_string())
}

#[derive(Default, Debug, Clone, PartialEq)]
pub(super) struct PasteObserverInfo {
    pub file_descriptor_id: i32,
    pub conn_id: i32,
    pub source_path: String,
    pub target_path: String,
}

impl PasteObserverInfo {
    fn exit_msg() -> Self {
        Self::default()
    }
}

struct ContextInfo {
    tx: Sender<io::Result<PasteObserverInfo>>,
    handle: thread::JoinHandle<()>,
}

pub struct PasteboardContext {
    pasteboard: Id<NSPasteboard>,
    observer: Arc<Mutex<PasteObserver>>,
    tx_handle: Option<ContextInfo>,
    tx_remove_file: Option<Sender<String>>,
    remove_file_handle: Option<thread::JoinHandle<()>>,
    tx_paste_task: Sender<FileContentsResponse>,
    paste_task: Arc<Mutex<PasteTask>>,
    pending_prefetch: Mutex<Option<(i32, i32)>>,
    staged_dirs: Arc<Mutex<Vec<PathBuf>>>,
}

unsafe impl Send for PasteboardContext {}
unsafe impl Sync for PasteboardContext {}

impl Drop for PasteboardContext {
    fn drop(&mut self) {
        self.observer.lock().unwrap().stop();
        if let Some(tx_handle) = self.tx_handle.take() {
            if tx_handle.tx.send(Ok(PasteObserverInfo::exit_msg())).is_ok() {
                tx_handle.handle.join().ok();
            }
        }
        cleanup_staged_dirs(&self.staged_dirs, None);
    }
}

impl CliprdrServiceContext for PasteboardContext {
    fn set_is_stopped(&mut self) -> Result<(), CliprdrError> {
        Ok(())
    }

    fn empty_clipboard(&mut self, conn_id: i32) -> Result<bool, CliprdrError> {
        Ok(self.empty_clipboard_(conn_id))
    }

    fn server_clip_file(&mut self, conn_id: i32, msg: ClipboardFile) -> Result<(), CliprdrError> {
        self.server_clip_file_(conn_id, msg)
    }

    fn get_progress_percent(&self) -> Option<ProgressPercent> {
        self.paste_task.lock().unwrap().progress_percent()
    }

    fn cancel(&mut self) {
        self.paste_task.lock().unwrap().cancel();
    }
}

impl PasteboardContext {
    fn init(&mut self) {
        let (tx_remove_file, rx_remove_file) = channel();
        let handle_remove_file = Self::init_thread_remove_file(rx_remove_file);
        self.tx_remove_file = Some(tx_remove_file.clone());
        self.remove_file_handle = Some(handle_remove_file);

        let (tx, rx) = channel();
        let observer: Arc<Mutex<PasteObserver>> = self.observer.clone();
        let handle = Self::init_thread_observer(tx_remove_file, rx, observer);
        let tx_handle_ctx = ContextInfo { tx, handle };
        self.tx_handle = Some(tx_handle_ctx);
        cleanup_stale_materialized_root();
    }

    fn init_thread_observer(
        tx_remove_file: Sender<String>,
        rx: Receiver<io::Result<PasteObserverInfo>>,
        observer: Arc<Mutex<PasteObserver>>,
    ) -> thread::JoinHandle<()> {
        let exit_msg = PasteObserverInfo::exit_msg();
        thread::spawn(move || loop {
            match rx.recv() {
                Ok(Ok(task_info)) => {
                    if task_info == exit_msg {
                        log::debug!("pasteboard item data provider: exit");
                        break;
                    }
                    tx_remove_file.send(task_info.source_path.clone()).ok();
                    observer.lock().unwrap().start(task_info);
                }
                Ok(Err(e)) => {
                    log::error!("pasteboard item data provider, inner error: {e}");
                }
                Err(e) => {
                    log::error!("pasteboard item data provider, error: {e}");
                    break;
                }
            }
        })
    }

    fn init_thread_remove_file(rx: Receiver<String>) -> thread::JoinHandle<()> {
        thread::spawn(move || {
            let mut cur_file: Option<String> = None;
            loop {
                match rx.recv_timeout(Duration::from_secs(30)) {
                    Ok(path) => {
                        if let Some(file) = cur_file.take() {
                            if !file.is_empty() {
                                std::fs::remove_file(&file).ok();
                            }
                        }
                        if !path.is_empty() {
                            cur_file = Some(path);
                        }
                    }
                    Err(e) => {
                        if let Some(file) = cur_file.take() {
                            if !file.is_empty() {
                                std::fs::remove_file(&file).ok();
                            }
                        }
                        if e == RecvTimeoutError::Disconnected {
                            break;
                        }
                    }
                }
            }
        })
    }

    // Just removing the file can also make paste option in the context menu disappear.
    fn empty_clipboard_(&mut self, _conn_id: i32) -> bool {
        *self.pending_prefetch.lock().unwrap() = None;
        self.tx_remove_file
            .as_ref()
            .map(|tx| tx.send("".to_string()).ok());
        // Keep rolling materialized dirs alive so recently copied files/images
        // referenced by editors or chat inputs remain readable until evicted or Drop.
        true
    }

    fn temp_files_count() -> usize {
        let mut count = 0;
        if let Ok(entries) = placeholder_dir().and_then(std::fs::read_dir) {
            for entry in entries {
                if let Ok(entry) = entry {
                    let path = entry.path();
                    if path.is_file() {
                        if let Some(file_name) = path.file_name() {
                            if let Some(file_name_str) = file_name.to_str() {
                                if file_name_str.starts_with(TEMP_FILE_PREFIX) {
                                    count += 1;
                                }
                            }
                        }
                    }
                }
            }
        }
        count
    }

    fn server_clip_file_(&mut self, conn_id: i32, msg: ClipboardFile) -> Result<(), CliprdrError> {
        match msg {
            ClipboardFile::FormatList { format_list } => {
                let temp_files = Self::temp_files_count();
                if temp_files >= 3 {
                    // The temp files should be 0 or 1 in normal case.
                    // We should not continue to paste files if there are more than 3 temp files.
                    return Err(CliprdrError::CommonError {
                        description: format!(
                            "too many temp files, current: {}, limit: {}",
                            temp_files, 3
                        ),
                    });
                }

                let task_lock = self.paste_task.lock().unwrap();
                if !task_lock.is_finished() {
                    if self.pending_prefetch.lock().unwrap().is_some()
                        || !self.staged_dirs.lock().unwrap().is_empty()
                    {
                        task_lock.cancel();
                    } else {
                        return Err(CliprdrError::CommonError {
                            description: "previous file paste task is not finished".to_string(),
                        });
                    }
                }
                drop(task_lock);
                self.handle_format_list(conn_id, format_list)?;
            }
            ClipboardFile::FormatDataResponse {
                msg_flags,
                format_data,
            } => {
                self.handle_format_data_response(conn_id, msg_flags, format_data)?;
            }
            ClipboardFile::FileContentsResponse {
                msg_flags,
                stream_id,
                requested_data,
            } => {
                self.handle_file_contents_response(conn_id, msg_flags, stream_id, requested_data)?;
            }
            ClipboardFile::TryEmpty => self.handle_try_empty(conn_id),
            _ => {}
        }
        Ok(())
    }

    fn handle_format_list(
        &self,
        conn_id: i32,
        format_list: Vec<(i32, String)>,
    ) -> Result<(), CliprdrError> {
        if let Some(tx_handle) = self.tx_handle.as_ref() {
            if !format_list
                .iter()
                .find(|(_, name)| name == FILECONTENTS_FORMAT_NAME)
                .map(|(id, _)| *id)
                .is_some()
            {
                return Err(CliprdrError::CommonError {
                    description: "no file contents format found".to_string(),
                });
            };
            let Some(file_descriptor_id) = format_list
                .iter()
                .find(|(_, name)| name == FILEDESCRIPTORW_FORMAT_NAME)
                .map(|(id, _)| *id)
            else {
                return Err(CliprdrError::CommonError {
                    description: "no file descriptor format found".to_string(),
                });
            };

            *self.pending_prefetch.lock().unwrap() = Some((conn_id, file_descriptor_id));
            let req = ClipboardFile::FormatDataRequest {
                requested_format_id: file_descriptor_id,
            };
            if let Err(e) = send_data(conn_id, req) {
                log::warn!(
                    "Failed to request file descriptors for prefetch ({}), falling back to lazy paste: {}",
                    conn_id,
                    e
                );
                *self.pending_prefetch.lock().unwrap() = None;
                autoreleasepool(|_| self.set_clipboard_item(tx_handle, conn_id, file_descriptor_id))?;
            }
        } else {
            return Err(CliprdrError::CommonError {
                description: "pasteboard context is not inited".to_string(),
            });
        }
        Ok(())
    }

    fn set_clipboard_item(
        &self,
        tx_handle: &ContextInfo,
        conn_id: i32,
        file_descriptor_id: i32,
    ) -> Result<(), CliprdrError> {
        let tx = tx_handle.tx.clone();
        let provider = create_pasteboard_file_url_provider(
            PasteObserverInfo {
                file_descriptor_id,
                conn_id,
                source_path: "".to_string(),
                target_path: "".to_string(),
            },
            tx,
        );
        unsafe {
            let types = NSArray::from_vec(vec![NSString::from_str(
                &NSPasteboardTypeFileURL.to_string(),
            )]);
            let item = objc2_app_kit::NSPasteboardItem::new();
            item.setDataProvider_forTypes(&ProtocolObject::from_id(provider), &types);
            // Universal Clipboard would hand the placeholder to the user's other Macs, where it
            // replaces the file they copied.
            self.pasteboard.prepareForNewContentsWithOptions(
                NSPasteboardContentsOptions::NSPasteboardContentsCurrentHostOnly,
            );
            if !self
                .pasteboard
                .writeObjects(&Id::cast(NSArray::from_vec(vec![item])))
            {
                return Err(CliprdrError::CommonError {
                    description: "failed to write objects".to_string(),
                });
            }
        }
        Ok(())
    }

    fn handle_format_data_response(
        &self,
        conn_id: i32,
        msg_flags: i32,
        format_data: Vec<u8>,
    ) -> Result<(), CliprdrError> {
        log::debug!("handle format data response, msg_flags: {msg_flags}");
        if msg_flags != 0x1 {
            // return failure message?
        }

        let pending = {
            let mut guard = self.pending_prefetch.lock().unwrap();
            if guard.map(|(cid, _)| cid == conn_id).unwrap_or(false) {
                guard.take()
            } else {
                None
            }
        };

        if let Some((_, file_descriptor_id)) = pending {
            let files = FileDescription::parse_file_descriptors(format_data, conn_id)?;
            let total_size: u64 = files.iter().map(|f| f.size).sum();
            if !files.is_empty() && total_size <= AUTO_MATERIALIZE_MAX_BYTES {
                if let Ok(staging_dir) = create_staging_dir() {
                    let staged_dirs = self.staged_dirs.clone();
                    let staging_dir_cb = staging_dir.clone();
                    let mut task_lock = self.paste_task.lock().unwrap();
                    task_lock.start_with_callback(
                        staging_dir,
                        files,
                        Box::new(move |res| match res {
                            Ok(dir) => {
                                let top_entries = collect_top_level_entries(&dir);
                                if top_entries.is_empty() {
                                    std::fs::remove_dir_all(&dir).ok();
                                    return;
                                }
                                if let Err(e) = write_materialized_files_to_pasteboard(&top_entries)
                                {
                                    log::error!(
                                        "Failed to publish materialized clipboard files: {}",
                                        e
                                    );
                                    std::fs::remove_dir_all(&dir).ok();
                                    return;
                                }
                                retain_staged_dir(&staged_dirs, dir, MAX_RETAINED_STAGED_DIRS);
                            }
                            Err(()) => {
                                std::fs::remove_dir_all(&staging_dir_cb).ok();
                            }
                        }),
                    );
                    return Ok(());
                }
            }
            if let Some(tx_handle) = self.tx_handle.as_ref() {
                autoreleasepool(|_| {
                    self.set_clipboard_item(tx_handle, conn_id, file_descriptor_id)
                })?;
            }
            return Ok(());
        }

        let mut task_lock = self.paste_task.lock().unwrap();
        let target_dir = PASTE_OBSERVER_INFO
            .lock()
            .unwrap()
            .as_ref()
            .map(|task| task.target_path.clone());
        // unreachable in normal case
        let Some(target_dir) = target_dir.as_ref().map(|d| Path::new(d).parent()).flatten() else {
            return Err(CliprdrError::CommonError {
                description: "failed to get parent path".to_string(),
            });
        };
        // unreachable in normal case
        if !target_dir.exists() {
            return Err(CliprdrError::CommonError {
                description: "target path does not exist".to_string(),
            });
        }
        let target_dir = target_dir.to_owned();
        match FileDescription::parse_file_descriptors(format_data, conn_id) {
            Ok(files) => {
                task_lock.start(target_dir, files);
                Ok(())
            }
            Err(e) => {
                PASTE_OBSERVER_INFO
                    .lock()
                    .unwrap()
                    .replace(PasteObserverInfo::default());
                Err(e)
            }
        }
    }

    fn handle_file_contents_response(
        &self,
        conn_id: i32,
        msg_flags: i32,
        stream_id: i32,
        requested_data: Vec<u8>,
    ) -> Result<(), CliprdrError> {
        log::debug!("handle file contents response");
        self.tx_paste_task
            .send(FileContentsResponse {
                conn_id,
                msg_flags,
                stream_id,
                requested_data,
            })
            .ok();
        Ok(())
    }

    fn handle_try_empty(&mut self, conn_id: i32) {
        log::debug!("empty_clipboard called");
        let ret = self.empty_clipboard_(conn_id);
        log::debug!(
            "empty_clipboard called, conn_id {}, return {}",
            conn_id,
            ret
        );
    }
}

fn handle_paste_result(task_info: &PasteObserverInfo) {
    log::info!(
        "file {} is pasted to {}",
        &task_info.source_path,
        &task_info.target_path
    );
    if Path::new(&task_info.target_path).parent().is_none() {
        log::error!(
            "failed to get parent path of {}, no need to perform pasting",
            &task_info.target_path
        );
        return;
    }

    PASTE_OBSERVER_INFO
        .lock()
        .unwrap()
        .replace(task_info.clone());
    // to-do: add a timeout to clear data in `PASTE_OBSERVER_INFO`.
    std::fs::remove_file(&task_info.source_path).ok();
    std::fs::remove_file(&task_info.target_path).ok();
    let data = ClipboardFile::FormatDataRequest {
        requested_format_id: task_info.file_descriptor_id,
    };
    allow_err!(send_data(task_info.conn_id as _, data));
}

#[inline]
pub fn create_pasteboard_context() -> ResultType<Box<PasteboardContext>> {
    let pasteboard: Option<Id<NSPasteboard>> =
        unsafe { msg_send_id![NSPasteboard::class(), generalPasteboard] };
    let Some(pasteboard) = pasteboard else {
        bail!("failed to get general pasteboard");
    };
    let mut observer = PasteObserver::new();
    observer.init(handle_paste_result)?;
    let (tx, rx) = channel();
    let mut context = Box::new(PasteboardContext {
        pasteboard,
        observer: Arc::new(Mutex::new(observer)),
        tx_handle: None,
        tx_remove_file: None,
        remove_file_handle: None,
        tx_paste_task: tx,
        paste_task: Arc::new(Mutex::new(PasteTask::new(rx))),
        pending_prefetch: Mutex::new(None),
        staged_dirs: Arc::new(Mutex::new(Vec::new())),
    });
    context.init();
    Ok(context)
}

fn materialized_root_dir() -> io::Result<PathBuf> {
    Ok(PathBuf::from(placeholder_dir()?).join(MATERIALIZED_CLIP_DIR))
}

fn cleanup_stale_materialized_root() {
    if let Ok(root) = materialized_root_dir() {
        if root.exists() {
            std::fs::remove_dir_all(&root).ok();
        }
    }
}

fn create_staging_dir() -> io::Result<PathBuf> {
    let dir = materialized_root_dir()?.join(uuid::Uuid::new_v4().to_string());
    std::fs::create_dir_all(&dir)?;
    Ok(dir)
}

fn retain_staged_dir(
    staged_dirs: &Arc<Mutex<Vec<PathBuf>>>,
    dir: PathBuf,
    max_retained: usize,
) {
    let evicted: Vec<PathBuf> = {
        let mut guard = staged_dirs.lock().unwrap();
        guard.push(dir);
        if guard.len() > max_retained {
            let overflow = guard.len() - max_retained;
            guard.drain(0..overflow).collect()
        } else {
            Vec::new()
        }
    };
    for old_dir in evicted {
        std::fs::remove_dir_all(&old_dir).ok();
    }
}

fn cleanup_staged_dirs(staged_dirs: &Arc<Mutex<Vec<PathBuf>>>, keep: Option<PathBuf>) {
    let old_dirs: Vec<PathBuf> = {
        let mut guard = staged_dirs.lock().unwrap();
        let taken = std::mem::take(&mut *guard);
        if let Some(dir) = keep {
            guard.push(dir);
        }
        taken
    };
    for dir in old_dirs {
        std::fs::remove_dir_all(&dir).ok();
    }
}

fn collect_top_level_entries(dir: &Path) -> Vec<PathBuf> {
    let mut entries = Vec::new();
    if let Ok(rd) = std::fs::read_dir(dir) {
        for entry in rd.flatten() {
            entries.push(entry.path());
        }
    }
    entries.sort();
    entries
}

pub(crate) fn path_to_file_url(path: &Path) -> String {
    let s = path.to_string_lossy();
    let mut encoded = String::with_capacity(s.len() + 16);
    encoded.push_str("file://");
    if !s.starts_with('/') {
        encoded.push('/');
    }
    for &b in s.as_bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'.' | b'_' | b'~' | b'/') {
            encoded.push(b as char);
        } else {
            encoded.push_str(&format!("%{:02X}", b));
        }
    }
    encoded
}

fn write_materialized_files_to_pasteboard(paths: &[PathBuf]) -> Result<(), CliprdrError> {
    autoreleasepool(|_| unsafe {
        let pasteboard: Option<Id<NSPasteboard>> =
            msg_send_id![NSPasteboard::class(), generalPasteboard];
        let Some(pasteboard) = pasteboard else {
            return Err(CliprdrError::CommonError {
                description: "failed to get general pasteboard".to_string(),
            });
        };
        let mut items = Vec::with_capacity(paths.len());
        for path in paths {
            let url = path_to_file_url(path);
            let item = objc2_app_kit::NSPasteboardItem::new();
            item.setString_forType(&NSString::from_str(&url), &NSPasteboardTypeFileURL);
            items.push(item);
        }
        pasteboard.prepareForNewContentsWithOptions(
            NSPasteboardContentsOptions::NSPasteboardContentsCurrentHostOnly,
        );
        if !pasteboard.writeObjects(&Id::cast(NSArray::from_vec(items))) {
            return Err(CliprdrError::CommonError {
                description: "failed to write materialized file urls to pasteboard".to_string(),
            });
        }
        Ok(())
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encodes_spaces_and_unicode_in_file_url() {
        let url = path_to_file_url(Path::new("/var/folders/T/rustdesk_clip/测试 文件 (1).pdf"));
        assert!(url.starts_with("file:///var/folders/T/rustdesk_clip/"));
        assert!(url.contains("%20"));
        assert!(url.contains("%E6%B5%8B%E8%AF%95"));
        assert!(!url.contains(' '));
    }

    #[test]
    fn retains_rolling_staged_dirs_and_evicts_oldest() {
        let root = std::env::temp_dir().join(format!(
            "rustdesk_clip_retention_test_{}",
            uuid::Uuid::new_v4()
        ));
        std::fs::create_dir_all(&root).unwrap();
        let staged = Arc::new(Mutex::new(Vec::new()));
        let mut created = Vec::new();

        for idx in 0..25 {
            let dir = root.join(format!("batch_{idx:02}"));
            std::fs::create_dir_all(&dir).unwrap();
            std::fs::write(dir.join("img.png"), format!("data-{idx}")).unwrap();
            created.push(dir.clone());
            retain_staged_dir(&staged, dir, MAX_RETAINED_STAGED_DIRS);
        }

        // Oldest 5 should be evicted, newest 20 should remain readable on disk.
        for dir in &created[0..5] {
            assert!(!dir.exists(), "expected oldest dir {:?} to be evicted", dir);
        }
        for dir in &created[5..25] {
            assert!(
                dir.join("img.png").exists(),
                "expected retained dir {:?} to stay readable",
                dir
            );
        }

        cleanup_staged_dirs(&staged, None);
        for dir in &created[5..25] {
            assert!(!dir.exists());
        }
        std::fs::remove_dir_all(&root).ok();
    }
}
