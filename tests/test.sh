#!/usr/bin/env bash
# Tests for winkeys. Safe to run: everything happens in a throwaway fake home
# folder, and system commands (hidutil, launchctl, karabiner_cli) are only printed.
#   ./tests/test.sh
set -uo pipefail

W="$(cd "$(dirname "$0")/.." && pwd)/winkeys.command"
FAKE=$(mktemp -d -t winkeys-test)
export HOME=$FAKE WINKEYS_DRY_RUN=1 WINKEYS_SKIP_APP_CHECK=1
trap 'rm -rf "$FAKE"' EXIT

pass=0 fail=0
G=$'\e[32m' R=$'\e[31m' B=$'\e[1m' D=$'\e[2m' N=$'\e[0m'
check() { # check "description" command...
  if "${@:2}" >/dev/null 2>&1; then printf '  %s✓%s %s\n' "$G" "$N" "$1"; pass=$((pass+1))
  else printf '  %s✗ %s%s\n' "$R" "$1" "$N"; fail=$((fail+1)); fi
}
section() { printf '\n%s%s%s\n' "$B" "$1" "$N"; }
has()     { grep -qF -- "$2" "$1"; }
hasnt()   { ! grep -qF -- "$2" "$1" 2>/dev/null; }
count()   { [[ $(grep -oF -- "$2" "$1" | wc -l | tr -d ' ') == "$3" ]]; }
json_ok() { plutil -convert xml1 -o /dev/null "$1"; }
out_has() { local o; o=$("${@:2}" 2>&1); [[ $o == *"$1"* ]]; }

KCFG=$HOME/.config/karabiner/karabiner.json
KASSET=$HOME/.config/karabiner/assets/complex_modifications/winkeys-windows-shortcuts.json
KEYB=$HOME/Library/KeyBindings/DefaultKeyBinding.dict
AGENT=$HOME/Library/LaunchAgents/com.winkeys.modifier-swap.plist

printf '%swinkeys tests%s %s(fake home: %s)%s\n' "$B" "$N" "$D" "$FAKE" "$N"

# Pretend the user already has Karabiner with a rule of their own, and a
# custom key-binding file. winkeys must never lose either.
mkdir -p "$(dirname "$KCFG")" "$(dirname "$KEYB")"
echo '{"profiles":[{"name":"Default profile","selected":true,"complex_modifications":{"rules":[{"description":"my caps lock rule","manipulators":[]}]}}]}' > "$KCFG"
echo '{ "^w" = deleteWordBackward:; }' > "$KEYB"

section "Basics"
check "script has no syntax errors"                 bash -n "$W"
check "help works"                                   out_has "winkeys.command undo" "$W" --help
check "status with nothing set up"                   out_has "Nothing set up yet" "$W" status
check "switching before setup asks to set up first"  out_has "Pick option 1 or 2 first" "$W" mac

section "Option 1: Karabiner"
"$W" karabiner >/dev/null 2>&1
check "rule file is valid JSON"                      json_ok "$KASSET"
check "karabiner.json is still valid JSON"           json_ok "$KCFG"
check "all 8 winkeys rules were turned on"           count "$KCFG" '"[winkeys]' 8
check "the user's own rule was kept"                 has "$KCFG" "my caps lock rule"
check "a backup of karabiner.json was made"          test -f "$KCFG.winkeys-backup"
check "Ctrl+C is mapped to Cmd+C"                    has "$KCFG" '"key_code": "c"'
check "terminals are excluded"                       has "$KCFG" 'com\\.apple\\.Terminal'
check "Ctrl+Option+Cmd+W toggle rule exists"         has "$KCFG" 'switches between Windows and Mac'
"$W" karabiner >/dev/null 2>&1
check "running it twice doesn't duplicate rules"     count "$KCFG" '"[winkeys]' 8
check "'mac' sets the Karabiner switch to Mac"       out_has '"winkeys_mac_mode":1' "$W" mac
check "'windows' sets it back to Windows"            out_has '"winkeys_mac_mode":0' "$W" windows
check "status reports Karabiner mode"                out_has "Karabiner mode is set up" "$W" status

section "Option 2: no-install swap"
"$W" swap >/dev/null 2>&1
check "picking option 2 removes the Karabiner rules" hasnt "$KCFG" '"[winkeys]'
check "...but keeps the user's own rule"             has "$KCFG" "my caps lock rule"
check "login item is a valid plist"                  plutil -lint "$AGENT"
check "login item swaps Ctrl and Cmd"                has "$AGENT" "0x7000000E3"
check "key-binding file is valid"                    plutil -lint "$KEYB"
check "Home goes to start of line"                   has "$KEYB" "moveToBeginningOfLine:"
check "the user's old key bindings were backed up"   has "$KEYB.winkeys-backup" '"^w"'
check "status reports Windows shortcuts on"          out_has "Windows shortcuts are on" "$W" status

section "Switching between Windows and Mac (option 2)"
"$W" mac >/dev/null 2>&1
check "'mac' removes the login item"                 test ! -f "$AGENT"
check "'mac' restores the user's key bindings"       has "$KEYB" '"^w"'
check "status says Mac shortcuts are on"             out_has "Mac shortcuts are on right now" "$W" status
"$W" toggle >/dev/null 2>&1
check "'toggle' brings Windows shortcuts back"       test -f "$AGENT"
check "...including Home/End"                        has "$KEYB" "moveToBeginningOfLine:"

section "Undo"
"$W" undo >/dev/null 2>&1
check "login item is gone"                           test ! -f "$AGENT"
check "user's original key bindings are back"        has "$KEYB" '"^w"'
check "no winkeys rules left in Karabiner"           hasnt "$KCFG" '"[winkeys]'
check "user's Karabiner rule survived everything"    has "$KCFG" "my caps lock rule"
check "status is back to nothing set up"             out_has "Nothing set up yet" "$W" status

section "Ways of running it"
check "one-liner style: bash <(...)"                 out_has "Nothing set up yet" bash <(cat "$W") status
check "pipe style: cat | bash"                       out_has "Nothing set up yet" bash -c "cat '$W' | bash -s -- status"
check "interactive menu reads a typed answer" \
  out_has "Nothing set up yet" bash -c "(sleep 1; printf '5\n'; sleep 1) | script -q /dev/null '$W'"

printf '\n%s%d passed%s' "$G" "$pass" "$N"
if (( fail )); then printf ', %s%d failed%s\n' "$R" "$fail" "$N"; exit 1; else printf '\n'; fi
