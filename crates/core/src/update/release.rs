//! Đọc JSON bản phát hành của GitHub và chọn bản mới hơn bản đang chạy.

use super::{Source, UpdateError, UrlPolicy};
use semver::Version;
use serde::Deserialize;

/// Tên file checksum trong mỗi bản phát hành.
pub const SUMS_NAME: &str = "SHA256SUMS";

/// Ghi chú phát hành hiện trong menu dài nhất chừng này.
const NOTES_LINES: usize = 8;
const NOTES_CHARS: usize = 480;

/// Bản mới hơn đang có trên máy chủ.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Offer {
    pub version: String,
    /// Ghi chú ngắn, chữ thường không định dạng.
    pub notes: String,
    pub zip_name: String,
    pub zip_url: String,
    pub zip_bytes: u64,
    pub sums_url: String,
}

#[derive(Deserialize)]
struct Release {
    tag_name: String,
    #[serde(default)]
    draft: bool,
    #[serde(default)]
    prerelease: bool,
    body: Option<String>,
    #[serde(default)]
    assets: Vec<Asset>,
}

#[derive(Deserialize)]
struct Asset {
    name: String,
    browser_download_url: String,
    size: u64,
}

/// Tên file ZIP của một phiên bản, theo quy ước phát hành.
pub fn package_name(version: &str) -> String {
    format!("CarSML-v{version}-win64.zip")
}

/// Tìm bản mới hơn `current` trong `json` (một bản phát hành hoặc danh sách). `Ok(None)`: đang dùng bản mới nhất.
pub fn find_update(
    json: &str,
    current: &str,
    source: &Source,
    policy: &UrlPolicy,
) -> Result<Option<Offer>, UpdateError> {
    let bad = |e: String| UpdateError::BadRelease(e);
    let current = Version::parse(current).map_err(|e| bad(format!("{current}: {e}")))?;
    let releases: Vec<Release> = if json.trim_start().starts_with('[') {
        serde_json::from_str(json)
    } else {
        serde_json::from_str(json).map(|one| vec![one])
    }
    .map_err(|e| bad(e.to_string()))?;

    let single = releases.len() == 1;
    let mut newest: Option<(Version, Release)> = None;
    for release in releases {
        if release.draft {
            continue;
        }
        let tag = &release.tag_name;
        let version = match Version::parse(tag.strip_prefix('v').unwrap_or(tag)) {
            Ok(version) => version,
            Err(e) if single => return Err(bad(format!("tag {tag}: {e}"))),
            // Trong danh sách có thể lẫn tag khác, bỏ qua.
            Err(_) => continue,
        };
        // Bản đánh dấu prerelease trên GitHub, hoặc phiên bản dạng 0.2.0-rc.1.
        if (release.prerelease || !version.pre.is_empty()) && !source.allow_prerelease {
            continue;
        }
        if newest.as_ref().is_none_or(|(best, _)| version > *best) {
            newest = Some((version, release));
        }
    }
    let Some((version, release)) = newest else {
        return Ok(None);
    };
    // `>` của semver xét cả phần +build, vốn không phải là bản mới hơn.
    if version.cmp_precedence(&current).is_le() {
        return Ok(None);
    }

    let version = version.to_string();
    let zip_name = package_name(&version);
    let zip = asset(&release, &zip_name, policy)?;
    let sums = asset(&release, SUMS_NAME, policy)?;
    if zip.size > source.max_download_bytes() {
        return Err(UpdateError::TooLarge);
    }
    Ok(Some(Offer {
        notes: short_notes(release.body.as_deref().unwrap_or_default()),
        zip_url: zip.browser_download_url.clone(),
        zip_bytes: zip.size,
        sums_url: sums.browser_download_url.clone(),
        version,
        zip_name,
    }))
}

fn asset<'a>(
    release: &'a Release,
    name: &str,
    policy: &UrlPolicy,
) -> Result<&'a Asset, UpdateError> {
    let found = release
        .assets
        .iter()
        .find(|a| a.name == name)
        .ok_or_else(|| UpdateError::MissingAsset(name.to_owned()))?;
    if !policy.allows(&found.browser_download_url) {
        return Err(UpdateError::BadRelease(format!(
            "địa chỉ không được phép: {}",
            found.browser_download_url
        )));
    }
    Ok(found)
}

/// Rút ghi chú Markdown thành vài dòng chữ thường.
fn short_notes(body: &str) -> String {
    let mut out = String::new();
    let lines = body.lines().map(str::trim).filter(|l| !l.is_empty());
    for (i, line) in lines.enumerate() {
        if i == NOTES_LINES {
            out.push_str("\n…");
            break;
        }
        let (bullet, text) = match line.strip_prefix("- ").or(line.strip_prefix("* ")) {
            Some(rest) => ("• ", rest),
            None => ("", line.trim_start_matches('#').trim_start()),
        };
        if i > 0 {
            out.push('\n');
        }
        out.push_str(bullet);
        out.extend(
            text.chars()
                .filter(|c| !c.is_control() && !matches!(c, '*' | '`')),
        );
    }
    if out.chars().count() > NOTES_CHARS {
        out = out.chars().take(NOTES_CHARS).collect();
        out.push('…');
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn source(allow_prerelease: bool) -> Source {
        Source {
            release_url: "https://api.github.com/x".into(),
            allow_prerelease,
            max_download_mb: 100,
        }
    }

    fn release(tag: &str, extra: &str) -> String {
        let version = tag.trim_start_matches('v');
        format!(
            r#"{{"tag_name": "{tag}", "body": "Ghi chú", "assets": [
                {{"name": "CarSML-v{version}-win64.zip", "size": 1000,
                  "browser_download_url": "https://github.com/a/{tag}.zip"}},
                {{"name": "SHA256SUMS", "size": 90, "browser_download_url": "https://github.com/a/SHA256SUMS"}}
            ]{extra}}}"#
        )
    }

    fn find(json: &str, current: &str, pre: bool) -> Result<Option<Offer>, UpdateError> {
        find_update(json, current, &source(pre), &UrlPolicy::default())
    }

    #[test]
    fn newer_release_is_offered() {
        let offer = find(&release("v0.2.0", ""), "0.1.0", false)
            .unwrap()
            .unwrap();
        assert_eq!(offer.version, "0.2.0");
        assert_eq!(offer.zip_name, "CarSML-v0.2.0-win64.zip");
        assert_eq!(offer.zip_url, "https://github.com/a/v0.2.0.zip");
        assert_eq!(offer.zip_bytes, 1000);
        assert_eq!(offer.notes, "Ghi chú");
    }

    #[test]
    fn versions_compare_as_numbers() {
        for (tag, current, newer) in [
            ("v0.10.0", "0.9.0", true),
            ("v1.0.0", "1.0.0-rc.1", true),
            ("v0.1.0", "0.1.0", false),
            ("v0.1.0+build2", "0.1.0", false),
            ("v0.0.9", "0.1.0", false),
            ("v0.9.0", "0.10.0", false),
        ] {
            let offer = find(&release(tag, ""), current, false).unwrap();
            assert_eq!(offer.is_some(), newer, "{tag} so với {current}");
        }
    }

    #[test]
    fn drafts_and_prereleases_are_skipped() {
        let draft = release("v0.2.0", r#", "draft": true"#);
        let pre = release("v0.2.0", r#", "prerelease": true"#);
        let rc = release("v0.2.0-rc.1", "");
        assert_eq!(find(&draft, "0.1.0", true).unwrap(), None);
        for json in [&pre, &rc] {
            assert_eq!(find(json, "0.1.0", false).unwrap(), None);
            assert!(find(json, "0.1.0", true).unwrap().is_some());
        }
    }

    #[test]
    fn newest_of_a_list_wins() {
        let list = format!(
            "[{}, {}, {}, {}]",
            release("v0.2.0", ""),
            release("v0.10.0", ""),
            release("mau-xe", ""),
            release("v0.3.0", "")
        );
        assert_eq!(
            find(&list, "0.1.0", false).unwrap().unwrap().version,
            "0.10.0"
        );
        assert_eq!(find("[]", "0.1.0", false).unwrap(), None);
    }

    #[test]
    fn broken_answers_are_errors() {
        for json in [
            "",
            "{",
            "<html>",
            "null",
            "{}",
            r#"{"tag_name": 5}"#,
            &release("abc", ""),
        ] {
            assert_eq!(
                find(json, "0.1.0", false).unwrap_err().code(),
                "bad_release",
                "{json}"
            );
        }
    }

    #[test]
    fn assets_must_exist_and_come_from_github() {
        let none = r#"{"tag_name": "v0.2.0", "assets": []}"#;
        assert_eq!(
            find(none, "0.1.0", false).unwrap_err().code(),
            "missing_asset"
        );
        let elsewhere = release("v0.2.0", "").replace("https://github.com", "https://xau.com");
        assert_eq!(
            find(&elsewhere, "0.1.0", false).unwrap_err().code(),
            "bad_release"
        );
        let huge = release("v0.2.0", "").replace("1000", "200000000");
        assert_eq!(find(&huge, "0.1.0", false).unwrap_err().code(), "too_large");
    }

    #[test]
    fn notes_become_short_plain_text() {
        assert_eq!(
            short_notes("## Mới\r\n\r\n- **Gương** đẹp hơn\n* `x`"),
            "Mới\n• Gương đẹp hơn\n• x"
        );
        assert!(short_notes(&"dài ".repeat(1000)).chars().count() <= NOTES_CHARS + 1);
        assert!(short_notes(&"a\n".repeat(50)).ends_with("\n…"));
    }
}
