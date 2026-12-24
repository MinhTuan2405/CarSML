//! `CarSmlGpu`: danh sách card đồ họa của máy và lựa chọn card trong Windows, để game/system/gpu_switch.gd quyết định.
//! Ngoài Windows thì danh sách rỗng, nên không bao giờ đổi card.

use carsml_core::gpu::{Adapter, better_adapter};
use godot::prelude::*;

#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct CarSmlGpu {}

#[godot_api]
impl CarSmlGpu {
    /// Mỗi card một Dictionary `name`, `dedicated_mb`, `software`, `discrete`; card mạnh nhất đứng đầu.
    #[func]
    fn adapters(&self) -> Array<VarDictionary> {
        windows_adapters().iter().map(to_dictionary).collect()
    }

    /// Vị trí trong `adapters` của card rời nên dùng thay cho card tích hợp `current`, -1 nếu không có.
    #[func]
    fn better_index(&self, current: GString, adapters: Array<VarDictionary>) -> i64 {
        let list: Vec<Adapter> = adapters
            .iter_shared()
            .map(|d| from_dictionary(&d))
            .collect();
        better_adapter(&current.to_string(), &list).map_or(-1, |i| i as i64)
    }

    /// Người dùng đã đặt riêng CarSML ở mức tiết kiệm điện trong Cài đặt đồ họa của Windows.
    #[func]
    fn windows_prefers_integrated(&self) -> bool {
        gpu_preference().is_some_and(|flags| flags.split(';').any(|f| f == "GpuPreference=1"))
    }

    /// Mọi tham số lúc mở game, gồm cả tham số Godot đã tự xử lý và dấu `--`.
    #[func]
    fn launch_args(&self) -> PackedStringArray {
        std::env::args_os()
            .skip(1)
            .map(|a| GString::from(a.to_string_lossy().as_ref()))
            .collect()
    }
}

fn to_dictionary(a: &Adapter) -> VarDictionary {
    vdict! {
        "name" => &GString::from(&a.name),
        "dedicated_mb" => a.dedicated_mb as i64,
        "software" => a.software,
        "discrete" => a.is_discrete(),
    }
}

fn from_dictionary(d: &VarDictionary) -> Adapter {
    let mb: i64 = d
        .get("dedicated_mb")
        .and_then(|v| v.try_to().ok())
        .unwrap_or(0);
    Adapter {
        name: d.get("name").map(|v| v.to_string()).unwrap_or_default(),
        dedicated_mb: mb.max(0) as u64,
        software: d
            .get("software")
            .and_then(|v| v.try_to().ok())
            .unwrap_or(false),
    }
}

/// Cùng lời gọi và cùng thứ tự với driver D3D12 của Godot 4.8 (rendering_context_driver_d3d12.cpp, `create_adapter`),
/// nên vị trí ở đây chính là `--gpu-index` của driver đó. Lỗi ở bước nào cũng trả những gì đã đọc được.
#[cfg(windows)]
fn windows_adapters() -> Vec<Adapter> {
    use windows::Win32::Graphics::Dxgi::{
        CreateDXGIFactory2, DXGI_ADAPTER_FLAG_SOFTWARE, DXGI_CREATE_FACTORY_FLAGS,
        DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE, IDXGIAdapter1, IDXGIFactory1, IDXGIFactory6,
    };
    use windows::core::Interface;

    let mut found = Vec::new();
    // SAFETY: lời gọi DXGI thường, con trỏ do crate `windows` quản lý.
    unsafe {
        let Ok(factory) = CreateDXGIFactory2::<IDXGIFactory1>(DXGI_CREATE_FACTORY_FLAGS(0)) else {
            return found;
        };
        let ranked = factory.cast::<IDXGIFactory6>().ok();
        for i in 0..16 {
            let adapter: windows::core::Result<IDXGIAdapter1> = match &ranked {
                Some(f) => f.EnumAdapterByGpuPreference(i, DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE),
                None => factory.EnumAdapters1(i),
            };
            let Ok(desc) = adapter.and_then(|a| a.GetDesc1()) else {
                break;
            };
            let len = desc
                .Description
                .iter()
                .position(|&c| c == 0)
                .unwrap_or(desc.Description.len());
            found.push(Adapter {
                name: String::from_utf16_lossy(&desc.Description[..len]),
                dedicated_mb: desc.DedicatedVideoMemory as u64 / (1024 * 1024),
                software: desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE.0 as u32 != 0,
            });
        }
    }
    found
}

#[cfg(not(windows))]
fn windows_adapters() -> Vec<Adapter> {
    Vec::new()
}

/// Giá trị Windows lưu cho exe này ở `UserGpuPreferences`, ví dụ `GpuPreference=2;`.
#[cfg(windows)]
fn gpu_preference() -> Option<String> {
    use windows::Win32::System::Registry::{HKEY_CURRENT_USER, RRF_RT_REG_SZ, RegGetValueW};
    use windows::core::{HSTRING, w};

    let exe = HSTRING::from(std::env::current_exe().ok()?.as_os_str());
    let mut buffer = [0u16; 512];
    let mut bytes = size_of_val(&buffer) as u32;
    // SAFETY: `bytes` là đúng kích thước của `buffer`.
    let result = unsafe {
        RegGetValueW(
            HKEY_CURRENT_USER,
            w!("SOFTWARE\\Microsoft\\DirectX\\UserGpuPreferences"),
            &exe,
            RRF_RT_REG_SZ,
            None,
            Some(buffer.as_mut_ptr().cast()),
            Some(&mut bytes),
        )
    };
    if result.is_err() {
        return None;
    }
    let len = buffer.iter().position(|&c| c == 0).unwrap_or(buffer.len());
    Some(String::from_utf16_lossy(&buffer[..len]))
}

#[cfg(not(windows))]
fn gpu_preference() -> Option<String> {
    None
}
