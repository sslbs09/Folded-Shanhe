class_name DesktopController
extends Node3D
## DesktopController —— 桌面调试第一人称适配
##
## 无头显时的调试路径：WASD 平移 + 鼠标环视（点击画面锁定准星，Esc 释放）。
## 视线中心为准星；与 InteractionSystem 配合完成射线交互。
## 注意：该模式不能替代 VR 实机验证（见交付文档《XR实机测试状态》）。

var camera: Camera3D
var enabled := true
var mouse_sensitivity := 0.0022
var walk_speed := 2.4
var sprint_speed := 4.0
var bounds := Rect2(Vector2(-6.6, -4.6), Vector2(13.2, 9.2))  # 房间可行走范围(x,z)
var _pitch := 0.0

func _ready() -> void:
	camera = Camera3D.new()
	camera.position = Vector3(0, 1.62, 0)
	camera.fov = 72.0
	add_child(camera)
	camera.make_current()

func setup_spawn(t: Transform3D) -> void:
	global_transform = Transform3D(Basis(Vector3.UP, t.basis.get_euler().y), t.origin)
	_pitch = 0.0

## 课程引导：把视线缓慢转向正在发生变化的桌面（桌 A / 桌 B）。
## 只在视线偏离较大时介入；玩家仍可用鼠标随时接管。
var _focus_tween: Tween

func _cancel_focus() -> void:
	if _focus_tween != null:
		_focus_tween.kill()
		_focus_tween = null

func aim_at(target: Vector3, duration := 0.9) -> void:
	var d := target - camera.global_position
	if d.length() < 0.01:
		return
	var want_yaw := atan2(-d.x, -d.z)
	var want_pitch := atan2(d.y, Vector2(d.x, d.z).length())
	var dyaw := wrapf(want_yaw - rotation.y, -PI, PI)
	if absf(dyaw) < 0.35 and absf(want_pitch - _pitch) < 0.28:
		return
	var y0 := rotation.y
	var p0 := _pitch
	_cancel_focus()
	_focus_tween = create_tween()
	_focus_tween.tween_method(func(t: float) -> void:
		rotation.y = y0 + dyaw * t
		_pitch = lerpf(p0, want_pitch, t)
		camera.rotation.x = _pitch, 0.0, 1.0, duration)

## 课程引导：移动到桌边并看向沙盘，让展开后的地形成为画面中心。
func focus_at(target_pos: Vector3, look_target: Vector3, duration := 1.1) -> void:
	var eye := target_pos + Vector3.UP * camera.position.y
	var d := look_target - eye
	if d.length() < 0.01:
		return
	var want_yaw := atan2(-d.x, -d.z)
	var want_pitch := atan2(d.y, Vector2(d.x, d.z).length())
	var y0 := rotation.y
	var p0 := _pitch
	var b0 := position
	var dyaw := wrapf(want_yaw - y0, -PI, PI)
	_cancel_focus()
	_focus_tween = create_tween()
	_focus_tween.tween_method(func(t: float) -> void:
		position = b0.lerp(target_pos, t)
		rotation.y = y0 + dyaw * t
		_pitch = lerpf(p0, want_pitch, t)
		camera.rotation.x = _pitch, 0.0, 1.0, duration)

func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		_cancel_focus()
		rotation.y -= event.relative.x * mouse_sensitivity
		_pitch = clampf(_pitch - event.relative.y * mouse_sensitivity, deg_to_rad(-78), deg_to_rad(78))
		camera.rotation.x = _pitch
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			# 点击空白处锁定准星；若已锁定则交给主流程做交互
			if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
				Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
				get_viewport().set_input_as_handled()

func _physics_process(delta: float) -> void:
	if not enabled:
		return
	var locked := Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED
	var input2 := Vector2.ZERO
	if locked:
		if Input.is_physical_key_pressed(KEY_A):
			input2.x -= 1.0
		if Input.is_physical_key_pressed(KEY_D):
			input2.x += 1.0
		if Input.is_physical_key_pressed(KEY_W):
			input2.y -= 1.0
		if Input.is_physical_key_pressed(KEY_S):
			input2.y += 1.0
	if input2.length_squared() > 0.0:
		var speed := sprint_speed if Input.is_physical_key_pressed(KEY_SHIFT) else walk_speed
		var dir := (transform.basis * Vector3(input2.x, 0, input2.y))
		dir.y = 0
		dir = dir.normalized() * speed * delta
		var np := position + dir
		np.x = clampf(np.x, bounds.position.x, bounds.end.x)
		np.z = clampf(np.z, bounds.position.y, bounds.end.y)
		position = np
