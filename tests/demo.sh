#!/usr/bin/env bash
# Try the winkeys menu without changing anything on this Mac.
# Uses a throwaway fake home folder and only prints system commands.
#   ./tests/demo.sh
W="$(cd "$(dirname "$0")/.." && pwd)/winkeys.command"
FAKE=$(mktemp -d -t winkeys-demo)
trap 'rm -rf "$FAKE"' EXIT
export HOME=$FAKE WINKEYS_DRY_RUN=1 WINKEYS_SKIP_APP_CHECK=1
mkdir -p "$FAKE/.config/karabiner"
echo '{"profiles":[{"name":"Default profile","selected":true}]}' > "$FAKE/.config/karabiner/karabiner.json"

echo $'\e[2m'"DEMO: nothing here touches your real keyboard settings. Choose q to leave."$'\e[0m'
while true; do
  "$W" || true
  read -r -p $'\n\e[2mPress Return to show the menu again, or type q to quit: \e[0m' again
  [[ $again == q* ]] && break
done
