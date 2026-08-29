@tool
extends Resource

## **`@tool` が要る。**図を組む画面がエディタの中からこの資源を読む。

## 図の上の一つの状態。**名前がそのまま状態の名前**になる。
##
## 実行時はこの一枚から `GMornState` のノードが作られる。
## 図と実物を別々に持たないので、線を引き替えた覚えがないのに動きが違う、が起きない。
##
## **`@tool` を外さない。**図を組む画面がエディタの中からこの資源を読む。

## 状態の名前。同じ親の下で重ならないようにする。
@export var state_name := ""
## 親の状態の名前。空なら根の直下。
@export var parent := ""
## 子を持つとき、既定で入る子の名前。空なら最初の子。
@export var initial_child := ""
## 図の上の置き場所。**実行には使わない**（見た目だけ）。
@export var graph_position := Vector2.ZERO
## この状態に持たせる台本（`gmorn_state.gd` を継いだもの）。空なら素の状態。
@export_file("*.gd") var script_path := ""

## 機械の根からの道。親をたどって組む。
func path_in(graph: Resource) -> String:
	var parts: Array[String] = [state_name]
	var at := parent
	var guard := 0
	while not at.is_empty() and guard < 64:
		guard += 1
		parts.push_front(at)
		var up: Resource = graph.node_of(at)
		at = String(up.parent) if up != null else ""
	return "/".join(parts)
