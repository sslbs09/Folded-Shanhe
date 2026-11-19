class_name CallbackInteractable
extends Interactable
## CallbackInteractable —— 回调式交互物
##
## 用 on_call Callable 挂接行为，避免为每个道具写子类脚本：
##   var it := CallbackInteractable.new()
##   it.on_call = func(actor): do_something()

var on_call: Callable

func on_interact(actor: Node) -> void:
	if on_call.is_valid():
		on_call.call(actor)
