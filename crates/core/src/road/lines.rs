//! Dòng của từng phần tử trong file JSON, để câu báo lỗi chỉ đúng chỗ cần sửa.

use std::collections::HashMap;

/// Khóa là đường dẫn kiểu `segments/3/points/1`. Chỉ gọi với văn bản mà `serde_json` đã đọc được.
pub fn line_map(text: &str) -> HashMap<String, usize> {
    let mut scan = Scan {
        bytes: text.as_bytes(),
        at: 0,
        line: 1,
        found: HashMap::new(),
    };
    scan.value(String::new());
    scan.found
}

struct Scan<'a> {
    bytes: &'a [u8],
    at: usize,
    line: usize,
    found: HashMap<String, usize>,
}

impl Scan<'_> {
    /// Bỏ khoảng trắng, dấu phẩy, dấu hai chấm rồi trả ký tự kế tiếp.
    fn next(&mut self) -> u8 {
        while let Some(&b) = self.bytes.get(self.at) {
            match b {
                b'\n' => self.line += 1,
                b' ' | b'\t' | b'\r' | b',' | b':' => {}
                _ => return b,
            }
            self.at += 1;
        }
        0
    }

    fn string(&mut self) -> String {
        self.at += 1;
        let from = self.at;
        while let Some(&b) = self.bytes.get(self.at) {
            match b {
                b'"' => break,
                b'\\' => self.at += 2,
                _ => self.at += 1,
            }
        }
        let to = self.at.min(self.bytes.len());
        self.at += 1;
        String::from_utf8_lossy(&self.bytes[from..to]).into_owned()
    }

    fn value(&mut self, path: String) {
        let first = self.next();
        self.found.insert(path.clone(), self.line);
        let child = |key: &str| {
            if path.is_empty() {
                key.to_owned()
            } else {
                format!("{path}/{key}")
            }
        };
        match first {
            b'{' => {
                self.at += 1;
                while !matches!(self.next(), b'}' | 0) {
                    let key = self.string();
                    self.value(child(&key));
                }
                self.at += 1;
            }
            b'[' => {
                self.at += 1;
                let mut i = 0;
                while !matches!(self.next(), b']' | 0) {
                    self.value(child(&i.to_string()));
                    i += 1;
                }
                self.at += 1;
            }
            b'"' => {
                self.string();
            }
            _ => {
                while let Some(b) = self.bytes.get(self.at) {
                    if matches!(b, b',' | b'}' | b']' | b' ' | b'\n' | b'\r' | b'\t') {
                        break;
                    }
                    self.at += 1;
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::line_map;

    #[test]
    fn finds_lines_of_nested_elements() {
        let map = line_map(
            "{\n\"a\": [1,\n 2],\n\"b\": {\"c\\\"\": \"x: ,\\\"\"\n, \"d\": [{\"e\": -1.5e3},\n{\"e\": true}]}\n}",
        );
        assert_eq!(map["a/1"], 3);
        assert_eq!(map["b/d"], 5);
        assert_eq!(map["b/d/0/e"], 5);
        assert_eq!(map["b/d/1/e"], 6);
    }
}
