extends RefCounted

## 検査で使う、振る舞いを書き留めるだけの状態たち。
## 継いだ先から `KINDS.Recorder` の形で引く。

class Recorder extends "res://addons/gmorn_state/gmorn_state.gd":
	var sink: Array = []
	var tag := ""
	func _on_enter(_payload: Dictionary) -> void:
		sink.append("enter:" + tag)
	func _on_exit() -> void:
		sink.append("exit:" + tag)
	func _on_tick(_delta: float) -> void:
		sink.append("tick:" + tag)
	func _on_input(_event: InputEvent) -> bool:
		sink.append("input:" + tag)
		return false

class Slow extends "res://addons/gmorn_state/gmorn_state.gd":
	var sink: Array = []
	var tag := ""
	## 入るのに一こまかかる。待っている間に道が伸びないことを見る。
	func _on_enter(_payload: Dictionary) -> void:
		sink.append("enter-begin:" + tag)
		await get_tree().process_frame
		sink.append("enter-end:" + tag)

class Lingering extends "res://addons/gmorn_state/gmorn_state.gd":
	var sink: Array = []
	## **待たせずに**走らせる。機械は入り終えたと見なして先へ進むので、
	## 目が覚めたときには別の場面になっている。実際の場面切り替えと同じ形。
	func _on_enter(_payload: Dictionary) -> void:
		_linger()
	func _linger() -> void:
		var alive := await sleep(0.2)
		sink.append("woke:%s" % alive)

class Eater extends "res://addons/gmorn_state/gmorn_state.gd":
	var sink: Array = []
	var tag := ""
	func _on_input(_event: InputEvent) -> bool:
		sink.append("input:" + tag)
		return true
