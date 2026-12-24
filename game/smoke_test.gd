extends RefCounted
## Kiểm tra lõi Rust nạp được và tính đúng. Không dùng model, chạy được với --headless.
## Lớp Rust gọi qua ClassDB: nếu thiếu thư viện thì báo FAIL thay vì hỏng cả script.

const CORE_CLASS := "CarSmlCore"

var _failures := 0


func run() -> int:
	print("[SMOKE] godot=%s os=%s" % [Engine.get_version_info().string, OS.get_name()])
	_check("extension_loaded", ClassDB.class_exists(CORE_CLASS), true)
	if _failures == 0:
		var core: Object = ClassDB.instantiate(CORE_CLASS)
		_check("core_version", core.call("version"), ProjectSettings.get_setting("application/config/version"))
		_check("ms_to_kmh(25)", snappedf(core.call("ms_to_kmh", 25.0), 1e-6), 90.0)
		_check("kmh_to_ms(-18)", snappedf(core.call("kmh_to_ms", -18.0), 1e-6), -5.0)
	print("[SMOKE] RESULT %s" % ("PASS" if _failures == 0 else "FAIL"))
	return 0 if _failures == 0 else 1


func _check(check: String, actual: Variant, expected: Variant) -> void:
	var ok: bool = typeof(actual) == typeof(expected) and actual == expected
	if not ok:
		_failures += 1
	print("[SMOKE] %s %s actual=%s expected=%s" % ["PASS" if ok else "FAIL", check, actual, expected])
