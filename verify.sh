#!/bin/sh
# この部品だけを確かめる。
#
# リポジトリ直下に project.godot は置けない。取り込む側が
# addons/gmorn_state へ submodule として入れるため、そこに project.godot が
# あるとGodotが「別のプロジェクト」と見なしてフォルダごと書き出しから外す。
#
# 代わりに、一時の置き場へ最小のプロジェクトを作って、その中へこの部品を写して回す。
set -eu

addon_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
godot_bin=${GODOT_BIN:-/Applications/Godot_4.8.app/Contents/MacOS/Godot}
if [ -z "${GODOT_BIN:-}" ] && [ ! -x "$godot_bin" ]; then
  godot_bin=$(command -v godot || echo /Applications/Godot.app/Contents/MacOS/Godot)
fi
version=$("$godot_bin" --version)
features=$(printf '%s\n' "$version" | cut -d. -f1-2)
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

mkdir -p "$work_dir/addons/gmorn_state"
cp "$addon_dir"/*.gd "$addon_dir"/plugin.cfg "$work_dir/addons/gmorn_state/"
cp -R "$addon_dir"/parts "$work_dir/addons/gmorn_state/parts"
cp "$addon_dir/verify.gd" "$work_dir/verify.gd"

cat > "$work_dir/project.godot" <<PROJECT
config_version=5

[application]

config/name="GMornState Verify"
config/features=PackedStringArray("$features")

[editor_plugins]

enabled=PackedStringArray("res://addons/gmorn_state/plugin.cfg")
PROJECT

import_log="$work_dir/import.log"
if ! "$godot_bin" --headless --path "$work_dir" --import >"$import_log" 2>&1 || grep -q 'ERROR:' "$import_log"; then
  cat "$import_log" >&2
  exit 1
fi

# 台本が読めなかったときも Godot は 0 で終える。**通った印を必ず突き合わせる。**
# 出力はためずにそのまま流す（ためると、落ちたときに何も見えなくなる）。
log="$work_dir/verify.log"
"$godot_bin" --headless --path "$work_dir" --script verify.gd 2>&1 | tee "$log"
# 実行時エラーは `_ok` を通らないので、印だけでは拾えない。
# （`push_error` の "ERROR:" は検査がわざと出すことがあるので見ない）
if grep -q "SCRIPT ERROR" "$log"; then
  printf 'NG: 実行時エラーが出ている\n' >&2
  exit 1
fi
if grep -q "GMornState: 確認できた" "$log"; then
  exit 0
fi
printf 'NG: 検査が最後まで走っていない\n' >&2
exit 1
