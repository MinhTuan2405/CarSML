//! Cầu nối GDExtension. Chỉ chuyển dữ liệu giữa lõi và Godot, không chứa logic mô phỏng.

mod car_lights;
mod car_sim;
mod gpu;
mod law;
mod lessons;
mod roads;
mod traffic;
mod traffic_lamps;
mod traffic_people;
mod traffic_scenario;
mod trip;
mod updater;

use godot::prelude::*;

struct CarSmlExtension;

#[gdextension]
unsafe impl ExtensionLibrary for CarSmlExtension {}

/// Lõi mô phỏng nhìn từ GDScript.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct CarSmlCore {}

#[godot_api]
impl CarSmlCore {
    #[func]
    fn version(&self) -> GString {
        carsml_core::VERSION.into()
    }

    /// Mọi tham số lúc mở game. `OS.get_cmdline_args()` của Godot bỏ mất các tham số mà chính nó hiểu, như `--windowed`.
    #[func]
    fn launch_args(&self) -> PackedStringArray {
        std::env::args_os()
            .skip(1)
            .map(|a| GString::from(&*a.to_string_lossy()))
            .collect()
    }

    #[func]
    fn ms_to_kmh(&self, ms: f64) -> f64 {
        carsml_core::units::ms_to_kmh(ms)
    }

    #[func]
    fn kmh_to_ms(&self, kmh: f64) -> f64 {
        carsml_core::units::kmh_to_ms(kmh)
    }
}
