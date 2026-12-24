//! Dùng chung cho các test đường.
#![allow(dead_code)]

use carsml_core::road::{Network, Problem};

pub fn text(id: &str) -> String {
    let path = format!("{}/../../data/roads/{id}.json", env!("CARGO_MANIFEST_DIR"));
    std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{path}: {e}"))
}

pub fn parse(text: &str) -> Network {
    Network::from_json(text).unwrap_or_else(|p| panic!("{}", list(&p)))
}

pub fn load(id: &str) -> Network {
    parse(&text(id))
}

pub fn list(problems: &[Problem]) -> String {
    problems.iter().map(|p| format!("{p}\n")).collect()
}

/// Thay đúng một chỗ trong văn bản.
pub fn change(text: &str, from: &str, to: &str) -> String {
    assert_eq!(text.matches(from).count(), 1, "cần đúng một chỗ: {from}");
    text.replace(from, to)
}
