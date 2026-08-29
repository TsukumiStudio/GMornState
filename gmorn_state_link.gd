@tool
extends Resource

## 図の上の一本の線＝**許される遷移**。
##
## 線の無い移り方は、機械が拒んで声を上げる。図に描いていない道は通れない、
## を実行時に守らせるのがこの一枚の役目。
##
## **`@tool` を外さない。**図を組む画面がエディタの中からこの資源を読む。

## 出どころの状態名。`*` はどの状態からでも。
@export var from := ""
## 行き先の状態名。
@export var to := ""
## この合図（`fire()` に渡す名前）で移る。
## 空なら合図では移らない——`change()` を許すためだけの線になる。
@export var trigger := ""
## 追加の条件。`set_condition()` で登録した名前。空なら無条件。
@export var condition := ""
## 同じ合図の線が複数あるとき、**小さいほど先に見る**。
@export var priority := 0

func describes(state_name: String) -> bool:
	return from == state_name or from == "*"
