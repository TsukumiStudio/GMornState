@tool
extends Control

## 状態の図を組む画面の土台。部品の用意だけを持つ。
##
## **正はシーンの木。**この画面は `GMornStateMachine` のノードとその子を
## そのまま映して、置き場所と線の繋ぎ替えだけを書き戻す。
## 状態を足す・振る舞いを足すのはシーンドックと同じことなので、
## ここで足したものもシーンにそのまま残る（保存は Ctrl+S）。

const STATE_SCRIPT := preload("../gmorn_state.gd")
const BEHAVIOUR_SCRIPT := preload("../gmorn_state_behaviour.gd")
const LINK_SCRIPT := preload("../gmorn_state_link.gd")

## いま映している機械。
var machine: Node = null
## いま潜っている状態。`null` なら機械の直下。
var at: Node = null
## 図の上の名前 → 画面のノード。
var boxes: Dictionary = {}
## 名前 → その箱の出口の並び（`{behaviour, link, label}` の配列）。
var outs: Dictionary = {}
## 脇の欄で見ている状態。
var picked: Node = null
## 実行中に光らせる道（`day_loop/play/desk_idle` の形）。
var active_path := ""

var crumbs: HBoxContainer = null
var edit: GraphEdit = null
var side: VBoxContainer = null
var note: Label = null

func _init() -> void:
	name = "状態図"

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	## **上のタブの置き場は `VBoxContainer`。**そこではアンカーが効かないので、
	## 伸び代を渡さないと高さが最小（＝ボタンの列だけ）まで潰れ、
	## `GraphEdit` が 0 の高さになって**図が一つも描かれない**。
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var split := HSplitContainer.new()
	split.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(split)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(left)

	var bar := HBoxContainer.new()
	left.add_child(bar)
	crumbs = HBoxContainer.new()
	crumbs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(crumbs)
	bar.add_child(_button("状態を足す", "_add_state_pressed"))
	bar.add_child(_button("振る舞いを足す", "_add_behaviour_pressed"))

	edit = GraphEdit.new()
	edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	## 置き場が潰れても、図の面だけは読める高さを残す。
	edit.custom_minimum_size = Vector2(0, 320)
	edit.right_disconnects = true
	edit.show_grid = true
	left.add_child(edit)

	note = Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(note)

	var right := ScrollContainer.new()
	right.custom_minimum_size = Vector2(300, 0)
	split.add_child(right)
	side = VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(side)

	_wire_graph_edit()
	refresh()

## 継いだ先が埋める。**土台からは呼ぶだけ**で、中身は上の段が持つ。
func _wire_graph_edit() -> void:
	pass

func refresh() -> void:
	pass

func _build_side() -> void:
	pass

# --- 木を読む ---

## いま映している階層の親。潜っていなければ機械そのもの。
func host() -> Node:
	return at if at != null else machine

## その親の直下にある状態。**シーンに並べた順のまま**返る。
func child_states(of: Node) -> Array[Node]:
	var found: Array[Node] = []
	if of == null:
		return found
	for child in of.get_children():
		if child.has_method("_gmorn_enter"):
			found.append(child)
	return found

## 木のどこかから名前で引く。**同じ名前が二つあると図が指せない**ので、
## そのときは声を上げる（機械の `resolve` と同じ決まり）。
func state_named(state_name: String) -> Node:
	if machine == null or state_name.is_empty():
		return null
	return machine.resolve(state_name) as Node

# --- 小さな部品 ---

func _button(text: String, method: String, arg: Variant = null) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	var target := Callable(self, method)
	button.pressed.connect(target if arg == null else target.bind(arg))
	return button

func _label(text: String) -> Label:
	var item := Label.new()
	item.text = text
	return item

## 一行の文字欄。変えたその場で木へ書き戻す。
func _line(value: String, method: String, extra: Variant = null) -> LineEdit:
	var field := LineEdit.new()
	field.text = value
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var target := Callable(self, method)
	field.text_submitted.connect(target if extra == null else target.bind(extra))
	field.focus_exited.connect(func() -> void:
		if extra == null:
			target.call(field.text)
		else:
			target.call(field.text, extra))
	return field

func _row(label_text: String, field: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	var name_label := _label(label_text)
	name_label.custom_minimum_size = Vector2(72, 0)
	row.add_child(name_label)
	row.add_child(field)
	return row

func _clear(host_node: Node) -> void:
	for child in host_node.get_children():
		host_node.remove_child(child)
		child.queue_free()

## 書き換えたことをエディタへ知らせる。**シーンが正**なので、
## 保存は普通のシーン保存（Ctrl+S）に任せる。
func _touch() -> void:
	if Engine.is_editor_hint() and EditorInterface.get_edited_scene_root() != null:
		EditorInterface.mark_scene_as_unsaved()

## 映す機械を差し替える。エディタがノードを選んだときに呼ばれる。
func set_machine(value: Node) -> void:
	machine = value
	at = null
	picked = null
	if is_inside_tree():
		refresh()
