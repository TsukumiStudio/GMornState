@tool
extends Control

## 状態の図を組む画面の土台。部品の用意だけを持つ。
##
## **書き換えるのは図（`.tres`）だけ。**シーンには触らないので、
## シーンドックとの同期や Undo の噛み合わせを抱えずに済む。

const GRAPH_SCRIPT := preload("../gmorn_state_graph.gd")
const NODE_SCRIPT := preload("../gmorn_state_node.gd")
const LINK_SCRIPT := preload("../gmorn_state_link.gd")

## いま開いている図。
var graph: Resource = null
## いま潜っている親の名前。空なら根。
var at := ""
## 図の上の名前 → 画面のノード。
var boxes: Dictionary = {}
## 脇の欄で編集している状態の名前。
var picked := ""
## 実行中に光らせる道（`day_loop/play/desk_idle` の形）。
var active_path := ""

var crumbs: HBoxContainer = null
var edit: GraphEdit = null
var side: VBoxContainer = null
var link_rows: VBoxContainer = null
var note: Label = null
var open_menu: MenuButton = null
## 「図を開く」に並べた道。押された番号から引く。
var found_graphs: Array[String] = []

func _init() -> void:
	name = "状態図"

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	## **上のタブの置き場は `VBoxContainer`。**そこではアンカーが効かないので、
	## 伸び代を渡さないと高さが最小（＝ボタンの列だけ）まで潰れ、
	## `GraphEdit` が 0 の高さになって**図が一つも描かれない**。
	## 窓へ直に置く撮影の道具では起きないので、見た目だけでは気付けない。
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
	## **タブの中から図を開ける。**FileSystem で探させない。
	open_menu = MenuButton.new()
	open_menu.text = "図を開く"
	open_menu.flat = false
	open_menu.get_popup().id_pressed.connect(_open_picked)
	open_menu.about_to_popup.connect(_fill_open_menu)
	bar.add_child(open_menu)
	bar.add_child(_button("新しい図", "_new_graph_pressed"))
	bar.add_child(_button("状態を足す", "_add_state_pressed"))
	bar.add_child(_button("保存", "_save_pressed"))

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

## 図から画面を並べ直す。
func refresh() -> void:
	pass

## 脇の欄を組み直す。
func _build_side() -> void:
	pass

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

## 一行の文字欄。変えたその場で図へ書き戻す。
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

func _clear(host: Node) -> void:
	for child in host.get_children():
		host.remove_child(child)
		child.queue_free()

## プロジェクトの中から状態の図を探す。
## **中身を読み込まずに頭だけ見る。**全部 `load` すると開くたびに待たされる。
func find_graphs(from := "res://") -> Array[String]:
	var found: Array[String] = []
	_scan(from, found)
	found.sort()
	return found

func _scan(at: String, found: Array[String]) -> void:
	var dir := DirAccess.open(at)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry.begins_with("."):
			entry = dir.get_next()
			continue
		var path := at.path_join(entry)
		if dir.current_is_dir():
			_scan(path, found)
		elif entry.ends_with(".tres"):
			var head := FileAccess.get_file_as_string(path).substr(0, 2048)
			if head.contains("gmorn_state_graph.gd"):
				found.append(path)
		entry = dir.get_next()
	dir.list_dir_end()

func _fill_open_menu() -> void:
	var popup := open_menu.get_popup()
	popup.clear()
	found_graphs = find_graphs()
	if found_graphs.is_empty():
		popup.add_item("（図が一つも無い。「新しい図」で作る）")
		popup.set_item_disabled(0, true)
		return
	for index in range(found_graphs.size()):
		popup.add_item(found_graphs[index], index)

func _open_picked(index: int) -> void:
	if index < 0 or index >= found_graphs.size():
		return
	set_graph(load(found_graphs[index]))

## 図を差し替える。エディタが `.tres` を選んだときに呼ばれる。
func set_graph(value: Resource) -> void:
	graph = value
	at = ""
	picked = ""
	if is_inside_tree():
		refresh()
