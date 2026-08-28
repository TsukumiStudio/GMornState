# GMornState

## 概要

入れ子の状態でゲーム全体を組むGodotアドオン。

タイトル・本編・結果のような大きな区切りと、その中の細かい区切りを、同じ形の入れ子で書く。区切りが変わるまで待てて、`await` をまたいだあとに「自分はまだ居るか」を必ず確かめられる。

## 動作環境

- Godot 4.x（4.7で確認）

## 何ができるか

- **入れ子で書ける**。`本編` の中に `開始前` `進行中` `結果` を置ける。`is_in("本編")` はその三つのどこに居ても真になるので、「本編の間だけ効く」処理を一箇所で書ける。兄弟へ移るとき、共通の親は出入りしない。
- **移り変わりを待てる**。`await change("結果")` は、出る側の片付けと入る側の支度が終わるまで戻らない。中で `await` していない状態なら、その場で戻る。
- **await をまたいで自分の生死が分かる**。`if not await sleep(0.5): return` と書ける。`await` から目覚めたときに別の状態へ移っていれば `false` が返る。これが無いと、消したはずの絵を古い処理がもう一度出す。同じ状態へ入り直した場合も、前の処理は自分が過去だと分かる。
- **一時的な画面を重ねられる**。設定やポーズのように、下の場面を抜けずに上へ乗せる。持ち主の状態を渡しておけば、そこから出たときに自動で閉じる。閉じ忘れると、透明なのに押せない場所が残る。
- **入力を配れる**。奥の状態から手前へ、重ねが先。受け取った状態が `true` を返した時点で止まる。
- **状態が値を預かる**。「つまんでいる物」「一覧の役目」のような、その状態でしか意味を持たない値を `payload` に置ける。状態から出れば一緒に消えるので、次の操作へ古い値が残らない。

## 使い方

### 1. 取り込む

アドオン一式をリポジトリ直下へ置いてある。取り込む側の `addons/gmorn_state` へそのまま submodule として足せる。

```
git submodule add https://github.com/TsukumiStudio/GMornState.git addons/gmorn_state
```

Godotのエディタで「プロジェクト設定 → プラグイン」から `GMornState` を有効にする。「ノードを追加」に `GMornStateMachine` と `GMornState` が出るようになる。

**リポジトリ直下に `project.godot` は置かない。** 置くとGodotがそこを別のプロジェクトと見なし、**そのフォルダを丸ごとスキャンから外す**。submoduleとして取り込んだ場合、エディタでは動くのに書き出した実行ファイルにだけアドオンが入らない。

### 2. 状態を並べる

`GMornStateMachine` の子に `GMornState` を並べる。**ノード名がそのまま状態の名前**になり、子を持たせると入れ子になる。

```
Machine (GMornStateMachine)
├── タイトル
├── 本編
│   ├── 開始前
│   ├── 進行中
│   └── 結果
└── 設定
```

親へ移ると、その中の既定の子まで一気に入る。既定の子は最初の子で、`initial_state` に名前を書けば変えられる。

台本の要らない状態は、コードから並べてもよい。

```gdscript
machine.add_state("本編")
machine.add_state("進行中", "本編")
await machine.start("タイトル")
```

### 3. 状態を書く

`GMornState` を継いで、`_on_enter` `_on_exit` `_on_tick` `_on_input` だけを書く。

```gdscript
extends "res://addons/gmorn_state/gmorn_state.gd"

var _残機 := 3

func _on_enter(_payload: Dictionary) -> void:
	_残機 = 3
	%開始表示.show()
	## 一秒見せてから始める。**その間に別の場面へ移ったらここで引き返す。**
	if not await sleep(1.0):
		return
	%開始表示.hide()

func _on_exit() -> void:
	%開始表示.hide()

func _on_tick(delta: float) -> void:
	_経過 += delta

func _on_input(event: InputEvent) -> bool:
	if event.is_action_pressed("ui_cancel"):
		await machine.open("設定")
		return true
	return false
```

`await` を挟む処理では、必ず自分の生死を確かめる。用意してあるのは三つ。

| 書き方 | 意味 |
|---|---|
| `if not await sleep(0.5): return` | 待って、まだ自分が居るなら続ける |
| `if not await hold(tween.finished): return` | 合図を待って、まだ自分が居るなら続ける |
| `var l := life()` … `if not l.valid: return` | 自前で待つとき、待つ前に命を取っておく |

### 4. 移る

```gdscript
await machine.change("進行中")          # 移る
await machine.change("進行中", {"武器": "剣"})  # 値を預ける（`payload` で引ける）
await machine.change("本編")            # 親を指すと既定の子まで入る
await machine.change("進行中", {}, true) # 同じ場所へ入り直す
machine.is_in("本編")                   # 親の名前でも真
machine.current_path()                  # "本編/進行中"
```

### 5. 重ねる

下の場面を抜けずに、上へ乗せる。

```gdscript
await machine.open("設定")                      # 本編は活きたまま
await machine.open("一覧", {"役目": "読込"})       # 重ねにも値を預けられる
await machine.open("ポーズ", {}, "本編")          # 本編から出たら自動で閉じる
machine.is_open("設定")
machine.resolve("一覧").payload["役目"]         # → "読込"
await machine.close()                          # いちばん上を閉じる
await machine.close_all()                      # 全部閉じる
```

第三引数の**持ち主**を渡した重ねだけが、その状態から出たときに自動で閉じる。持ち主を省いた重ねは、`close()` を呼ぶまで残る。

**「場面が変わったら閉じる」を暗黙にはしない。** どの段が「場面」かは機械には決められず、`本編/進行中` から `本編/一時停止` のような細かい移り変わりでも道は変わる。そこで一律に閉じると、いま出しているポーズ画面や演出中の印まで巻き添えで消え、目には原因の見えない不具合になる。

預けた値は**その状態が活きている間だけ**のもの。閉じて開き直すと空に戻るので、
「閉じ忘れた前回の設定が次に残る」ということが起きない。

### 6. 入力と毎こま

機械の `handle_input` を入れると `_input` を受け取り、活きている状態へ奥から手前の順に配る。**既定は切**——取り込む側が自前の `_input` を持っている間は取り合いになるため、使うときだけ入れる。`handle_tick` は既定で入っていて、毎こま `_on_tick` を親から子の順に配る。

追いかけたいときは `log_changes` を入れると、移り変わりが標準出力に出る。

### 7. 状態を見る

エディタで `GMornState` を有効にすると、右側へ**「状態」ドック**が出る。エディタから実行しているあいだ、そこに動いているゲームの状態がそのまま映る。

```
day_loop/play/desk_holding
/root/Main/States   day_loop/play/desk_idle → day_loop/play/desk_holding
▾ 状態
  ▾ 本編
      開始前
    ● 進行中
    ▣ ポーズ
▾ 重ね
  ▣ ポーズ
      持ち主: 本編
▾ 預かり
    item = <体温計>
```

- 活きている道だけが色付きで出る。いちばん奥の状態には `●`、開いている重ねには `▣`
- 重ねは持ち主と預かり値も並ぶ。**「閉じ忘れた重ねが入力を食っている」がその場で分かる**
- 畳んだ節・選んだ行・スクロールは描き直しても残る。**木の形が変わらないかぎり行は作り直さず、印と色だけを書き換える**（作り直すと、見ている場所が毎回いちばん上へ飛ぶ）
- 同じ中身が届いたときは木へ触らない（打ち直しはたいてい同じものが来る）
- 実行を止めても最後の姿は薄く残る——落ちた瞬間にどこに居たかが要る

見取り図はデバッガの通り道で送っている（`EngineDebugger.send_message`）ので、**エディタから実行したときにしか流れない**。書き出した実行ファイルでは何もせず、速さにも響かない。切りたいときは機械の `debug_broadcast` を外す。

### 8. 確かめる

```
./verify.sh
```

出入りの順、`await` をまたいだ生死、重ね、入力の配り先を画面なしで回す。一つでも駄目なら 1 で終わる。

## ライセンス

UNLICENSE（パブリックドメイン）。
