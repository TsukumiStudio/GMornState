@tool
extends Node

## 一つの状態。`GMornStateMachine` の子として置き、名前がそのまま状態の名前になる。
##
## **中身は子ノードの振る舞い（`GMornStateBehaviour`）が持つ。**一つの状態に
## 何枚でも並べられて、上から順に呼ばれる。行き先も振る舞いが `@export` の線で
## 持つので、**この台本を継いで中身を書く必要はない。**
##
##     States (GMornStateMachine)
##     └ play (GMornState)
##       ├ DeskInput (振る舞い)  つまんだ先 → desk_holding
##       └ DayEnd    (振る舞い)  終わったら → day_result
##
## 子に `GMornState` を置くと入れ子になる。親が持つのは「どの場面か」で、
## 子が持つのは「その場面の中でいま何をしているか」。親へ移ると、
## その中の既定の子まで一気に入る。
##
## `await` を挟む処理は、必ず `sleep()` `hold()` か `life()` で自分の生死を確かめる。

const LIFE := preload("gmorn_state_life.gd")

## 子の状態を持つとき、既定で入る子の名前。空なら最初の子。
@export var initial_state := ""
## 図の上の置き場所。**動きには関わらない**（見た目だけ）。
@export var graph_position := Vector2.ZERO

## 入れてくれた機械。`_on_enter` より前に入る。
var machine: Node = null
## `change()` に渡された引き継ぎ。入るたびに置き換わる。
var payload := {}

var _life: RefCounted = null
var _active := false

## いま活きている（入り終えて、まだ出ていない）か。
func active() -> bool:
	return _active

## 待つ前に取る命。起きたら `.valid` を見る。
func life() -> RefCounted:
	return _life

## 状態の名前。ノード名がそのまま名前になる。
func state_name() -> String:
	return name

## 機械の根からの道。`"day_loop/play"` のような形で返る。
func state_path() -> String:
	var parts: Array[String] = []
	var node: Node = self
	while node != null and node != machine:
		parts.push_front(String(node.name))
		node = node.get_parent()
	return "/".join(parts)

## 眠って、起きたときにまだ自分が居るかを返す。
## `if not await sleep(0.5): return` と書く。
func sleep(seconds: float) -> bool:
	var token := _life
	if seconds > 0.0:
		await get_tree().create_timer(seconds).timeout
	else:
		await get_tree().process_frame
	return token != null and token.valid

## 合図を待って、まだ自分が居るかを返す。
## `if not await hold(tween.finished): return` と書く。
func hold(sig: Signal) -> bool:
	var token := _life
	await sig
	return token != null and token.valid

## 一こま待って、まだ自分が居るかを返す。
func frame() -> bool:
	var token := _life
	await get_tree().process_frame
	return token != null and token.valid

# --- 振る舞い ---

## ぶら下がっている振る舞い。**置いた順**に返る。
func behaviours() -> Array[Node]:
	var found: Array[Node] = []
	for child in get_children():
		if child.has_method("_gmorn_behaviour"):
			found.append(child)
	return found

## この状態から出ている線を、書いた振る舞いと欄の名前つきで返す。
## 図はこれを読んで、**一行に一つずつ**出口を並べる。
func links() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for behaviour in behaviours():
		for row in behaviour.links():
			var entry: Dictionary = row.duplicate()
			entry["behaviour"] = behaviour
			found.append(entry)
	return found

# --- 継ぐ側が書く ---

## 入った。`await` してよい。機械は終わるまで待つ。
func _on_enter(_payload: Dictionary) -> void:
	pass

## 出る。`await` してよい。ここへ来た時点で `life()` は既に無効になっている
## （入ったときに始めた処理を、片付けの前に必ず止めるため）。
func _on_exit() -> void:
	pass

## 活きている間、毎こま。親から子の順に呼ばれる。
func _on_tick(_delta: float) -> void:
	pass

## 入力。子から親の順に呼ばれ、`true` を返した時点で止まる。
func _on_input(_event: InputEvent) -> bool:
	return false

# --- 機械から呼ぶ ---

func _gmorn_enter(from_machine: Node, with_payload: Dictionary) -> void:
	machine = from_machine
	payload = with_payload
	_life = LIFE.new()
	_active = true
	await _on_enter(with_payload)
	## **振る舞いは置いた順に、一枚ずつ待つ。**前の一枚が演出を待っている間は
	## 次が始まらない。順番が要る（幕を下ろしてから絵を差し替える）ためで、
	## 待たせたくない処理は `await` を挟まずに書く。
	for behaviour in behaviours():
		behaviour._gmorn_attach(self, from_machine)
		await behaviour._on_state_enter(with_payload)

## 毎こま。自分の `_on_tick` のあと、振る舞いを置いた順に回す。
func _gmorn_tick(delta: float) -> void:
	_on_tick(delta)
	for behaviour in behaviours():
		behaviour._on_state_update(delta)

## 入力。振る舞いを置いた順に配り、`true` が出た時点で止める。
func _gmorn_input(event: InputEvent) -> bool:
	for behaviour in behaviours():
		if behaviour._on_state_input(event):
			return true
	return _on_input(event)

func _gmorn_exit() -> void:
	if _life != null:
		_life.valid = false
	_active = false
	## 片付けは**置いた順の逆**。あとに足したものから畳む。
	var list := behaviours()
	for i in range(list.size() - 1, -1, -1):
		await list[i]._on_state_exit()
	await _on_exit()

## 子を持つとき、既定で入る子。無ければ `null`。
func _gmorn_initial_child() -> Node:
	var children := _gmorn_child_states()
	if children.is_empty():
		return null
	if initial_state.is_empty():
		return children[0]
	for child in children:
		if String(child.name) == initial_state:
			return child
	push_error("GMornState: %s の既定の子 '%s' が無い" % [state_path(), initial_state])
	return children[0]

func _gmorn_child_states() -> Array[Node]:
	var found: Array[Node] = []
	for child in get_children():
		if child.has_method("_gmorn_enter"):
			found.append(child)
	return found
