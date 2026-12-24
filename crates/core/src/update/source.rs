//! Nguồn cập nhật (`data/update.json`) và các địa chỉ được phép tải.

use super::UpdateError;
use serde::Deserialize;

/// Máy chủ được phép. Nằm trong code chứ không trong file cấu hình, để sửa file cấu hình không mở thêm được máy chủ lạ.
/// Hai tên `*.githubusercontent.com` là nơi GitHub chuyển hướng tới khi tải file của bản phát hành.
const HOSTS: [&str; 4] = [
    "api.github.com",
    "github.com",
    "objects.githubusercontent.com",
    "release-assets.githubusercontent.com",
];

/// Nội dung `data/update.json`.
#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Source {
    /// Địa chỉ trả JSON của một bản phát hành (`.../releases/latest`) hoặc danh sách (`.../releases`).
    pub release_url: String,
    /// Nhận cả bản thử (prerelease). Muốn thấy bản thử thì `release_url` phải là dạng danh sách.
    #[serde(default)]
    pub allow_prerelease: bool,
    /// File ZIP lớn hơn mức này thì không tải.
    pub max_download_mb: u64,
}

impl Source {
    pub fn from_json(text: &str, policy: &UrlPolicy) -> Result<Self, UpdateError> {
        let source: Self =
            serde_json::from_str(text).map_err(|e| UpdateError::Config(e.to_string()))?;
        if !policy.allows(&source.release_url) {
            return Err(UpdateError::Config(format!(
                "địa chỉ không được phép: {}",
                source.release_url
            )));
        }
        Ok(source)
    }

    pub fn max_download_bytes(&self) -> u64 {
        self.max_download_mb.saturating_mul(1 << 20)
    }
}

/// Chỉ cho `https` tới các máy chủ của GitHub. Khi test có thêm đúng một địa chỉ `http://127.0.0.1:<cổng>`.
#[derive(Debug, Clone, Default)]
pub struct UrlPolicy {
    test_origin: Option<String>,
}

impl UrlPolicy {
    /// `origin` phải là `http://127.0.0.1:<cổng>`, không kèm gì thêm.
    pub fn with_test_origin(origin: &str) -> Result<Self, UpdateError> {
        let port = origin
            .strip_prefix("http://127.0.0.1:")
            .filter(|p| p.bytes().all(|b| b.is_ascii_digit()))
            .and_then(|p| p.parse::<u16>().ok());
        match port {
            Some(port) => Ok(Self {
                test_origin: Some(format!("http://127.0.0.1:{port}")),
            }),
            None => Err(UpdateError::Config(format!(
                "địa chỉ test không hợp lệ: {origin}"
            ))),
        }
    }

    pub fn allows(&self, url: &str) -> bool {
        // Chỉ nhận ký tự in được để không có khoảng trắng, xuống dòng hay chữ trông giống nhau trong địa chỉ.
        if !url.bytes().all(|b| b.is_ascii_graphic()) || url.contains('\\') {
            return false;
        }
        if let Some(origin) = &self.test_origin
            && url
                .strip_prefix(origin.as_str())
                .is_some_and(|rest| rest.starts_with('/'))
        {
            return true;
        }
        // So nguyên phần máy chủ: `github.com@xau.com`, `github.com:8443`, `github.com.xau.com` đều không khớp.
        url.strip_prefix("https://").is_some_and(|rest| {
            let host = rest.split(['/', '?', '#']).next().unwrap_or_default();
            HOSTS.contains(&host.to_ascii_lowercase().as_str())
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn allows_only_github_over_https() {
        let policy = UrlPolicy::default();
        for good in [
            "https://api.github.com/repos/MinhTuan2405/CarSML/releases/latest",
            "https://github.com/MinhTuan2405/CarSML/releases/download/v0.2.0/a.zip",
            "https://objects.githubusercontent.com/x?y=1",
            "https://release-assets.githubusercontent.com/x",
        ] {
            assert!(policy.allows(good), "{good}");
        }
        for bad in [
            "http://github.com/x",
            "http://127.0.0.1:8000/x",
            "https://127.0.0.1/x",
            "https://github.com.xau.com/x",
            "https://xau.com/github.com",
            "https://github.com@xau.com/x",
            "https://xau.com#github.com",
            "https://github.com:8443/x",
            "https://raw.githubusercontent.com/x",
            "https://github.com\\@xau.com/",
            "https://github.com/x\r\nHost: xau.com",
            "file:///etc/passwd",
            "",
        ] {
            assert!(!policy.allows(bad), "{bad}");
        }
    }

    #[test]
    fn test_origin_opens_one_local_port_only() {
        let policy = UrlPolicy::with_test_origin("http://127.0.0.1:8123").unwrap();
        assert!(policy.allows("http://127.0.0.1:8123/releases/latest"));
        assert!(policy.allows("https://github.com/x"));
        assert!(!policy.allows("http://127.0.0.1:81234/x"));
        assert!(!policy.allows("http://127.0.0.1:8123@xau.com/x"));
        assert!(!policy.allows("http://127.0.0.1:9000/x"));
        for bad in [
            "http://127.0.0.1",
            "http://localhost:80",
            "http://127.0.0.1:80/",
            "http://127.0.0.1:+80",
            "http://10.0.0.1:80",
            "https://xau.com",
        ] {
            assert!(UrlPolicy::with_test_origin(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn shipped_source_is_valid_and_points_to_github() {
        let text = include_str!("../../../../data/update.json");
        let source = Source::from_json(text, &UrlPolicy::default()).unwrap();
        assert!(source.release_url.contains("MinhTuan2405/CarSML"));
        assert!(!source.allow_prerelease);
        assert!(source.max_download_bytes() >= 500 << 20);
    }

    #[test]
    fn bad_source_is_reported() {
        let policy = UrlPolicy::default();
        for text in [
            "",
            "{}",
            r#"{"release_url": "https://xau.com/latest", "max_download_mb": 10}"#,
            r#"{"release_url": "http://github.com/latest", "max_download_mb": 10}"#,
        ] {
            let error = Source::from_json(text, &policy).unwrap_err();
            assert_eq!(error.code(), "config", "{text}");
        }
    }
}
