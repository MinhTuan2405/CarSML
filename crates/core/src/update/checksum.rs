//! Kiểm SHA-256 của file tải về theo `SHA256SUMS`.

use super::{Phase, Progress, UpdateError};
use sha2::{Digest, Sha256};
use std::fs::File;
use std::io::Read;
use std::path::Path;

/// Lấy mã SHA-256 của `name` trong nội dung `SHA256SUMS` (định dạng của lệnh `sha256sum`).
pub fn digest_for(sums: &str, name: &str) -> Result<[u8; 32], UpdateError> {
    sums.lines()
        .filter_map(|line| line.trim_end().split_once(char::is_whitespace))
        // Trước tên là dấu cách (kiểu chữ) hoặc dấu * (kiểu nhị phân).
        .find(|(_, file)| file.trim_start_matches([' ', '*']) == name)
        .and_then(|(hex, _)| parse_hex(hex))
        .ok_or(UpdateError::NoChecksum)
}

fn parse_hex(hex: &str) -> Option<[u8; 32]> {
    if hex.len() != 64 || !hex.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    let mut out = [0; 32];
    for (i, byte) in out.iter_mut().enumerate() {
        *byte = u8::from_str_radix(&hex[2 * i..2 * i + 2], 16).ok()?;
    }
    Some(out)
}

pub fn verify_file(
    path: &Path,
    expected: &[u8; 32],
    progress: &Progress,
) -> Result<(), UpdateError> {
    let mut file = File::open(path)?;
    progress.start(Phase::Verifying, file.metadata()?.len());
    let mut hash = Sha256::new();
    let mut buffer = vec![0; 1 << 20];
    loop {
        let n = file.read(&mut buffer)?;
        if n == 0 {
            break;
        }
        hash.update(&buffer[..n]);
        progress.advance(n as u64)?;
    }
    if hash.finalize()[..] == expected[..] {
        Ok(())
    } else {
        Err(UpdateError::ChecksumMismatch)
    }
}

#[cfg(test)]
mod tests {
    use super::super::testing::TempDir;
    use super::*;

    // Mã của chuỗi "abc" trong FIPS 180-2.
    const ABC: &str = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";

    #[test]
    fn reads_sha256sum_output() {
        let sums = format!(
            "{}  khac.zip\n{ABC}  a.zip\r\n{ABC} *b c.zip\n",
            "0".repeat(64)
        );
        assert_eq!(digest_for(&sums, "a.zip").unwrap()[..2], [0xba, 0x78]);
        assert_eq!(digest_for(&sums, "b c.zip").unwrap()[..2], [0xba, 0x78]);
        assert_eq!(digest_for(&sums, "khac.zip").unwrap(), [0; 32]);
    }

    #[test]
    fn missing_or_malformed_line_is_no_checksum() {
        for sums in ["", ABC, "xyz  a.zip", &format!("{}g  a.zip", &ABC[..63])] {
            assert_eq!(
                digest_for(sums, "a.zip").unwrap_err().code(),
                "no_checksum",
                "{sums}"
            );
        }
        assert!(digest_for(&format!("{ABC}  dir/a.zip"), "a.zip").is_err());
    }

    #[test]
    fn verifies_file_content() {
        let dir = TempDir::new();
        let file = dir.path().join("a.zip");
        std::fs::write(&file, "abc").unwrap();
        let digest = parse_hex(ABC).unwrap();
        verify_file(&file, &digest, &Progress::default()).unwrap();
        std::fs::write(&file, "abd").unwrap();
        let error = verify_file(&file, &digest, &Progress::default()).unwrap_err();
        assert_eq!(error.code(), "checksum");
        let cancelled = Progress::default();
        cancelled.cancel();
        assert_eq!(
            verify_file(&file, &digest, &cancelled).unwrap_err().code(),
            "cancelled"
        );
    }
}
