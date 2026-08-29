@tool
extends "parts/gmorn_state_editor_01.gd"

## 状態の図を組む画面。足す・繋ぐ・消す・潜る・保存。
##
## 図（`.tres`）だけを書き換え、書き換えたら必ず組み直す。
## 画面に覚えを残さないので、**図と見た目がずれることがない。**

func _wire_graph_edit() -> void:
	edit.connection_request.connect(_on_connect)
	edit.disconnection_request.connect(_on_disconnect)
	edit.delete_nodes_request.connect(_on_delete)
	edit.end_node_move.connect(_on_moved)
	edit.node_selected.connect(_on_selected)
	edit.node_deselected.connect(func(_node: Node) -> void: picked = ""; _build_side())

# --- 足す・繋ぐ・消す ---

func _add_state_pressed() -> void:
	if graph == null:
		return
	var entry: Resource = NODE_SCRIPT.new()
	entry.state_name = _free_name("状態")
	entry.parent = at
	entry.graph_position = Vector2(edit.scroll_offset + Vector2(120, 120)) / edit.zoom
	var states: Array[Resource] = graph.states.duplicate()
	states.append(entry)
	graph.states = states
	picked = String(entry.state_name)
	_touch()

## 同じ名前を作らない。図の綻びは、作った時点で起こさせない。
func _free_name(base: String) -> String:
	var index := 1
	while graph.node_of("%s%d" % [base, index]) != null:
		index += 1
	return "%s%d" % [base, index]

func _on_connect(from_node: StringName, _from: int, to_node: StringName, _to: int) -> void:
	if graph == null or String(from_node) == String(to_node):
		return
	var link: Resource = LINK_SCRIPT.new()
	link.from = String(from_node)
	link.to = String(to_node)
	var links: Array[Resource] = graph.links.duplicate()
	links.append(link)
	graph.links = links
	_touch()

func _on_disconnect(from_node: StringName, _from: int, to_node: StringName,
		_to: int) -> void:
	_drop_links(func(link: Resource) -> bool:
		return String(link.from) == String(from_node) \
			and String(link.to) == String(to_node))

func _on_delete(names: Array) -> void:
	if graph == null:
		return
	var doomed: Dictionary = {}
	for state_name in names:
		doomed[String(state_name)] = true
	## 消した状態にぶら下がる子と線も一緒に落とす。**孤児を残さない。**
	for state_name in doomed.keys():
		_mark_descendants(String(state_name), doomed)
	var states: Array[Resource] = []
	for entry in graph.states:
		if not doomed.has(String(entry.state_name)):
			states.append(entry)
	graph.states = states
	_drop_links(func(link: Resource) -> bool:
		return doomed.has(String(link.from)) or doomed.has(String(link.to)))

func _mark_descendants(parent: String, doomed: Dictionary) -> void:
	for entry in graph.children_of(parent):
		var child := String(entry.state_name)
		if doomed.has(child):
			continue
		doomed[child] = true
		_mark_descendants(child, doomed)

func _drop_links(is_doomed: Callable) -> void:
	if graph == null:
		return
	var links: Array[Resource] = []
	for link in graph.links:
		if not is_doomed.call(link):
			links.append(link)
	graph.links = links
	_touch()

func _on_moved() -> void:
	if graph == null:
		return
	for key in boxes:
		var entry: Resource = graph.node_of(String(key))
		if entry != null:
			entry.graph_position = (boxes[key] as GraphNode).position_offset
	_touch(false)

func _on_selected(node: Node) -> void:
	picked = String(node.name)
	_build_side()

# --- 脇の欄 ---

func _build_side() -> void:
	_clear(side)
	if graph == null:
		return
	side.add_child(_label("始まりの状態"))
	side.add_child(_line(String(graph.entry), "_set_entry"))
	side.add_child(HSeparator.new())

	var entry: Resource = graph.node_of(picked)
	if entry != null:
		side.add_child(_label("状態: %s" % picked))
		side.add_child(_row("名前", _line(String(entry.state_name), "_rename")))
		side.add_child(_row("既定の子", _line(String(entry.initial_child), "_set_initial")))
		side.add_child(_row("台本", _line(String(entry.script_path), "_set_script")))
		side.add_child(HSeparator.new())

	side.add_child(_label("線（この階層）"))
	link_rows = VBoxContainer.new()
	side.add_child(link_rows)
	for link in graph.links:
		if not boxes.has(String(link.from)) and String(link.from) != "*":
			continue
		if not boxes.has(String(link.to)):
			continue
		_add_link_row(link)

func _add_link_row(link: Resource) -> void:
	var box := VBoxContainer.new()
	var head := HBoxContainer.new()
	var title := _label("%s → %s" % [link.from, link.to])
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_button("消す", "_drop_link", link))
	box.add_child(head)
	box.add_child(_row("合図", _line(String(link.trigger), "_set_link_trigger", link)))
	box.add_child(_row("条件", _line(String(link.condition), "_set_link_condition", link)))
	box.add_child(_row("優先", _line(str(link.priority), "_set_link_priority", link)))
	box.add_child(HSeparator.new())
	link_rows.add_child(box)

func _drop_link(target: Resource) -> void:
	_drop_links(func(link: Resource) -> bool: return link == target)

func _set_link_trigger(value: String, link: Resource) -> void:
	link.trigger = value
	_touch(false)

func _set_link_condition(value: String, link: Resource) -> void:
	link.condition = value
	_touch(false)

func _set_link_priority(value: String, link: Resource) -> void:
	link.priority = int(value)
	_touch(false)

func _set_entry(value: String) -> void:
	graph.entry = value
	_touch()

func _set_initial(value: String) -> void:
	var entry: Resource = graph.node_of(picked)
	if entry != null:
		entry.initial_child = value
		_touch()

func _set_script(value: String) -> void:
	var entry: Resource = graph.node_of(picked)
	if entry != null:
		entry.script_path = value
		_touch(false)

## 名前を変えたら、親と線と既定の子の指し先も**まとめて付け替える**。
## 片方だけ変わると、図は綺麗なのに実行時だけ何も起きない、が起きる。
func _rename(value: String) -> void:
	var entry: Resource = graph.node_of(picked)
	if entry == null or value.is_empty() or value == picked:
		return
	if graph.node_of(value) != null:
		note.text = "その名前はもう使われている: %s" % value
		return
	var was := picked
	for other in graph.states:
		if String(other.parent) == was:
			other.parent = value
		if String(other.initial_child) == was:
			other.initial_child = value
	for link in graph.links:
		if String(link.from) == was:
			link.from = value
		if String(link.to) == was:
			link.to = value
	if String(graph.entry) == was:
		graph.entry = value
	entry.state_name = value
	if at == was:
		at = value
	picked = value
	_touch()

## 新しい図を作って開く。**置き場が決まるまでは保存できない**ので、
## 既定の置き場へそのまま書き出しておく。
func _new_graph_pressed() -> void:
	var made: Resource = GRAPH_SCRIPT.new()
	var path := "res://state_graph.tres"
	var index := 1
	while ResourceLoader.exists(path):
		index += 1
		path = "res://state_graph%d.tres" % index
	var code := ResourceSaver.save(made, path)
	if code != OK:
		note.text = "作れなかった（%d）" % code
		return
	set_graph(load(path))
	note.text = "作った: %s" % path

# --- 保存 ---

## 図を書き換えたことを控えて、必要なら組み直す。
func _touch(rebuild := true) -> void:
	if graph == null:
		return
	graph.emit_changed()
	if rebuild:
		refresh()
	else:
		_show_problems()

func _save_pressed() -> void:
	if graph == null or String(graph.resource_path).is_empty():
		note.text = "保存先が無い（FileSystem で .tres として作ってから開く）"
		return
	var code := ResourceSaver.save(graph, String(graph.resource_path))
	note.text = "保存した: %s" % graph.resource_path if code == OK \
		else "保存できなかった（%d）" % code
