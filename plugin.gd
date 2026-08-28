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
const GRAPH_TYPE := "GMornStateGraph"
const GRAPH_NODE_TYPE := "GMornStateNode"
const GRAPH_LINK_TYPE := "GMornStateLink"

var _viewer: Control = null
var _editor: Control = null
var _debugger: EditorDebuggerPlugin = null

func _path_of(file_name: String) -> String:
	return get_script().resource_path.get_base_dir().path_join(file_name)

func _enter_tree() -> void:
	add_custom_type(MACHINE_TYPE, "Node", load(_path_of("gmorn_state_machine.gd")), null)
	add_custom_type(STATE_TYPE, "Node", load(_path_of("gmorn_state.gd")), null)
	## 「新規リソース」から図を作れるようにする。
	add_custom_type(GRAPH_TYPE, "Resource", load(_path_of("gmorn_state_graph.gd")), null)
	add_custom_type(GRAPH_NODE_TYPE, "Resource", load(_path_of("gmorn_state_node.gd")), null)
	add_custom_type(GRAPH_LINK_TYPE, "Resource", load(_path_of("gmorn_state_link.gd")), null)
	_viewer = (load(_path_of("gmorn_state_viewer.gd")) as GDScript).new() as Control
	## インスペクターと同じ段へ入れる。**空いた隅へ置くと、出ていても気付かれない。**
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _viewer)
	_debugger = (load(_path_of("gmorn_state_debugger.gd")) as GDScript).new() \
		as EditorDebuggerPlugin
	## 図を組む画面。上のタブへ出し、`.tres` を選んだときだけ開く。
	_editor = (load(_path_of("gmorn_state_editor.gd")) as GDScript).new() as Control
	_editor.hide()
	get_editor_interface().get_editor_main_screen().add_child(_editor)
	_debugger.set("viewer", _viewer)
	_debugger.set("editor", _editor)
	add_debugger_plugin(_debugger)

# --- 上のタブとしての振る舞い ---

func _has_main_screen() -> bool:
	return true

func _get_plugin_name() -> String:
	return "状態図"

func _make_visible(visible: bool) -> void:
	if _editor != null:
		_editor.visible = visible

## 図の `.tres` を選んだときだけ、この画面が受け持つ。
func _handles(object: Object) -> bool:
	return object is Resource and (object as Resource).get_script() \
		== load(_path_of("gmorn_state_graph.gd"))

func _edit(object: Object) -> void:
	if _editor != null:
		_editor.call("set_graph", object as Resource)

func _exit_tree() -> void:
	if _editor != null:
		_editor.queue_free()
		_editor = null
	if _debugger != null:
		remove_debugger_plugin(_debugger)
		_debugger = null
	if _viewer != null:
		remove_control_from_docks(_viewer)
		_viewer.queue_free()
		_viewer = null
	remove_custom_type(STATE_TYPE)
	remove_custom_type(MACHINE_TYPE)
