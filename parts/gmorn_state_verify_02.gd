extends "gmorn_state_verify_01.gd"

## 図を組む画面。**書き換えた結果が木として筋を保つか**を、画面なしで見る。
## ここが崩れると、図は綺麗なのに実行時だけ何も起きない、という壊れ方をする。

const EDITOR := preload("res://addons/gmorn_state/gmorn_state_editor.gd")

## 検査用の木。タイトル・本編（進行中／一時停止）・結果。
##
##   タイトル ── はじめる ──▶ 本編 ── 終わる ──▶ 結果
func _sample_machine() -> Node:
	var log: Array = []
	var machine := _new_machine()
	var title := _make(machine, machine, "タイトル", Recorder, log)
	var main := _make(machine, machine, "本編", Recorder, log)
	main.initial_state = "進行中"
	var running := _make(machine, main, "進行中", Recorder, log)
	_make(machine, main, "一時停止", Recorder, log)
	_make(machine, machine, "結果", Recorder, log)
	machine.initial_state = "タイトル"
	_wire(title, Wire, "はじめる", log, "本編")
	_wire(running, Wire, "終わる", log, "結果")
	return machine

## **エディタの主画面と同じ置き方で建てる。**そこは `VBoxContainer` で、
## 窓へ直に置くとアンカーが効いてしまい、置き場が潰れる不具合を素通りする。
func _new_editor(machine: Node) -> Control:
	var host := VBoxContainer.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	var editor: Control = EDITOR.new()
	host.add_child(editor)
	editor.call("set_machine", machine)
	return editor

func _check_editor() -> void:
	var machine := _sample_machine()
	var editor := _new_editor(machine)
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
	editor.call("_dive", machine.get_node("本編"))
	boxes = editor.get("boxes")
	_ok(boxes.has("進行中") and boxes.has("一時停止") and not boxes.has("タイトル"),
		"潜った先の並びが違う: %s" % str(boxes.keys()))
	editor.call("_dive", null)

	## 足す。**名前は重ならない**ように自分で避ける。
	var before := machine.get_child_count()
	editor.call("_add_state_pressed")
	editor.call("_add_state_pressed")
	_ok(machine.get_child_count() == before + 2, "状態を足せない")
	_ok(machine.problems().is_empty(), "足した時点で木が崩れた: %s" % str(machine.problems()))

	editor.free()
	machine.free()

## 出口は**線を書いた欄の順**。その番号で繋ぐと、その欄の行き先が入る。
func _check_editor_ports() -> void:
	var log: Array = []
	var machine := _new_machine()
	var play := _make(machine, machine, "play", Recorder, log)
	_make(machine, machine, "title", Recorder, log)
	_make(machine, machine, "ending", Recorder, log)
	var fork: Node = _wire(play, Fork, "分かれ道", log)
	fork.進む = LINK.new()
	fork.戻る = LINK.new()
	var editor := _new_editor(machine)

	var rows: Array = (editor.get("outs") as Dictionary)["play"]
	_ok(rows.size() == 2, "出口が欄の数だけ並んでいない（%d）" % rows.size())
	_ok(rows[0]["link"] == fork.進む and rows[1]["link"] == fork.戻る,
		"出口の番号が欄の順と食い違う")

	## 二番目の口から繋ぐと、**二番目の欄**に行き先が入る。
	editor.call("_on_connect", StringName("play"), 1, StringName("title"), 0)
	_ok(String(fork.戻る.to) == "title" and String(fork.進む.to).is_empty(),
		"繋いだ口と欄が食い違う（進む=%s 戻る=%s）" % [fork.進む.to, fork.戻る.to])
	editor.call("_on_connect", StringName("play"), 0, StringName("ending"), 0)
	_ok(String(fork.進む.to) == "ending", "一番目の欄が繋がらない")

	editor.call("_on_disconnect", StringName("play"), 1, StringName("title"), 0)
	_ok(String(fork.戻る.to).is_empty() and String(fork.進む.to) == "ending",
		"切った口と欄が食い違う")

	editor.free()
	machine.free()

## 消すと、その状態を指していた線が繋いでいない状態へ戻る。**指し先の無い線を残さない。**
func _check_editor_delete() -> void:
	var machine := _sample_machine()
	var editor := _new_editor(machine)
	var wire: Node = machine.get_node("タイトル/はじめる")
	editor.call("_on_delete", [StringName("本編")])
	_ok(machine.get_node_or_null("本編") == null, "消したはずの状態が残っている")
	_ok(String(wire.次へ.to).is_empty(),
		"消えた状態を指す線が残っている（%s）" % wire.次へ.to)
	## **指し先の無い線は残さない。**繋いでいない線として残るのは正しい
	## （どこへ繋ぐかは人が決める）ので、綻びは「行き先が無い」だけを見る。
	var joined := "\n".join(machine.problems())
	_ok(not joined.contains("行き先"), "消えた状態を指したままの線がある: %s" % joined)
	editor.free()
	machine.free()

## 名前を変えたら、既定の子と線の指し先もまとめて付け替わる。
func _check_editor_rename() -> void:
	var machine := _sample_machine()
	var editor := _new_editor(machine)
	var wire: Node = machine.get_node("タイトル/はじめる")
	editor.set("picked", machine.get_node("本編"))
	editor.call("_rename", "ほんぺん")
	_ok(machine.get_node_or_null("ほんぺん") != null
		and machine.get_node_or_null("本編") == null, "名前が変わっていない")
	_ok(String(wire.次へ.to) == "ほんぺん",
		"線の行き先が付け替わっていない（%s）" % wire.次へ.to)
	_ok(machine.problems().is_empty(), "改名で木が崩れた: %s" % str(machine.problems()))

	## 既にある名前へは変えさせない。
	editor.set("picked", machine.get_node("結果"))
	editor.call("_rename", "ほんぺん")
	_ok(machine.get_node_or_null("結果") != null, "重なる名前へ変えられてしまう")
	editor.free()
	machine.free()

## 動かした置き場所が木へ書き戻り、実行中の道が光ること。
func _check_editor_move_and_highlight() -> void:
	var machine := _sample_machine()
	var editor := _new_editor(machine)
	var boxes: Dictionary = editor.get("boxes")
	(boxes["結果"] as GraphNode).position_offset = Vector2(320, 128)
	editor.call("_on_moved")
	_ok(machine.get_node("結果").graph_position == Vector2(320, 128),
		"動かした置き場所が木へ戻らない（%s）"
		% str(machine.get_node("結果").graph_position))

	editor.call("highlight", "本編/進行中")
	_ok((boxes["本編"] as GraphNode).self_modulate != Color.WHITE,
		"活きている道が光らない")
	_ok((boxes["結果"] as GraphNode).self_modulate == Color.WHITE,
		"活きていない状態まで光っている")
	editor.call("highlight", "")
	_ok((boxes["本編"] as GraphNode).self_modulate == Color.WHITE,
		"止めても光ったまま")
	editor.free()
	machine.free()
