extends Node
## V16：教师教学会话客户端（WebSocketPeer）。
##
## 与 tools/teacher/server.js 的 /ws 端点同步“教学语义状态”（章节/时间/关注地点/
## 二维或三维/场景模式/图层），不同步相机或地形网格。
## 服务未启动时保持本地可用：state 为空，场景按默认研究室运行。

signal state_changed(state: Dictionary)
signal connection_changed(connected: bool)

const DEFAULT_PORT := 8765
const DEFAULT_TOKEN := "shanhe"

var peer := WebSocketPeer.new()
var connected := false
var state: Dictionary = {}
var last_revision := -1
var port := DEFAULT_PORT
var token := DEFAULT_TOKEN
var _retry := 0.0
var _started := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--teacher-port="):
			port = int(a.get_slice("=", 1))
		elif a.begins_with("--teacher-token="):
			token = a.get_slice("=", 1)
	_connect()

func _connect() -> void:
	_started = true
	var url := "ws://127.0.0.1:%d/ws?token=%s" % [port, token]
	peer.connect_to_url(url)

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
			print("[TEACH] connected ws://127.0.0.1:%d" % port)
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

## 本地注入（自检/离线演示），与远端消息走同一处理路径
func apply_local(s: Dictionary) -> void:
	var sd := s.duplicate(true)
	sd["revision"] = last_revision + 1
	last_revision = int(sd["revision"])
	state = sd
	state_changed.emit(state)

func is_connected_to_teacher() -> bool:
	return connected