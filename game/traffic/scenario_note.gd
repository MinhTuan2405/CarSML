extends Node
## Sau mỗi tình huống bất ngờ thì nói ngắn trên HUD chuyện gì vừa xảy ra, rồi tự tắt. Không chấm điểm, không phạt: việc đó của v0.5, v0.6.

const Texts := preload("res://ui/texts.gd")
## Câu nằm trên màn hình chừng này giây `[ước]`: đủ đọc một dòng khi đang lái.
const SHOWN := 6.0

var _hud: Node
var _text := ""
var _left := 0.0


func _init(traffic: Node3D, hud: Node) -> void:
	_hud = hud
	traffic.scenario.connect(_on_scenario)


func _on_scenario(what: Dictionary) -> void:
	# Banner đang nói chuyện khác (đã đến nơi) thì để yên.
	if not what.ended or _hud.banner_text() not in ["", _text]:
		return
	_text = Texts.t("scenario_" + what.id)
	_left = SHOWN
	_hud.show_banner(_text)


func _process(delta: float) -> void:
	if _text == "":
		return
	_left -= delta
	var mine: bool = _hud.banner_text() == _text
	if _left <= 0.0 or not mine:
		if mine:
			_hud.show_banner("")
		_text = ""
