@tool
extends EditorPlugin

## GMornState を組み込むための入口。
##
## 状態は場面ごとに置くものなので、自動読み込みには登録しない。代わりに
## 「ノードを追加」から選べるようにする。台本を手で貼り付ける手間を省く。
##
## あわせて右側へ「状態」ドックを出し、実行中のゲームの状態をそのまま映す。

const MACHINE_TYPE := "GMornStateMachine"
const STATE_TYPE := "GMornState"

var _viewer: Control = null
var _debugger: EditorDebuggerPlugin = null

func _path_of(file_name: String) -> String:
	return get_script().resource_path.get_base_dir().path_join(file_name)

func _enter_tree() -> void:
	add_custom_type(MACHINE_TYPE, "Node", load(_path_of("gmorn_state_machine.gd")), null)
	add_custom_type(STATE_TYPE, "Node", load(_path_of("gmorn_state.gd")), null)
	_viewer = (load(_path_of("gmorn_state_viewer.gd")) as GDScript).new() as Control
	## インスペクターと同じ段へ入れる。**空いた隅へ置くと、出ていても気付かれない。**
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _viewer)
	_debugger = (load(_path_of("gmorn_state_debugger.gd")) as GDScript).new() \
		as EditorDebuggerPlugin
	_debugger.set("viewer", _viewer)
	add_debugger_plugin(_debugger)

func _exit_tree() -> void:
	if _debugger != null:
		remove_debugger_plugin(_debugger)
		_debugger = null
	if _viewer != null:
		remove_control_from_docks(_viewer)
		_viewer.queue_free()
		_viewer = null
	remove_custom_type(STATE_TYPE)
	remove_custom_type(MACHINE_TYPE)
