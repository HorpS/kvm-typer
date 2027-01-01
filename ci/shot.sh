[ "$GITHUB_ACTIONS" = true ] || exit 1
mkdir -p shots t z; swiftc -swift-version 5 ci/drive.swift -o t/drive; swiftc ci/win.swift -o t/win; swiftc ci/dark.swift -o t/dark
ls "/System/Library/Desktop Pictures" | head -40; defaults read com.apple.universalaccess reduceTransparency; defaults write com.apple.universalaccess reduceTransparency -bool false
ditto -x -k macos/KVM-Typer-macOS.zip z
DB="/Library/Application Support/com.apple.TCC/TCC.db"
sudo sqlite3 "$DB" "CREATE TEMP TABLE t AS SELECT * FROM access WHERE service='kTCCServiceAccessibility' LIMIT 1; UPDATE t SET client='local.kvmtyper', client_type=0, csreq=NULL, auth_value=2; INSERT OR REPLACE INTO access SELECT * FROM t;"; sudo pkill tccd; sleep 1
printf 'ip addr add 10.0.0.5/24 dev eth0\nsystemctl restart NetworkManager.service\nip route add default via 10.0.0.1\nping -c1 example.com\n' | pbcopy
n=0; find "/System/Library/Desktop Pictures" -maxdepth 1 -name '*.heic' -o -maxdepth 1 -name '*.jpg' | head -4 > t/walls; sed 's/^/wall: /' t/walls
t/dark "$(head -1 t/walls)"; open "z/KVM Typer.app"; sleep 8; t/drive press Paste; sleep 2
while read -r w; do n=$((n+1)); t/dark "$w"; sleep 3; t/win; screencapture -x shots/full-$n.png; screencapture -x -o -l "$(t/win | cut -d' ' -f1)" shots/win-$n.png; done < t/walls; true
