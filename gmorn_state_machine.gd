extends Node

## 入れ子の状態を束ねる機械。
##
## 子に `GMornState` を並べ、その子にさらに `GMornState` を並べると入れ子になる。
## 活きているのは根から葉までの一本道（`chain`）で、そこへ被せる一時的な画面
## （経典・記録の一覧・設定など）は `open()` / `close()` の重ね（`overlay`）に置く。
##
## 移り変わりは待てる。`await change("play")` は、出る側の片付けと入る側の支度が
## 終わるまで戻らない。中で `await` していない状態なら、その場で戻る。

const STATE := preload("gmorn_state.gd")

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

# --- 移り変わり ---

## 最初の状態へ入る。
func start(path: String, with_payload := {}) -> void:
	await change(path, with_payload)

## 移る。`path` が親なら、その中の既定の子まで一気に入る。
## いまと同じ道になるときは何もしない（`force` を立てると入り直す）。
func change(path: String, with_payload := {}, force := false) -> void:
	_pending = {"path": path, "payload": with_payload, "force": force}
	if _changing:
		## 進行中の移り変わりが、終わり際にこの依頼を拾う。
		return
	_changing = true
	while not _pending.is_empty():
		var request := _pending
		_pending = {}
		await _apply(request)
	_changing = false

## いまの道の上に、抜けずに重ねる。経典・記録の一覧・設定のような一時的な画面。
func open(path: String, with_payload := {}) -> void:
	var state := resolve(path)
	if state == null or _overlays.has(state) or _chain.has(state):
		return
	_overlays.append(state)
	if log_changes:
		print("[GMornState] open %s" % state.state_path())
	overlay_opened.emit(state.state_path())
	await state._gmorn_enter(self, with_payload)

## 重ねを閉じる。名前を省くといちばん上を閉じる。
func close(path := "") -> void:
	if _overlays.is_empty():
		return
	var state: Node = null
	if path.is_empty():
		state = _overlays[-1]
	else:
		for candidate in _overlays:
			if String(candidate.name) == path or candidate.state_path() == path:
				state = candidate
				break
	if state == null:
		return
	_overlays.erase(state)
	if log_changes:
		print("[GMornState] close %s" % state.state_path())
	overlay_closed.emit(state.state_path())
	await state._gmorn_exit()

## 開いている重ねを、上から順に全部閉じる。
func close_all() -> void:
	while not _overlays.is_empty():
		await close()

func _apply(request: Dictionary) -> void:
	var target := resolve(String(request["path"]))
	if target == null:
		return
	var next := _chain_to(target)
	if next.is_empty():
		return
	if not bool(request["force"]) and next == _chain:
		return
	var from := current_path()
	var with_payload: Dictionary = request["payload"]

	## 重ねは下の場面に属するもの。場面が変わる前に必ず閉じる。
	await close_all()

	var shared := 0
	while shared < _chain.size() and shared < next.size() \
			and _chain[shared] == next[shared]:
		shared += 1
	## 入り直しは指した状態から。上に居る親まで巻き添えにしない。
	if bool(request["force"]):
		shared = mini(shared, maxi(next.find(target), 0))
	## 奥から順に出る。**出し終えるまで木を書き換えない**ので、
	## 片付けの途中でも `current_path()` は出ている側を指す。
	for i in range(_chain.size() - 1, shared - 1, -1):
		var leaving: Node = _chain[i]
		await leaving._gmorn_exit()
		_chain.resize(i)
	## 手前から順に入る。入った時点で道に加えるので、
	## `_on_enter` の中から `is_in()` を見ても自分が居る。
	for i in range(shared, next.size()):
		var entering: Node = next[i]
		_chain.append(entering)
		await entering._gmorn_enter(self, with_payload)
		## 中で行き先が変わったら、ここで手を引く。続きは呼び出し元の輪が捌く。
		if not _pending.is_empty():
			break
	var to := current_path()
	if log_changes:
		print("[GMornState] %s -> %s" % [from if not from.is_empty() else "(なし)", to])
	changed.emit(from, to)

## 根からその状態まで、さらに既定の子をたどって葉までを並べる。
func _chain_to(target: Node) -> Array[Node]:
	var upward: Array[Node] = []
	var node: Node = target
	while node != null and node != self:
		if not node.has_method("_gmorn_enter"):
			push_error("GMornState: %s は機械の外にある" % target.name)
			return []
		upward.push_front(node)
		node = node.get_parent()
	if node != self:
		push_error("GMornState: %s は機械の下にない" % target.name)
		return []
	var deepest: Node = target
	var guard := 0
	while guard < 64:
		guard += 1
		var child: Node = deepest._gmorn_initial_child()
		if child == null:
			break
		upward.append(child)
		deepest = child
	return upward

# --- 配る ---

func _process(delta: float) -> void:
	if _changing:
		return
	for state in _chain:
		state._on_tick(delta)
	for state in _overlays:
		state._on_tick(delta)

func _input(event: InputEvent) -> void:
	if _changing:
		return
	for i in range(_overlays.size() - 1, -1, -1):
		if _overlays[i]._on_input(event):
			get_viewport().set_input_as_handled()
			return
	for i in range(_chain.size() - 1, -1, -1):
		if _chain[i]._on_input(event):
			get_viewport().set_input_as_handled()
			return
