@tool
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
## エディタから実行しているとき、見取り図を「状態」ドックへ送るか。
## デバッガが繋がっていないとき（書き出した実行ファイル・画面なしの検査）は何もしない。
@export var debug_broadcast := true

## ドックとやり取りする合図の頭。
const DEBUG_PREFIX := "gmorn_state"
## 何も起きなくてもこの間隔で送り直す。**途中でドックを開いても追いつける。**
const DEBUG_HEARTBEAT := 1.0

var _chain: Array[Node] = []
var _overlays: Array[Node] = []
## 重ねの持ち主。**持ち主が道から抜けたときだけ**その重ねを閉じる。
var _overlay_owners: Dictionary = {}
var _changing := false
var _pending: Dictionary = {}

var _debug_wait := 0.0

func _ready() -> void:
	set_process(handle_tick or debug_active())
	set_process_input(handle_input)
	send_snapshot("start")

# --- 見取り図 ---

## エディタのデバッガが繋がっていて、見取り図を送る設定か。
func debug_active() -> bool:
	return debug_broadcast and not Engine.is_editor_hint() and EngineDebugger.is_active()

## いまの状態を、そのまま送れる形で書き出す。ドックはこれだけを読む。
func state_snapshot() -> Dictionary:
	var rows: Array = []
	_snapshot_rows(self, 0, rows)
	var overlay_rows: Array = []
	for state in _overlays:
		var owner_state: Node = _overlay_owners.get(state, null)
		overlay_rows.append({
			"path": state.state_path(),
			"owner": owner_state.state_path() if owner_state != null else "",
			"payload": readable_payload(state.payload),
		})
	var leaf_state := leaf()
	return {
		"machine": String(get_path()) if is_inside_tree() else String(name),
		"path": current_path(),
		"rows": rows,
		"overlays": overlay_rows,
		"payload": readable_payload(leaf_state.payload) if leaf_state != null else {},
	}

func _snapshot_rows(node: Node, depth: int, into: Array) -> void:
	var deepest := leaf()
	for child in node.get_children():
		if not child.has_method("_gmorn_enter"):
			continue
		into.append({
			"name": String(child.name),
			"depth": depth,
			"active": _chain.has(child),
			"leaf": child == deepest,
			"overlay": _overlays.has(child),
		})
		_snapshot_rows(child, depth + 1, into)

## 預かり値は絵や台本そのものを指していることがある。
## **そのままでは送れない**ので、読める字へ直してから渡す。
func readable_payload(values: Dictionary) -> Dictionary:
	var out := {}
	for key in values:
		var value: Variant = values[key]
		## **捨てられた物へ `is` を使うと、そこで落ちる。**先に型だけを見る。
		if typeof(value) == TYPE_OBJECT:
			if not is_instance_valid(value):
				out[String(key)] = "<捨てられた>"
				continue
			var object := value as Object
			if object is Node:
				out[String(key)] = "<%s>" % (object as Node).name
			else:
				out[String(key)] = "<%s>" % object.get_class()
		else:
			out[String(key)] = str(value)
	return out

## 見取り図を送る。`event` は何が起きたかの一行。
func send_snapshot(event: String) -> void:
	if not debug_active():
		return
	_debug_wait = 0.0
	var snapshot := state_snapshot()
	snapshot["event"] = event
	EngineDebugger.send_message(DEBUG_PREFIX + ":sync", [snapshot])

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
		## **`StringName` のまま比べる。**`String()` へ直すと、毎フレームの問い合わせが
		## そのたびに文字列を作る。ここは一番よく通る道。
		if state.name == path:
			return true
	return false

## 開いている重ねの中に居るか。
func is_open(path := "") -> bool:
	if path.is_empty():
		return not _overlays.is_empty()
	## 名前だけの問い合わせでは道を組み立てない。`state_path()` は根まで遡って
	## 配列を作るので、毎フレーム呼ばれるとそこが効いてくる。
	var by_path := path.contains("/")
	for state in _overlays:
		if state.name == path:
			return true
		if by_path and state.state_path() == path:
			return true
	return false

## 開いている重ねの、いちばん上。無ければ `null`。
func top_overlay() -> Node:
	return _overlays[-1] if not _overlays.is_empty() else null

## 移り変わりの最中か。
func changing() -> bool:
	return _changing
