@tool
extends VBoxContainer

## エディタの「状態」ドック。実行中のゲームの見取り図をそのまま映す。
##
## 中身は `GMornStateMachine.state_snapshot()` が作った辞書だけ。
## ここでは絵の作り方しか持たないので、状態の決まりが増えても手を入れずに済む。

const ACTIVE_MARK := "●"
const OVERLAY_MARK := "▣"

var _path_label: Label = null
var _event_label: Label = null
var _tree: Tree = null
var _machine := ""
var _running := false

func _init() -> void:
	name = "状態"
	add_theme_constant_override("separation", 4)

func _ready() -> void:
	custom_minimum_size = Vector2(240, 240)
	_path_label = Label.new()
	_path_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_path_label.add_theme_font_size_override("font_size", 15)
	add_child(_path_label)
	_event_label = Label.new()
	_event_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_event_label)
	_tree = Tree.new()
	_tree.hide_root = true
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.allow_reselect = true
	add_child(_tree)
	set_running(false)

## ゲームが動いているか。止まったら最後の姿を薄く残す。
func set_running(value: bool) -> void:
	_running = value
	if _tree == null:
		return
	_tree.modulate.a = 1.0 if value else 0.5
	if not value:
		_event_label.text = "止まっている（最後の姿）" if _tree.get_root() != null \
			else ""
	if _tree.get_root() == null:
		_path_label.text = "エディタから実行すると、ここに状態が出る"

## 見取り図を受け取って描き直す。呼ばれるのはデバッガの合図が来たときだけ。
func show_snapshot(snapshot: Dictionary) -> void:
	_machine = String(snapshot.get("machine", ""))
	_running = true
	_tree.modulate.a = 1.0
	var path := String(snapshot.get("path", ""))
	_path_label.text = path if not path.is_empty() else "（まだ始まっていない）"
	var event := String(snapshot.get("event", ""))
	_event_label.text = "%s   %s" % [_machine, event] if not event.is_empty() else _machine
	_rebuild(snapshot)

func _accent() -> Color:
	if has_theme_color("accent_color", "Editor"):
		return get_theme_color("accent_color", "Editor")
	return Color(0.4, 0.7, 1.0)

func _dim() -> Color:
	if has_theme_color("font_disabled_color", "Editor"):
		return get_theme_color("font_disabled_color", "Editor")
	return Color(1, 1, 1, 0.5)

func _rebuild(snapshot: Dictionary) -> void:
	## 開いている枝を覚えてから作り直す。**畳んだところが毎回開き直すと読めない。**
	var collapsed := _collapsed_sections()
	_tree.clear()
	var root := _tree.create_item()
	_build_states(root, snapshot.get("rows", []) as Array, collapsed)
	_build_overlays(root, snapshot.get("overlays", []) as Array, collapsed)
	_build_payload(root, snapshot.get("payload", {}) as Dictionary, collapsed)

func _collapsed_sections() -> Dictionary:
	var out := {}
	var root := _tree.get_root()
	if root == null:
		return out
	var item := root.get_first_child()
	while item != null:
		out[item.get_text(0)] = item.collapsed
		item = item.get_next()
	return out

func _section(root: TreeItem, title: String, collapsed: Dictionary) -> TreeItem:
	var item := _tree.create_item(root)
	item.set_text(0, title)
	item.set_custom_color(0, _dim())
	item.collapsed = bool(collapsed.get(title, false))
	return item

## 状態の木。活きている道だけを強調し、いちばん奥に印を付ける。
func _build_states(root: TreeItem, rows: Array, collapsed: Dictionary) -> void:
	var section := _section(root, "状態", collapsed)
	## 深さごとの親を覚えて、届いた順にぶら下げる。
	var parents: Dictionary = {-1: section}
	for row_v in rows:
		var row := row_v as Dictionary
		var depth := int(row.get("depth", 0))
		var parent: TreeItem = parents.get(depth - 1, section)
		var item := _tree.create_item(parent)
		var label := String(row.get("name", ""))
		if bool(row.get("leaf", false)):
			label = "%s %s" % [ACTIVE_MARK, label]
		elif bool(row.get("overlay", false)):
			label = "%s %s" % [OVERLAY_MARK, label]
		item.set_text(0, label)
		if bool(row.get("active", false)) or bool(row.get("overlay", false)):
			item.set_custom_color(0, _accent())
		else:
			item.set_custom_color(0, _dim())
		parents[depth] = item

## 開いている重ねと、その持ち主。持ち主が空なら手で閉じるまで残るもの。
func _build_overlays(root: TreeItem, overlays: Array, collapsed: Dictionary) -> void:
	var section := _section(root, "重ね", collapsed)
	if overlays.is_empty():
		var empty := _tree.create_item(section)
		empty.set_text(0, "（なし）")
		empty.set_custom_color(0, _dim())
		return
	for overlay_v in overlays:
		var overlay := overlay_v as Dictionary
		var item := _tree.create_item(section)
		var owner_path := String(overlay.get("owner", ""))
		item.set_text(0, "%s %s" % [OVERLAY_MARK, String(overlay.get("path", ""))])
		item.set_custom_color(0, _accent())
		if not owner_path.is_empty():
			var owner_item := _tree.create_item(item)
			owner_item.set_text(0, "持ち主: %s" % owner_path)
			owner_item.set_custom_color(0, _dim())
		_add_payload_rows(item, overlay.get("payload", {}) as Dictionary)

## いちばん奥の状態が預かっている値。
func _build_payload(root: TreeItem, payload: Dictionary, collapsed: Dictionary) -> void:
	var section := _section(root, "預かり", collapsed)
	if payload.is_empty():
		var empty := _tree.create_item(section)
		empty.set_text(0, "（なし）")
		empty.set_custom_color(0, _dim())
		return
	_add_payload_rows(section, payload)

func _add_payload_rows(parent: TreeItem, payload: Dictionary) -> void:
	for key in payload:
		var item := _tree.create_item(parent)
		item.set_text(0, "%s = %s" % [String(key), String(payload[key])])
