extends "gmorn_state_verify_01.gd"

## 図を組む画面。**書き換えた結果が図として筋を保つか**を、画面なしで見る。
## ここが崩れると、図は綺麗なのに実行時だけ何も起きない、という壊れ方をする。

const EDITOR := preload("res://addons/gmorn_state/gmorn_state_editor.gd")

## **エディタの主画面と同じ置き方で建てる。**そこは `VBoxContainer` で、
## 窓へ直に置くとアンカーが効いてしまい、置き場が潰れる不具合を素通りする。
func _new_editor(graph: Resource) -> Control:
	var host := VBoxContainer.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	var editor: Control = EDITOR.new()
	host.add_child(editor)
	editor.call("set_graph", graph)
	return editor

func _check_editor() -> void:
	var graph := _sample_graph()
	var editor := _new_editor(graph)
	var boxes: Dictionary = editor.get("boxes")
	_ok(boxes.has("タイトル") and boxes.has("本編") and boxes.has("結果"),
		"根の階層に出るはずの状態が出ていない: %s" % str(boxes.keys()))
	_ok(not boxes.has("進行中"), "潜っていない階層の子まで出ている")

	## **図の面が高さを持っているか。**箱を並べていても、置き場が潰れていれば
	## 画面には何も映らない。「並べた」と「見える」は別なので、寸法で押さえる。
	await process_frame
	var edit: Control = editor.get("edit")
	_ok(edit.size.y > 200.0 and edit.size.x > 200.0,
		"図の面が潰れている（%s）。置き場が VBoxContainer のとき伸び代が要る"
		% str(edit.size))

	## 潜ると、その中だけが並ぶ。
	editor.call("_dive", "本編")
	boxes = editor.get("boxes")
	_ok(boxes.has("進行中") and boxes.has("一時停止") and not boxes.has("タイトル"),
		"潜った先の並びが違う: %s" % str(boxes.keys()))
	editor.call("_dive", "")

	## 足す。**名前は重ならない**ように自分で避ける。
	var before: int = graph.states.size()
	editor.call("_add_state_pressed")
	editor.call("_add_state_pressed")
	_ok(graph.states.size() == before + 2, "状態を足せない")
	_ok(graph.problems().is_empty(), "足した時点で図が崩れた: %s" % str(graph.problems()))

	## 繋ぐ・切る。
	var links: int = graph.links.size()
	editor.call("_on_connect", StringName("結果"), 0, StringName("タイトル"), 0)
	_ok(graph.links.size() == links + 1, "線を引けない")
	_ok(editor.get("graph").links_from("結果").any(
		func(link: Resource) -> bool: return String(link.to) == "タイトル"),
		"引いた線が図に入っていない")
	editor.call("_on_disconnect", StringName("結果"), 0, StringName("タイトル"), 0)
	_ok(graph.links.size() == links, "線を切れない")

	## 自分から自分へは引かせない。
	editor.call("_on_connect", StringName("結果"), 0, StringName("結果"), 0)
	_ok(graph.links.size() == links, "自分から自分への線が引けてしまう")

	editor.free()

## 消すと、ぶら下がる子と関わる線も一緒に落ちる。**孤児を残さない。**
func _check_editor_delete() -> void:
	var graph := _sample_graph()
	var editor := _new_editor(graph)
	editor.call("_on_delete", [StringName("本編")])
	_ok(graph.node_of("本編") == null, "消したはずの状態が残っている")
	_ok(graph.node_of("進行中") == null and graph.node_of("一時停止") == null,
		"中の子が孤児として残っている")
	for link in graph.links:
		_ok(String(link.from) != "進行中" and String(link.to) != "本編",
			"消えた状態を指す線が残っている（%s → %s）" % [link.from, link.to])
	_ok(graph.problems().is_empty(), "消したあとの図が崩れている: %s"
		% str(graph.problems()))
	editor.free()

## 名前を変えたら、親・既定の子・線・始まりの指し先もまとめて付け替わる。
func _check_editor_rename() -> void:
	var graph := _sample_graph()
	var editor := _new_editor(graph)
	editor.set("picked", "本編")
	editor.call("_rename", "ほんぺん")
	_ok(graph.node_of("ほんぺん") != null and graph.node_of("本編") == null,
		"名前が変わっていない")
	_ok(String(graph.node_of("進行中").parent) == "ほんぺん",
		"子の親が付け替わっていない（%s）" % graph.node_of("進行中").parent)
	_ok(String(graph.node_of("ほんぺん").initial_child) == "進行中",
		"既定の子が壊れた")
	var linked := false
	for link in graph.links:
		if String(link.from) == "タイトル" and String(link.to) == "ほんぺん":
			linked = true
	_ok(linked, "線の行き先が付け替わっていない")
	_ok(graph.problems().is_empty(), "改名で図が崩れた: %s" % str(graph.problems()))

	## 既にある名前へは変えさせない。
	editor.set("picked", "結果")
	editor.call("_rename", "ほんぺん")
	_ok(graph.node_of("結果") != null, "重なる名前へ変えられてしまう")
	editor.free()

## 動かした置き場所が図へ書き戻り、実行中の道が光ること。
func _check_editor_move_and_highlight() -> void:
	var graph := _sample_graph()
	var editor := _new_editor(graph)
	var boxes: Dictionary = editor.get("boxes")
	(boxes["結果"] as GraphNode).position_offset = Vector2(320, 128)
	editor.call("_on_moved")
	_ok(graph.node_of("結果").graph_position == Vector2(320, 128),
		"動かした置き場所が図へ戻らない（%s）" % str(graph.node_of("結果").graph_position))

	editor.call("highlight", "本編/進行中")
	_ok((boxes["本編"] as GraphNode).self_modulate != Color.WHITE,
		"活きている道が光らない")
	_ok((boxes["結果"] as GraphNode).self_modulate == Color.WHITE,
		"活きていない状態まで光っている")
	editor.call("highlight", "")
	_ok((boxes["本編"] as GraphNode).self_modulate == Color.WHITE,
		"止めても光ったまま")
	editor.free()

## タブの中から図を開ける口。**FileSystem で探させない**ための道。
func _check_editor_open_menu() -> void:
	var editor := _new_editor(null)
	var found: Array = editor.call("find_graphs", "res://addons/gmorn_state")
	_ok(found.is_empty(), "図でない .tres まで拾っている: %s" % str(found))

	## 一枚置いて、拾えることを見る。
	var graph := _sample_graph()
	var path := "res://addons/gmorn_state/_probe_graph.tres"
	_ok(ResourceSaver.save(graph, path) == OK, "図を書き出せない")
	found = editor.call("find_graphs", "res://addons/gmorn_state")
	_ok(found == [path], "置いた図を拾えない: %s" % str(found))

	editor.call("_fill_open_menu")
	editor.call("_open_picked", 0)
	_ok(editor.get("graph") != null, "選んだ図が開かない")
	_ok((editor.get("boxes") as Dictionary).has("タイトル"),
		"開いた図の状態が並んでいない")

	DirAccess.remove_absolute(path)
	editor.free()
