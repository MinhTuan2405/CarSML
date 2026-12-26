//! Ghi và đọc chuyến đi trên đĩa. Trong thư mục lưu:
//! ```text
//! trip.json            bản mới nhất
//! trip.backup.json     bản ngay trước đó
//! trip.tmp             đang ghi dở; chỉ được dùng khi máy tắt đúng giữa hai lần đổi tên
//! trip.broken-1.json   file hỏng, giữ lại chứ không xóa
//! ```

use super::{SaveError, Trip, decode, encode};
use std::fs::{self, File};
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};
use std::thread::{self, JoinHandle};

const CURRENT: &str = "trip.json";
const BACKUP: &str = "trip.backup.json";
const TEMP: &str = "trip.tmp";
/// File thật chừng 0,4 MB ở mức Bình thường, hơn 1 MB ở mức Ùn tắc; lớn hơn mức này thì không phải do game ghi.
const MAX_BYTES: u64 = 8 << 20;
/// Giữ nhiều nhất chừng này file hỏng, sau đó file cuối bị ghi đè để thư mục không phình mãi.
const MAX_BROKEN: u32 = 20;

pub enum Loaded {
    /// Chưa lưu chuyến nào.
    Nothing,
    Trip {
        trip: Box<Trip>,
        /// File chính hỏng nên lấy bản dự phòng; nội dung là các lý do.
        problems: Vec<String>,
    },
    /// Có file nhưng không file nào dùng được.
    Broken(Vec<String>),
}

pub struct TripStore {
    dir: PathBuf,
    writing: Option<JoinHandle<Result<(), SaveError>>>,
}

impl TripStore {
    /// Thư mục được tạo ở lần ghi đầu tiên.
    pub fn new(dir: impl Into<PathBuf>) -> Self {
        Self {
            dir: dir.into(),
            writing: None,
        }
    }

    /// Ghi xong mới trả về.
    pub fn save(&mut self, trip: &Trip) -> Result<(), SaveError> {
        let text = encode(trip)?;
        // Lần ghi nền trước có hỏng cũng không sao, lần này ghi cái mới hơn.
        let _ = self.wait();
        write(&self.dir, &text)
    }

    /// Đổi ra chữ và ghi ở luồng khác để không làm khựng hình. Trả lỗi của lần ghi nền trước, nếu có. Lần trước còn chưa xong thì bỏ
    /// qua lần này.
    pub fn save_in_background(&mut self, trip: &Trip) -> Result<(), SaveError> {
        if self.writing.as_ref().is_some_and(|w| !w.is_finished()) {
            return Ok(());
        }
        let before = self.wait();
        let (dir, trip) = (self.dir.clone(), trip.clone());
        self.writing = Some(thread::spawn(move || write(&dir, &encode(&trip)?)));
        before
    }

    /// Chờ lần ghi nền xong và lấy kết quả của nó.
    pub fn wait(&mut self) -> Result<(), SaveError> {
        match self.writing.take() {
            Some(w) => w
                .join()
                .unwrap_or_else(|_| Err(io::Error::other("luồng ghi bị hỏng").into())),
            None => Ok(()),
        }
    }

    /// Tìm chuyến dùng được: bản mới nhất, rồi bản dự phòng. `usable` xét điều mà file không tự biết, như tuyến và xe còn tồn tại
    /// không. File không dùng được bị đổi tên để giữ lại.
    pub fn load(&mut self, usable: impl Fn(&Trip) -> Result<(), String>) -> Loaded {
        let _ = self.wait();
        let mut problems = Vec::new();
        for name in [CURRENT, TEMP, BACKUP] {
            let path = self.dir.join(name);
            let found = read(&path)
                .and_then(|trip| usable(&trip).map(|()| trip).map_err(SaveError::Unusable));
            match found {
                Ok(trip) => {
                    return Loaded::Trip {
                        trip: Box::new(trip),
                        problems,
                    };
                }
                Err(SaveError::Io(e)) if e.kind() == io::ErrorKind::NotFound => {}
                // File tạm dở dang là chuyện bình thường khi mất điện, lần ghi sau đè lên.
                Err(_) if name == TEMP => {}
                Err(error) => {
                    problems.push(format!("{name}: {error}"));
                    set_aside(&path);
                }
            }
        }
        if problems.is_empty() {
            Loaded::Nothing
        } else {
            Loaded::Broken(problems)
        }
    }

    /// Cất mọi file đang có sang tên file hỏng, khi nội dung đọc được nhưng không đặt được xe vào đường.
    pub fn reject(&mut self) {
        let _ = self.wait();
        for name in [CURRENT, BACKUP] {
            set_aside(&self.dir.join(name));
        }
        let _ = fs::remove_file(self.dir.join(TEMP));
    }

    /// Chuyến đã xong hoặc người chơi bỏ: xóa. File chính xóa sau cùng để không bao giờ chỉ còn bản cũ hơn.
    pub fn forget(&mut self) -> io::Result<()> {
        let _ = self.wait();
        for name in [TEMP, BACKUP, CURRENT] {
            match fs::remove_file(self.dir.join(name)) {
                Err(e) if e.kind() != io::ErrorKind::NotFound => return Err(e),
                _ => {}
            }
        }
        Ok(())
    }
}

impl Drop for TripStore {
    fn drop(&mut self) {
        let _ = self.wait();
    }
}

fn write(dir: &Path, text: &str) -> Result<(), SaveError> {
    fs::create_dir_all(dir)?;
    let (current, temp) = (dir.join(CURRENT), dir.join(TEMP));
    let mut file = File::create(&temp)?;
    file.write_all(text.as_bytes())?;
    file.sync_all()?;
    drop(file);
    // Chỉ một file còn tốt mới được thay bản dự phòng.
    match read(&current) {
        Ok(_) => fs::rename(&current, dir.join(BACKUP))?,
        Err(SaveError::Io(e)) if e.kind() == io::ErrorKind::NotFound => {}
        Err(_) => set_aside(&current),
    }
    fs::rename(&temp, &current)?;
    Ok(())
}

fn read(path: &Path) -> Result<Trip, SaveError> {
    let mut bytes = Vec::new();
    File::open(path)?
        .take(MAX_BYTES + 1)
        .read_to_end(&mut bytes)?;
    if bytes.len() as u64 > MAX_BYTES {
        return Err(SaveError::Damaged("lớn bất thường".into()));
    }
    let text = std::str::from_utf8(&bytes).map_err(|e| SaveError::Damaged(e.to_string()))?;
    decode(text)
}

/// Đổi tên file hỏng. Không đổi được thì để yên: lần đọc sau vẫn thấy nó hỏng.
fn set_aside(path: &Path) {
    let free = (1..MAX_BROKEN)
        .map(|n| path.with_file_name(format!("trip.broken-{n}.json")))
        .find(|p| !p.exists())
        .unwrap_or_else(|| path.with_file_name(format!("trip.broken-{MAX_BROKEN}.json")));
    let _ = fs::rename(path, free);
}

#[cfg(test)]
mod tests {
    use super::super::VERSION;
    use super::super::format::tests::{sealed, trip};
    use super::*;
    use crate::update::testing::TempDir;

    fn any(_: &Trip) -> Result<(), String> {
        Ok(())
    }

    fn distance(loaded: &Loaded) -> Option<f64> {
        match loaded {
            Loaded::Trip { trip, .. } => Some(trip.distance_m),
            _ => None,
        }
    }

    fn files(dir: &Path) -> Vec<String> {
        let mut names: Vec<_> = fs::read_dir(dir)
            .unwrap()
            .map(|e| e.unwrap().file_name().into_string().unwrap())
            .collect();
        names.sort();
        names
    }

    /// Các kiểu hỏng của một file lưu tốt.
    fn damages(good: &[u8]) -> Vec<(&'static str, Vec<u8>)> {
        let mut flipped = good.to_vec();
        let middle = good.len() / 2;
        flipped[middle] ^= 1;
        let newer = r#"{"kind": "carsml-trip", "version": 99, "trip": {}}"#;
        vec![
            ("cắt cụt", good[..good.len() * 2 / 3].to_vec()),
            ("rỗng", vec![]),
            ("toàn số 0", vec![0; good.len()]),
            ("sai một bit", flipped),
            ("json lỗi", b"{\"kind\": ".to_vec()),
            ("mới hơn game", newer.into()),
            ("quá lớn", vec![b' '; MAX_BYTES as usize + 1]),
        ]
    }

    #[test]
    fn keeps_the_previous_save_as_backup() {
        let dir = TempDir::new();
        let saves = dir.path().join("saves");
        let mut store = TripStore::new(&saves);
        assert!(matches!(store.load(any), Loaded::Nothing));
        for d in [1.0, 2.0, 3.0] {
            store.save(&trip(d)).unwrap();
        }
        assert_eq!(files(&saves), [BACKUP, CURRENT]);
        assert_eq!(distance(&store.load(any)), Some(3.0));
        assert_eq!(read(&saves.join(BACKUP)).unwrap().distance_m, 2.0);
        store.forget().unwrap();
        assert!(files(&saves).is_empty());
        store.forget().unwrap();
    }

    #[test]
    fn damaged_file_falls_back_to_the_backup_and_is_kept() {
        let good = encode(&trip(9.0)).unwrap();
        for (what, bytes) in damages(good.as_bytes()) {
            let dir = TempDir::new();
            let mut store = TripStore::new(dir.path());
            store.save(&trip(1.0)).unwrap();
            store.save(&trip(2.0)).unwrap();
            fs::write(dir.path().join(CURRENT), &bytes).unwrap();
            let Loaded::Trip { trip: t, problems } = store.load(any) else {
                panic!("{what}: mất cả bản dự phòng");
            };
            assert_eq!((t.distance_m, problems.len()), (1.0, 1), "{what}");
            let kept = dir.path().join("trip.broken-1.json");
            assert_eq!(fs::read(&kept).unwrap(), bytes, "{what}");
            // Lưu tiếp thì bản dự phòng tốt vẫn còn.
            store.save(&trip(3.0)).unwrap();
            assert_eq!(files(dir.path()), [BACKUP, "trip.broken-1.json", CURRENT]);
            assert_eq!(distance(&store.load(any)), Some(3.0));
        }
    }

    #[test]
    fn both_files_damaged_means_a_new_trip_and_nothing_deleted() {
        let good = encode(&trip(9.0)).unwrap();
        for (what, bytes) in damages(good.as_bytes()) {
            let dir = TempDir::new();
            let mut store = TripStore::new(dir.path());
            for name in [CURRENT, BACKUP] {
                fs::write(dir.path().join(name), &bytes).unwrap();
            }
            let Loaded::Broken(problems) = store.load(any) else {
                panic!("{what}: đáng lẽ hỏng cả hai");
            };
            assert_eq!(problems.len(), 2, "{what}");
            assert_eq!(
                files(dir.path()),
                ["trip.broken-1.json", "trip.broken-2.json"]
            );
            assert!(
                matches!(store.load(any), Loaded::Nothing),
                "chỉ báo một lần"
            );
        }
    }

    #[test]
    fn a_damaged_file_never_replaces_the_backup() {
        let dir = TempDir::new();
        let mut store = TripStore::new(dir.path());
        store.save(&trip(1.0)).unwrap();
        store.save(&trip(2.0)).unwrap();
        fs::write(dir.path().join(CURRENT), "hỏng khi game đang chạy").unwrap();
        store.save(&trip(3.0)).unwrap();
        assert_eq!(read(&dir.path().join(BACKUP)).unwrap().distance_m, 1.0);
        assert_eq!(files(dir.path()), [BACKUP, "trip.broken-1.json", CURRENT]);
    }

    /// Mất điện ở từng thời điểm của `write`.
    #[test]
    fn power_loss_while_writing_loses_nothing() {
        let dir = TempDir::new();
        let mut store = TripStore::new(dir.path());
        store.save(&trip(1.0)).unwrap();
        store.save(&trip(2.0)).unwrap();
        let next = encode(&trip(3.0)).unwrap();
        fs::write(dir.path().join(TEMP), &next[..next.len() / 2]).unwrap();
        assert_eq!(distance(&store.load(any)), Some(2.0), "đang ghi file tạm");
        fs::write(dir.path().join(TEMP), &next).unwrap();
        fs::rename(dir.path().join(CURRENT), dir.path().join(BACKUP)).unwrap();
        assert_eq!(
            distance(&store.load(any)),
            Some(3.0),
            "giữa hai lần đổi tên"
        );
        fs::write(dir.path().join(TEMP), "").unwrap();
        assert_eq!(
            distance(&store.load(any)),
            Some(2.0),
            "file tạm chưa xuống đĩa"
        );
        assert!(!files(dir.path()).iter().any(|f| f.contains("broken")));
    }

    #[test]
    fn a_road_that_is_gone_counts_as_broken() {
        let dir = TempDir::new();
        let mut store = TripStore::new(dir.path());
        store.save(&trip(1.0)).unwrap();
        let gone = |t: &Trip| Err(format!("không còn {}", t.road));
        assert!(matches!(store.load(gone), Loaded::Broken(p) if p.len() == 1));
        store.save(&trip(1.0)).unwrap();
        store.reject();
        assert_eq!(
            files(dir.path()),
            ["trip.broken-1.json", "trip.broken-2.json"]
        );
    }

    #[test]
    fn broken_files_do_not_pile_up() {
        let dir = TempDir::new();
        let mut store = TripStore::new(dir.path());
        for _ in 0..30 {
            fs::write(dir.path().join(CURRENT), "hỏng").unwrap();
            assert!(matches!(store.load(any), Loaded::Broken(_)));
        }
        assert_eq!(files(dir.path()).len(), MAX_BROKEN as usize);
    }

    #[test]
    fn background_save_reaches_the_disk() {
        let dir = TempDir::new();
        let mut store = TripStore::new(dir.path().join("a/b"));
        store.save_in_background(&trip(5.0)).unwrap();
        store.wait().unwrap();
        assert_eq!(distance(&store.load(any)), Some(5.0));
        // Thư mục không tạo được: lỗi về ở lần gọi sau, không sập.
        fs::write(dir.path().join("file"), "").unwrap();
        let mut blocked = TripStore::new(dir.path().join("file/saves"));
        assert!(blocked.save(&trip(1.0)).is_err());
        blocked.save_in_background(&trip(1.0)).unwrap();
        assert!(blocked.wait().is_err());
    }

    #[test]
    fn old_version_on_disk_is_upgraded_by_the_next_save() {
        let dir = TempDir::new();
        let mut value = serde_json::to_value(trip(0.0)).unwrap();
        value["km"] = 2.0.into();
        fs::write(dir.path().join(CURRENT), sealed(0, &value)).unwrap();
        let mut store = TripStore::new(dir.path());
        let Loaded::Trip { trip, .. } = store.load(any) else {
            panic!("không đọc được bản cũ");
        };
        assert_eq!(trip.distance_m, 2000.0);
        store.save(&trip).unwrap();
        let text = fs::read_to_string(dir.path().join(CURRENT)).unwrap();
        assert!(text.contains(&format!("\"version\": {VERSION}")));
    }

    /// Cập nhật game chỉ được đụng tới thư mục cài. `scripts/test-update.sh` thử việc này trọn vòng bằng Wine.
    #[test]
    fn update_script_only_uses_paths_inside_the_game_folder() {
        let script = include_str!("../update/apply.cmd").to_lowercase();
        assert_eq!(script.matches("cd /d \"%~dp0..\"").count(), 1);
        for outside in [
            "appdata",
            "userprofile",
            "homepath",
            "public",
            "saves",
            ":\\",
            "..\\",
        ] {
            assert!(!script.contains(outside), "apply.cmd nhắc tới {outside}");
        }
    }
}
