extends SceneTree

## 検査の土台と、入れ子の出入り・`await` をまたいだ命。
## 重ね・入力・見取り図は継いだ先の `verify.gd` が見る。

const MACHINE := preload("res://addons/gmorn_state/gmorn_state_machine.gd")
const STATE := preload("res://addons/gmorn_state/gmorn_state.gd")
const VIEWER := preload("res://addons/gmorn_state/gmorn_state_viewer.gd")
const BEHAVIOUR := preload("res://addons/gmorn_state/gmorn_state_behaviour.gd")
const LINK := preload("res://addons/gmorn_state/gmorn_state_link.gd")
const KINDS := preload("gmorn_state_verify_kinds.gd")
const Recorder := KINDS.Recorder
const Slow := KINDS.Slow
const Lingering := KINDS.Lingering
const Eater := KINDS.Eater
const Wire := KINDS.Wire
const Fork := KINDS.Fork
const Biter := KINDS.Biter

var _failed := false
## 動いた件数。**途中で実行時エラーが出て検査ごと消えていないか**を突き合わせる。
var _done := 0

## `assert` は失敗しても走り続け、終了の値も 0 のまま。それでは検査台が
## 「通った」と嘘をつく。**自分で数え、一つでも駄目なら 1 で終える。**
func _ok(condition: bool, message: String) -> void:
	_done += 1
	if condition:
		return
	_failed = true
	printerr("NG: %s" % message)

func _make(machine: Node, parent: Node, state_name: String, script: GDScript,
		sink: Array) -> Node:
	var node: Node = script.new()
	node.name = state_name
	node.sink = sink
	if "tag" in node:
		node.tag = state_name
	parent.add_child(node)
	return node

## 検査用の機械。**線の守りは切っておく**——入れ子や重ねを見る検査は
## 配線の話ではないので、そこへ線を書かせると読めなくなる。
## 守り自体は `_check_enforce` が専門に見る。
func _new_machine() -> Node:
	var machine: Node = MACHINE.new()
	machine.name = "Machine"
	machine.auto_start = false
	machine.enforce_links = false
	root.add_child(machine)
	return machine

## 状態へ振る舞いを一枚ぶら下げる。`to` を渡すとその行き先の線も差す。
func _wire(state: Node, script: GDScript, behaviour_name: String,
		sink: Array, to := "") -> Node:
	var node: Node = script.new()
	node.name = behaviour_name
	if "sink" in node:
		node.sink = sink
	if "tag" in node:
		node.tag = behaviour_name
	if not to.is_empty() and "次へ" in node:
		var link: Resource = LINK.new()
		link.to = to
		node.次へ = link
	state.add_child(node)
	return node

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
