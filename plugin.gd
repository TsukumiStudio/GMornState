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
const BEHAVIOUR_TYPE := "GMornStateBehaviour"
const LINK_TYPE := "GMornStateLink"

var _viewer: Control = null
var _editor: Control = null
var _editor_dock: EditorDock = null
var _debugger: EditorDebuggerPlugin = null

func _path_of(file_name: String) -> String:
	return get_script().resource_path.get_base_dir().path_join(file_name)

func _enter_tree() -> void:
	add_custom_type(MACHINE_TYPE, "Node", load(_path_of("gmorn_state_machine.gd")), null)
	add_custom_type(STATE_TYPE, "Node", load(_path_of("gmorn_state.gd")), null)
	## 状態にぶら下げる振る舞い。**「ノードを追加」から選べる**ようにする。
	add_custom_type(BEHAVIOUR_TYPE, "Node", load(_path_of("gmorn_state_behaviour.gd")), null)
	## 「新規リソース」から線を作れるようにする。
	add_custom_type(LINK_TYPE, "Resource", load(_path_of("gmorn_state_link.gd")), null)
	_viewer = (load(_path_of("gmorn_state_viewer.gd")) as GDScript).new() as Control
	## インスペクターと同じ段へ入れる。**空いた隅へ置くと、出ていても気付かれない。**
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _viewer)
	_debugger = (load(_path_of("gmorn_state_debugger.gd")) as GDScript).new() \
		as EditorDebuggerPlugin
	## 図を組む画面。上のタブへ出し、機械のノードを選んだときだけ受け持つ。
	_editor = (load(_path_of("gmorn_state_editor.gd")) as GDScript).new() as Control
	if _has_main_screen():
		_editor.hide()
		get_editor_interface().get_editor_main_screen().add_child(_editor)
	else:
		_editor_dock = EditorDock.new()
		_editor_dock.title = _editor.name
		_editor_dock.layout_key = "GMornStateEditor"
		_editor_dock.icon_name = &"GraphEdit"
		_editor_dock.default_slot = ClassDB.class_get_integer_constant(&"EditorDock", &"DOCK_SLOT_MAIN_SCREEN")
		_editor_dock.available_layouts = ClassDB.class_get_integer_constant(&"EditorDock", &"DOCK_LAYOUT_MAIN_SCREEN")
		_editor_dock.add_child(_editor)
		add_dock(_editor_dock)
	_debugger.set("viewer", _viewer)
	_debugger.set("editor", _editor)
	add_debugger_plugin(_debugger)

# --- 上のタブとしての振る舞い ---

## 4.8 では自分でドックを登録・解放する。4.7 に無い定数は ClassDB から引く。
func _has_main_screen() -> bool:
	return not ClassDB.class_has_integer_constant(&"EditorDock", &"DOCK_SLOT_MAIN_SCREEN")

func _get_plugin_name() -> String:
	return "状態図"

func _make_visible(visible: bool) -> void:
	if _editor != null and _editor_dock == null:
		_editor.visible = visible

## `GMornStateMachine` のノードを選んだときだけ、この画面が受け持つ。
func _handles(object: Object) -> bool:
	return object is Node and (object as Node).has_method("all_links")

func _edit(object: Object) -> void:
	if _editor != null:
		_editor.call("set_machine", object as Node)
		if object != null and _editor_dock != null:
			_editor_dock.make_visible()

func _exit_tree() -> void:
	if _editor_dock != null:
		remove_dock(_editor_dock)
		_editor_dock.queue_free()
		_editor_dock = null
	elif _editor != null:
		_editor.queue_free()
	_editor = null
	if _debugger != null:
		remove_debugger_plugin(_debugger)
		_debugger = null
	if _viewer != null:
		remove_control_from_docks(_viewer)
		_viewer.queue_free()
		_viewer = null
	remove_custom_type(LINK_TYPE)
	remove_custom_type(BEHAVIOUR_TYPE)
	remove_custom_type(STATE_TYPE)
	remove_custom_type(MACHINE_TYPE)
