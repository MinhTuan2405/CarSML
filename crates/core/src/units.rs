//! Đổi đơn vị. Lõi tính bằng SI; km/h chỉ dùng để hiển thị và đọc dữ liệu luật.

const KMH_PER_MS: f64 = 3.6;

pub fn ms_to_kmh(ms: f64) -> f64 {
    ms * KMH_PER_MS
}

pub fn kmh_to_ms(kmh: f64) -> f64 {
    kmh / KMH_PER_MS
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn converts_known_speeds() {
        assert_eq!(ms_to_kmh(0.0), 0.0);
        assert!((ms_to_kmh(25.0) - 90.0).abs() < 1e-9);
        assert!((kmh_to_ms(120.0) - 33.333_333_333).abs() < 1e-6);
    }

    #[test]
    fn round_trips_including_reverse() {
        for kmh in [-20.0, 0.0, 50.0, 80.0, 120.0] {
            assert!((ms_to_kmh(kmh_to_ms(kmh)) - kmh).abs() < 1e-9);
        }
    }
}
