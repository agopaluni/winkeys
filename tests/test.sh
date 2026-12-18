#!/usr/bin/env bash
# Tests for winkeys. Safe to run: everything happens in a throwaway fake home
# folder, and system commands (hidutil, launchctl, karabiner_cli) are only printed.
#   ./tests/test.sh
set -uo pipefail

W="$(cd "$(dirname "$0")/.." && pwd)/winkeys.command"
FAKE=$(mktemp -d -t winkeys-test)
# WINKEYS_FAKE_KEYBOARDS="" means "no separate keyboard connected" unless a test says otherwise.
export HOME=$FAKE WINKEYS_DRY_RUN=1 WINKEYS_SKIP_APP_CHECK=1 WINKEYS_FAKE_KEYBOARDS="" WINKEYS_NO_PROMPT=1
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
HELPER=$HOME/.config/winkeys/apply-swap.sh
KBD=$HOME/.config/winkeys/keyboard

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
check "login item runs the swap helper"             has "$AGENT" "apply-swap.sh"
check "swap helper swaps Ctrl and Cmd"               has "$HELPER" "0x7000000E3"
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

section "Separate keyboard (like a Logitech MX Keys)"
# Two Logitech keyboards and a Logitech mouse, as hidutil and Karabiner see them.
MXKEYS='{"vendor_id":1133,"product_id":45915,"is_keyboard":true,"is_pointing_device":true}'
K780='{"vendor_id":1133,"product_id":45900,"is_keyboard":true}'
export WINKEYS_FAKE_KARABINER_DEVICES='[{"device_identifiers":'$MXKEYS',"product":"MX Keys"},{"device_identifiers":'$K780',"product":"K780"},{"device_identifiers":{"vendor_id":1133,"product_id":45108,"is_keyboard":true,"is_pointing_device":true},"product":"MX Master 3S"},{"device_identifiers":{"is_keyboard":true},"is_built_in_keyboard":true,"is_apple":true,"product":"Apple Internal Keyboard / Trackpad"}]'
KBS=$'0x46d 0xb35b MX Keys\n0x46d 0xb34c K780'
devices() { plutil -extract profiles.0.devices raw -o - "$KCFG" 2>/dev/null || echo 0; }
dev()     { plutil -extract "profiles.0.devices.$1" raw -o - "$KCFG" 2>/dev/null; }
# The user had switched the MX Keys off in Karabiner themselves; undo must bring that back.
plutil -insert profiles.0.devices -json '[{"identifiers":'$MXKEYS',"ignore":true}]' "$KCFG"
OUT=$FAKE/out.txt

WINKEYS_FAKE_KEYBOARDS=$KBS WINKEYS_FAKE_KEY=option "$W" karabiner >"$OUT" 2>&1
check "finds the separate keyboard"                  has "$OUT" "Found a separate keyboard: K780, MX Keys"
check "asks for the key left of the space bar"       has "$OUT" "left of the space bar"
check "Alt key detected: Windows-order keyboard"     test "$(cat "$KBD")" = pc
check "adds a 9th rule that swaps Alt and Windows"   count "$KCFG" '"[winkeys]' 9
check "...only on separate keyboards"                has "$KCFG" '"is_built_in_keyboard": true'
check "...Alt (left_option) becomes ⌘"               has "$KASSET" '"from":{"key_code":"left_option"'
check "karabiner.json is still valid JSON"           json_ok "$KCFG"
check "Karabiner switched on for MX Keys"            test "$(dev 0.ignore)" = false
check "...and for K780 (new entry)"                  test "$(dev 1.ignore)" = false
check "mouse and built-in keyboard left alone"       test "$(devices)" = 2
check "says which keyboards Karabiner now works on"  has "$OUT" "Karabiner now works on: MX Keys, K780"
check "status explains the separate keyboard"        out_has "its Alt key acts as ⌘" "$W" status
WINKEYS_FAKE_KEYBOARDS=$KBS WINKEYS_FAKE_KEY=option "$W" karabiner >/dev/null 2>&1
check "running it again doesn't duplicate anything"  test "$(devices)/$(grep -c '"\[winkeys]' "$KCFG")" = 2/9
"$W" undo >/dev/null 2>&1
check "undo removes the device entry winkeys added"  test "$(devices)" = 1
check "...and puts the user's MX Keys setting back"  test "$(dev 0.ignore)" = true
check "...and forgets the keyboard"                  test ! -f "$KBD"

WINKEYS_FAKE_KEYBOARDS=$KBS WINKEYS_FAKE_KEY=command "$W" karabiner >"$OUT" 2>&1
check "⌘ key detected: keyboard already Mac-order"   test "$(cat "$KBD")" = mac
check "...so no swap rule is added"                  count "$KCFG" '"[winkeys]' 8
WINKEYS_FAKE_KEYBOARDS=$KBS WINKEYS_FAKE_KEY=none "$W" keyboard >"$OUT" 2>&1
check "no key pressed: says how to try again"        has "$OUT" "pick 7"
check "...and keeps the earlier answer"              test "$(cat "$KBD")" = mac
check "'keyboard' with none connected says so"       out_has "No separate keyboard found" "$W" keyboard
"$W" karabiner >"$OUT" 2>&1
check "no separate keyboard: no question asked"      hasnt "$OUT" "Found a separate keyboard"
"$W" undo >/dev/null 2>&1

WINKEYS_FAKE_KEYBOARDS=$KBS WINKEYS_FAKE_KEY=option "$W" swap >"$OUT" 2>&1
check "option 2 also checks the keyboard"            test "$(cat "$KBD")" = pc
check "swap helper is valid bash"                    bash -n "$HELPER"
check "swap helper fixes Windows-order keyboards"    has "$HELPER" "PC_KEYBOARD=1"
check "login item re-checks every 10 seconds"        has "$AGENT" "<integer>10</integer>"
check "login item is still a valid plist"            plutil -lint "$AGENT"

# Run the helper against a stand-in hidutil to see exactly what it would change.
STUB=$FAKE/hidutil LOG=$FAKE/hidutil.log
cat > "$FAKE/list.txt" <<'EOF'
Services:
VendorID ProductID LocationID UsagePage Usage RegistryID  Transport Class                         Product                            UserClass Built-In
0x0      0x0       0x2d       1         6     0x100000c5c FIFO      AppleHIDKeyboardEventDriverV2 Apple Internal Keyboard / Trackpad (null)    1
0x46d    0xb35b    0x0        1         6     0x100001234 Bluetooth AppleHIDKeyboardEventDriverV2 MX Keys                            (null)    0
0x46d    0xb034    0x0        1         6     0x100001240 Bluetooth AppleHIDKeyboardEventDriverV2 MX Master 3S                       (null)    0
0x4c     0x267     0x0        1         6     0x100001250 Bluetooth AppleHIDKeyboardEventDriverV2 Magic Keyboard                     (null)    0
0x16c0   0x27db    0x0        1         6     0x100001260 (null)    AppleHIDKeyboardEventDriverV2 Karabiner DriverKit VirtualHIDKeyboard (null) 0

Devices:
VendorID ProductID LocationID UsagePage Usage RegistryID  Transport Class Product UserClass Built-In
0x46d    0xb35b    0x0        1         6     0x100001200 Bluetooth X     MX Keys (null)    0
EOF
printf '#!/bin/bash\necho "$*" >> "%s"\n[[ $1 == list ]] && cat "%s"\nexit 0\n' "$LOG" "$FAKE/list.txt" > "$STUB"; chmod +x "$STUB"
sed "s#/usr/bin/hidutil#$STUB#g; s#/usr/sbin/sysctl -n kern.boottime#echo boot1#" "$HELPER" > "$FAKE/helper.sh"
bash "$FAKE/helper.sh"
check "helper swaps Ctrl and ⌘ on every keyboard"    has "$LOG" 'property --set {"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":0x7000000E0'
check "...and fixes Alt on the MX Keys only"         count "$LOG" "property --matching" 1
check "...addressed by its vendor and product"       has "$LOG" '"VendorID":0x46d,"ProductID":0xb35b'
: > "$LOG"; bash "$FAKE/helper.sh"
check "helper does nothing if no keyboard changed"   count "$LOG" "property" 0
sed -i '' 's/0x100001234/0x100009999/' "$FAKE/list.txt"; bash "$FAKE/helper.sh"
check "...but re-applies when a keyboard reconnects" count "$LOG" "property --matching" 1

WINKEYS_FAKE_KEYBOARDS=$KBS WINKEYS_FAKE_KEY=command "$W" keyboard >"$OUT" 2>&1
check "pick 7 in option 2 updates the helper"        has "$HELPER" "PC_KEYBOARD=0"
"$W" undo >/dev/null 2>&1
check "undo removes the helper"                      test ! -f "$HELPER"
unset WINKEYS_FAKE_KARABINER_DEVICES

section "Ways of running it"
check "one-liner style: bash <(...)"                 out_has "Nothing set up yet" bash <(cat "$W") status
check "pipe style: cat | bash"                       out_has "Nothing set up yet" bash -c "cat '$W' | bash -s -- status"
check "interactive menu reads a typed answer" \
  out_has "Nothing set up yet" env -u WINKEYS_NO_PROMPT bash -c "(sleep 1; printf '5\n'; sleep 1) | script -q /dev/null '$W'"

printf '\n%s%d passed%s' "$G" "$pass" "$N"
if (( fail )); then printf ', %s%d failed%s\n' "$R" "$fail" "$N"; exit 1; else printf '\n'; fi
