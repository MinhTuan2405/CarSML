extends RefCounted
## Chân côn, phím lên xuống số và nút khởi động cho bàn phím và tay cầm (côn là nút LB). Phím chỉ có nhấn và nhả, nên ở đây làm thay phần khéo của bàn chân:
## - Nhấn giữ phím côn: đạp hết côn. Nhả phím mà đang giữ ga: nhả côn tới điểm bám, chờ xe bắt kịp máy rồi mới nhả hết.
## - Nhả phím mà không giữ ga: chân bật khỏi côn. Xe đang đứng thì chết máy, đúng như nhả côn đột ngột.
## - Côn chưa dính thì chân ga chỉ giữ vòng tua vừa đủ, không rú máy.
## Bàn đạp côn thật và cần chữ H của bộ vô lăng (V06-04) thì đi thẳng vào xe, không ai làm thay: `pedal`, `lever`.
## keyboard.gd gọi `press`, `drive` và nghe `hint`.

signal hint(text: String)

const KeyGuide := preload("res://ui/key_guide.gd")

const PRESS := 8.0
## Vị trí bàn đạp ngay trên điểm bám và chỗ giữ khi đề-pa; khớp `bite` trong data/vehicles/sedan_d_mt.toml.
const FREE := 0.72
const HOLD := 0.5
## Tốc độ nhả, phần hành trình mỗi giây: qua khoảng chết, tới điểm giữ, lúc đang giữ, khi đã khớp, và khi chân bật ra.
const TO_BITE := 6.0
const INTO_BITE := 0.5
const HOLDING := 0.05
const CLOSE := 2.0
const DUMP := 6.0
## Máy và trục vào hộp số lệch dưới mức này (vòng/phút) là đã khớp. Xe chạy nhanh hơn mức `ROLLING` thì chỉ là sang số.
const MATCHED := 150.0
const ROLLING := 1100.0
## Vòng tua chân ga giữ khi côn chưa dính, và khoảng để giảm ga dần tới đó.
const LAUNCH_RPM := 1900.0
const LAUNCH_BAND := 700.0
## Bấm đổi số mà côn chưa xuống tới thì giữ yêu cầu thêm chừng này giây.
const SHIFT_WAIT := 0.35
const OVER_REV := 300.0

## Bàn đạp côn, 1 là đạp hết.
var clutch := 0.0
## Bàn đạp côn thật, -1 là không có. Số mà cần chữ H đang ở, "N" là ở giữa, rỗng là không có cần.
var pedal := -1.0
var lever := ""

var _shift := 0
var _shift_left := 0.0
var _start := false
var _last_engine := ""
var _reminded := false
var _screaming := false
## Chỗ cần chữ H đã thấy lần trước, số còn đang xin vào, và đã nói vì sao không vào được.
var _lever_at := ""
var _lever_wants := ""
var _lever_asked := ""
var _lever_told := false
var _shifts_itself := false


func press(action: String) -> void:
	match action:
		"shift_up":
			_ask(1)
		"shift_down":
			_ask(-1)
		"engine_start":
			_start = true


func release() -> void:
	clutch = 0.0
	_shift = 0
	_start = false
	_last_engine = ""
	# Xe được đặt lại ở mo mà cần thật còn ở số nào thì xin vào lại số đó.
	_lever_at = ""


## Trả {clutch, gear, start} của khung hình này và phần ga tối đa `gas_limit`. `gas` là ga đang nhấn, 0..1; `pressing` là đang giữ côn.
func drive(state: Dictionary, gas: float, pressing: bool, delta: float) -> Dictionary:
	_move_clutch(state, gas, pressing, delta)
	_explain(state, gas)
	var by_lever := _wanted_by_lever(state)
	var by_key := _wanted_shift(state, delta)
	var out := {"clutch": clutch, "gear": by_key if by_key != "" else by_lever, "start": _start, "gas_limit": 1.0}
	_start = false
	if pedal < 0.0 and state.needs_clutch and state.clutch_grip < 0.98 and state.gear != 0:
		out.gas_limit = clampf((maxf(LAUNCH_RPM, state.input_rpm + 200.0) - state.rpm) / LAUNCH_BAND, 0.0, 1.0)
	return out


func _ask(step: int) -> void:
	_shift = step
	_shift_left = SHIFT_WAIT


func _move_clutch(state: Dictionary, gas: float, pressing: bool, delta: float) -> void:
	if not state.manual:
		clutch = 0.0
		return
	if pedal >= 0.0:
		clutch = maxf(pedal, 1.0 if pressing else 0.0)
		return
	if pressing:
		clutch = move_toward(clutch, 1.0, PRESS * delta)
		return
	var speed := CLOSE
	if clutch > FREE:
		speed = TO_BITE
	elif state.gear != 0 and state.engine == "running" and state.input_rpm < ROLLING and absf(state.rpm - state.input_rpm) > MATCHED:
		if gas == 0.0:
			speed = DUMP
		else:
			speed = INTO_BITE if clutch > HOLD else HOLDING
	clutch = move_toward(clutch, 0.0, speed * delta)


## Yêu cầu đổi số gửi đi mỗi khung hình tới khi được, hoặc hết giờ thì nói vì sao không được.
func _wanted_shift(state: Dictionary, delta: float) -> String:
	if _shift == 0:
		return ""
	if _shift_left < SHIFT_WAIT and (state.refusal == "" or _shift_left <= 0.0):
		if state.refusal != "":
			hint.emit(refusal_text(state, "%s" % _name(state.gear + _shift)))
		_shift = 0
		return ""
	_shift_left -= delta
	return "+" if _shift > 0 else "-"


## Cần chữ H: mỗi lần cần sang chỗ khác thì xin đúng số đó tới khi vào được. Chưa đạp đủ côn thì lõi cho nghiến số và từ chối; giữ cần ở đó
## rồi đạp thêm côn là vào. Người chơi vẫn sang số bằng phím được, cần thật không giành lại tới khi nó dời chỗ.
func _wanted_by_lever(state: Dictionary) -> String:
	if state.needs_shifting == _shifts_itself:
		_shifts_itself = not state.needs_shifting
		_lever_at = ""
	if lever != _lever_at:
		_lever_at = lever
		_lever_wants = lever
		_lever_told = false
		if _shifts_itself and lever not in ["", "N"]:
			hint.emit(KeyGuide.TEXT.lever_unused_auto if not state.manual else KeyGuide.TEXT.lever_unused_aid)
	if _shifts_itself or _lever_wants == _name(state.gear):
		_lever_wants = ""
	elif _lever_wants != "":
		if state.refusal != "" and not _lever_told and _lever_asked == _lever_wants:
			_lever_told = true
			hint.emit(refusal_text(state, _lever_wants))
	_lever_asked = _lever_wants
	return _lever_wants


## Câu giải thích cho lần từ chối gần nhất. `to` là số người lái muốn vào.
static func refusal_text(state: Dictionary, to: String) -> String:
	match state.refusal:
		"clutch":
			return KeyGuide.TEXT.clutch_first % [KeyGuide.keys_of("clutch")[0], to]
		"over_rev":
			return KeyGuide.TEXT.over_rev_refused % to
		"no_gear":
			return KeyGuide.TEXT.no_gear if state.manual or state.selector in ["D", "S", "M"] else KeyGuide.TEXT.drive_first % KeyGuide.keys_of("gear_d")[0]
		"neutral":
			return KeyGuide.TEXT.neutral_first
	return KeyGuide.TEXT.stop_first % to


static func _name(gear: int) -> String:
	return "R" if gear < 0 else ("N" if gear == 0 else str(gear))


## Cách nổ máy, tùy xe và số đang ở.
static func start_text(state: Dictionary) -> String:
	var pedal: String = KeyGuide.keys_of("clutch")[0] if state.manual else KeyGuide.keys_of("brake")[0]
	return (KeyGuide.TEXT.start_manual if state.manual else KeyGuide.TEXT.start_auto) % [pedal, KeyGuide.keys_of("engine_start")[0]]


## Nhắc khi máy chết, khi đạp ga mà máy chưa nổ hoặc còn ở mo, và khi máy quay quá vòng.
func _explain(state: Dictionary, gas: float) -> void:
	if state.engine != _last_engine:
		if state.engine == "stalled":
			if state.fuel_l <= 0.0:
				hint.emit(KeyGuide.TEXT.no_fuel)
			elif state.auto_start and state.manual:
				hint.emit(KeyGuide.TEXT.stalled_auto % KeyGuide.keys_of("clutch")[0])
			else:
				hint.emit(KeyGuide.TEXT.stalled + " " + start_text(state))
			_reminded = true
		elif state.engine == "on":
			hint.emit(KeyGuide.TEXT.power_on + " " + start_text(state))
		_last_engine = state.engine
	if gas == 0.0:
		_reminded = false
	elif not _reminded:
		if state.engine in ["off", "on"]:
			_reminded = true
			hint.emit(KeyGuide.TEXT.engine_off + " " + start_text(state))
		elif state.needs_shifting and state.gear == 0 and state.engine == "running" and _shift == 0:
			_reminded = true
			var keys := [KeyGuide.keys_of("clutch")[0], KeyGuide.keys_of("shift_up")[0]]
			hint.emit(KeyGuide.TEXT.choose_first % keys if state.needs_clutch else KeyGuide.TEXT.choose_first_easy % keys[1])
	var screaming: bool = state.rpm > state.max_rpm + OVER_REV
	if screaming and not _screaming:
		hint.emit(KeyGuide.TEXT.over_rev)
	_screaming = screaming
