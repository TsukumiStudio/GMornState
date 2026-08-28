extends SceneTree

## 入れ子の出入りの順、await をまたいだ生死、重ね、入力の配り先を確かめる。
##
## ここが崩れると、場面が変わったあとに古い処理が戻ってきて、
## 消したはずの絵をもう一度出す。目には「たまに変になる」としか映らない。

const MACHINE := preload("res://addons/gmorn_state/gmorn_state_machine.gd")
const STATE := preload("res://addons/gmorn_state/gmorn_state.gd")

class Recorder extends "res://addons/gmorn_state/gmorn_state.gd":
	var sink: Array = []
	var tag := ""
	func _on_enter(_payload: Dictionary) -> void:
		sink.append("enter:" + tag)
	func _on_exit() -> void:
		sink.append("exit:" + tag)
	func _on_tick(_delta: float) -> void:
		sink.append("tick:" + tag)
	func _on_input(_event: InputEvent) -> bool:
		sink.append("input:" + tag)
		return false

class Slow extends "res://addons/gmorn_state/gmorn_state.gd":
	var sink: Array = []
	var tag := ""
	## 入るのに一こまかかる。待っている間に道が伸びないことを見る。
	func _on_enter(_payload: Dictionary) -> void:
		sink.append("enter-begin:" + tag)
		await get_tree().process_frame
		sink.append("enter-end:" + tag)

class Lingering extends "res://addons/gmorn_state/gmorn_state.gd":
	var sink: Array = []
	## **待たせずに**走らせる。機械は入り終えたと見なして先へ進むので、
	## 目が覚めたときには別の場面になっている。実際の場面切り替えと同じ形。
	func _on_enter(_payload: Dictionary) -> void:
		_linger()
	func _linger() -> void:
		var alive := await sleep(0.2)
		sink.append("woke:%s" % alive)

class Eater extends "res://addons/gmorn_state/gmorn_state.gd":
	var sink: Array = []
	var tag := ""
	func _on_input(_event: InputEvent) -> bool:
		sink.append("input:" + tag)
		return true

var _failed := false

## `assert` は失敗しても走り続け、終了の値も 0 のまま。それでは検査台が
## 「通った」と嘘をつく。**自分で数え、一つでも駄目なら 1 で終える。**
func _ok(condition: bool, message: String) -> void:
	if condition:
		return
	_failed = true
	printerr("NG: %s" % message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	for check in ["_check_nesting", "_check_life", "_check_overlay",
			"_check_input", "_check_paths"]:
		await call(check)
		if _failed:
			printerr("GMornState: %s で止めた" % check)
			quit(1)
			return
	print("GMornState: 確認できた")
	quit(0)

func _make(machine: Node, parent: Node, state_name: String, script: GDScript,
		sink: Array) -> Node:
	var node: Node = script.new()
	node.name = state_name
	node.sink = sink
	if "tag" in node:
		node.tag = state_name
	parent.add_child(node)
	return node

func _new_machine() -> Node:
	var machine: Node = MACHINE.new()
	machine.name = "Machine"
	root.add_child(machine)
	return machine

## 親へ移ると既定の子まで入り、共通の親は出入りしない。
func _check_nesting() -> void:
	var log: Array = []
	var machine := _new_machine()
	var title := _make(machine, machine, "title", Recorder, log)
	var day := _make(machine, machine, "day_loop", Recorder, log)
	_make(machine, day, "day_intro", Recorder, log)
	_make(machine, day, "play", Recorder, log)

	await machine.start("title")
	_ok(machine.current_path() == "title",
		"最初の道が '%s' になっている" % machine.current_path())

	log.clear()
	await machine.change("day_loop")
	_ok(machine.current_path() == "day_loop/day_intro",
		"親へ移っても既定の子まで入っていない（%s）" % machine.current_path())
	_ok(log == ["exit:title", "enter:day_loop", "enter:day_intro"],
		"出入りの順が違う: %s" % str(log))

	## 親の名前でも「その中に居る」と言えること。ここが入れ子の値打ち。
	_ok(machine.is_in("day_loop"), "親の名前で中に居ると言えない")
	_ok(machine.is_in("day_intro"), "葉の名前で中に居ると言えない")
	_ok(machine.is_in("day_loop/day_intro"), "道で中に居ると言えない")
	_ok(not machine.is_in("title"), "出たはずの状態にまだ居る")

	## 兄弟へ移るとき、共通の親は出入りしない。
	log.clear()
	await machine.change("play")
	_ok(log == ["exit:day_intro", "enter:play"],
		"共通の親まで出入りしている: %s" % str(log))

	## 同じ場所への移りは何もしない。二重に入り直さない。
	log.clear()
	await machine.change("play")
	_ok(log.is_empty(), "同じ状態へ移って何かしている: %s" % str(log))
	await machine.change("play", {}, true)
	_ok(log == ["exit:play", "enter:play"], "force で入り直せていない: %s" % str(log))

	## 移るときに渡した値は、入った状態が預かる。机の手が掴んだ物をこれで持つ。
	await machine.change("day_intro", {"item": "紙"})
	_ok(machine.leaf().payload.get("item", "") == "紙", "移るときに渡した値を引けない")
	await machine.change("play")
	_ok(machine.leaf().payload.get("item", "") == "", "前の状態の預かりが持ち越されている")

	## 入るのに時間がかかっても、終わるまで `change` は戻らない。
	var slow_log: Array = []
	_make(machine, day, "slow", Slow, slow_log)
	await machine.change("day_loop/slow")
	_ok(slow_log == ["enter-begin:slow", "enter-end:slow"],
		"入り終える前に戻っている: %s" % str(slow_log))

	machine.free()

## await をまたいだ命。出たあとに戻ってきた処理は、自分が過去だと分かる。
func _check_life() -> void:
	var log: Array = []
	var machine := _new_machine()
	_make(machine, machine, "waiting", Lingering, log)
	_make(machine, machine, "next", Recorder, log)

	await machine.start("waiting")
	var state: Node = machine.leaf()
	var token: RefCounted = state.life()
	_ok(token.valid, "入ったのに命が無効")

	await machine.change("next")
	_ok(not token.valid, "出たのに命が有効なまま。古い処理が続いてしまう")
	## 待っていた側が起きて、自分が過去だと気付いている。
	await create_timer(0.3).timeout
	_ok(log.has("woke:false"),
		"出たあとに起きた処理が、自分を活きていると思っている: %s" % str(log))

	## 入り直しても、前の命は無効のまま。
	await machine.change("waiting")
	var second: RefCounted = machine.leaf().life()
	_ok(second != token, "入り直しても同じ命を使い回している")
	_ok(not token.valid, "入り直したら前の命まで有効に戻った")
	_ok(second.valid, "入り直したのに新しい命が無効")

	## 待っている処理を残したまま消すと、起きた先が消えた木を触る。
	await create_timer(0.3).timeout
	machine.free()

## 重ねは下の場面を出さずに乗り、場面が変わるときに必ず閉じる。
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
