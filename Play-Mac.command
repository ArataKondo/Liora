#!/bin/sh
cd "$(dirname "$0")" || exit 1
GODOT_BIN=""
for candidate in \
  "$HOME/Documents/Codex/2026-12-29/new-chat/work/Godot.app/Contents/MacOS/Godot" \
  "../work/Godot.app/Contents/MacOS/Godot" \
  "/Applications/Godot.app/Contents/MacOS/Godot" \
  "$HOME/Downloads/Godot.app/Contents/MacOS/Godot" \
  "./Godot.app/Contents/MacOS/Godot"
do
  if [ -x "$candidate" ]; then
    GODOT_BIN="$candidate"
    break
  fi
done
if [ -z "$GODOT_BIN" ]; then
  echo "Godot.app が見つかりませんでした。"
  exit 1
fi
if [ ! -f .godot/global_script_class_cache.cfg ]; then
  "$GODOT_BIN" --headless --path "$PWD" --import || exit 1
fi
exec "$GODOT_BIN" --path "$PWD" "$@"
