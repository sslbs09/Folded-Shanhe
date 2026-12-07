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
var _state: Dictionary = {}
var _rehearsal_btn: Button
var _beat_panel: PanelContainer
var _beat_bar: HBoxContainer
var _coach: Label
var _next_btn: Button
var _play_btn: Button
var _beat_buttons: Array = []
var _beat := 0
var _rehearsal := false
var _playing := false
var _timer: Timer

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
	_rehearsal_btn = _button("▶ 开始四渡预演", _toggle_rehearsal)
	_button("退出查阅（Esc）", close)
	# 底部节拍条：预演时不靠“猜”，每一拍都给出敌情、我情和选择。
	_beat_panel = PanelContainer.new()
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(0.08, 0.075, 0.065, 0.92)
	bsb.border_color = Color(0.62, 0.52, 0.36, 0.55)
	bsb.set_border_width_all(1)
	bsb.corner_radius_top_left = 3
	bsb.corner_radius_top_right = 3
	bsb.corner_radius_bottom_left = 3
	bsb.corner_radius_bottom_right = 3
	_beat_panel.add_theme_stylebox_override("panel", bsb)
	_beat_panel.visible = false
	add_child(_beat_panel)
	var beat_box := VBoxContainer.new()
	beat_box.add_theme_constant_override("separation", 5)
	_beat_panel.add_child(beat_box)
	_coach = Label.new()
	_coach.add_theme_font_override("font", Fonts.get_font())
	_coach.add_theme_font_size_override("font_size", 15)
	_coach.add_theme_color_override("font_color", Color(0.97, 0.92, 0.80))
	_coach.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_coach.custom_minimum_size = Vector2(760, 0)
	beat_box.add_child(_coach)
	_beat_bar = HBoxContainer.new()
	_beat_bar.add_theme_constant_override("separation", 6)
	beat_box.add_child(_beat_bar)
	_play_btn = _small_button("▶ 自动讲解", _toggle_play)
	_beat_bar.add_child(_play_btn)
	_next_btn = _small_button("下一步 →", _next_beat)
	_next_btn.custom_minimum_size = Vector2(92, 34)
	var next_sb := StyleBoxFlat.new()
	next_sb.bg_color = Color(0.70, 0.43, 0.10)
	next_sb.corner_radius_top_left = 3
	next_sb.corner_radius_top_right = 3
	next_sb.corner_radius_bottom_left = 3
	next_sb.corner_radius_bottom_right = 3
	_next_btn.add_theme_stylebox_override("normal", next_sb)
	_next_btn.add_theme_color_override("font_color", Color(1.0, 0.97, 0.88))
	_beat_bar.add_child(_next_btn)
	_timer = Timer.new()
	_timer.wait_time = 10.0
	_timer.one_shot = true
	_timer.timeout.connect(_on_beat_timer)
	add_child(_timer)
	_status = Label.new()
	_status.add_theme_font_override("font", Fonts.get_font())
	_status.add_theme_font_size_override("font_size", 17)
	_status.add_theme_color_override("font_color", Color(0.95, 0.90, 0.80))
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_status)
	visible = false

func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(66, 42)
	b.add_theme_font_override("font", Fonts.get_font())
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(action)
	_tools.add_child(b)
	return b

func _small_button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(58, 34)
	b.add_theme_font_override("font", Fonts.get_font())
	b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(action)
	return b

func _make_beat_buttons() -> void:
	if painter == null or not _beat_buttons.is_empty():
		return
	for i in painter.rehearsal_count():
		var info: Dictionary = painter.rehearsal_info(i)
		var idx := i
		var b := _small_button(str(info.get("label", "第%d拍" % (i + 1))), func(): _set_beat(idx))
		b.toggle_mode = true
		_beat_bar.add_child(b)
		_beat_buttons.append(b)
	var close_btn := _small_button("关闭", _toggle_rehearsal)
	_beat_bar.add_child(close_btn)

func open(_tex: Texture2D, state: Dictionary = {}) -> void:
	if not visible:
		_previous_mouse_mode = Input.mouse_mode
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_state = state.duplicate(true)
	refresh(state)
	_layout()
	reset_view()

func refresh(state: Dictionary) -> void:
	if painter == null:
		return
	_state = state.duplicate(true)
	var safe := GeoData.map_access(state)
	painter.set_overview(true)
	painter.set_enemy_allowed(bool(safe.get("campaign_review", false)))
	painter.set_show_enemy(true)
	painter.set_view(GeoData.global_bbox, str(safe.get("focus_location", "")), float(safe.get("time_sort", 8)), str(safe.get("chapter_id", "N1_zunyi")), safe.get("layers", ["terrain"]), "global")
	painter.set_access_state(safe)
	if _rehearsal_btn != null:
		_rehearsal_btn.visible = painter.enemy_allowed
	if _rehearsal:
		_start_rehearsal()
	else:
		painter.set_rehearsal_beat(-1)
		if _beat_panel != null:
			_beat_panel.visible = false

func close() -> void:
	if not visible:
		return
	_stop_play()
	_rehearsal = false
	if _beat_panel != null:
		_beat_panel.visible = false
	if _rehearsal_btn != null:
		_rehearsal_btn.text = "▶ 开始四渡预演"
	if painter != null:
		painter.set_rehearsal_beat(-1)
		painter.set_enemy_allowed(false)
	visible = false
	_dragging = false
	Input.mouse_mode = _previous_mouse_mode
	closed.emit()

func _toggle_rehearsal() -> void:
	if painter == null or not painter.enemy_allowed:
		return
	if _rehearsal:
		_stop_play()
		_rehearsal = false
		_beat_panel.visible = false
		_rehearsal_btn.text = "▶ 开始四渡预演"
		painter.set_rehearsal_beat(-1)
		painter.set_view(GeoData.global_bbox, str(_state.get("focus_location", "")), float(_state.get("time_sort", 8)), str(_state.get("chapter_id", "N1_zunyi")), _state.get("layers", ["terrain"]), "global")
		painter.set_access_state(GeoData.map_access(_state))
		reset_view()
		return
	_rehearsal = true
	_rehearsal_btn.text = "退出四渡预演"
	_beat_panel.visible = true
	_make_beat_buttons()
	_layout()
	_start_rehearsal()

func _start_rehearsal() -> void:
	_beat = 0
	painter.set_rehearsal_beat(_beat)
	_update_beat_ui()
	reset_view()

func _set_beat(index: int) -> void:
	if painter == null:
		return
	_beat = clampi(index, 0, painter.rehearsal_count() - 1)
	painter.set_rehearsal_beat(_beat)
	_update_beat_ui()
	_update_status()

func _next_beat() -> void:
	if painter == null:
		return
	if _beat >= painter.rehearsal_count() - 1:
		_stop_play()
		_set_beat(0)
		return
	_set_beat(_beat + 1)

func _update_beat_ui() -> void:
	for i in _beat_buttons.size():
		var b: Button = _beat_buttons[i]
		b.button_pressed = (i == _beat)
	var info: Dictionary = painter.rehearsal_info(_beat) if painter != null else {}
	if _play_btn != null and not _playing:
		_play_btn.text = "▶ 自动讲解"
	if _coach != null and painter != null:
		_coach.text = "第%d/%d拍｜%s" % [
			_beat + 1, painter.rehearsal_count(),
			str(info.get("coach", "先看地图上的蓝色敌军线，再看红军路线。"))]
	if _next_btn != null and painter != null:
		_next_btn.text = "重看第1拍" if _beat >= painter.rehearsal_count() - 1 else "下一步 →"
	_update_status()

func _toggle_play() -> void:
	if not _rehearsal:
		_toggle_rehearsal()
		if not _rehearsal:
			return
	if _playing:
		_stop_play()
		_play_btn.text = "▶ 自动讲解"
		return
	if painter != null and _beat >= painter.rehearsal_count() - 1:
		_set_beat(0)
	_playing = true
	_play_btn.text = "⏸ 暂停讲解"
	_timer.start()

func _on_beat_timer() -> void:
	if not _rehearsal or painter == null:
		return
	if _beat >= painter.rehearsal_count() - 1:
		_stop_play()
		return
	_set_beat(_beat + 1)
	_timer.start()

func _stop_play() -> void:
	_playing = false
	if _timer != null:
		_timer.stop()
	if _play_btn != null:
		_play_btn.text = "▶ 自动讲解"

func _update_status() -> void:
	if _rehearsal:
		var info: Dictionary = painter.rehearsal_info(_beat) if painter != null else {}
		var tip := "点「重看第1拍」或按 → 重看" if painter != null and _beat >= painter.rehearsal_count() - 1 else "点「下一步」或按 → 推进"
		_status.text = "第%d/%d拍 · %s　·　%s　·　Esc 退出" % [
			_beat + 1, painter.rehearsal_count() if painter != null else 0,
			str(info.get("title", "")), tip]
		return
	_status.text = "第一次看：点上方「开始四渡预演」→ ①苟坝 ②鲁班场 ③三渡 ④四渡　·　滚轮缩放 · Esc 退出"

func _layout() -> void:
	if _canvas == null:
		return
	var vp := get_viewport_rect().size
	_tools.position = Vector2(18, 12)
	_canvas.position = Vector2(12, 64)
	_canvas.size = Vector2(maxf(1, vp.x - 24), maxf(1, vp.y - 108))
	_status.position = Vector2(20, vp.y - 34)
	if _beat_panel != null:
		if _coach != null:
			_coach.custom_minimum_size = Vector2(minf(760.0, maxf(300.0, vp.x - 80.0)), 0)
		var bs := _beat_panel.get_combined_minimum_size() + Vector2(18, 10)
		_beat_panel.size = bs
		# 预演时把“先看什么 / 下一步”放在页眉位置，避免盖住地图下缘的渡口和路线。
		_beat_panel.position = Vector2(18, 58)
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
			KEY_SPACE:
				if _rehearsal:
					_toggle_play()
			KEY_RIGHT, KEY_ENTER:
				if _rehearsal:
					_next_beat()
			KEY_LEFT:
				if _rehearsal and _beat > 0:
					_set_beat(_beat - 1)
			KEY_1:
				if _rehearsal:
					_set_beat(0)
			KEY_2:
				if _rehearsal:
					_set_beat(1)
			KEY_3:
				if _rehearsal:
					_set_beat(2)
			KEY_4:
				if _rehearsal:
					_set_beat(3)
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and visible:
		_layout()
