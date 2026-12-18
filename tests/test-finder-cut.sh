#!/usr/bin/env bash
# Tests for finder-cut, alone and together with winkeys. Safe to run: uses a
# throwaway fake home folder and only prints system commands.
#   ./tests/test-finder-cut.sh
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
F="$ROOT/finder-cut.command" W="$ROOT/winkeys.command"
FAKE=$(mktemp -d -t finder-cut-test)
export HOME=$FAKE WINKEYS_DRY_RUN=1 WINKEYS_SKIP_APP_CHECK=1 WINKEYS_FAKE_KEYBOARDS="" WINKEYS_NO_PROMPT=1  # no separate keyboard
trap 'rm -rf "$FAKE"' EXIT

pass=0 fail=0
G=$'\e[32m' R=$'\e[31m' B=$'\e[1m' D=$'\e[2m' N=$'\e[0m'
check() {
  if "${@:2}" >/dev/null 2>&1; then printf '  %s✓%s %s\n' "$G" "$N" "$1"; pass=$((pass+1))
  else printf '  %s✗ %s%s\n' "$R" "$1" "$N"; fail=$((fail+1)); fi
}
section() { printf '\n%s%s%s\n' "$B" "$1" "$N"; }
has()     { grep -qF -- "$2" "$1"; }
hasnt()   { ! grep -qF -- "$2" "$1" 2>/dev/null; }
count()   { [[ $(grep -oF -- "$2" "$1" | wc -l | tr -d ' ') == "$3" ]]; }
out_has() { local o; o=$("${@:2}" 2>&1); [[ $o == *"$1"* ]]; }
json_ok() { plutil -convert xml1 -o /dev/null "$1"; }

KCFG=$HOME/.config/karabiner/karabiner.json
rule()    { plutil -extract "profiles.0.complex_modifications.rules.$1.$2" raw -o - "$KCFG" 2>/dev/null; }
first_is()  { [[ $(rule 0 description) == "$1"* ]]; }
manips_is() { [[ $(rule 0 manipulators) == "$1" ]]; }   # raw on an array prints its length

reset_home() {
  rm -rf "$FAKE"/.config "$FAKE"/Library
  mkdir -p "$(dirname "$KCFG")"
  echo '{"profiles":[{"name":"Default profile","selected":true,"complex_modifications":{"rules":[{"description":"my caps lock rule","manipulators":[]}]}}]}' > "$KCFG"
}

printf '%sfinder-cut tests%s %s(fake home: %s)%s\n' "$B" "$N" "$D" "$FAKE" "$N"

section "Basics"
reset_home
check "script has no syntax errors"                 bash -n "$F"
check "help works"                                   out_has "finder-cut.command off" "$F" --help
check "status says off"                              out_has "finder-cut is off" "$F" status
check "rule file is valid JSON (⌘ only)"             bash -c "'$F' rules 0 | plutil -convert xml1 -o /dev/null -"
check "rule file is valid JSON (⌘ and Ctrl)"         bash -c "'$F' rules 1 | plutil -convert xml1 -o /dev/null -"

section "On its own (no winkeys)"
"$F" on >/dev/null 2>&1
check "karabiner.json is still valid JSON"           json_ok "$KCFG"
check "finder-cut rule is first"                     first_is "[finder-cut]"
check "has cut, paste, cancel and Esc (4 actions)"   manips_is 4
check "only works in Finder"                         has "$KCFG" 'com\\.apple\\.finder'
check "⌘X copies the files"                          has "$KCFG" '"key_code": "x"'
check "paste after a cut is Finder's Move (⌘⌥V)"     has "$KCFG" '"option"'
check "no Ctrl shortcuts without winkeys"            hasnt "$KCFG" '"control"'
check "the user's own rule was kept"                 has "$KCFG" "my caps lock rule"
check "a backup of karabiner.json was made"          test -f "$KCFG.finder-cut-backup"
"$F" on >/dev/null 2>&1
check "running it twice doesn't duplicate it"        count "$KCFG" '"[finder-cut]' 1
check "status says on with ⌘X"                       out_has "⌘X cuts files" "$F" status

section "winkeys set up after finder-cut"
check "winkeys reminds you to re-run finder-cut"     out_has "run it again so Ctrl+X" "$W" karabiner
check "finder-cut stays ahead of winkeys' rules"     first_is "[finder-cut]"
check "status suggests re-running finder-cut"        out_has "run finder-cut again" "$F" status
"$F" on >/dev/null 2>&1
check "re-running adds Ctrl+X / Ctrl+V (7 actions)"  manips_is 7
check "Ctrl versions pause in winkeys' Mac mode"     has "$KCFG" '"winkeys_mac_mode"'
check "still first, so it wins over winkeys' Ctrl+X" first_is "[finder-cut]"
check "winkeys' 8 rules are untouched"               count "$KCFG" '"[winkeys]' 8
"$W" karabiner >/dev/null 2>&1
check "re-installing winkeys keeps finder-cut first" first_is "[finder-cut]"

section "winkeys set up before finder-cut"
reset_home
"$W" karabiner >/dev/null 2>&1
"$F" on >/dev/null 2>&1
check "Ctrl+X / Ctrl+V are included right away"      manips_is 7
check "finder-cut goes ahead of winkeys"             first_is "[finder-cut]"
check "status mentions Ctrl+X"                       out_has "Ctrl+X cuts files" "$F" status

section "winkeys no-install mode"
check "winkeys warns that finder-cut won't work"     out_has "finder-cut doesn't work in this mode" "$W" swap
"$F" off >/dev/null 2>&1
check "finder-cut refuses to turn on"                out_has "can't work with" "$F" on
check "...and adds nothing"                          hasnt "$KCFG" '"[finder-cut]'
"$W" undo >/dev/null 2>&1

section "Turning it off"
reset_home
"$W" karabiner >/dev/null 2>&1
"$F" on >/dev/null 2>&1
"$F" off >/dev/null 2>&1
check "finder-cut rule is gone"                      hasnt "$KCFG" '"[finder-cut]'
check "winkeys' rules are untouched"                 count "$KCFG" '"[winkeys]' 8
check "the user's own rule is still there"           has "$KCFG" "my caps lock rule"
check "karabiner.json is valid JSON"                 json_ok "$KCFG"
check "turning off twice is harmless"                out_has "nothing to remove" "$F" off

section "Ways of running it"
check "one-liner style: bash <(...)"                 out_has "finder-cut is off" bash <(cat "$F") status
check "interactive menu reads a typed answer" \
  out_has "finder-cut is off" bash -c "(sleep 1; printf '2\n'; sleep 1) | script -q /dev/null '$F'"

printf '\n%s%d passed%s' "$G" "$pass" "$N"
if (( fail )); then printf ', %s%d failed%s\n' "$R" "$fail" "$N"; exit 1; else printf '\n'; fi
