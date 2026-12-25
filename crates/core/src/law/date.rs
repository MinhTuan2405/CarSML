//! Ngày dương lịch viết `YYYY-MM-DD`, như trong bảng luật.

use serde::Deserialize;
use std::fmt;

/// Thứ tự của các trường cũng là thứ tự thời gian.
#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq, PartialOrd, Ord, Hash)]
#[serde(try_from = "String")]
pub struct Date {
    year: i32,
    month: u32,
    day: u32,
}

impl Date {
    pub fn new(year: i32, month: u32, day: u32) -> Option<Self> {
        let real = (1..=9999).contains(&year)
            && (1..=12).contains(&month)
            && (1..=days_in(year, month)).contains(&day);
        real.then_some(Self { year, month, day })
    }

    pub fn parse(text: &str) -> Option<Self> {
        let digits = |b: &str| b.bytes().all(|c| c.is_ascii_digit());
        let mut parts = text.split('-');
        let (y, m, d) = (parts.next()?, parts.next()?, parts.next()?);
        if parts.next().is_some() || (y.len(), m.len(), d.len()) != (4, 2, 2) {
            return None;
        }
        if !(digits(y) && digits(m) && digits(d)) {
            return None;
        }
        Self::new(y.parse().ok()?, m.parse().ok()?, d.parse().ok()?)
    }

    pub fn next(self) -> Self {
        Self::new(self.year, self.month, self.day + 1)
            .or_else(|| Self::new(self.year, self.month + 1, 1))
            .or_else(|| Self::new(self.year + 1, 1, 1))
            .unwrap_or(self)
    }

    pub fn previous(self) -> Self {
        let last = |y: i32, m: u32| Self::new(y, m, days_in(y, m));
        Self::new(self.year, self.month, self.day.wrapping_sub(1))
            .or_else(|| last(self.year, self.month.wrapping_sub(1)))
            .or_else(|| last(self.year - 1, 12))
            .unwrap_or(self)
    }

    /// Dời chừng ấy tháng, giữ ngày trong tháng; tháng ngắn hơn thì lấy ngày cuối tháng. Ra ngoài lịch thì giữ nguyên.
    pub fn add_months(self, months: i32) -> Self {
        let count = self.year * 12 + self.month as i32 - 1 + months;
        let (year, month) = (count.div_euclid(12), count.rem_euclid(12) as u32 + 1);
        Self::new(year, month, self.day.min(days_in(year, month))).unwrap_or(self)
    }
}

fn days_in(year: i32, month: u32) -> u32 {
    match month {
        2 if year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) => 29,
        2 => 28,
        4 | 6 | 9 | 11 => 30,
        _ => 31,
    }
}

impl TryFrom<String> for Date {
    type Error = String;

    fn try_from(text: String) -> Result<Self, String> {
        Self::parse(&text).ok_or_else(|| format!("ngày \"{text}\" không có thật hoặc sai dạng"))
    }
}

impl fmt::Display for Date {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "{:04}-{:02}-{:02}", self.year, self.month, self.day)
    }
}
