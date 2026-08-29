@tool
extends "parts/gmorn_state_machine_01.gd"

## 移り変わりと、活きている状態への配り。
## いまどこかは `parts/gmorn_state_machine_00.gd`、
## 線の引き当ては `parts/gmorn_state_machine_01.gd` が持つ。

## `_ready` で `initial_state`（無ければ最初の子）へ自分から入るか。
@export var auto_start := true
## 始まりの状態の名前。空なら最初の子。
@export var initial_state := ""

func _ready() -> void:
	super()
	if Engine.is_editor_hint() or not auto_start:
		return
	var entry := initial_state
	if entry.is_empty():
		for child in get_children():
			if child.has_method("_gmorn_enter"):
				entry = String(child.name)
				break
	if not entry.is_empty():
		await start(entry)

# --- 移り変わり ---

## 最初の状態へ入る。
func start(path: String, with_payload := {}) -> void:
	await change(path, with_payload)

## 線をたどる。振る舞いの `go()` はここへ来る。
func go(link: Resource, with_payload := {}) -> void:
	if link == null or link.empty():
		push_error("GMornState: 繋がっていない線をたどろうとした")
		return
	await change(String(link.to), with_payload)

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
##
## `owner` にその重ねが属する状態の名前を渡すと、**その状態から出たときに自動で閉じる**。
## 省いたときは自動では閉じない。どの段に属するかを機械は決められないので、
## 「場面が変わったら閉じる」を暗黙にはしない——机の手のような細かい移り変わりでも
## 道は変わるため、勝手に閉じると演出中や会話まで巻き添えで消える。
func open(path: String, with_payload := {}, owner := "") -> void:
	var state := resolve(path)
	if state == null or _overlays.has(state) or _chain.has(state):
		return
	_overlays.append(state)
	if owner.is_empty():
		_overlay_owners.erase(state)
	else:
		var owner_state := resolve(owner)
		if owner_state == null:
			push_error("GMornState: 重ね '%s' の持ち主 '%s' が無い" % [path, owner])
		else:
			_overlay_owners[state] = owner_state
	if log_changes:
		print("[GMornState] open %s" % state.state_path())
	overlay_opened.emit(state.state_path())
	await state._gmorn_enter(self, with_payload)
	send_snapshot("重ね %s を開いた" % state.state_path())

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
	_overlay_owners.erase(state)
	if log_changes:
		print("[GMornState] close %s" % state.state_path())
	overlay_closed.emit(state.state_path())
	await state._gmorn_exit()
	send_snapshot("重ね %s を閉じた" % state.state_path())

## 開いている重ねを、上から順に全部閉じる。
func close_all() -> void:
	while not _overlays.is_empty():
		await close()

## 出ていく状態を持ち主にしている重ねを、上から順に閉じる。
func _close_owned_by(leaving: Array[Node]) -> void:
	if leaving.is_empty() or _overlay_owners.is_empty():
		return
	for i in range(_overlays.size() - 1, -1, -1):
		if i >= _overlays.size():
			continue
		var state: Node = _overlays[i]
		if leaving.has(_overlay_owners.get(state, null)):
			await close(state.state_path())

func _apply(request: Dictionary) -> void:
	var target := resolve(String(request["path"]))
	if target == null:
		return
	## **描いていない移り方は通さない。**線の無い道を通れるなら、
	## 図は絵でしかなくなる（実態とずれても誰も気付かない）。
	if not reachable(String(target.name)):
		push_error("GMornState: 図に %s → %s の線が無い"
			% [current_path() if not current_path().is_empty() else "(なし)", target.name])
		return
	var next := _chain_to(target)
	if next.is_empty():
		return
	if not bool(request["force"]) and next == _chain:
		return
	var from := current_path()
	var with_payload: Dictionary = request["payload"]

	var shared := 0
	while shared < _chain.size() and shared < next.size() \
			and _chain[shared] == next[shared]:
		shared += 1
	## 入り直しは指した状態から。上に居る親まで巻き添えにしない。
	if bool(request["force"]):
		shared = mini(shared, maxi(next.find(target), 0))
	## 出ていく状態に属する重ねを、場面を捨てる前に閉じる。
	## 残しておくと、透明なのに押せない場所ができる。
	await _close_owned_by(_chain.slice(shared))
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
	send_snapshot("%s → %s" % [from if not from.is_empty() else "(なし)", to])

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
	if debug_active():
		_debug_wait += delta
		if _debug_wait >= DEBUG_HEARTBEAT:
			send_snapshot("")
	if not handle_tick:
		return
	for state in _chain:
		state._gmorn_tick(delta)
	for state in _overlays:
		state._gmorn_tick(delta)

func _input(event: InputEvent) -> void:
	if _changing:
		return
	for i in range(_overlays.size() - 1, -1, -1):
		if _overlays[i]._gmorn_input(event):
			get_viewport().set_input_as_handled()
			return
	for i in range(_chain.size() - 1, -1, -1):
		if _chain[i]._gmorn_input(event):
			get_viewport().set_input_as_handled()
			return
