#!/bin/sh
# この部品だけを確かめる。
#
# リポジトリ直下に project.godot は置けない。取り込む側が
# addons/gmorn_state へ submodule として入れるため、そこに project.godot が
# あるとGodotが「別のプロジェクト」と見なしてフォルダごと書き出しから外す。
#
# 代わりに、一時の置き場へ最小のプロジェクトを作って、その中へこの部品を写して回す。
set -eu

addon_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
godot_bin=${GODOT_BIN:-$(command -v godot 2>/dev/null || echo /Applications/Godot.app/Contents/MacOS/Godot)}
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

mkdir -p "$work_dir/addons/gmorn_state"
cp "$addon_dir"/*.gd "$addon_dir"/plugin.cfg "$work_dir/addons/gmorn_state/"
cp -R "$addon_dir"/parts "$work_dir/addons/gmorn_state/parts"
cp "$addon_dir/verify.gd" "$work_dir/verify.gd"

cat > "$work_dir/project.godot" <<'PROJECT'
config_version=5

[application]

config/name="GMornState Verify"
config/features=PackedStringArray("4.7")
PROJECT

"$godot_bin" --headless --path "$work_dir" --import >/dev/null 2>&1 || true

# 台本が読めなかったときも Godot は 0 で終える。**通った印を必ず突き合わせる。**
out=$("$godot_bin" --headless --path "$work_dir" --script verify.gd 2>&1)
code=$?
printf '%s\n' "$out"
if [ $code -ne 0 ]; then
  exit $code
fi
case "$out" in
  *"GMornState: 確認できた"*) exit 0 ;;
  *) printf 'NG: 検査が最後まで走っていない\n' >&2; exit 1 ;;
esac
