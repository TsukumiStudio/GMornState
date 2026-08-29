@tool
extends "gmorn_state_editor_00.gd"

## 木から画面を組み立てる係。**シーンが正**で、画面はその写し。
## 動かした結果は必ずノードへ書き戻してから組み直す。

## ノードの幅。振る舞いの名前と欄の名前が並ぶので広めに取る。
const BOX_WIDTH := 240.0
## 置き場所を持たない状態を並べる間隔と始まり。
const LANE := Vector2(320, 200)
const LANE_ORIGIN := Vector2(40, 110)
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
	if machine == null:
		crumbs.add_child(_label(
			"状態機械が選ばれていない（シーンドックで GMornStateMachine を選ぶ）"))
		return
	crumbs.add_child(_button(String(machine.name), "_dive", null))
	var trail: Array[Node] = []
	var walk := at
	while walk != null and walk != machine:
		trail.push_front(walk)
		walk = walk.get_parent()
	for step in trail:
		crumbs.add_child(_label("›"))
		crumbs.add_child(_button(String(step.name), "_dive", step))

## 置き場所を持たない状態へ、その階層の中で重ならない場所を配る。
func _lay_out(states: Array[Node]) -> void:
	var index := 0
	for state in states:
		if Vector2(state.graph_position) == Vector2.ZERO:
			state.graph_position = LANE_ORIGIN + Vector2(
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
	outs.clear()
	if machine == null:
		return
	var states := child_states(host())
	_lay_out(states)
	for state in states:
		var box := _make_box(state)
		edit.add_child(box)
		boxes[String(state.name)] = box

## 一つの状態の箱。
##
##   ┌ play ───────────────┐
##   ●  入口                │   ← 入口はここ一つだけ
##   │  DeskInput           │   ← 振る舞いの名前
##   │    つまんだ先      ● │   ← **線を書いた欄の行から**出る
##   │  DayEnd              │
##   │    終わったら      ● │
##   │  中へ（5）           │
##   └──────────────────────┘
func _make_box(state: Node) -> GraphNode:
	var box := GraphNode.new()
	box.name = String(state.name)
	box.title = String(state.name)
	box.position_offset = Vector2(state.graph_position)
	box.draggable = true
	box.custom_minimum_size = Vector2(BOX_WIDTH, 0)

	var slot := 0
	## 入口の行。**題の帯には口を付けられない**ので、最初の行を入口にする。
	var door := _label("入口")
	door.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(door)
	box.set_slot(slot, true, 0, Color(0.55, 0.75, 1.0), false, 0, Color.TRANSPARENT)
	slot += 1

	var rows: Array[Dictionary] = []
	for behaviour in state.behaviours():
		var head := _label("  %s" % behaviour.name)
		head.add_theme_color_override("font_color", Color(0.62, 0.68, 0.82))
		box.add_child(head)
		slot += 1
		for row in behaviour.links():
			var line := HBoxContainer.new()
			var shown := _label("    %s" % String(row["label"]))
			shown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			shown.clip_text = true
			line.add_child(shown)
			var link: Resource = row["link"]
			line.add_child(_label("（未接続）" if link.empty() else ""))
			box.add_child(line)
			box.set_slot(slot, false, 0, Color.TRANSPARENT,
				true, 0, Color(0.78, 0.55, 0.36))
			slot += 1
			rows.append({"behaviour": behaviour, "link": link,
				"label": String(row["label"])})
	if state.behaviours().is_empty():
		var empty := _label("  （振る舞いなし）")
		empty.add_theme_color_override("font_color", Color(0.5, 0.5, 0.55))
		box.add_child(empty)
		slot += 1

	var inner := child_states(state)
	if not inner.is_empty():
		var dive := _button("中へ（%d）" % inner.size(), "_dive", state)
		box.add_child(dive)
		slot += 1
	outs[String(state.name)] = rows
	return box

## 出口は**書いた欄の順**に並ぶ。`connect_node` は口の番号で繋ぐので、
## その番号がそのまま `outs` の添字になる。
func _build_connections() -> void:
	if machine == null:
		return
	for key in boxes:
		var rows: Array = outs.get(key, [])
		for index in range(rows.size()):
			var link: Resource = rows[index]["link"]
			if link.empty():
				continue
			var target := state_named(String(link.to))
			if target == null:
				continue
			## 同じ階層に居る線だけを描く。外へ出る線は箱の中の字で読む。
			var to_name := String(target.name)
			if not boxes.has(to_name):
				continue
			edit.connect_node(StringName(key), index, StringName(to_name), 0)

func _show_problems() -> void:
	if machine == null:
		note.text = ""
		return
	var problems: Array = machine.problems()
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

func _dive(into: Variant) -> void:
	at = into as Node
	picked = null
	refresh()
