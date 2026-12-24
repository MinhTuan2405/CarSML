class_name MixRecorder
extends RefCounted
## Thu nhiều bus ra WAV mà không phụ thuộc tải máy. Luồng trộn của Godot chạy theo đồng hồ thật, còn cảnh thu chạy theo khung hình;
## máy bận thì hai bên lệch nhau. Ở đây cảnh thu giữ khóa của bộ trộn và chỉ thả ra khi mô phỏng đã đi tới hết phần đã trộn, nên
## mẫu thứ n luôn ứng với giây n / tần số của kịch bản. Chạy cùng `--fixed-fps 60`:
##
##     recorder.start(buses)
##     mỗi khung hình: recorder.advance_to(t)   # t là giây của kịch bản, trước khi mô phỏng khung hình đó
##     recorder.save(thư mục)                   # <tên bus>.wav, 32 bit dấu phẩy động, hai kênh

## Chờ một khối lâu nhất chừng này rồi báo hỏng; bình thường driver Dummy trộn một khối mỗi 93 ms.
const LIMIT_USEC := 30_000_000

## Khác rỗng là bản thu hỏng, không dùng được.
var error := ""

var _buses: Array[StringName] = []
var _taps: Array[AudioEffectCapture] = []
var _data: Array[PackedByteArray] = []
var _frames := 0


func start(buses: Array[StringName]) -> void:
	_buses = buses
	AudioServer.lock()
	for bus in buses:
		var tap := AudioEffectCapture.new()
		tap.buffer_length = 2.0
		AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), tap)
		_taps.append(tap)
		_data.append(PackedByteArray())


func advance_to(t: float) -> void:
	while error == "" and _frames <= t * AudioServer.get_mix_rate():
		_mix_one_block()


func _mix_one_block() -> void:
	var start := Time.get_ticks_usec()
	AudioServer.unlock()
	while _taps[-1].get_frames_available() == 0 and Time.get_ticks_usec() - start < LIMIT_USEC:
		OS.delay_usec(200)
	# Vào được khóa là khối đang trộn đã xong ở mọi bus.
	AudioServer.lock()
	var count := _taps[0].get_frames_available()
	for i in _taps.size():
		if count == 0 or _taps[i].get_frames_available() != count or _taps[i].get_discarded_frames() > 0:
			error = "bus %s thu được %d mẫu, cần %d, rơi %d" % [_buses[i], _taps[i].get_frames_available(), count, _taps[i].get_discarded_frames()]
			return
		_data[i].append_array(_taps[i].get_buffer(count).to_byte_array())
	_frames += count


## Trả khóa cho bộ trộn rồi ghi file.
func save(folder: String) -> void:
	AudioServer.unlock()
	for i in _buses.size():
		var path := folder.path_join("%s.wav" % _buses[i].to_lower())
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			error = "không ghi được " + path
			return
		var rate := int(AudioServer.get_mix_rate())
		file.store_buffer("RIFF".to_ascii_buffer())
		file.store_32(36 + _data[i].size())
		file.store_buffer("WAVEfmt ".to_ascii_buffer())
		file.store_32(16)
		file.store_16(3)
		file.store_16(2)
		file.store_32(rate)
		file.store_32(rate * 8)
		file.store_16(8)
		file.store_16(32)
		file.store_buffer("data".to_ascii_buffer())
		file.store_32(_data[i].size())
		file.store_buffer(_data[i])
