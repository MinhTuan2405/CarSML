extends Node3D
## Mở cảnh ngay trước chỗ xảy ra một tình huống bất ngờ và lái bằng bàn phím: `godot --path game -- --scenario <mã> [--seed n]`.
## Vào số D rồi chạy theo tốc độ của đoạn đường, tình huống xảy ra ở vài trăm mét tới. Phím "về điểm đầu" dựng lại đúng tình huống đó.

const Stage := preload("res://dev/scenario_stage.gd")

var _main: Node3D
var _id := ""
var _seed := 1


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--scenario")
	_id = args[i + 1] if i + 1 < args.size() else ""
	i = args.find("--seed")
	_seed = maxi(1, int(args[i + 1])) if i >= 0 and i + 1 < args.size() else 1
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	if _main.error != "":
		get_tree().quit(1)
		return
	# Qua tình huống này rồi lái tiếp thì như chơi bình thường.
	_main.traffic.surprises = true
	_main.traffic.scenario.connect(func(what: Dictionary) -> void:
		print("[SCENARIO] %s chỗ %d %s" % [what.id, what.place, "xong" if what.ended else "bắt đầu"]))
	# Phím về điểm đầu vẫn đi qua main.restart, dựng lại ngay sau đó.
	_main.restarted.connect(_open, CONNECT_DEFERRED)
	_open()


func _open() -> void:
	var start := Stage.open(_main, _id, _seed)
	if start.is_empty():
		printerr("Không có tình huống '%s'. Các mã: %s" % [_id, ", ".join(Stage.names(_main))])
		get_tree().quit(1)
		return
	print("[SCENARIO] %s seed %d: chỗ %d, nên chạy %.0f km/h" % [_id, _seed, start.place, start.speed * 3.6])
