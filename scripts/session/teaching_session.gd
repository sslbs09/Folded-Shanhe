extends Node
## V16/V17：教师教学会话客户端（WebSocketPeer）。
##
## 与 tools/teacher/server.js 的 /ws 端点同步“教学语义状态”（章节/时间/关注地点/
## 二维或三维/视野范围/场景模式/图层），不同步相机或地形网格。
## 服务未启动时保持本地可用：state 为空，场景按默认研究室运行。
##
## V17：本机回环连接不再使用固定 token；局域网由服务端每次启动生成随机配对码，
## 学生端可用 --teacher-token= / SHANHE_TEACHER_TOKEN 提供，绝不写入源码。

signal state_changed(state: Dictionary)
signal connection_changed(connected: bool)

const DEFAULT_PORT := 8765

var peer := WebSocketPeer.new()
var connected := false
var state: Dictionary = {}
var last_revision := -1
var port := DEFAULT_PORT
var token := ""
var host := "127.0.0.1"
var _retry := 0.0
var _started := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--teacher-port="):
			port = int(a.get_slice("=", 1))
		elif a.begins_with("--teacher-token="):
			token = a.get_slice("=", 1)
		elif a.begins_with("--teacher-host="):
			host = a.get_slice("=", 1)
		elif a.begins_with("--teacher-url="):
			var u := a.get_slice("=", 1)
			var tail := u.get_slice("://", 1)
			host = tail.get_slice(":", 0)
			if tail.find(":") >= 0:
				port = int(tail.get_slice(":", 1).get_slice("/", 0))
	if token == "":
		token = OS.get_environment("SHANHE_TEACHER_TOKEN")
	if host == "127.0.0.1":
		var env_url := OS.get_environment("SHANHE_TEACHER_WS")
		if env_url != "":
			var tail2 := env_url.get_slice("://", 1)
			host = tail2.get_slice(":", 0)
			if tail2.find(":") >= 0:
				port = int(tail2.get_slice(":", 1).get_slice("/", 0))
	_connect()

func _connect() -> void:
	_started = true
	var url := "ws://%s:%d/ws" % [host, port]
	if token != "":
		url += "?token=" + token.uri_encode()
	peer.connect_to_url(url)

func endpoint_label() -> String:
	return "ws://%s:%d" % [host, port]

func _process(delta: float) -> void:
	if not _started:
		return
	peer.poll()
	var st := peer.get_ready_state()
	if st == WebSocketPeer.STATE_OPEN:
		if not connected:
			connected = true
			connection_changed.emit(true)
			peer.send_text(JSON.stringify({"type": "hello"}))
			print("[TEACH] connected ", endpoint_label())
		while peer.get_available_packet_count() > 0:
			var txt := peer.get_packet().get_string_from_utf8()
			print("[TEACH] recv ", txt.substr(0, 90))
			_handle(txt)
	elif st == WebSocketPeer.STATE_CONNECTING:
		pass
	elif st == WebSocketPeer.STATE_CLOSED:
		if connected:
			connected = false
			connection_changed.emit(false)
			print("[TEACH] disconnected (本地继续可用)")
		_retry += delta
		if _retry >= 2.0:
			_retry = 0.0
			_connect()

func _handle(txt: String) -> void:
	var v: Variant = JSON.parse_string(txt)
	if v is not Dictionary:
		return
	var d := v as Dictionary
	if str(d.get("type", "")) != "state":
		return
	var s: Variant = d.get("state", {})
	if not (s is Dictionary):
		return
	var sd := s as Dictionary
	var rev := int(sd.get("revision", -1))
	if rev == last_revision:
		return
	last_revision = rev
	state = sd
	state_changed.emit(state)

func is_connected_to_teacher() -> bool:
	return connected

## 学生 → 教师：当前场景与学习进度摘要（教师页面只显示摘要，不接收作答全文）
func report_status(status: Dictionary) -> void:
	if not connected:
		return
	peer.send_text(JSON.stringify({"type": "student", "status": status}))