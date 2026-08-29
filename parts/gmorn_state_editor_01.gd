@tool
extends "gmorn_state_editor_00.gd"

## 図から画面を組み立てる係。**図が正**で、画面はその写し。
## 動かした結果は必ず図へ書き戻してから組み直す。

## ノードの幅。題が切れない太さを与える。
const BOX_WIDTH := 200.0
## 図の上での並べ方。置き場所を持たない状態は、この間隔で自動的に並べる。
const LANE := Vector2(280, 180)
## 並べ始める場所。**GraphEdit 自前のツールバーの下から始める**
## （左上へ置くと、拡大縮小の丸ボタンの裏へ潜って掴めない）。
const LANE_ORIGIN := Vector2(40, 110)
## 何個で折り返すか。横一列だと画面の外へ出ていく。
const PER_ROW := 3

## いま潜っている階層の状態と線を、画面へ並べ直す。
func refresh() -> void:
	if edit == null:
		return
	_build_crumbs()
	_build_boxes()
	_build_connections()
	_build_side()
	_show_problems()
	highlight(active_path)

func _build_crumbs() -> void:
	_clear(crumbs)
	if graph == null:
		crumbs.add_child(_label("図が選ばれていない（FileSystem で .tres を開く）"))
		return
	crumbs.add_child(_button("根", "_dive", ""))
	var trail: Array[String] = []
	var walk := at
	var guard := 0
	while not walk.is_empty() and guard < 64:
		guard += 1
		trail.push_front(walk)
		var up: Resource = graph.node_of(walk)
		walk = String(up.parent) if up != null else ""
	for step in trail:
		crumbs.add_child(_label("›"))
		crumbs.add_child(_button(step, "_dive", step))

## 置き場所を持たない状態へ、その階層の中で重ならない場所を配る。
func _lay_out(entries: Array) -> void:
	var index := 0
	for entry in entries:
		if Vector2(entry.graph_position) != Vector2.ZERO:
			index += 1
			continue
		entry.graph_position = LANE_ORIGIN + Vector2(
			(index % PER_ROW) * LANE.x, floor(index / PER_ROW) * LANE.y)
		index += 1

func _build_boxes() -> void:
	## **`GraphEdit` の連結層は消さない。**線を描く内部の部品なので、
	## 中身を空にするときは置いた要素だけを選んで落とす。
	for child in edit.get_children():
		if child is GraphElement:
			edit.remove_child(child)
			child.queue_free()
	boxes.clear()
	if graph == null:
		return
	var entries: Array = graph.children_of(at)
	_lay_out(entries)
	for entry in entries:
		var box := _make_box(entry)
		edit.add_child(box)
		boxes[String(entry.state_name)] = box

func _make_box(entry: Resource) -> GraphNode:
	var box := GraphNode.new()
	var state_name := String(entry.state_name)
	box.name = state_name
	box.title = state_name
	box.position_offset = Vector2(entry.graph_position)
	box.draggable = true
	## **読める大きさを与える。**中身が空だと題も出ないほど縮む。
	box.custom_minimum_size = Vector2(BOX_WIDTH, 0)
	var line := HBoxContainer.new()
	var children: Array = graph.children_of(state_name)
	if children.is_empty():
		var kind := _label("始まり" if String(graph.entry) == state_name else "状態")
		kind.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(kind)
	else:
		var dive := _button("中へ（%d）" % children.size(), "_dive", state_name)
		dive.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(dive)
	box.add_child(line)
	## 左が入口、右が出口。線は右から左へ引く。
	box.set_slot(0, true, 0, Color(0.55, 0.75, 1.0), true, 0, Color(0.55, 0.75, 1.0))
	## **合図は線の上に描けない**（GraphEdit が持っていない）ので、
	## 出どころの箱へ並べる。どの押し方でどこへ行くかが箱を見れば分かる。
	var triggers := _trigger_names(state_name)
	if not triggers.is_empty():
		var out := _label("→ " + " / ".join(triggers))
		out.clip_text = true
		box.add_child(out)
	return box

## その状態から出ている線の合図。名前の無い線は行き先で書く。
func _trigger_names(state_name: String) -> Array[String]:
	var names: Array[String] = []
	for link in graph.links:
		if String(link.from) != state_name:
			continue
		names.append(String(link.trigger) if not String(link.trigger).is_empty()
			else "（%s）" % link.to)
	return names

## この階層の中で閉じている線だけを描く。外へ出る線は脇の一覧で扱う。
func _build_connections() -> void:
	if graph == null:
		return
	for link in graph.links:
		var from := String(link.from)
		var to := String(link.to)
		if not boxes.has(from) or not boxes.has(to):
			continue
		edit.connect_node(StringName(from), 0, StringName(to), 0)

func _show_problems() -> void:
	if graph == null:
		note.text = ""
		return
	var problems: Array = graph.problems()
	note.text = "" if problems.is_empty() else "図の綻び: " + " / ".join(problems)

## 実行中の道を光らせる。**動いているゲームのいまが図の上に出る。**
func highlight(path: String) -> void:
	active_path = path
	if edit == null:
		return
	var parts := path.split("/") if not path.is_empty() else PackedStringArray()
	for key in boxes:
		var box: GraphNode = boxes[key]
		var on := false
		for part in parts:
			if String(part) == String(key):
				on = true
				break
		box.modulate = Color(1, 1, 1) if on else Color(0.72, 0.72, 0.72)
		box.self_modulate = Color(1.35, 1.2, 0.85) if on else Color.WHITE

func _dive(into: String) -> void:
	at = into
	picked = ""
	refresh()
