@tool
extends "parts/gmorn_state_editor_01.gd"

## 状態の図を組む画面。繋ぐ・切る・潜る・足す・改名。
##
## **書き換えるのはシーンの木だけ。**画面に覚えを残さないので、
## 図と実物がずれることがない。保存は普通のシーン保存（Ctrl+S）。

func _wire_graph_edit() -> void:
	edit.connection_request.connect(_on_connect)
	edit.disconnection_request.connect(_on_disconnect)
	edit.delete_nodes_request.connect(_on_delete)
	edit.end_node_move.connect(_on_moved)
	edit.node_selected.connect(_on_selected)
	edit.node_deselected.connect(func(_node: Node) -> void:
		picked = null
		_build_side())

# --- 繋ぐ・切る ---

## 出口の番号から、その線を書いた欄を引き当てて行き先を入れる。
func _link_at(from_node: String, port: int) -> Resource:
	var rows: Array = outs.get(from_node, [])
	if port < 0 or port >= rows.size():
		return null
	return rows[port]["link"] as Resource

func _on_connect(from_node: StringName, from_port: int, to_node: StringName,
		_to_port: int) -> void:
	var link := _link_at(String(from_node), from_port)
	if link == null:
		return
	link.to = String(to_node)
	_touch()
	refresh()

func _on_disconnect(from_node: StringName, from_port: int, _to_node: StringName,
		_to_port: int) -> void:
	var link := _link_at(String(from_node), from_port)
	if link == null:
		return
	link.to = ""
	_touch()
	refresh()

# --- 足す・消す ---

## 状態を足す。**シーンドックで足すのと同じこと**で、置いた先も同じ。
func _add_state_pressed() -> void:
	if machine == null:
		return
	var node := Node.new()
	node.set_script(STATE_SCRIPT)
	node.name = _free_name("状態")
	node.graph_position = Vector2(edit.scroll_offset + Vector2(120, 120)) / edit.zoom
	host().add_child(node)
	_own(node)
	picked = node
	_touch()
	refresh()

## 選んでいる状態へ振る舞いを一枚足す。中身は台本を貼って書く。
func _add_behaviour_pressed() -> void:
	if picked == null:
		note.text = "先に状態を選ぶ（箱を押す）"
		return
	var node := Node.new()
	node.set_script(BEHAVIOUR_SCRIPT)
	node.name = "振る舞い"
	picked.add_child(node)
	_own(node)
	_touch()
	refresh()
	## 足した先で台本を書けるように、インスペクターをそこへ向ける。
	if Engine.is_editor_hint():
		EditorInterface.get_selection().clear()
		EditorInterface.get_selection().add_node(node)

## 開いているシーンの持ち物にする。**これを忘れると保存されない。**
func _own(node: Node) -> void:
	if not Engine.is_editor_hint():
		return
	var scene_root := EditorInterface.get_edited_scene_root()
	if scene_root != null:
		node.owner = scene_root

## 同じ名前を作らない。図の綻びは、作った時点で起こさせない。
func _free_name(base: String) -> String:
	var index := 1
	while state_named("%s%d" % [base, index]) != null:
		index += 1
	return "%s%d" % [base, index]

func _on_delete(names: Array) -> void:
	if machine == null:
		return
	for state_name in names:
		var state := state_named(String(state_name))
		if state == null:
			continue
		## 消した状態を指していた線は、繋いでいない状態へ戻す。**指し先の無い線を残さない。**
		for row in machine.all_links():
			var link: Resource = row["link"]
			if String(link.to) == String(state_name):
				link.to = ""
		state.get_parent().remove_child(state)
		state.queue_free()
	picked = null
	_touch()
	refresh()

func _on_moved() -> void:
	for key in boxes:
		var state := state_named(String(key))
		if state != null:
			state.graph_position = (boxes[key] as GraphNode).position_offset
	_touch()

func _on_selected(node: Node) -> void:
	picked = state_named(String(node.name))
	_build_side()

# --- 脇の欄 ---

func _build_side() -> void:
	_clear(side)
	if machine == null:
		side.add_child(_label("シーンドックで GMornStateMachine を選ぶと、ここに出る"))
		return
	side.add_child(_label("始まりの状態"))
	side.add_child(_line(String(machine.initial_state), "_set_entry"))
	side.add_child(HSeparator.new())
	if picked == null:
		side.add_child(_label("箱を押すと、その状態の中身が出る"))
		return
	side.add_child(_label("状態: %s" % picked.name))
	side.add_child(_row("名前", _line(String(picked.name), "_rename")))
	side.add_child(_row("既定の子", _line(String(picked.initial_state), "_set_initial")))
	side.add_child(HSeparator.new())
	side.add_child(_label("線（この状態から出る）"))
	var rows: Array = outs.get(String(picked.name), [])
	if rows.is_empty():
		side.add_child(_label("振る舞いに @export var 次へ: Resource を書くと増える"))
		return
	for row in rows:
		_add_link_row(row)

func _add_link_row(row: Dictionary) -> void:
	var link: Resource = row["link"]
	var box := VBoxContainer.new()
	box.add_child(_label("%s ／ %s" % [row["behaviour"].name, row["label"]]))
	box.add_child(_row("行き先", _line(String(link.to), "_set_link_to", link)))
	box.add_child(_row("呼び名", _line(String(link.label), "_set_link_label", link)))
	box.add_child(HSeparator.new())
	side.add_child(box)

func _set_link_to(value: String, link: Resource) -> void:
	link.to = value
	_touch()
	refresh()

func _set_link_label(value: String, link: Resource) -> void:
	link.label = value
	_touch()
	refresh()

func _set_entry(value: String) -> void:
	machine.initial_state = value
	_touch()

func _set_initial(value: String) -> void:
	if picked != null:
		picked.initial_state = value
		_touch()

## 名前を変えたら、**その名前を指している線もまとめて付け替える**。
## 片方だけ変わると、図は綺麗なのに実行時だけ何も起きない、が起きる。
func _rename(value: String) -> void:
	if picked == null or value.is_empty() or value == String(picked.name):
		return
	if state_named(value) != null:
		note.text = "その名前はもう使われている: %s" % value
		return
	var was := String(picked.name)
	for row in machine.all_links():
		var link: Resource = row["link"]
		if String(link.to) == was:
			link.to = value
	for state in [machine] + _all_states():
		if String(state.initial_state) == was:
			state.initial_state = value
	picked.name = value
	_touch()
	refresh()

func _all_states() -> Array[Node]:
	var found: Array[Node] = []
	_walk_states(machine, found)
	return found

func _walk_states(node: Node, into: Array[Node]) -> void:
	for child in node.get_children():
		if not child.has_method("_gmorn_enter"):
			continue
		into.append(child)
		_walk_states(child, into)
