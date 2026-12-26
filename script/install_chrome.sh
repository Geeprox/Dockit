#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "${1:-}" =~ ^[a-p]{32}$ ]] || { echo "Usage: ./script/install_chrome.sh EXTENSION_ID" >&2; exit 1; }
swift build -c release --product DockitTabs
BIN="$HOME/Library/Application Support/Dockit/DockitTabs"
DIR="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts"
mkdir -p "$(dirname "$BIN")" "$DIR"
install -m 755 "$(swift build -c release --show-bin-path)/DockitTabs" "$BIN"
cat > "$DIR/app.dockit.bridge.json" <<JSON
{"name":"app.dockit.bridge","description":"Dockit tab handoff","type":"stdio","path":"$BIN","allowed_origins":["chrome-extension://$1/"]}
JSON
echo "已安装当前用户的 Dockit Chrome 通信程序。"
