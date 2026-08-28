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
## 木の形の指紋（名前と深さ）。**形が変わらないかぎり作り直さない。**
var _shape := ""
var _state_items: Array[TreeItem] = []
var _states_section: TreeItem = null
var _overlays_section: TreeItem = null
var _payload_section: TreeItem = null
## 直前に描いた中身の指紋。同じものが来たら触らない（打ち直しはたいてい同じ）。
var _drawn := 0
## 実際に木へ触った回数。**同じ中身では増えない**ことを検査が見る。
var redraws := 0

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
		_event_label.text = "止まっている（最後の姿）" if _states_section != null \
			else ""
	if _states_section == null:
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
	## 中身が同じなら木へ触らない。**触ると選んだ行もスクロールも飛ぶ。**
	var drawn := [snapshot.get("path", ""), snapshot.get("rows", []),
		snapshot.get("overlays", []), snapshot.get("payload", {})].hash()
	if drawn == _drawn and _states_section != null:
		return
	_drawn = drawn
	_redraw(snapshot)

func _accent() -> Color:
	if has_theme_color("accent_color", "Editor"):
		return get_theme_color("accent_color", "Editor")
	return Color(0.4, 0.7, 1.0)

func _dim() -> Color:
	if has_theme_color("font_disabled_color", "Editor"):
		return get_theme_color("font_disabled_color", "Editor")
	return Color(1, 1, 1, 0.5)

func _redraw(snapshot: Dictionary) -> void:
	redraws += 1
	var rows: Array = snapshot.get("rows", []) as Array
	if _states_section == null:
		_build_sections()
	_apply_states(rows)
	_fill_overlays(snapshot.get("overlays", []) as Array)
	_fill_payload(snapshot.get("payload", {}) as Dictionary)

func _build_sections() -> void:
	_tree.clear()
	var root := _tree.create_item()
	_states_section = _tree.create_item(root)
	_states_section.set_text(0, "状態")
	_states_section.set_custom_color(0, _dim())
	_overlays_section = _tree.create_item(root)
	_overlays_section.set_text(0, "重ね")
	_overlays_section.set_custom_color(0, _dim())
	_payload_section = _tree.create_item(root)
	_payload_section.set_text(0, "預かり")
	_payload_section.set_custom_color(0, _dim())
	_shape = ""

## 木の形の指紋。名前と深さが同じなら、行はそのまま使い回す。
func _shape_of(rows: Array) -> String:
	var parts: Array[String] = []
	for row_v in rows:
		var row := row_v as Dictionary
		parts.append("%d:%s" % [int(row.get("depth", 0)), String(row.get("name", ""))])
	return "|".join(parts)

## 状態の木。**形が同じなら色と印だけ書き換える**ので、
## 選んだ行・スクロール・畳んだ節がそのまま残る。
func _apply_states(rows: Array) -> void:
	var shape := _shape_of(rows)
	if shape != _shape:
		_clear_children(_states_section)
		_state_items.clear()
		var parents: Dictionary = {-1: _states_section}
		for row_v in rows:
			var row := row_v as Dictionary
			var depth := int(row.get("depth", 0))
			var parent: TreeItem = parents.get(depth - 1, _states_section)
			var item := _tree.create_item(parent)
			parents[depth] = item
			_state_items.append(item)
		_shape = shape
	for index in range(mini(rows.size(), _state_items.size())):
		var row := rows[index] as Dictionary
		var item := _state_items[index]
		var label := String(row.get("name", ""))
		if bool(row.get("leaf", false)):
			label = "%s %s" % [ACTIVE_MARK, label]
		elif bool(row.get("overlay", false)):
			label = "%s %s" % [OVERLAY_MARK, label]
		item.set_text(0, label)
		item.set_custom_color(0, _accent() if bool(row.get("active", false))
			or bool(row.get("overlay", false)) else _dim())

## 開いている重ねと、その持ち主。持ち主が空なら手で閉じるまで残るもの。
func _fill_overlays(overlays: Array) -> void:
	_clear_children(_overlays_section)
	if overlays.is_empty():
		_empty_row(_overlays_section)
		return
	for overlay_v in overlays:
		var overlay := overlay_v as Dictionary
		var item := _tree.create_item(_overlays_section)
		item.set_text(0, "%s %s" % [OVERLAY_MARK, String(overlay.get("path", ""))])
		item.set_custom_color(0, _accent())
		var owner_path := String(overlay.get("owner", ""))
		if not owner_path.is_empty():
			var owner_item := _tree.create_item(item)
			owner_item.set_text(0, "持ち主: %s" % owner_path)
			owner_item.set_custom_color(0, _dim())
		_add_payload_rows(item, overlay.get("payload", {}) as Dictionary)

## いちばん奥の状態が預かっている値。
func _fill_payload(payload: Dictionary) -> void:
	_clear_children(_payload_section)
	if payload.is_empty():
		_empty_row(_payload_section)
		return
	_add_payload_rows(_payload_section, payload)

func _empty_row(parent: TreeItem) -> void:
	var item := _tree.create_item(parent)
	item.set_text(0, "（なし）")
	item.set_custom_color(0, _dim())

func _clear_children(parent: TreeItem) -> void:
	var child := parent.get_first_child()
	while child != null:
		var next := child.get_next()
		child.free()
		child = next

func _add_payload_rows(parent: TreeItem, payload: Dictionary) -> void:
	for key in payload:
		var item := _tree.create_item(parent)
		item.set_text(0, "%s = %s" % [String(key), String(payload[key])])
