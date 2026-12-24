extends RefCounted
## Cần số trong cabin: chọn bộ cần theo hộp số, đưa cần tới đúng ô của số mà lõi đang gài. Số tự động chạy trong một rãnh P R N D S,
## tự chọn số (M) nằm lệch về phía người lái ở ngang D; số sàn theo sơ đồ chữ H, R ở ngoài cùng bên trái phía trước.
## Cần đi theo rãnh: chỉ sang cột khác ở hàng ngang (mo, hoặc D của số tự động). Chưa có model thì chỉ tính vị trí, không có hình.

## Ô của từng số trên bệ: (cột, dương sang phải; hàng, dương về trước). Khớp AUTO, MANUAL trong tools/shifter_sedan.py.
const AUTO := {"P": Vector2(0, 2), "R": Vector2(0, 1), "N": Vector2(0, 0), "D": Vector2(0, -1), "S": Vector2(0, -2), "M": Vector2(-1, -1)}
const MANUAL := {
	-1: Vector2(-1.5, 2), 1: Vector2(-0.5, 2), 2: Vector2(-0.5, -2), 3: Vector2(0.5, 2), 4: Vector2(0.5, -2), 5: Vector2(1.5, 2), 6: Vector2(1.5, -2),
}
## Mo: lò xo giữ cần ở giữa cột 3-4.
const NEUTRAL := Vector2(0.5, 0)
## Khoảng cách cột, hàng trên mặt bệ và độ sâu khớp cầu, mét. Khớp COLUMN, ROW, PIVOT trong tools/shifter_sedan.py.
const COLUMN := 0.013
const ROW := 0.010
const PIVOT := 0.10
## Tay gạt đi mỗi giây chừng này ô, rồi làm mượt bằng hằng số thời gian này.
const SPEED := 24.0
const SMOOTH := 0.03

## Ô đang ở, đã làm mượt; test và ảnh chụp đọc ở đây.
var at := Vector2.ZERO

var _hand := Vector2.ZERO
var _manual := false
var _levers := {}
var _gates := {}


func _init(model: Node3D) -> void:
	if model == null:
		return
	for manual: bool in [false, true]:
		var kind := "Manual" if manual else "Auto"
		var lever: Node3D = model.find_child("Shift" + kind, true, false)
		var gate: Node3D = model.find_child("Gate" + kind, true, false)
		if lever == null or gate == null:
			push_warning("Model xe thiếu cần số, chạy lại tools/build_models.sh player")
			_levers.clear()
			return
		_levers[manual] = {"node": lever, "rest": lever.basis}
		_gates[manual] = gate


## Ô mà cần phải ở, theo trạng thái của CarSim.
static func slot(state: Dictionary) -> Vector2:
	if state.manual:
		return MANUAL.get(state.gear, NEUTRAL)
	return AUTO[state.selector]


## Đặt cần vào chỗ ngay, không chuyển động: lúc đặt xe xuống hoặc đổi hộp số.
func snap(state: Dictionary) -> void:
	_manual = state.manual
	_hand = slot(state)
	at = _hand
	for manual: bool in _levers:
		_levers[manual].node.visible = manual == _manual
		_gates[manual].visible = manual == _manual
	_show()


func follow(state: Dictionary, delta: float) -> void:
	if state.manual != _manual:
		snap(state)
		return
	var goal := slot(state)
	if at == goal:
		return
	_move_hand(goal, SPEED * delta)
	at = _hand + (at - _hand) * exp(-delta / SMOOTH)
	if _hand == goal and at.distance_to(goal) < 0.002:
		at = goal
	_show()


## Đi `left` ô dọc theo rãnh: về hàng ngang, sang cột, rồi vào ô.
func _move_hand(goal: Vector2, left: float) -> void:
	var cross := 0.0 if _manual else AUTO.D.y
	while left > 0.0 and _hand != goal:
		var next := goal
		if _hand.x != goal.x:
			next = Vector2(_hand.x, cross) if _hand.y != cross else Vector2(goal.x, cross)
		var step := minf(left, _hand.distance_to(next))
		_hand = _hand.move_toward(next, step)
		left -= step


func _show() -> void:
	if _levers.is_empty():
		return
	# Gốc node là khớp cầu, trục Y dọc cần, -Z về trước: nghiêng cho thân cần cắt mặt bệ đúng ở ô đang tới.
	var lever: Dictionary = _levers[_manual]
	var toward := Vector3(at.x * COLUMN, PIVOT, -at.y * ROW).normalized()
	lever.node.basis = lever.rest * Basis(Quaternion(Vector3.UP, toward))
