//! Cầu nối GDExtension. Chỉ chuyển dữ liệu giữa lõi và Godot, không chứa logic mô phỏng.

mod car_sim;
mod gpu;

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

    #[func]
    fn ms_to_kmh(&self, ms: f64) -> f64 {
        carsml_core::units::ms_to_kmh(ms)
    }

    #[func]
    fn kmh_to_ms(&self, kmh: f64) -> f64 {
        carsml_core::units::kmh_to_ms(kmh)
    }
}
