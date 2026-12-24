extends ColorRect
## Tấm che lúc đang dựng cảnh của tuyến khác: màn hình đứng một lát nên phải nói rõ, và nút phía sau không bấm được.

const Look := preload("res://ui/menu_theme.gd")
const Texts := preload("res://ui/texts.gd")


func _init() -> void:
	color = Look.NAVY
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = Look.theme()
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.add_child(Look.label(Texts.t("loading"), 40))
	add_child(center)
