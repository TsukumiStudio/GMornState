extends "res://addons/gmorn_state/parts/gmorn_state_verify_02.gd"

## 重ね・入力・道の引き方・見取り図・ドックの描き直し。
## 土台と入れ子の出入りは `parts/gmorn_state_verify_00.gd` が持つ。

## 動くはずの件数。減ったら、途中で実行時エラーが出て検査ごと消えている。
const CHECKS_EXPECTED := 109

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var pages := preload("res://addons/gmorn_state/gmorn_page_flow.gd").new()
	var visits := []
	var visit := func(id: int) -> void: visits.append(id)
	var leave := func() -> void: await process_frame
	pages.open(&"a", visit.bind(1))
	pages.change(&"b", leave, visit.bind(2))
	assert(not pages.accepts(&"a"))
	pages.open(&"a", visit.bind(3))
	await process_frame
	assert(visits == [1, 3] and pages.accepts(&"a"))
	await pages.change(&"b", leave, visit.bind(4))
	assert(visits == [1, 3, 4] and pages.accepts(&"b"))
	pages.cancel()
	assert(not pages.accepts(&"b"))
	for check in ["_check_tool_scripts", "_check_nesting", "_check_life", "_check_overlay",
			"_check_input", "_check_paths",
			"_check_behaviour", "_check_behaviour_input", "_check_links",
			"_check_loose_link", "_check_problems", "_check_enforce",
			"_check_editor", "_check_editor_ports", "_check_editor_delete",
			"_check_editor_rename", "_check_editor_move_and_highlight",
			"_check_snapshot", "_check_viewer"]:
		await call(check)
		if _failed:
			printerr("GMornState: %s で止めた" % check)
			quit(1)
			return
	if _done != CHECKS_EXPECTED:
		printerr("NG: 検査が %d 件しか動いていない（%d 件のはず）。途中で実行時エラーが出ている"
			% [_done, CHECKS_EXPECTED])
		quit(1)
		return
	print("GMornState: 確認できた（%d件）" % _done)
	quit(0)

## エディタの中で読まれる台本は、**必ず `@tool`**。図を組む画面はエディタの中で
## 状態と振る舞いの関数を呼ぶ。
##
## 付け忘れると、エディタは置き換えの器しか作らない。値は読めるのに関数が
## 無い扱いになるので、**図を開いても状態が一つも並ばない**——しかも画面には
## 何も出ず、出力に error が一行出るだけなので、目でも動かしても気付けない。
const TOOL_SCRIPTS := [
	"gmorn_state.gd", "gmorn_state_machine.gd", "gmorn_state_behaviour.gd",
	"gmorn_state_link.gd",
	"gmorn_state_editor.gd", "gmorn_state_viewer.gd", "plugin.gd",
	"parts/gmorn_state_machine_00.gd",
	"parts/gmorn_state_editor_00.gd", "parts/gmorn_state_editor_01.gd",
]

func _check_tool_scripts() -> void:
	for name in TOOL_SCRIPTS:
		var path := "res://addons/gmorn_state/%s" % name
		var text := FileAccess.get_file_as_string(path)
		_ok(text.begins_with("@tool\n"), "%s の頭に @tool が無い" % name)

func _check_overlay() -> void:
	var log: Array = []
	var machine := _new_machine()
	var play := _make(machine, machine, "play", Recorder, log)
	_make(machine, play, "hand_idle", Recorder, log)
	_make(machine, play, "hand_holding", Recorder, log)
	_make(machine, machine, "title", Recorder, log)
	_make(machine, machine, "book", Recorder, log)

	await machine.start("play")
	log.clear()
	await machine.open("book")
	_ok(machine.current_path() == "play/hand_idle",
		"重ねが下の場面を押しのけた（%s）" % machine.current_path())
	_ok(machine.is_open("book"), "重ねが開いていない")
	_ok(log == ["enter:book"], "重ねの出入りが違う: %s" % str(log))

	## 開いている間だけ預かる値。閉じたら消えるので、次に開いたとき前回が残らない。
	_ok(machine.resolve("book").payload.get("mode", "") == "",
		"預けていない値が入っている")
	await machine.close()
	await machine.open("book", {"mode": "load"})
	_ok(machine.resolve("book").payload.get("mode", "") == "load",
		"重ねへ預けた値を引けない")

	log.clear()
	await machine.close()
	_ok(not machine.is_open(), "重ねが閉じていない")
	_ok(log == ["exit:book"], "重ねの片付けが違う: %s" % str(log))
	await machine.open("book")
	_ok(machine.resolve("book").payload.get("mode", "") == "",
		"閉じたのに前回預けた値が残っている")
	await machine.close()

	## 持ち主を渡さない重ねは、場面が変わっても**勝手には閉じない**。
	## 机の手のような細かい移り変わりでも道は変わるため、暗黙に閉じると巻き添えが出る。
	await machine.open("book")
	await machine.change("title")
	_ok(machine.is_open("book"), "持ち主のない重ねが勝手に閉じた")
	await machine.close()

	## 持ち主を渡した重ねは、その状態から出た時点で閉じる。
	await machine.change("play")
	await machine.open("book", {}, "play")
	log.clear()
	await machine.change("title")
	_ok(not machine.is_open(), "持ち主が抜けても重ねが残っている")
	_ok(log == ["exit:book", "exit:hand_idle", "exit:play", "enter:title"],
		"重ねを閉じる前に場面を捨てている: %s" % str(log))

	## **中の細かい状態が移っただけでは閉じない。**ここが要で、
	## 机の手が「つまむ」へ移るたびに演出中や会話が消えると、目には原因が見えない。
	await machine.change("play")
	await machine.open("book", {}, "play")
	await machine.change("hand_holding")
	_ok(machine.is_open("book"), "中の状態が移っただけで重ねが閉じた")
	await machine.change("hand_idle")
	_ok(machine.is_open("book"), "中の状態が戻っただけで重ねが閉じた")
	await machine.close_all()

	machine.free()

## 入力は奥から手前へ、重ねが先。受け取った時点で止まる。
func _check_input() -> void:
	var log: Array = []
	var machine := _new_machine()
	machine.handle_input = true
	machine.handle_tick = true
	machine._ready()
	var day := _make(machine, machine, "day_loop", Recorder, log)
	_make(machine, day, "play", Recorder, log)
	var eaten: Array = []
	_make(machine, machine, "book", Eater, eaten)

	await machine.start("day_loop")
	log.clear()
	machine._process(0.016)
	_ok(log == ["tick:day_loop", "tick:play"],
		"毎こまが親から子の順でない: %s" % str(log))

	log.clear()
	machine._input(InputEventKey.new())
	_ok(log == ["input:play", "input:day_loop"],
		"入力が奥から手前の順でない: %s" % str(log))

	## 重ねが受け取ったら、下まで届かない。
	await machine.open("book")
	log.clear()
	eaten.clear()
	machine._input(InputEventKey.new())
	_ok(eaten == ["input:book"], "重ねが入力を受けていない: %s" % str(eaten))
	_ok(log.is_empty(), "重ねが受けたのに下まで届いている: %s" % str(log))

	machine.free()

## 道の引き方。名前だけでも、根からの道でも引ける。
func _check_paths() -> void:
	var machine := _new_machine()
	var built: Node = machine.add_state("day_loop")
	_ok(built != null, "add_state が状態を作れていない")
	machine.add_state("play", "day_loop")
	_ok(machine.has_state("play"), "名前で状態を引けない")
	_ok(machine.has_state("day_loop/play"), "道で状態を引けない")
	_ok(not machine.has_state("day_loop/nothing"), "無い道を有ると言っている")
	await machine.start("day_loop")
	_ok(machine.current_path() == "day_loop/play",
		"既定の子まで入っていない（%s）" % machine.current_path())
	_ok(machine.leaf_name() == "play", "葉の名前が違う（%s）" % machine.leaf_name())
	machine.free()

## 見取り図。ドックはこの辞書だけを読むので、形が崩れると何も映らなくなる。
func _check_snapshot() -> void:
	var log: Array = []
	var machine := _new_machine()
	var day := _make(machine, machine, "day_loop", Recorder, log)
	_make(machine, day, "play", Recorder, log)
	_make(machine, machine, "book", Recorder, log)
	await machine.start("day_loop")

	var held := Node2D.new()
	held.name = "体温計"
	root.add_child(held)
	await machine.change("play", {"item": held}, true)
	await machine.open("book", {"mode": "load"}, "day_loop")

	var snapshot: Dictionary = machine.state_snapshot()
	_ok(String(snapshot["path"]) == "day_loop/play",
		"見取り図の道が違う（%s）" % String(snapshot["path"]))
	var rows: Array = snapshot["rows"]
	_ok(rows.size() == 3, "木の行数が違う（%d）" % rows.size())
	_ok(String(rows[0]["name"]) == "day_loop" and bool(rows[0]["active"])
			and not bool(rows[0]["leaf"]),
		"親の行が活きた枝として出ていない: %s" % str(rows[0]))
	_ok(String(rows[1]["name"]) == "play" and int(rows[1]["depth"]) == 1
			and bool(rows[1]["leaf"]),
		"いちばん奥の行に印が付いていない: %s" % str(rows[1]))
	_ok(String(rows[2]["name"]) == "book" and bool(rows[2]["overlay"])
			and not bool(rows[2]["active"]),
		"重ねの行が重ねとして出ていない: %s" % str(rows[2]))

	## **預かり値は絵や台本そのものを指す。**そのままでは送れないので字に直す。
	_ok(String(snapshot["payload"].get("item", "")) == "<体温計>",
		"預かっている物が読める字になっていない（%s）"
			% str(snapshot["payload"].get("item", "")))
	var overlays: Array = snapshot["overlays"]
	_ok(overlays.size() == 1 and String(overlays[0]["path"]) == "book"
			and String(overlays[0]["owner"]) == "day_loop"
			and String(overlays[0]["payload"]["mode"]) == "load",
		"重ねの行に持ち主と預かりが入っていない: %s" % str(overlays))

	## 捨てられた物を指していても、送れる形のままであること。
	held.free()
	var after: Dictionary = machine.state_snapshot()
	_ok(String(after["payload"].get("item", "")) == "<捨てられた>",
		"捨てられた物を指したまま送ろうとしている（%s）"
			% str(after["payload"].get("item", "")))

	machine.free()

## ドックの描き直し。見取り図を渡したら木ができ、活きた道に印が付くこと。
## **同じ中身では木へ触らない**（触ると選んだ行もスクロールも飛ぶ）。
func _check_viewer() -> void:
	var viewer: Control = VIEWER.new()
	root.add_child(viewer)
	await process_frame
	var snapshot := {
		"machine": "/root/Main/States",
		"path": "day_loop/play",
		"event": "title → day_loop/play",
		"rows": [
			{"name": "day_loop", "depth": 0, "active": true, "leaf": false, "overlay": false},
			{"name": "play", "depth": 1, "active": true, "leaf": true, "overlay": false},
			{"name": "book", "depth": 0, "active": false, "leaf": false, "overlay": true},
		],
		"overlays": [{"path": "book", "owner": "day_loop", "payload": {"mode": "load"}}],
		"payload": {"item": "<体温計>"},
	}
	viewer.call("show_snapshot", snapshot)
	var tree := viewer.get_child(2) as Tree
	_ok(tree != null and tree.get_root() != null, "見取り図を渡しても木ができない")
	var sections: Array[String] = []
	var section := tree.get_root().get_first_child()
	while section != null:
		sections.append(section.get_text(0))
		section = section.get_next()
	_ok(sections == ["状態", "重ね", "預かり"], "並びが違う: %s" % str(sections))

	var states := tree.get_root().get_first_child()
	var day_item := states.get_first_child()
	_ok(day_item.get_text(0) == "day_loop", "木の一行目が違う（%s）" % day_item.get_text(0))
	var play_item := day_item.get_first_child()
	_ok(play_item != null and play_item.get_text(0) == "● play",
		"いちばん奥の行に印が付いていない")

	## 同じ中身が来ても木へ触らない。打ち直しはたいてい同じものが来る。
	var drew: int = viewer.get("redraws")
	viewer.call("show_snapshot", snapshot.duplicate(true))
	_ok(int(viewer.get("redraws")) == drew, "同じ中身を渡しても木を描き直している")

	## 形が同じで印だけ動いたときは、行を作り直さず色と印だけ書き換える。
	## **選んだ行が残ることで確かめる**——作り直すと選択ごと消える
	## （捨てた行と作った行が同じ番地に載ることがあり、同一かの比較では見分けられない）。
	play_item.select(0)
	var moved := snapshot.duplicate(true)
	(moved["rows"][1] as Dictionary)["leaf"] = false
	(moved["rows"][0] as Dictionary)["leaf"] = true
	moved["path"] = "day_loop"
	viewer.call("show_snapshot", moved)
	_ok(int(viewer.get("redraws")) == drew + 1, "中身が変わったのに描き直していない")
	var selected := tree.get_selected()
	_ok(selected != null and selected.get_text(0) == "play",
		"形が同じなのに行を作り直している（選んだ行が消えた）")
	_ok(tree.get_root().get_first_child().get_first_child().get_text(0) == "● day_loop",
		"印が付け替わっていない")

	## **選んだ行を捨てても落ちないこと。**重ねと預かりの行は描き直しのたびに
	## 捨てて作り直すので、そこを選んだまま次の合図が来る場面が普通にある。
	var overlay_row := tree.get_root().get_first_child().get_next().get_first_child()
	_ok(overlay_row != null, "重ねの行が出ていない")
	overlay_row.select(0)
	var stirred := snapshot.duplicate(true)
	stirred["overlays"] = [{"path": "settings", "owner": "", "payload": {}}]
	viewer.call("show_snapshot", stirred)
	_ok(true, "選んだ重ねの行を捨てたところで落ちた")

	## 畳んだ節は、形が変わって作り直しても畳んだまま。
	states.collapsed = true
	viewer.call("show_snapshot", {"path": "day_loop", "rows": [], "overlays": [],
		"payload": {}})
	_ok(tree.get_root().get_first_child().collapsed, "畳んだ節が描き直しで開いてしまう")

	viewer.free()
