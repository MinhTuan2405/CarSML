extends Node
## Máy hai card mà game lại chạy trên card tích hợp: mở lại game bằng driver Direct3D 12 trên card rời.
##
## Godot mặc định dùng Vulkan và đã tự ưu tiên card rời, nhưng chỉ trong những card mà Vulkan liệt kê và cho hiện hình. Khi card rời
## không có ở đó thì Direct3D 12 vẫn thấy nó, vì danh sách lấy thẳng từ Windows. Chi tiết và dẫn chứng: DECISIONS.md.
##
## Đường lùi: tiến trình mới không chạy được trên card rời thì tiến trình này chơi tiếp trên card cũ, và không thử lại cho tới
## bản game sau. Tắt hẳn bằng `--keep-gpu` hoặc `set_enabled(false)`.

const GpuInfo := preload("res://system/gpu_info.gd")
const Relaunch := preload("res://system/relaunch.gd")

const FILE := "user://gpu_switch.cfg"
const KEEP_FLAG := "--keep-gpu"
## Người chơi tự chọn card hoặc driver thì làm đúng như vậy.
const MANUAL_FLAGS := ["--gpu-index", "--rendering-driver", "--rendering-method", KEEP_FLAG]
## Đã mở được trên card rời mà game chết sớm chừng này lần liền thì thôi.
const MAX_CRASHES := 2
const GAVE_UP := 99
const STABLE_SECONDS := 20.0
const TEXT := {
	"moving": "Đang chuyển sang card rời\n%s",
	"windows": "Windows đang đặt CarSML chạy bằng card tiết kiệm điện nên game không dùng %s.\nĐổi tại Cài đặt > Hệ thống > Màn hình > Đồ họa: chọn CarSML, chọn Hiệu năng cao.",
	"failed": "Không chuyển được sang %s nên game chạy bằng %s.\nHãy cập nhật driver của card rời.",
}

var _key := ""


## Quyết định có chuyển không. Không đụng tới máy, nên thử được với danh sách card giả.
## Trả {index: vị trí card để chuyển hoặc -1, target: tên card rời, notice: câu báo người chơi}.
static func plan(info: Dictionary, list: Array, prefers_integrated: bool, args: PackedStringArray, crashes: int) -> Dictionary:
	var stay := {"index": -1, "target": "", "notice": ""}
	# Chỉ xét Vulkan: Direct3D 12 đã xếp card mạnh nhất đứng đầu, OpenGL là đường lùi khi hai driver kia hỏng.
	if info.driver != "vulkan" or info.kind != "integrated" or not ClassDB.class_exists("CarSmlGpu"):
		return stay
	for arg in args:
		if arg in MANUAL_FLAGS or arg.begins_with(Relaunch.FLAG):
			return stay
	var typed: Array[Dictionary] = []
	typed.assign(list)
	var index: int = ClassDB.instantiate("CarSmlGpu").call("better_index", info.name, typed)
	if index < 0:
		return stay
	stay.target = list[index].name
	if prefers_integrated:
		stay.notice = TEXT.windows % stay.target
	elif crashes >= MAX_CRASHES:
		stay.notice = TEXT.failed % [stay.target, info.name]
	else:
		stay.index = index
	return stay


## Trả true khi game đã chạy ở tiến trình mới và tiến trình này phải thoát. `notice` nhận câu báo nếu có.
func run(info: Dictionary, list: Array, args: PackedStringArray, notice: Callable, driver := "d3d12") -> bool:
	if not enabled():
		return false
	var prefers: bool = ClassDB.class_exists("CarSmlGpu") and ClassDB.instantiate("CarSmlGpu").call("windows_prefers_integrated")
	var target := ""
	for a: Dictionary in list:
		if a.discrete:
			target = a.name
			break
	_key = "%s > %s, %s" % [info.name, target, ProjectSettings.get_setting("application/config/version")]
	var choice := plan(info, list, prefers, args, _crashes(_key))
	if choice.index < 0:
		if choice.notice != "":
			notice.call(choice.notice)
		return false
	print("[GPU] Đang ở %s, mở lại bằng %s trên %s" % [info.name, driver, choice.target])
	var cover := _cover(TEXT.moving % choice.target)
	# Ghi trước khi mở: nếu cả máy treo thì lần sau vẫn biết là đã thử.
	_save("crashes", _key, _crashes(_key) + 1)
	var relaunch := Relaunch.new()
	add_child(relaunch)
	# Hai tiến trình không ghi chung một file log.
	var ok: bool = await relaunch.run(Relaunch.arguments(["--rendering-driver", driver, "--gpu-index", str(choice.index),
		"--log-file", OS.get_user_data_dir().path_join("logs/card-roi.log")]))
	if ok:
		print("[GPU] Game đã chạy trên card rời, xem tiếp ở logs/card-roi.log")
		return true
	_save("crashes", _key, GAVE_UP)
	cover.queue_free()
	notice.call(TEXT.failed % [choice.target, info.name])
	return false


## Tiến trình mới: báo đã lên đúng card rời chưa. False thì nó phải thoát, để tiến trình cũ chơi tiếp.
func confirm() -> bool:
	for i in 5:
		await get_tree().process_frame
	var ok: bool = GpuInfo.read().kind == "discrete"
	Relaunch.answer(ok)
	if ok:
		get_tree().create_timer(STABLE_SECONDS, true, false, true).timeout.connect(_settled)
	return ok


## Chạy yên một lúc hoặc thoát đàng hoàng thì xóa số lần chết.
func _settled() -> void:
	if FileAccess.file_exists(FILE):
		var file := ConfigFile.new()
		if file.load(FILE) == OK and file.has_section("crashes"):
			file.erase_section("crashes")
			file.save(FILE)


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE and Relaunch.is_relaunched() and GpuInfo.read().kind == "discrete":
		_settled()


## Cho menu Cài đặt. Có tác dụng từ lần mở game sau.
static func enabled() -> bool:
	return _load("settings", "auto", true)


static func set_enabled(on: bool) -> void:
	_save("settings", "auto", on)


static func _crashes(key: String) -> int:
	return _load("crashes", key.md5_text(), 0)


static func _load(section: String, key: String, default: Variant) -> Variant:
	var file := ConfigFile.new()
	if file.load(FILE) != OK:
		return default
	var v: Variant = file.get_value(section, key, default)
	return v if typeof(v) == typeof(default) else default


static func _save(section: String, key: String, value: Variant) -> void:
	var file := ConfigFile.new()
	file.load(FILE)
	file.set_value(section, key.md5_text() if section == "crashes" else key, value)
	if file.save(FILE) != OK:
		push_warning("Không ghi được %s" % FILE)


func _cover(text: String) -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = 100
	var back := ColorRect.new()
	back.color = Color("0f1c30")
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(back)
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", load("res://tex/font.ttf"))
	label.add_theme_font_size_override("font_size", 40)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(label)
	add_child(layer)
	return layer
