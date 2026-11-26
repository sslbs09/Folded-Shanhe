class_name AudioBus
extends Node
## AudioBus —— V19 研究室音频总线（程序化合成，零外部素材）。
##
## 职责：
##   1. 后台循环播放"研究室底噪"（room_ambience）；
##   2. 对外暴露 play_click / play_map_grow / play_task_done / play_chime；
##   3. 全局开关（快捷键 N），状态持久化到 user://audio.cfg；
##      注意：不写入 LearningRecord，不改变既有学习记录语义。
##
## 所有音效 fire-and-forget，不 await、不阻塞主循环；
## 双桌连续生长时序不受音频回调影响。

const CFG_PATH := "user://audio.cfg"

var amb_player: AudioStreamPlayer
var sfx_player: AudioStreamPlayer
var big_player: AudioStreamPlayer

var enabled := true
var volume_db := -8.0

signal toggled(is_on: bool)


func _ready() -> void:
	# headless / 无音频设备环境：静默降级，不创建 player、不播放，绝不阻塞 _ready
	if DisplayServer.get_name() == "headless":
		enabled = false
		return
	_load_settings()

	amb_player = AudioStreamPlayer.new()
	amb_player.bus = &"Master"
	amb_player.stream = SynthBank.room_ambience()
	amb_player.volume_db = volume_db - 12.0  # 底噪再压一层
	amb_player.autoplay = false
	add_child(amb_player)

	sfx_player = AudioStreamPlayer.new()
	sfx_player.bus = &"Master"
	sfx_player.volume_db = volume_db
	add_child(sfx_player)

	big_player = AudioStreamPlayer.new()
	big_player.bus = &"Master"
	big_player.volume_db = volume_db
	add_child(big_player)

	_apply_enabled()
	toggled.connect(_on_toggled)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(CFG_PATH)
	enabled = bool(cfg.get_value("audio", "enabled", true))
	volume_db = float(cfg.get_value("audio", "volume_db", -8.0))


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "enabled", enabled)
	cfg.set_value("audio", "volume_db", volume_db)
	cfg.save(CFG_PATH)


func _apply_enabled() -> void:
	if enabled:
		if amb_player != null and not amb_player.playing:
			amb_player.play()
	else:
		if amb_player != null and amb_player.playing:
			amb_player.stop()
		if sfx_player != null and sfx_player.playing:
			sfx_player.stop()
		if big_player != null and big_player.playing:
			big_player.stop()


func toggle() -> bool:
	enabled = not enabled
	_save_settings()
	_apply_enabled()
	toggled.emit(enabled)
	return enabled


func set_enabled(on: bool) -> void:
	if enabled == on:
		return
	enabled = on
	_save_settings()
	_apply_enabled()
	toggled.emit(enabled)


func play_click() -> void:
	if not enabled:
		return
	sfx_player.stream = SynthBank.ui_click()
	sfx_player.play()


func play_map_grow() -> void:
	if not enabled:
		return
	big_player.stream = SynthBank.map_grow()
	big_player.play()


func play_task_done() -> void:
	if not enabled:
		return
	big_player.stream = SynthBank.task_done()
	big_player.play()


func play_chime() -> void:
	if not enabled:
		return
	big_player.stream = SynthBank.bell_chime()
	big_player.play()


func _on_toggled(_on: bool) -> void:
	# 状态变化时的 UI 提示由 research_room.gd 监听并显示。
	pass
