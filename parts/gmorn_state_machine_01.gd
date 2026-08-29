extends "gmorn_state_machine_00.gd"

## 線の引き当て。**線は状態が持つ**（正確には、状態にぶら下げた振る舞いが
## `@export` で持つ）ので、機械は木を辿って集めるだけでよい。
##
## 図の資源は持たない。**シーンの木がそのまま図**なので、
## 「図を直したのに動きが変わらない」も「動きを直したのに図が古い」も起きない。

## 描いていない移り方を拒むか。**シーンを正にするなら入れておく。**
@export var enforce_links := true

# --- 線を集める ---

## その状態から出ている線。振る舞いの並び順のまま返る。
func links_from(state: Node) -> Array[Dictionary]:
	if state == null or not state.has_method("links"):
		return []
	return state.links()

## `from` から `to_name` への線があるか。
func linked(from_state: Node, to_name: String) -> bool:
	for row in links_from(from_state):
		var link: Resource = row["link"]
		if String(link.to) == to_name:
			return true
		## 道で指した線も、末尾の名前で引き当てる。
		if String(link.to).get_file() == to_name:
			return true
	return false

## いま活きているどこかから `to_name` へ行けるか。**線の無い道は通さない。**
func reachable(to_name: String) -> bool:
	if not enforce_links or _chain.is_empty():
		return true
	for state in _chain:
		## **いま居る状態へ入り直すのは移り方ではない。**同じ場面を組み直すときに
		## 二度書く（幕の裏で捨てて建て直す）ので、ここに線を求めると図が汚れる。
		if String(state.name) == to_name:
			return true
		if linked(state, to_name):
			return true
	## 重ねの上から出す線も見る。設定の中の「タイトルへ」がこれ。
	for state in _overlays:
		if linked(state, to_name):
			return true
	return false

## 木の中の全部の線を、出どころつきで返す。検査と図がこれを読む。
func all_links() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	_collect_links(self, found)
	return found

func _collect_links(node: Node, into: Array) -> void:
	for child in node.get_children():
		if not child.has_method("_gmorn_enter"):
			continue
		for row in links_from(child):
			var entry: Dictionary = row.duplicate()
			entry["from"] = child
			into.append(entry)
		_collect_links(child, into)

## 線の行き先が全部あるか。**組む前に見る**——名前の打ち間違いは
## 実行時に「何も起きない」で表れるので、そこまで持ち越さない。
func problems() -> Array[String]:
	var found: Array[String] = []
	for row in all_links():
		var link: Resource = row["link"]
		var from: Node = row["from"]
		var where := "%s の %s" % [String(from.name), String(row["label"])]
		if link.empty():
			found.append("%s が繋がっていない" % where)
			continue
		if not has_state(String(link.to)):
			found.append("%s の行き先 '%s' が無い" % [where, link.to])
	return found
