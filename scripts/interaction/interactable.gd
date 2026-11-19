class_name Interactable
extends Area3D
## Interactable —— 可交互物基类
##
## 桌面模式：准星射线点击（InteractionSystem）；
## XR 模式：控制器射线/握持（XRRig）。
## 挂在 Area3D 上，需带 CollisionShape3D；collision_layer=2、mask=0。

@export var display_name := "交互物"
@export var prompt := "查看"
@export var enabled := true
@export var grabbable := false   ## XR 握持键可抓取（桌面模式不使用）

func can_interact() -> bool:
	return enabled

func on_interact(_actor: Node) -> void:
	pass
