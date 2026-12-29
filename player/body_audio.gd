extends Node
## 疲労に追従して呼吸と心拍を鳴らす。休息に入っても少しずつ落ち着く。

var breath := AudioStreamPlayer.new()
var heartbeat := AudioStreamPlayer.new()
var _effort := 0.0
var _breath_elapsed := 0.0
var _beat_elapsed := 0.0

func _ready() -> void:
	breath.stream = preload("res://assets/breath.wav")
	heartbeat.stream = preload("res://assets/heartbeat.wav")
	add_child(breath)
	add_child(heartbeat)
	reset()

func reset() -> void:
	breath.stop()
	heartbeat.stop()
	_effort = 0.0
	# 短い負荷にも反応するよう、最初の呼吸と心拍だけ早めに始める。
	_breath_elapsed = 3.5
	_beat_elapsed = 0.5

func update(dt: float, fatigue_ratio: float) -> void:
	var target := sqrt(clampf(fatigue_ratio, 0.0, 1.0))
	if target == 0.0 and _effort == 0.0:
		return
	var rate := 3.5 if target > _effort else 0.45
	_effort = move_toward(_effort, target, dt * rate)
	if _effort == 0.0:
		reset()
		return

	breath.volume_linear = 0.35 * _effort
	heartbeat.volume_linear = 0.32 * _effort * _effort
	# 音の途中で再生位置を巻き戻さず、次の一息・一拍までの間隔を調整する。
	_breath_elapsed += dt
	_beat_elapsed += dt
	if not breath.playing and _breath_elapsed >= lerpf(3.9, 1.95, _effort):
		breath.pitch_scale = lerpf(0.95, 1.12, _effort)
		breath.play()
		_breath_elapsed = 0.0
	if not heartbeat.playing and _beat_elapsed >= lerpf(1.0, 0.62, _effort):
		heartbeat.play()
		_beat_elapsed = 0.0
