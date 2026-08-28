@tool
extends EditorDebuggerPlugin

## 実行中のゲームと「状態」ドックのあいだ。
##
## ドックはエディタ側、状態はゲーム側にある。両者は別のプロセスなので、
## Godot のデバッガの通り道（`EngineDebugger.send_message`）で見取り図だけを渡す。
## **エディタから実行したときにしか繋がらない。**書き出した実行ファイルでは何も流れない。

const PREFIX := "gmorn_state"

var viewer: Control = null
## 図を組む画面。実行中の道をそこでも光らせる。
var editor: Control = null

func _has_capture(capture: String) -> bool:
	return capture == PREFIX

## 版によって、頭を落とした名前で届くことがある。**どちらでも受ける。**
func _capture(message: String, data: Array, _session_id: int) -> bool:
	if message != PREFIX + ":sync" and message != "sync":
		return false
	if data.is_empty():
		return true
	if viewer == null or not is_instance_valid(viewer):
		return true
	var snapshot := data[0] as Dictionary
	viewer.call("show_snapshot", snapshot)
	if editor != null and is_instance_valid(editor):
		editor.call("highlight", String(snapshot.get("path", "")))
	return true

## 実行の開始と終了を受けて、ドックの見え方を切り替える。
## 止まったあとも最後の姿は残す——落ちた瞬間にどこに居たかが要る。
func _setup_session(session_id: int) -> void:
	var session := get_session(session_id)
	if session == null:
		return
	session.started.connect(_on_started)
	session.stopped.connect(_on_stopped)

func _on_started() -> void:
	_set_running(true)

func _on_stopped() -> void:
	_set_running(false)

func _set_running(value: bool) -> void:
	if viewer != null and is_instance_valid(viewer):
		viewer.call("set_running", value)
	if not value and editor != null and is_instance_valid(editor):
		editor.call("highlight", "")
