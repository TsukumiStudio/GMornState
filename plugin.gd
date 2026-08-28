@tool
extends EditorPlugin

## GMornState を組み込むための入口。
##
## 状態は場面ごとに置くものなので、自動読み込みには登録しない。代わりに
## 「ノードを追加」から選べるようにする。台本を手で貼り付ける手間を省く。

const MACHINE_TYPE := "GMornStateMachine"
const STATE_TYPE := "GMornState"

func _path_of(file_name: String) -> String:
	return get_script().resource_path.get_base_dir().path_join(file_name)

func _enter_tree() -> void:
	add_custom_type(MACHINE_TYPE, "Node", load(_path_of("gmorn_state_machine.gd")), null)
	add_custom_type(STATE_TYPE, "Node", load(_path_of("gmorn_state.gd")), null)

func _exit_tree() -> void:
	remove_custom_type(STATE_TYPE)
	remove_custom_type(MACHINE_TYPE)
