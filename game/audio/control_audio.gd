extends Node3D
## Tiếng xi nhan, còi và gạt mưa. Mỗi khung hình gọi `update` với trạng thái của `CarLights`; tiếng tích tắc bám đúng lúc đèn đổi
## sáng tắt nên không bao giờ lệch nhịp nháy. Các file .wav dựng bằng tools/synth_car_audio.py.

const CLICK_DB := -13.0
const WIPER_DB := -17.0
const HORN_DB := -3.0
const HORN_ATTACK := 0.015
const HORN_RELEASE := 0.04

var horn_level := 0.0
## Số tiếng đã phát, để test so với số lần đèn đổi.
var clicks_played := 0
var strokes_played := 0

var _tick := _player("signal_tick", CLICK_DB, Vector3(-0.38, 0.85, -0.7))
var _tock := _player("signal_tock", CLICK_DB, Vector3(-0.38, 0.85, -0.7))
var _wiper := _player("wiper", WIPER_DB, Vector3(0, 1.1, -0.9))
var _horn := _player("horn", CarAudio.SILENT_DB, Vector3(0, 0.6, -2.2))
var _clicks := 0
var _strokes := 0


func _ready() -> void:
	# Còi là vòng lặp chạy sẵn ở mức câm như các tiếng của CarAudio, bật tắt không lách tách.
	_horn.play()


func update(lights: Dictionary, delta: float) -> void:
	if lights.clicks != _clicks:
		_clicks = lights.clicks
		clicks_played += 1
		(_tick if lights.turn_left or lights.turn_right else _tock).play()
	if lights.strokes != _strokes:
		_strokes = lights.strokes
		strokes_played += 1
		_wiper.pitch_scale = 1.35 if lights.wiper_mode == "fast" else 1.0
		_wiper.play()
	var target := 1.0 if lights.horn else 0.0
	horn_level = CarAudio._toward(horn_level, target, HORN_ATTACK if target > 0.0 else HORN_RELEASE, clampf(delta, 0.0, 0.25))
	_horn.volume_db = maxf(HORN_DB + CarAudio._db(horn_level), CarAudio.SILENT_DB)


func _player(file: String, volume: float, at: Vector3) -> AudioStreamPlayer3D:
	CarAudio._make_buses()
	var p := AudioStreamPlayer3D.new()
	p.name = file
	p.stream = load("res://audio/%s.wav" % file)
	p.bus = CarAudio.BUS_SFX
	p.volume_db = volume
	p.position = at
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	p.max_distance = 80.0
	p.attenuation_filter_cutoff_hz = 20500.0
	p.panning_strength = 0.4
	add_child(p)
	return p
