//! `CarSmlUpdater`: phần tự cập nhật nhìn từ GDScript (`game/update/updater.gd`). GDScript tải bằng HTTPRequest; lớp này
//! chuyển nội dung cho lõi, chạy phần kiểm và giải nén ở luồng riêng, rồi gọi script thay file.
//!
//! Hàm trả lỗi bằng mã ngắn (`UpdateError::code`), rỗng là được. Câu chữ cho người chơi nằm ở `game/ui/texts.gd`.

use crate::car_sim::data_dir;
use carsml_core::update::{
    self, DOWNLOAD_NAME, HELPER_NAME, LOCK_NAME, Offer, Phase, Progress, Source, UpdateError,
    UrlPolicy,
};
use godot::classes::{DirAccess, Os};
use godot::prelude::*;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::thread::JoinHandle;

#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct CarSmlUpdater {
    source: Option<Source>,
    policy: UrlPolicy,
    /// Thư mục chứa game sẽ được thay. Không có khi chạy từ mã nguồn.
    install_dir: Option<PathBuf>,
    offer: Option<Offer>,
    staging: Option<PathBuf>,
    job: Option<Job>,
}

struct Job {
    progress: Arc<Progress>,
    thread: Option<JoinHandle<Result<(), UpdateError>>>,
}

#[godot_api]
impl CarSmlUpdater {
    /// Đọc `data/update.json`. `test_origin` khác rỗng (chỉ từ tham số dòng lệnh) thì lấy thông tin từ máy chủ giả
    /// `http://127.0.0.1:<cổng>`; khi đó `test_install_dir` thay cho thư mục chứa exe.
    #[func]
    fn open(&mut self, test_origin: GString, test_install_dir: GString) -> GString {
        let result = self.try_open(&test_origin.to_string(), &test_install_dir.to_string());
        code_of(result)
    }

    #[func]
    fn release_url(&self) -> GString {
        self.source
            .as_ref()
            .map_or_else(GString::new, |s| GString::from(&s.release_url))
    }

    #[func]
    fn url_allowed(&self, url: GString) -> bool {
        self.policy.allows(&url.to_string())
    }

    /// Chỉ bản đã đóng gói mới tự thay được file của mình.
    #[func]
    fn can_install(&self) -> bool {
        self.install_dir.is_some()
    }

    /// Đọc trả lời của `release_url`. Trả {error, newer} và khi có bản mới thì thêm {version, notes, zip_url,
    /// zip_bytes, sums_url}.
    #[func]
    fn read_release(&mut self, json: GString, current_version: GString) -> VarDictionary {
        self.offer = None;
        let found = match &self.source {
            Some(source) => update::find_update(
                &json.to_string(),
                &current_version.to_string(),
                source,
                &self.policy,
            ),
            None => Err(UpdateError::Config("chưa mở".into())),
        };
        match found {
            Ok(Some(offer)) => {
                let answer = vdict! {
                    "error" => "",
                    "newer" => true,
                    "version" => offer.version.as_str(),
                    "notes" => offer.notes.as_str(),
                    "zip_url" => offer.zip_url.as_str(),
                    "zip_bytes" => offer.zip_bytes as i64,
                    "sums_url" => offer.sums_url.as_str(),
                };
                self.offer = Some(offer);
                answer
            }
            Ok(None) => vdict! { "error" => "", "newer" => false },
            Err(e) => vdict! { "error" => &code_of(Err(e)), "newer" => false },
        }
    }

    /// Tạo thư mục tạm cạnh game cho bản vừa đọc ở `read_release`. Trả {error, path}: nơi lưu file ZIP.
    #[func]
    fn begin_download(&mut self) -> VarDictionary {
        match self.try_begin() {
            Ok(path) => vdict! { "error" => "", "path" => &path_to_godot(&path) },
            Err(e) => vdict! { "error" => &code_of(Err(e)), "path" => "" },
        }
    }

    /// Bắt đầu kiểm checksum và giải nén ở luồng riêng; hỏi tiến độ bằng `poll`.
    #[func]
    fn start_prepare(&mut self, sums: GString) {
        let (Some(staging), Some(offer)) = (self.staging.clone(), &self.offer) else {
            godot_error!("CarSmlUpdater.start_prepare: chưa gọi begin_download");
            return;
        };
        let free = free_bytes(&staging);
        let (name, sums) = (offer.zip_name.clone(), sums.to_string());
        let progress = Arc::new(Progress::default());
        let shared = progress.clone();
        let thread =
            std::thread::spawn(move || update::prepare(&staging, &name, &sums, free, &shared));
        self.job = Some(Job {
            progress,
            thread: Some(thread),
        });
    }

    /// {done, error, phase, fraction}. `phase` là "verify" hoặc "extract". `done` và `error` rỗng: thay file được rồi.
    #[func]
    fn poll(&mut self) -> VarDictionary {
        let Some(job) = &mut self.job else {
            return vdict! { "done" => true, "error" => "io", "phase" => "", "fraction" => 0.0 };
        };
        let phase = match job.progress.phase() {
            Phase::Extracting => "extract",
            _ => "verify",
        };
        let fraction = job.progress.fraction();
        if job.thread.as_ref().is_some_and(|t| !t.is_finished()) {
            return vdict! { "done" => false, "error" => "", "phase" => phase, "fraction" => fraction };
        }
        let result = match job.thread.take().map(JoinHandle::join) {
            Some(Ok(result)) => result,
            _ => Err(UpdateError::Io(std::io::Error::other(
                "luồng giải nén hỏng",
            ))),
        };
        self.job = None;
        vdict! { "done" => true, "error" => &code_of(result), "phase" => phase, "fraction" => fraction }
    }

    /// Dừng việc đang chạy và xóa mọi thứ đã tải. Bản đang chơi không bị đụng tới.
    #[func]
    fn discard(&mut self) {
        if let Some(job) = self.job.take() {
            job.progress.cancel();
            if let Some(thread) = job.thread {
                let _ = thread.join();
            }
        }
        if self.staging.take().is_some()
            && let Some(dir) = &self.install_dir
        {
            let _ = update::take_last_run(dir);
        }
    }

    /// Chạy script thay file. Trả rỗng thì phải thoát game ngay: script đang chờ game thoát, đợi tối đa khoảng một phút.
    /// `relaunch_args` là tham số cho game khi mở lại, chỉ dùng khi test.
    #[func]
    fn install_and_restart(&mut self, relaunch_args: PackedStringArray) -> GString {
        let Some(staging) = self.staging.clone() else {
            return "io".into();
        };
        code_of(launch_helper(&staging, &relaunch_args))
    }

    /// Kết quả lần thay file trước: "updated", "kept_old", "broken", hoặc rỗng. Đọc xong thì dọn thư mục tạm.
    #[func]
    fn take_last_run(&self) -> GString {
        let last = self.install_dir.as_deref().and_then(update::take_last_run);
        last.map_or_else(GString::new, |l| l.code().into())
    }
}

impl CarSmlUpdater {
    fn try_open(&mut self, origin: &str, test_dir: &str) -> Result<(), UpdateError> {
        self.install_dir = packaged_dir();
        if !origin.is_empty() {
            self.policy = UrlPolicy::with_test_origin(origin)?;
            if !test_dir.is_empty() {
                self.install_dir = Some(PathBuf::from(test_dir));
            }
        }
        let path = data_dir().join("update.json");
        let text = std::fs::read_to_string(&path)
            .map_err(|e| UpdateError::Config(format!("data/update.json: {e}")))?;
        let mut source = Source::from_json(&text, &self.policy)?;
        if !origin.is_empty() {
            source.release_url = format!("{origin}/releases/latest");
        }
        self.source = Some(source);
        Ok(())
    }

    fn try_begin(&mut self) -> Result<PathBuf, UpdateError> {
        let dir = self
            .install_dir
            .as_deref()
            .ok_or_else(|| UpdateError::Config("không phải bản đã đóng gói".into()))?;
        let bytes = self.offer.as_ref().map_or(0, |o| o.zip_bytes);
        let staging = update::prepare_staging(dir)?;
        let zip = staging.join(DOWNLOAD_NAME);
        let free = free_bytes(&staging);
        self.staging = Some(staging);
        if free < update::space_to_download(bytes) {
            return Err(UpdateError::DiskFull);
        }
        Ok(zip)
    }
}

/// Thư mục chứa `CarSML.exe` khi chạy bản đã xuất.
fn packaged_dir() -> Option<PathBuf> {
    let os = Os::singleton();
    if !os.has_feature("template") {
        return None;
    }
    let exe = os.get_executable_path().to_string();
    Path::new(&exe).parent().map(Path::to_path_buf)
}

fn free_bytes(dir: &Path) -> u64 {
    // Không hỏi được thì coi như đủ: ổ đầy thật vẫn bị bắt khi ghi.
    DirAccess::open(&path_to_godot(dir)).map_or(u64::MAX, |d| d.get_space_left())
}

fn path_to_godot(path: &Path) -> GString {
    GString::from(&path.to_string_lossy().replace('\\', "/"))
}

fn code_of(result: Result<(), UpdateError>) -> GString {
    match result {
        Ok(()) => GString::new(),
        Err(e) => {
            godot_print!("[UPDATE] lỗi {e}");
            e.code().into()
        }
    }
}

#[cfg(windows)]
fn launch_helper(staging: &Path, args: &PackedStringArray) -> Result<(), UpdateError> {
    use std::os::windows::fs::OpenOptionsExt;

    // Mở độc quyền và không đóng: script chỉ xóa được file này khi game đã thoát hẳn, kể cả khi game bị tắt ngang.
    let lock = std::fs::OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .share_mode(0)
        .open(staging.join(LOCK_NAME))?;

    // Gọi script bằng tên tương đối từ thư mục của nó. Đưa cả đường dẫn cho `cmd /c` thì hỏng khi thư mục có dấu ngoặc
    // hay `&`, như "Program Files (x86)". Dùng OS.create_process của Godot vì nó không cho tiến trình con thừa kế các
    // file đang mở; thừa kế thì chính script giữ CarSML.pck và không thay được file đó.
    let before = std::env::current_dir().ok();
    std::env::set_current_dir(staging)?;
    let system = std::env::var("SystemRoot").unwrap_or_else(|_| r"C:\Windows".into());
    let mut command = PackedStringArray::new();
    for part in ["/d", "/c", &format!(".\\{HELPER_NAME}")] {
        command.push(part);
    }
    command.extend_array(args);
    let pid = Os::singleton().create_process(&format!(r"{system}\System32\cmd.exe"), &command);
    if let Some(before) = before {
        let _ = std::env::set_current_dir(before);
    }
    if pid <= 0 {
        return Err(UpdateError::Io(std::io::Error::other(
            "không chạy được cmd.exe",
        )));
    }
    std::mem::forget(lock);
    Ok(())
}

#[cfg(not(windows))]
fn launch_helper(staging: &Path, _args: &PackedStringArray) -> Result<(), UpdateError> {
    Err(UpdateError::Config(format!(
        "chỉ bản Windows chạy được {:?}, khóa {LOCK_NAME}",
        staging.join(HELPER_NAME)
    )))
}
