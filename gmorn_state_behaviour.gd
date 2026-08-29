@tool
extends Node

## 状態にぶら下げる振る舞い。**状態ノードの子として並べる。**
##
## 一つの状態に何枚でも足せて、上から順に呼ばれる。「入ったら経典を出す」
## 「押されたら次へ」のような一つの役目ごとに一枚にすると、状態が読める。
##
## 継ぐ側が書くのは四つだけ。
##
##     func _on_state_enter(payload: Dictionary) -> void
##     func _on_state_update(delta: float) -> void
##     func _on_state_exit() -> void
##     func _on_state_input(event: InputEvent) -> bool
##
## 行き先は `@export var 次へ: Resource` に線を差して `go(次へ)` と書く。
## **状態の名前をコードへ書かない。**
##
##     @export var 次へ: Resource    ## GMornStateLink を差す
##     func _on_state_enter(_payload: Dictionary) -> void:
##         if not await sleep(1.0): return
##         go(次へ)

const LINK := preload("gmorn_state_link.gd")

## ぶら下がっている状態。`_on_state_enter` より前に入る。
var state: Node = null
## 状態を束ねている機械。
var machine: Node = null

## この台本が振る舞いであることの目印。状態はこれで子を見分ける。
func _gmorn_behaviour() -> bool:
	return true

# --- 状態から借りるもの ---

## いま活きているか。
func active() -> bool:
	return state != null and state.active()

## 待つ前に取る命。起きたら `.valid` を見る。
func life() -> RefCounted:
	return state.life() if state != null else null

## `change()` に渡された引き継ぎ。
func payload() -> Dictionary:
	return state.payload if state != null else {}

## 眠って、起きたときにまだ自分が居るかを返す。
func sleep(seconds: float) -> bool:
	return await state.sleep(seconds) if state != null else false

## 合図を待って、まだ自分が居るかを返す。
func hold(sig: Signal) -> bool:
	return await state.hold(sig) if state != null else false

## 一こま待って、まだ自分が居るかを返す。
func frame() -> bool:
	return await state.frame() if state != null else false

# --- 移る ---

## 線をたどる。**繋いでいない線は声を上げる**——図の繋ぎ忘れは、
## 実行時に「何も起きない」で表れるので、そこで黙らせない。
func go(link: Resource, with_payload := {}) -> void:
	if link == null or link.empty():
		push_error("GMornState: %s の線が繋がっていない" % _where())
		return
	if machine == null:
		return
	await machine.change(String(link.to), with_payload)

## 図の上に並べる線を、書いた欄の名前つきで返す。
## **並びは書いた順**。図はこの順に一行ずつ出口を置く。
func links() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for prop in get_property_list():
		if int(prop["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE == 0:
			continue
		if int(prop["type"]) != TYPE_OBJECT:
			continue
		var value: Variant = get(String(prop["name"]))
		if value == null or not (value is Resource):
			continue
		if (value as Resource).get_script() != LINK:
			continue
		var link := value as Resource
		var shown := String(link.label)
		found.append({
			"field": String(prop["name"]),
			"label": shown if not shown.is_empty() else String(prop["name"]),
			"link": link,
		})
	return found

func _where() -> String:
	if state == null:
		return String(name)
	return "%s/%s" % [state.state_path(), name]

# --- 継ぐ側が書く ---

## 入った。`await` してよい。状態はここが終わるまで待つ。
func _on_state_enter(_payload: Dictionary) -> void:
	pass

## 活きている間、毎こま。
func _on_state_update(_delta: float) -> void:
	pass

## 出る。ここへ来た時点で `life()` は無効になっている。
func _on_state_exit() -> void:
	pass

## 入力。`true` を返した時点で、後ろの振る舞いへは渡らない。
func _on_state_input(_event: InputEvent) -> bool:
	return false

# --- 状態から呼ぶ ---

func _gmorn_attach(to_state: Node, to_machine: Node) -> void:
	state = to_state
	machine = to_machine
