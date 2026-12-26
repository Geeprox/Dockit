#!/bin/bash
# A read-only local provider. Run once, or run with --watch to refresh it.
set -euo pipefail
DIR="$HOME/Library/Application Support/Dockit/Widgets"
mkdir -p "$DIR"
while true; do
  read -r FREE USED <<< "$(df -Pk "$HOME" | awk 'END {gsub("%","",$5);print int($4/1048576),$5}')"
  FILE="$(mktemp "$DIR/.disk.XXXXXX")"
  printf '{"id":"disk","name":"本机磁盘","value":"%s GiB 可用","progress":%s,"detail":"主目录所在卷已用 %s%%，由 df 提供。"}\n' "$FREE" "$USED" "$USED" > "$FILE"
  mv "$FILE" "$DIR/disk.json"
  [[ "${1:-}" == --watch ]] || break
  sleep 60
done
