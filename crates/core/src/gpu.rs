//! Chọn card đồ họa trên máy có nhiều card. Chỉ là luật chọn; danh sách card do cầu nối đọc từ Windows.

/// Card tích hợp mượn RAM của máy nên Windows chỉ báo vài chục tới vài trăm MB bộ nhớ riêng. Card rời đủ sức
/// chạy game có từ 1 GB trở lên.
const DISCRETE_MIN_MB: u64 = 1024;

/// Một card theo cách DXGI mô tả.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Adapter {
    pub name: String,
    pub dedicated_mb: u64,
    /// Bộ vẽ bằng CPU của Windows (Microsoft Basic Render Driver).
    pub software: bool,
}

impl Adapter {
    /// Bộ nhớ riêng không đủ để phân biệt: BIOS có thể cắt 2 GB hoặc hơn cho card tích hợp AMD, nên xét thêm tên.
    pub fn is_discrete(&self) -> bool {
        !self.software && self.dedicated_mb >= DISCRETE_MIN_MB && !is_amd_integrated(&self.name)
    }
}

/// Vị trí card rời nên chuyển sang khi game đang chạy trên card tích hợp `current`, hoặc `None` nếu không có.
///
/// `adapters` theo thứ tự Windows xếp từ mạnh tới yếu, nên lấy card rời đầu tiên. Vị trí trả về dùng được thẳng cho
/// `--gpu-index` của driver D3D12, vì Godot liệt kê card bằng đúng lời gọi đó.
pub fn better_adapter(current: &str, adapters: &[Adapter]) -> Option<usize> {
    let current = plain_name(current);
    adapters
        .iter()
        .position(|a| a.is_discrete() && plain_name(&a.name) != current)
}

/// "AMD Radeon(TM) Graphics", "AMD Radeon 780M Graphics"; card rời thì là "AMD Radeon RX 6600M".
fn is_amd_integrated(name: &str) -> bool {
    let name = plain_name(name);
    name.contains("radeon") && name.ends_with("graphics")
}

/// Vulkan và DXGI có thể viết tên cùng một card khác nhau ở (TM), (R), hoa thường và khoảng trắng.
fn plain_name(name: &str) -> String {
    let name = name.to_lowercase().replace("(tm)", " ").replace("(r)", " ");
    name.split_whitespace().collect::<Vec<_>>().join(" ")
}

#[cfg(test)]
mod tests {
    use super::*;

    const AMD_IGPU: &str = "AMD Radeon(TM) Graphics";
    const RTX_3050: &str = "NVIDIA GeForce RTX 3050 Laptop GPU";

    fn adapter(name: &str, dedicated_mb: u64) -> Adapter {
        Adapter {
            name: name.into(),
            dedicated_mb,
            software: false,
        }
    }

    fn basic_render() -> Adapter {
        Adapter {
            name: "Microsoft Basic Render Driver".into(),
            dedicated_mb: 0,
            software: true,
        }
    }

    #[test]
    fn hybrid_laptop_moves_to_the_discrete_card() {
        let list = [
            adapter(RTX_3050, 3962),
            adapter(AMD_IGPU, 485),
            basic_render(),
        ];
        assert_eq!(better_adapter(AMD_IGPU, &list), Some(0));
        // Windows cũ không xếp theo sức mạnh: card tích hợp đứng trước.
        let list = [adapter(AMD_IGPU, 485), adapter(RTX_3050, 3962)];
        assert_eq!(better_adapter(AMD_IGPU, &list), Some(1));
    }

    #[test]
    fn integrated_only_stays() {
        for (name, mb) in [
            (AMD_IGPU, 512),
            (AMD_IGPU, 4096),
            ("Intel(R) UHD Graphics", 128),
            ("AMD Radeon 780M Graphics", 2048),
        ] {
            assert_eq!(
                better_adapter(name, &[adapter(name, mb), basic_render()]),
                None
            );
        }
        // Cùng một card nhưng Vulkan ghi tên khác DXGI.
        let list = [adapter(AMD_IGPU, 2048), basic_render()];
        assert_eq!(better_adapter("AMD Radeon Graphics", &list), None);
    }

    #[test]
    fn two_discrete_cards_take_the_strongest() {
        let list = [
            adapter("NVIDIA GeForce RTX 4090", 24000),
            adapter("AMD Radeon RX 6600M", 8000),
            adapter(AMD_IGPU, 512),
        ];
        assert_eq!(better_adapter(AMD_IGPU, &list), Some(0));
    }

    #[test]
    fn empty_or_software_only_list_stays() {
        assert_eq!(better_adapter(AMD_IGPU, &[]), None);
        assert_eq!(better_adapter(AMD_IGPU, &[basic_render()]), None);
        assert_eq!(better_adapter("", &[]), None);
    }

    #[test]
    fn names_match_across_apis() {
        let list = [adapter(RTX_3050, 3962)];
        assert_eq!(
            better_adapter("nvidia geforce  RTX 3050 laptop gpu", &list),
            None
        );
    }
}
