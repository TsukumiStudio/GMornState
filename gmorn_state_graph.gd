@tool
extends Resource

## 状態の図。状態と線をまとめて一枚の資源に持つ。
##
## `GMornStateMachine` の `graph` へ差すと、実行時にこのとおりの入れ子が組まれ、
## `fire()` の合図はここに描いた線だけをたどる。
##
## **`@tool` を外さない。**図を組む画面はエディタの中からこの資源の関数を呼ぶ。
## 外すとエディタでは置き換えの器しか作られず、値は読めるのに `children_of()` が
## 無い扱いになって、**状態が一つも並ばない**（画面は空、出力にだけ error が出る）。

const NODE := preload("gmorn_state_node.gd")
const LINK := preload("gmorn_state_link.gd")

@export var states: Array[Resource] = []
@export var links: Array[Resource] = []
## 始まりの状態の名前。空なら根の直下の最初の状態。
@export var entry := ""

func node_of(state_name: String) -> Resource:
	for state in states:
		if String(state.state_name) == state_name:
			return state
	return null

## その親の直下にある状態を、並べた順のまま返す。
func children_of(parent: String) -> Array[Resource]:
	var out: Array[Resource] = []
	for state in states:
		if String(state.parent) == parent:
			out.append(state)
	return out

## その状態から出ている線。**優先の小さい順**に返す。
func links_from(state_name: String) -> Array[Resource]:
	var out: Array[Resource] = []
	for link in links:
		if link.describes(state_name):
			out.append(link)
	out.sort_custom(func(a: Resource, b: Resource) -> bool:
		return int(a.priority) < int(b.priority))
	return out

## 最初に入る状態。指していなければ根の直下の最初。
func entry_state() -> String:
	if not entry.is_empty():
		return entry
	var roots := children_of("")
	return String(roots[0].state_name) if not roots.is_empty() else ""

## 図として筋が通っているか。**組む前に見る**——名前の打ち間違いは
## 実行時に「何も起きない」で表れるので、そこまで持ち越さない。
func problems() -> Array[String]:
	var found: Array[String] = []
	var seen := {}
	for state in states:
		var full := String(state.path_in(self))
		if seen.has(full):
			found.append("状態の名前が重なっている: %s" % full)
		seen[full] = true
		if not String(state.parent).is_empty() and node_of(String(state.parent)) == null:
			found.append("%s の親 '%s' が無い" % [state.state_name, state.parent])
		var initial := String(state.initial_child)
		if not initial.is_empty() and node_of(initial) == null:
			found.append("%s の既定の子 '%s' が無い" % [state.state_name, initial])
	for link in links:
		if String(link.from) != "*" and node_of(String(link.from)) == null:
			found.append("線の出どころ '%s' が無い" % link.from)
		if node_of(String(link.to)) == null:
			found.append("線の行き先 '%s' が無い" % link.to)
	if not entry.is_empty() and node_of(entry) == null:
		found.append("始まりの状態 '%s' が無い" % entry)
	return found
