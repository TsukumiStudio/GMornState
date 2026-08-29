extends "gmorn_state_verify_00.gd"

## 振る舞いと線。**中身は状態の子が持ち、行き先は書いた欄が持つ。**
## 重ね・入力・図を組む画面は継いだ先が見る。

## 振る舞いは置いた順に呼ばれ、片付けは逆順。状態自身の `_on_enter` が先。
func _check_behaviour() -> void:
	var log: Array = []
	var machine := _new_machine()
	var play := _make(machine, machine, "play", Recorder, log)
	_make(machine, machine, "title", Recorder, log)
	_wire(play, Wire, "一枚目", log)
	_wire(play, Wire, "二枚目", log)

	await machine.start("play")
	_ok(log == ["enter:play", "b-enter:一枚目", "b-enter:二枚目"],
		"入りの順が違う: %s" % str(log))

	log.clear()
	machine._process(0.1)
	_ok(log == ["tick:play", "b-update:一枚目", "b-update:二枚目"],
		"毎こまの順が違う: %s" % str(log))

	log.clear()
	await machine.change("title")
	_ok(log.slice(0, 3) == ["b-exit:二枚目", "b-exit:一枚目", "exit:play"],
		"片付けが逆順になっていない: %s" % str(log))

	machine.free()

## 入力は置いた順。`true` を返した振る舞いより後ろへは渡らない。
func _check_behaviour_input() -> void:
	var log: Array = []
	var machine := _new_machine()
	var play := _make(machine, machine, "play", Recorder, log)
	_wire(play, Biter, "食う", log)
	_wire(play, Wire, "その後ろ", log)
	machine.handle_input = true
	await machine.start("play")

	log.clear()
	machine._input(InputEventKey.new())
	_ok(log == ["b-input:食う"], "食った先へ入力が漏れている: %s" % str(log))

	machine.free()

## 線は**書いた欄の順**に、欄の名前つきで並ぶ。図はこの順に出口を置く。
func _check_links() -> void:
	var log: Array = []
	var machine := _new_machine()
	var play := _make(machine, machine, "play", Recorder, log)
	_make(machine, machine, "title", Recorder, log)
	_make(machine, machine, "ending", Recorder, log)
	var fork: Node = _wire(play, Fork, "分かれ道", log)
	var ahead: Resource = LINK.new()
	ahead.to = "ending"
	var back: Resource = LINK.new()
	back.to = "title"
	back.label = "やめる"
	fork.進む = ahead
	fork.戻る = back

	var rows: Array = play.links()
	_ok(rows.size() == 2, "線の数が違う（%d）" % rows.size())
	_ok(String(rows[0]["field"]) == "進む" and String(rows[1]["field"]) == "戻る",
		"線が書いた順に並んでいない: %s" % str(rows))
	_ok(String(rows[0]["label"]) == "進む", "呼び名が無いとき欄の名前にならない")
	_ok(String(rows[1]["label"]) == "やめる", "付けた呼び名が使われていない")

	## `go()` はその線の行き先へ移る。**状態の名前をコードへ書かない。**
	await machine.start("play")
	await fork.go(back)
	_ok(machine.current_path() == "title", "線をたどれない（%s）" % machine.current_path())

	machine.free()

## 繋いでいない線は、黙って何もしないのではなく声を上げる。
func _check_loose_link() -> void:
	var log: Array = []
	var machine := _new_machine()
	var play := _make(machine, machine, "play", Recorder, log)
	_make(machine, machine, "title", Recorder, log)
	var wire: Node = _wire(play, Wire, "宙ぶらりん", log)
	wire.次へ = LINK.new()
	await machine.start("play")

	print("（次の ERROR は、繋いでいない線を拒めることの確認）")
	await wire.go(wire.次へ)
	_ok(machine.current_path() == "play",
		"繋いでいない線で移ってしまう（%s）" % machine.current_path())

	var problems: Array = machine.problems()
	_ok("\n".join(problems).contains("繋がっていない"),
		"繋ぎ忘れを見逃す: %s" % str(problems))

	machine.free()

## 行き先の打ち間違いは、走らせる前に言う。
func _check_problems() -> void:
	var log: Array = []
	var machine := _new_machine()
	var play := _make(machine, machine, "play", Recorder, log)
	_wire(play, Wire, "打ち間違い", log, "そんな状態は無い")

	var joined := "\n".join(machine.problems())
	_ok(joined.contains("行き先 'そんな状態は無い' が無い"),
		"無い行き先を見逃す: %s" % joined)

	machine.free()

## **描いていない移り方は通さない。**図を絵ではなく契約にする。
func _check_enforce() -> void:
	var log: Array = []
	var machine := _new_machine()
	machine.enforce_links = true
	var title := _make(machine, machine, "title", Recorder, log)
	var day := _make(machine, machine, "day_loop", Recorder, log)
	_make(machine, day, "day_intro", Recorder, log)
	_make(machine, machine, "ending", Recorder, log)
	_wire(title, Wire, "はじめる", log, "day_loop")

	await machine.start("title")
	_ok(machine.current_path() == "title", "始まりへ入れない（%s）" % machine.current_path())

	await machine.change("day_loop")
	_ok(machine.current_path() == "day_loop/day_intro",
		"引いた線をたどれない（%s）" % machine.current_path())

	print("（次の ERROR は、線の無い移り方を拒めることの確認）")
	await machine.change("ending")
	_ok(machine.current_path() == "day_loop/day_intro",
		"線の無い移り方が通ってしまう（%s）" % machine.current_path())

	## **いま居る状態へ入り直すのは移り方ではない。**場面を組み直すとき、
	## 幕の裏で捨てて建て直すために同じ名前を二度書く。
	## ここに線を求めると、図が自分への線だらけになって読めなくなる。
	var reentered := {"count": 0}
	machine.changed.connect(func(_from: String, _to: String) -> void:
		reentered["count"] += 1)
	await machine.change("day_loop", {}, true)
	_ok(reentered["count"] == 1 and machine.current_path() == "day_loop/day_intro",
		"線が無くても、いま居る状態へは入り直せるはず（%d回・%s）"
		% [reentered["count"], machine.current_path()])

	machine.free()
