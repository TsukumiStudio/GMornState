extends "gmorn_state_verify_00.gd"

## 図（`.tres`）から組み立てる道と、合図で線をたどる道。
## 重ね・入力・ドックは継いだ先の `verify.gd` が見る。

const GRAPH := preload("res://addons/gmorn_state/gmorn_state_graph.gd")
const GRAPH_NODE := preload("res://addons/gmorn_state/gmorn_state_node.gd")
const GRAPH_LINK := preload("res://addons/gmorn_state/gmorn_state_link.gd")

func _state(state_name: String, parent := "", initial := "") -> Resource:
	var entry: Resource = GRAPH_NODE.new()
	entry.state_name = state_name
	entry.parent = parent
	entry.initial_child = initial
	return entry

func _link(from: String, to: String, trigger := "", condition := "",
		priority := 0) -> Resource:
	var link: Resource = GRAPH_LINK.new()
	link.from = from
	link.to = to
	link.trigger = trigger
	link.condition = condition
	link.priority = priority
	return link

func _sample_graph() -> Resource:
	var graph: Resource = GRAPH.new()
	var states: Array[Resource] = [
		_state("タイトル"),
		_state("本編", "", "進行中"),
		_state("進行中", "本編"),
		_state("一時停止", "本編"),
		_state("結果"),
	]
	var links: Array[Resource] = [
		_link("タイトル", "本編", "はじめる"),
		_link("進行中", "一時停止", "止める"),
		_link("一時停止", "進行中", "戻す"),
		_link("進行中", "結果", "終わる", "やり切った"),
		_link("*", "タイトル", "投げる"),
	]
	graph.states = states
	graph.links = links
	graph.entry = "タイトル"
	return graph

func _graph_machine(graph: Resource) -> Node:
	var machine: Node = MACHINE.new()
	machine.name = "Machine"
	machine.graph = graph
	return machine

## 図のとおりに入れ子が組まれ、合図が線をたどること。
func _check_graph() -> void:
	var graph := _sample_graph()
	_ok(graph.problems().is_empty(), "筋の通った図を通らないと言う: %s"
		% str(graph.problems()))

	var machine := _graph_machine(graph)
	root.add_child(machine)
	await process_frame
	_ok(machine.current_path() == "タイトル",
		"始まりの状態へ入っていない（%s）" % machine.current_path())
	_ok(machine.get_node_or_null("本編/進行中") != null,
		"図のとおりの入れ子が組まれていない")

	var moved: bool = await machine.fire("はじめる")
	_ok(moved and machine.current_path() == "本編/進行中",
		"合図で線をたどれない（%s）" % machine.current_path())

	moved = await machine.fire("知らない合図")
	_ok(not moved and machine.current_path() == "本編/進行中",
		"線の無い合図で移った（%s）" % machine.current_path())

	## 奥の状態の線が先。手前の親に同じ合図があっても、内側が受ける。
	moved = await machine.fire("止める")
	_ok(moved and machine.current_path() == "本編/一時停止",
		"奥の状態の線を拾えない（%s）" % machine.current_path())
	moved = await machine.fire("戻す")
	_ok(moved and machine.current_path() == "本編/進行中", "戻る線をたどれない")

	## 条件つきの線。**預けた判定が偽のあいだは移らない。**
	## **GDScript の無名関数は作った時点の値を写し取る。**
	## あとから変える値は、入れ物ごと渡す。
	var done := {"yes": false}
	machine.bind_condition("やり切った", func() -> bool: return bool(done["yes"]))
	moved = await machine.fire("終わる")
	_ok(not moved and machine.current_path() == "本編/進行中",
		"条件が偽なのに移った（%s）" % machine.current_path())
	done["yes"] = true
	moved = await machine.fire("終わる")
	_ok(moved and machine.current_path() == "結果",
		"条件が真になっても移らない（%s）" % machine.current_path())

	## どこからでも移れる線は、いちばん最後に見る。
	moved = await machine.fire("投げる")
	_ok(moved and machine.current_path() == "タイトル",
		"どこからでもの線をたどれない（%s）" % machine.current_path())

	## **図に線の無い移り方は拒む。**ここでわざと ERROR が一つ出る。
	print("（次の ERROR は、線の無い移り方を拒めることの確認）")
	await machine.change("結果")
	_ok(machine.current_path() == "タイトル",
		"線の無い移り方が通ってしまう（%s）" % machine.current_path())

	## **いま居る状態へ入り直すのは移り方ではない。**場面を組み直すとき、
	## 幕の裏で捨てて建て直すために同じ名前を二度書く。
	## ここに線を求めると、図が自分への線だらけになって読めなくなる。
	await machine.fire("はじめる")
	var reentered := {"count": 0}
	machine.changed.connect(func(_from: String, _to: String) -> void:
		reentered["count"] += 1)
	## 「本編」へ入る線は「タイトル」からしか無い。それでも**いま本編に居る**ので通る。
	await machine.change("本編", {}, true)
	_ok(reentered["count"] == 1 and machine.current_path() == "本編/進行中",
		"線が無くても、いま居る状態へは入り直せるはず（%d回・%s）"
		% [reentered["count"], machine.current_path()])

	machine.free()

## 中身の要る状態は、先にノードを置いておけば図がそれを使う。
## **資源からはシーンのノードを指せない**ので、この二段が繋ぎ目になる。
func _check_graph_adoption() -> void:
	var log: Array = []
	var graph: Resource = GRAPH.new()
	var states: Array[Resource] = [_state("本編", "", "進行中"), _state("進行中", "本編")]
	graph.states = states
	graph.entry = "本編"
	var machine := _graph_machine(graph)
	var main := _make(machine, machine, "本編", Recorder, log)
	_make(machine, main, "進行中", Recorder, log)
	root.add_child(machine)
	await process_frame

	_ok(log.slice(0, 2) == ["enter:本編", "enter:進行中"],
		"手で置いた状態が使われていない: %s" % str(log))
	_ok(machine.get_node("本編").get_child_count() == 1,
		"同じ名前の状態が二つ作られている（%d）"
			% machine.get_node("本編").get_child_count())
	_ok(not machine.get_node("本編").has_meta("gmorn_from_graph"),
		"手で置いた状態に図の印が付いている")

	machine.free()

## 名前の打ち間違いは、組む前に言う。実行時の「何も起きない」まで持ち越さない。
func _check_graph_problems() -> void:
	var graph: Resource = GRAPH.new()
	var states: Array[Resource] = [_state("本編"), _state("本編"),
		_state("迷子", "無い親")]
	var links: Array[Resource] = [_link("本編", "無い先", "行く")]
	graph.states = states
	graph.links = links
	graph.entry = "居ない"
	var problems: Array = graph.problems()
	var joined := "\n".join(problems)
	_ok(joined.contains("迷子 の親 '無い親' が無い"), "無い親を見逃す: %s" % joined)
	_ok(joined.contains("名前が重なっている"), "名前の重なりを見逃す: %s" % joined)
	_ok(joined.contains("行き先 '無い先' が無い"), "無い行き先を見逃す: %s" % joined)
	_ok(joined.contains("始まりの状態 '居ない' が無い"), "無い始まりを見逃す: %s" % joined)
