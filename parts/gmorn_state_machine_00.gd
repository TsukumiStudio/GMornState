extends Node

## 入れ子の状態を束ねる機械。
##
## 子に `GMornState` を並べ、その子にさらに `GMornState` を並べると入れ子になる。
## 活きているのは根から葉までの一本道（`chain`）で、そこへ被せる一時的な画面
## （経典・記録の一覧・設定など）は `open()` / `close()` の重ね（`overlay`）に置く。
##
## 移り変わりは待てる。`await change("play")` は、出る側の片付けと入る側の支度が
## 終わるまで戻らない。中で `await` していない状態なら、その場で戻る。

const STATE := preload("../gmorn_state.gd")

## 道が変わった。`from` `to` は `"day_loop/play"` の形。
signal changed(from: String, to: String)
## 重ねが開いた／閉じた。
signal overlay_opened(path: String)
signal overlay_closed(path: String)

## `_input` を受け取り、活きている状態へ配るか。
## 既定は切。取り込む側の `_input` と取り合いになるため、使うときだけ入れる。
@export var handle_input := false
## 毎こま `_on_tick` を配るか。
@export var handle_tick := true
## 移り変わりを標準出力へ出すか。追いかけるときだけ入れる。
@export var log_changes := false

var _chain: Array[Node] = []
var _overlays: Array[Node] = []
## 重ねの持ち主。**持ち主が道から抜けたときだけ**その重ねを閉じる。
var _overlay_owners: Dictionary = {}
var _changing := false
var _pending: Dictionary = {}

func _ready() -> void:
	set_process(handle_tick)
	set_process_input(handle_input)

# --- 組み立て ---

## 状態を作って足す。`parent` は機械の根からの道。空なら機械の直下。
## 台本を持たせたいときは、返ってきたノードへ `set_script()` する。
func add_state(state_name: String, parent := "") -> Node:
	var host: Node = self if parent.is_empty() else resolve(parent)
	if host == null:
		push_error("GMornState: 親 '%s' が無いので %s を足せない" % [parent, state_name])
		return null
	var node := Node.new()
	node.set_script(STATE)
	node.name = state_name
	host.add_child(node)
	return node

## 道か名前からノードを引く。
## `"day_loop/play"` のように `/` で区切れば根からの道。
## `"play"` のような名前だけなら、木全体から一つだけ見つかることを求める。
func resolve(path: String) -> Node:
	if path.is_empty():
		return null
	if path.contains("/"):
		var node: Node = self
		for part in path.split("/", false):
			var next: Node = null
			for child in node.get_children():
				if child.has_method("_gmorn_enter") and String(child.name) == part:
					next = child
					break
			if next == null:
				push_error("GMornState: 道 '%s' の '%s' が無い" % [path, part])
				return null
			node = next
		return node
	var found: Array[Node] = []
	_collect(self, path, found)
	if found.is_empty():
		push_error("GMornState: 状態 '%s' が無い" % path)
		return null
	if found.size() > 1:
		push_error("GMornState: 状態 '%s' が %d 個ある。道で指す必要がある"
			% [path, found.size()])
	return found[0]

func has_state(path: String) -> bool:
	if path.is_empty():
		return false
	if path.contains("/"):
		var node: Node = self
		for part in path.split("/", false):
			var next: Node = null
			for child in node.get_children():
				if child.has_method("_gmorn_enter") and String(child.name) == part:
					next = child
					break
			if next == null:
				return false
			node = next
		return true
	var found: Array[Node] = []
	_collect(self, path, found)
	return not found.is_empty()

func _collect(node: Node, wanted: String, into: Array[Node]) -> void:
	for child in node.get_children():
		if not child.has_method("_gmorn_enter"):
			continue
		if String(child.name) == wanted:
			into.append(child)
		_collect(child, wanted, into)

# --- いまどこか ---

## 根から葉までの道。まだ始めていなければ空。
func current_path() -> String:
	var parts: Array[String] = []
	for state in _chain:
		parts.append(String(state.name))
	return "/".join(parts)

## いちばん奥の状態。まだ始めていなければ `null`。
func leaf() -> Node:
	return _chain[-1] if not _chain.is_empty() else null

## いちばん奥の状態の名前。まだ始めていなければ空。
func leaf_name() -> String:
	var node := leaf()
	return String(node.name) if node != null else ""

## その状態の中に居るか。**親の名前でも真になる**ところが要で、
## `is_in("day_loop")` は導入・仕事場・終業のどこに居ても真。
## `/` を含む道を渡せば、その道で始まっているかを見る。
func is_in(path: String) -> bool:
	if path.is_empty():
		return false
	if path.contains("/"):
		return (current_path() + "/").begins_with(path.rstrip("/") + "/")
	for state in _chain:
		if String(state.name) == path:
			return true
	return false

## 開いている重ねの中に居るか。
func is_open(path := "") -> bool:
	if path.is_empty():
		return not _overlays.is_empty()
	for state in _overlays:
		if String(state.name) == path or state.state_path() == path:
			return true
	return false

## 開いている重ねの、いちばん上。無ければ `null`。
func top_overlay() -> Node:
	return _overlays[-1] if not _overlays.is_empty() else null

## 移り変わりの最中か。
func changing() -> bool:
	return _changing
