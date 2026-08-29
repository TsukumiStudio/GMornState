extends "gmorn_state_machine_00.gd"

## 図から状態を組み立てる係と、線の引き当て。
##
## **図（`.tres`）は形と線だけを持つ。**中身の要る状態は、機械の子へ同じ名前の
## ノードを置いておけばそれが使われる——そのノードの台本には
## `@export var 対象: Button` が書け、ノードピッカーも改名の追従も効く。
## 資源からはシーンの中のノードを指せないので、この二段にしてある。

const STATE_SCRIPT := preload("../gmorn_state.gd")

## 状態の図。差すと `_ready` でこのとおりの入れ子が組まれる。
@export var graph: Resource
## 図に線の無い移り方を拒むか。**図を正にするなら入れておく。**
@export var enforce_graph := true
## 図の始まりの状態へ、`_ready` で自分から入るか。
@export var auto_start := true

var _conditions: Dictionary = {}

# --- 線の条件 ---

## 線の条件に使う判定を名前で預ける。図には名前だけを書く。
## 資源からゲームの中身は見えないので、繋ぎ目はここになる。
func bind_condition(condition_name: String, test: Callable) -> void:
	_conditions[condition_name] = test

func condition_ok(condition_name: String) -> bool:
	if condition_name.is_empty():
		return true
	if not _conditions.has(condition_name):
		push_error("GMornState: 条件 '%s' が預けられていない" % condition_name)
		return false
	return bool((_conditions[condition_name] as Callable).call())

# --- 図から組み立てる ---

## 図のとおりに子を並べる。
## **同じ名前の子が既に置いてあれば、それを使う。**手で置いたノードは触らない。
func build_from_graph() -> void:
	if graph == null:
		return
	var problems: Array = graph.problems()
	if not problems.is_empty():
		for problem in problems:
			push_error("GMornState: 図が通らない — %s" % problem)
		return
	_build_children("", self)

func _build_children(parent_name: String, host: Node) -> void:
	for entry in graph.children_of(parent_name):
		var state_name := String(entry.state_name)
		var node := _adopt_or_create(host, state_name, String(entry.script_path))
		if node == null:
			continue
		node.initial_state = String(entry.initial_child)
		_build_children(state_name, node)

func _adopt_or_create(host: Node, state_name: String, script_path: String) -> Node:
	var existing := host.get_node_or_null(NodePath(state_name))
	if existing != null and existing.has_method("_gmorn_enter"):
		## 手で置いた中身つきの状態。**そのまま使う。**
		return existing
	var script: GDScript = STATE_SCRIPT
	if not script_path.is_empty():
		if not ResourceLoader.exists(script_path):
			push_error("GMornState: %s の台本 '%s' が無い" % [state_name, script_path])
			return null
		script = load(script_path) as GDScript
	var node := Node.new()
	node.set_script(script)
	node.name = state_name
	## 図から作ったものだけに印を付ける。組み直しで手置きの分を巻き込まない。
	node.set_meta("gmorn_from_graph", true)
	host.add_child(node)
	return node

# --- 線を引き当てる ---

## その合図で `from_name` から出ていける線。優先の小さいものから見る。
func match_link(from_name: String, trigger: String) -> Resource:
	if graph == null:
		return null
	for link in graph.links_from(from_name):
		if String(link.from) != from_name or String(link.trigger) != trigger:
			continue
		if not condition_ok(String(link.condition)):
			continue
		return link
	return null

## `from` から `to` への線が図にあるか。
func linked(from_name: String, to_name: String) -> bool:
	for link in graph.links_from(from_name):
		if String(link.to) == to_name:
			return true
	return false

## いま活きているどこかから `to` へ行けるか。**線の無い道は通さない。**
func reachable(to_name: String) -> bool:
	if graph == null or not enforce_graph or _chain.is_empty():
		return true
	for state in _chain:
		## **いま居る状態へ入り直すのは移り方ではない。**同じ場面を組み直すときに
		## 二度書く（幕の裏で捨てて建て直す）ので、ここに線を求めると図が汚れる。
		if String(state.name) == to_name:
			return true
		if linked(String(state.name), to_name):
			return true
	return linked("*", to_name)
