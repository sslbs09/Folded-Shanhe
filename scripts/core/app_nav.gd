extends CanvasLayer
## app_nav.gd —— 统一入口包内的全局「主菜单」返回按钮。
##
## 只在 custom feature = unified 的包里启用；普通主工程包 / 切片包不会出现这个按钮。
## F10 或右上角按钮回到 hub.tscn，方便在完整课程、切片、纪念稿之间切换。

const BODY_FONT := preload("res://assets/fonts/SourceHanSansCN-Regular.otf")

var _button: Button
## 入口页「进入 VR · 全作品」设置的跨场景请求；main.gd::_detect_mode 读它去尝试 OpenXR，
## XRFallback 在无运行时/头显时接管为桌面模拟头显视野。回入口即清零。
var vr_requested := false
## 从场景里主动回入口时置 true：入口页看到它就不再拿缓存的教师状态把学生弹回研究室
## （否则 F10 回入口会立刻被自动跟随拉回去，等于回不去）；教师之后发来新状态仍会正常进入。
var hub_back_suppress := false


func _ready() -> void:
	print("[APPNAV] enabled=%s" % str(OS.has_feature("unified")))
	if not OS.has_feature("unified"):
		set_process_unhandled_input(false)
		return
	# 放在课程/任务卡/会议面板（28 及以上）之下，避免右上角按钮压在面板标题栏上；F10 仍随时可用。
	layer = 25
	var root := Control.new()
	root.name = "AppNavRoot"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_button = Button.new()
	_button.name = "AppNavMenu"
	_button.text = "主菜单 · F10"
	_button.tooltip_text = "返回统一入口（F10）"
	_button.focus_mode = Control.FOCUS_NONE
	_button.custom_minimum_size = Vector2(112, 30)
	_button.add_theme_font_override("font", BODY_FONT)
	_button.add_theme_font_size_override("font_size", 12)
	_button.add_theme_color_override("font_color", Color("#9e9484"))
	_button.add_theme_color_override("font_hover_color", Color("#d2aa63"))
	_button.add_theme_stylebox_override("normal", _style(Color(0.04, 0.07, 0.08, 0.82), Color("#2c3b42")))
	_button.add_theme_stylebox_override("hover", _style(Color(0.08, 0.12, 0.14, 0.96), Color("#d2aa63")))
	_button.add_theme_stylebox_override("pressed", _style(Color(0.03, 0.05, 0.06, 0.98), Color("#d2aa63")))
	_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_button.offset_left = -126
	_button.offset_top = 12
	_button.offset_right = -14
	_button.offset_bottom = 42
	_button.pressed.connect(_go_home)
	root.add_child(_button)

	get_tree().scene_changed.connect(_on_scene_changed)
	call_deferred("_update_visibility")


func _style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(2)
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	return s


func _on_scene_changed() -> void:
	call_deferred("_update_visibility")


func _update_visibility() -> void:
	if _button == null:
		return
	var scene := get_tree().current_scene
	_button.visible = scene != null and scene.name != "Hub"


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F10:
		_go_home()
		get_viewport().set_input_as_handled()


func _go_home() -> void:
	var scene := get_tree().current_scene
	if scene != null and scene.name == "Hub":
		return
	# 3D 环视会把鼠标锁成 CAPTURED；回入口前先恢复可见鼠标，否则入口页点不动。
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	vr_requested = false
	hub_back_suppress = true
	get_tree().change_scene_to_file("res://scenes/experience/hub.tscn")
