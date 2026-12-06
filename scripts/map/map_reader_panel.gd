extends Control
## Vector paper reader: whole-page fit, cursor-centred zoom and bounded drag.
signal closed
const PAGE_SIZE := Vector2(1400, 972)
var painter: FieldMapPainter
var _canvas: Control
var _status: Label
var _tools: HBoxContainer
var _zoom := 1.0
var _fit := 1.0
var _dragging := false
var _previous_mouse_mode := Input.MOUSE_MODE_VISIBLE

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var background := ColorRect.new()
	background.color = Color(0.035, 0.032, 0.028, 0.98)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	_canvas = Control.new()
	_canvas.clip_contents = true
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.gui_input.connect(_on_canvas_input)
	add_child(_canvas)
	painter = FieldMapPainter.new()
	painter.size = PAGE_SIZE
	_canvas.add_child(painter)
	_tools = HBoxContainer.new()
	_tools.add_theme_constant_override("separation", 10)
	add_child(_tools)
	_button("－", func(): zoom_by(1.0 / 1.25))
	_button("＋", func(): zoom_by(1.25))
	_button("全幅复位（0）", reset_view)
	_button("退出查阅（Esc）", close)
	_status = Label.new()
	_status.add_theme_font_override("font", Fonts.get_font())
	_status.add_theme_font_size_override("font_size", 17)
	_status.add_theme_color_override("font_color", Color(0.95, 0.90, 0.80))
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_status)
	visible = false

func _button(text: String, action: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(66, 42)
	b.add_theme_font_override("font", Fonts.get_font())
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(action)
	_tools.add_child(b)

func open(_tex: Texture2D, state: Dictionary = {}) -> void:
	if not visible:
		_previous_mouse_mode = Input.mouse_mode
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	refresh(state)
	_layout()
	reset_view()

func refresh(state: Dictionary) -> void:
	if painter == null:
		return
	var safe := GeoData.map_access(state)
	painter.set_overview(true)
	painter.set_view(GeoData.global_bbox, str(safe.get("focus_location", "")), float(safe.get("time_sort", 8)), str(safe.get("chapter_id", "N1_zunyi")), safe.get("layers", ["terrain"]), "global")
	painter.set_access_state(safe)

func close() -> void:
	if not visible:
		return
	visible = false
	_dragging = false
	Input.mouse_mode = _previous_mouse_mode
	closed.emit()

func _layout() -> void:
	if _canvas == null:
		return
	var vp := get_viewport_rect().size
	_tools.position = Vector2(18, 12)
	_canvas.position = Vector2(12, 64)
	_canvas.size = Vector2(maxf(1, vp.x - 24), maxf(1, vp.y - 108))
	_status.position = Vector2(20, vp.y - 34)
	_fit = minf(_canvas.size.x / PAGE_SIZE.x, _canvas.size.y / PAGE_SIZE.y)
	reset_view()

func reset_view() -> void:
	if painter == null or _canvas == null:
		return
	_zoom = 1.0
	painter.scale = Vector2.ONE * _fit
	painter.position = (_canvas.size - PAGE_SIZE * _fit) * 0.5
	_update_status()

func zoom_by(factor: float, at: Vector2 = Vector2(-1, -1)) -> void:
	if at.x < 0:
		at = _canvas.size * 0.5
	var before := _zoom
	_zoom = clampf(_zoom * factor, 1.0, 4.0)
	var ratio := _zoom / before
	painter.position = at - (at - painter.position) * ratio
	painter.scale = Vector2.ONE * _fit * _zoom
	_clamp_pan()
	_update_status()

func _clamp_pan() -> void:
	var extent := PAGE_SIZE * _fit * _zoom
	for axis in 2:
		if extent[axis] <= _canvas.size[axis]:
			painter.position[axis] = (_canvas.size[axis] - extent[axis]) * 0.5
		else:
			painter.position[axis] = clampf(painter.position[axis], _canvas.size[axis] - extent[axis], 0.0)

func _update_status() -> void:
	_status.text = "全幅 ×%.2f　·　滚轮缩放　·　左键拖动　·　0 复位　·　Esc / E 退出" % _zoom

func _on_canvas_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_WHEEL_UP and button.pressed:
			zoom_by(1.2, button.position)
		elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN and button.pressed:
			zoom_by(1.0 / 1.2, button.position)
		elif button.button_index == MOUSE_BUTTON_LEFT:
			_dragging = button.pressed
		accept_event()
	elif event is InputEventMouseMotion:
		if _dragging and (event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT:
			painter.position += (event as InputEventMouseMotion).relative
			_clamp_pan()
		accept_event()

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_ESCAPE, KEY_E: close()
			KEY_0, KEY_HOME: reset_view()
			KEY_EQUAL, KEY_PLUS, KEY_KP_ADD: zoom_by(1.25)
			KEY_MINUS, KEY_KP_SUBTRACT: zoom_by(1.0 / 1.25)
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and visible:
		_layout()
