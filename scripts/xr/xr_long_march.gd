extends "res://scripts/xr/xr_bootstrap.gd"
## V12：完整体验的 XR 启动入口——同一 XR 初始化/焦点门控/退出码，
## 起始场景换成完整体验总控（全局沙盘 + 会议空间面板）。
## 无头显时只能做桌面模拟与静态接口验收；不得声称实机通过。

func _ready() -> void:
	start_scene_path = "res://scenes/experience/long_march.tscn"
	super()
