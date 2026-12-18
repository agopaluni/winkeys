#!/usr/bin/env bash
# winkeys — Windows-style keyboard shortcuts for macOS.
# https://github.com/agopaluni/winkeys
#
# Double-click this file, or run it in Terminal:
#   ./winkeys.command              interactive menu
#   ./winkeys.command karabiner    precise Windows shortcuts (needs Karabiner-Elements)
#   ./winkeys.command swap         no-install mode: swap Ctrl/⌘ + Home/End fixes
#   ./winkeys.command mac          switch to normal Mac shortcuts for now
#   ./winkeys.command windows      switch back to Windows shortcuts
#   ./winkeys.command status       show what is set up
#   ./winkeys.command undo         remove everything winkeys set up
#
# Or without downloading anything:
#   bash <(curl -fsSL https://raw.githubusercontent.com/agopaluni/winkeys/main/winkeys.command)
#
# Set WINKEYS_DRY_RUN=1 to print system commands (hidutil, launchctl) instead of running them.

set -euo pipefail

VERSION="1.0.0"

usage() {
  cat <<'EOF'
winkeys — Windows-style keyboard shortcuts for macOS

  winkeys.command              interactive menu
  winkeys.command karabiner    precise Windows shortcuts (needs Karabiner-Elements)
  winkeys.command swap         no-install mode: swap Ctrl/⌘ + Home/End fixes
  winkeys.command mac          switch to normal Mac shortcuts for now
  winkeys.command windows      switch back to Windows shortcuts
  winkeys.command status       show what is set up
  winkeys.command undo         remove everything winkeys set up
EOF
}

# Read answers from the keyboard even when the script itself arrives on stdin
# (curl … | bash).
ask() { # ask PROMPT VAR
  local reply=""
  if [[ -r /dev/tty ]]; then
    read -r -p "$1" reply </dev/tty || true
  else
    read -r -p "$1" reply || true
  fi
  printf -v "$2" '%s' "$reply"
}

RULE_PREFIX="[winkeys]"
KARABINER_APP="/Applications/Karabiner-Elements.app"
KARABINER_DIR="$HOME/.config/karabiner"
KARABINER_CFG="$KARABINER_DIR/karabiner.json"
KARABINER_ASSET="$KARABINER_DIR/assets/complex_modifications/winkeys-windows-shortcuts.json"
KEYBIND_FILE="$HOME/Library/KeyBindings/DefaultKeyBinding.dict"
KEYBIND_MARK="/* winkeys */"
AGENT_LABEL="com.winkeys.modifier-swap"
AGENT_PLIST="$HOME/Library/LaunchAgents/$AGENT_LABEL.plist"
STATE_DIR="$HOME/.config/winkeys"
MODE_FILE="$STATE_DIR/mode"
DRY_RUN="${WINKEYS_DRY_RUN:-0}"

if [[ -t 1 ]]; then
  B=$'\e[1m' G=$'\e[32m' Y=$'\e[33m' R=$'\e[31m' D=$'\e[2m' N=$'\e[0m'
else
  B="" G="" Y="" R="" D="" N=""
fi
ok()   { printf '%s✓%s %s\n' "$G" "$N" "$*"; }
warn() { printf '%s!%s %s\n' "$Y" "$N" "$*"; }
die()  { printf '%s✗%s %s\n' "$R" "$N" "$*" >&2; exit 1; }
run()  { if [[ $DRY_RUN == 1 ]]; then printf '%s[dry run]%s %s\n' "$D" "$N" "$*"; else "$@"; fi; }

[[ $(uname) == Darwin ]] || die "winkeys only runs on macOS."

# ───────────────────────── Karabiner mode ─────────────────────────
# Apps where Ctrl must stay Ctrl: terminals, and VMs / remote desktops
# (which should receive real Windows shortcuts).
EXCLUDED_APPS='
^com\\.apple\\.Terminal$
^com\\.googlecode\\.iterm2$
^net\\.kovidgoyal\\.kitty$
^com\\.mitchellh\\.ghostty$
^dev\\.warp\\.Warp
^org\\.alacritty$
^io\\.alacritty$
^co\\.zeit\\.hyper$
^com\\.github\\.wez\\.wezterm$
^com\\.microsoft\\.rdc
^com\\.vmware\\.fusion$
^com\\.parallels\\.
^com\\.utmapp\\.UTM$
^com\\.citrix\\.
^com\\.omnissa\\.horizon
'

condition() {
  local ids
  ids=$(printf '%s\n' "$EXCLUDED_APPS" | sed '/^$/d; s/.*/"&"/' | paste -sd, -)
  printf '{"type":"frontmost_application_unless","bundle_identifiers":[%s]}' "$ids"
}

# Karabiner variable that the toggle shortcut flips. Unset or 0 = Windows shortcuts on.
TOGGLE_VAR="winkeys_mac_mode"
TOGGLE_HINT="Ctrl + Option + ⌘ + W"
KARABINER_CLI="/Library/Application Support/org.pqrs/Karabiner-Elements/bin/karabiner_cli"

# manip FROM_KEY FROM_MODS TO_KEY TO_MODS   (mods are JSON arrays; Shift passes through)
manip() {
  printf '{"type":"basic","from":{"key_code":"%s","modifiers":{"mandatory":%s,"optional":["shift"]}},"to":[{"key_code":"%s","modifiers":%s}],"conditions":[%s,{"type":"variable_unless","name":"%s","value":1}]}' \
    "$1" "$2" "$3" "$4" "$(condition)" "$TOGGLE_VAR"
}

# toggle_manip IF_VALUE NEW_VALUE MESSAGE: Ctrl+Option+⌘+W flips the mode and
# shows MESSAGE on screen for 1.5 s.
toggle_manip() {
  local clear='{"set_notification_message":{"id":"winkeys","text":""}}'
  local cond='variable_unless'; [[ $1 == 1 ]] && cond='variable_if'
  printf '{"type":"basic","from":{"key_code":"w","modifiers":{"mandatory":["control","option","command"]}},"conditions":[{"type":"%s","name":"%s","value":1}],"to":[{"set_variable":{"name":"%s","value":%s}},{"set_notification_message":{"id":"winkeys","text":"%s"}}],"to_delayed_action":{"to_if_invoked":[%s],"to_if_canceled":[%s]},"parameters":{"basic.to_delayed_action_delay_milliseconds":1500}}' \
    "$cond" "$TOGGLE_VAR" "$TOGGLE_VAR" "$2" "$3" "$clear" "$clear"
}

rule() { # rule DESCRIPTION MANIP...
  local desc=$1; shift
  local IFS=,
  printf '{"description":"%s %s","manipulators":[%s]}' "$RULE_PREFIX" "$desc" "$*"
}

karabiner_rules_json() {
  local m=() k
  # Ctrl+letter → ⌘+letter
  for k in a b c d f g i k l n o p r s t u v w x z slash equal_sign hyphen 0 return_or_enter; do
    m+=("$(manip "$k" '["control"]' "$k" '["command"]')")
  done
  local r1; r1=$(rule "Ctrl + key acts like ⌘ + key (copy, paste, cut, undo, save, find, select all, new tab…)" "${m[@]}")

  local r2; r2=$(rule "Ctrl + Y = redo" \
    "$(manip y '["control"]' z '["command","shift"]')")

  local r3; r3=$(rule "Home / End go to start / end of line; Ctrl + Home / End go to top / bottom" \
    "$(manip home '[]' left_arrow '["command"]')" \
    "$(manip end '[]' right_arrow '["command"]')" \
    "$(manip home '["control"]' up_arrow '["command"]')" \
    "$(manip end '["control"]' down_arrow '["command"]')")

  local r4; r4=$(rule "Ctrl + arrows jump by word; Ctrl + Backspace / Delete delete a word" \
    "$(manip left_arrow '["control"]' left_arrow '["option"]')" \
    "$(manip right_arrow '["control"]' right_arrow '["option"]')" \
    "$(manip delete_or_backspace '["control"]' delete_or_backspace '["option"]')" \
    "$(manip delete_forward '["control"]' delete_forward '["option"]')")

  local r5; r5=$(rule "Alt + F4 quits the app" \
    "$(manip f4 '["command"]' q '["command"]')" \
    "$(manip f4 '["option"]' q '["command"]')")

  local r6; r6=$(rule "Ctrl + Shift + Esc opens Force Quit" \
    "$(manip escape '["control","shift"]' escape '["command","option"]')")

  local r7; r7=$(rule "Print Screen opens the screenshot toolbar" \
    "$(manip print_screen '[]' 5 '["command","shift"]')")

  local r0; r0=$(rule "$TOGGLE_HINT switches between Windows and Mac shortcuts" \
    "$(toggle_manip 0 1 'Mac shortcuts')" \
    "$(toggle_manip 1 0 'Windows shortcuts')")

  printf '{"title":"Windows-style shortcuts (winkeys)","rules":[%s,%s,%s,%s,%s,%s,%s,%s]}\n' \
    "$r0" "$r1" "$r2" "$r3" "$r4" "$r5" "$r6" "$r7"
}

# Adds (or removes) our rules in karabiner.json using JavaScript for Automation,
# which ships with every Mac, so no jq/python needed.
karabiner_merge() { # karabiner_merge add|remove
  local js; js=$(mktemp -t winkeys).js
  cat > "$js" <<'JS'
ObjC.import('Foundation');
function read(p) {
  const s = $.NSString.stringWithContentsOfFileEncodingError(p, $.NSUTF8StringEncoding, null);
  return s.isNil() ? null : ObjC.unwrap(s);
}
function run(argv) {
  const [cfgPath, assetPath, prefix, mode] = argv;
  const text = read(cfgPath);
  if (text === null) return 'NOCONFIG';
  const cfg = JSON.parse(text);
  const profiles = cfg.profiles || [];
  if (!profiles.length) return 'NOPROFILE';
  const ours = r => (r.description || '').startsWith(prefix);
  for (const p of profiles) {
    if (p.complex_modifications && p.complex_modifications.rules)
      p.complex_modifications.rules = p.complex_modifications.rules.filter(r => !ours(r));
  }
  let name = '';
  if (mode === 'add') {
    const prof = profiles.find(p => p.selected) || profiles[0];
    prof.complex_modifications = prof.complex_modifications || {};
    prof.complex_modifications.rules = prof.complex_modifications.rules || [];
    prof.complex_modifications.rules.push(...JSON.parse(read(assetPath)).rules);
    name = prof.name || 'Default profile';
  }
  const ok = $(JSON.stringify(cfg, null, 4) + '\n')
    .writeToFileAtomicallyEncodingError(cfgPath, true, $.NSUTF8StringEncoding, null);
  return ok ? 'OK:' + name : 'WRITEFAIL';
}
JS
  local out
  out=$(osascript -l JavaScript "$js" "$KARABINER_CFG" "$KARABINER_ASSET" "$RULE_PREFIX" "$1" 2>&1) || out="ERROR: $out"
  rm -f "$js"
  printf '%s' "$out"
}

install_karabiner() {
  if [[ ! -d $KARABINER_APP && -z ${WINKEYS_SKIP_APP_CHECK:-} ]]; then
    warn "Karabiner-Elements isn't installed. It's a free, open-source key remapper."
    if command -v brew >/dev/null; then
      ask "Install it now with Homebrew? [y/N] " a
      if [[ $a =~ ^[Yy] ]]; then
        brew install --cask karabiner-elements
      fi
    fi
    if [[ ! -d $KARABINER_APP ]]; then
      echo
      echo "${B}Opening the Karabiner-Elements website for you. Then:${N}"
      echo "  1. Click Download, open the downloaded file and install it."
      echo "  2. Open Karabiner-Elements and allow every permission it asks for"
      echo "     (it walks you through System Settings)."
      echo "  3. Run winkeys again and pick option 1."
      run open "https://karabiner-elements.pqrs.org/" 2>/dev/null || true
      return 1
    fi
  fi

  remove_swap quiet
  save_mode karabiner
  karabiner_set_mac_mode 0 >/dev/null 2>&1 || true

  mkdir -p "$(dirname "$KARABINER_ASSET")"
  karabiner_rules_json > "$KARABINER_ASSET"
  ok "Saved the rules to Karabiner's rule library."

  if [[ ! -f $KARABINER_CFG ]]; then
    run open -a "Karabiner-Elements" 2>/dev/null || true
    warn "Karabiner hasn't created its settings yet. Open Karabiner-Elements, allow its"
    echo "  permissions, then go to Complex Modifications → Add predefined rule and"
    echo "  enable everything under \"Windows-style shortcuts (winkeys)\"."
    return 0
  fi

  cp "$KARABINER_CFG" "$KARABINER_CFG.winkeys-backup"
  local res; res=$(karabiner_merge add)
  case $res in
    OK:*) ok "Turned the rules on in Karabiner profile \"${res#OK:}\" (backup: karabiner.json.winkeys-backup).";;
    *)    warn "Couldn't turn the rules on automatically ($res)."
          echo "  In Karabiner-Elements: Complex Modifications → Add predefined rule → winkeys.";;
  esac
  echo
  echo "${B}You now have:${N}"
  echo "  Ctrl+C / V / X / Z / Y / A / S / F / T / W / N / P …   like on Windows"
  echo "  Home / End, Ctrl+Home / End, Ctrl+←/→, Ctrl+Backspace     like on Windows"
  echo "  Alt+F4 quits, Ctrl+Shift+Esc force-quits, Print Screen takes a screenshot"
  echo "  Alt+Tab already works: on a Mac keyboard ⌘ sits where Alt is."
  echo
  echo "${B}Switch between Windows and Mac shortcuts any time with $TOGGLE_HINT.${N}"
  echo "${D}A message on screen shows which one you're in. A restart switches back to Windows.${N}"
  echo "${D}Terminals, VMs and Remote Desktop are left alone, so Ctrl+C still interrupts there.${N}"
  echo "${D}Ctrl+←/→ no longer switch Spaces; use Ctrl+↑ (Mission Control) or a 3-finger swipe.${N}"
  if [[ -f $KARABINER_CFG ]] && grep -qF "[finder-cut]" "$KARABINER_CFG" && ! grep -qF "Ctrl+X then Ctrl+V" "$KARABINER_CFG"; then
    echo
    warn "finder-cut is on: run it again so Ctrl+X / Ctrl+V cut and paste files in Finder too."
  fi
}

# Sets the toggle variable directly (same effect as pressing the shortcut).
karabiner_set_mac_mode() { # 1 = Mac shortcuts, 0 = Windows shortcuts
  [[ -x $KARABINER_CLI || $DRY_RUN == 1 ]] || return 1
  run "$KARABINER_CLI" --set-variables "{\"$TOGGLE_VAR\":$1}"
}

remove_karabiner() {
  local did=0
  if [[ -f $KARABINER_ASSET ]]; then rm -f "$KARABINER_ASSET"; did=1; fi
  if [[ -f $KARABINER_CFG ]] && grep -qF "$RULE_PREFIX" "$KARABINER_CFG"; then
    cp "$KARABINER_CFG" "$KARABINER_CFG.winkeys-backup"
    local res; res=$(karabiner_merge remove)
    [[ $res == OK:* ]] || warn "Couldn't edit karabiner.json ($res); remove the [winkeys] rules in Karabiner."
    did=1
  fi
  [[ ${1:-} == quiet || $did == 0 ]] || ok "Removed the Karabiner rules."
}

# ───────────────────────── No-install (swap) mode ─────────────────────────
# HID usage IDs: Left Ctrl E0, Left ⌘ E3, Right Ctrl E4, Right ⌘ E7.
SWAP_MAP='{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":0x7000000E0,"HIDKeyboardModifierMappingDst":0x7000000E3},{"HIDKeyboardModifierMappingSrc":0x7000000E3,"HIDKeyboardModifierMappingDst":0x7000000E0},{"HIDKeyboardModifierMappingSrc":0x7000000E4,"HIDKeyboardModifierMappingDst":0x7000000E7},{"HIDKeyboardModifierMappingSrc":0x7000000E7,"HIDKeyboardModifierMappingDst":0x7000000E4}]}'

# With Ctrl and ⌘ swapped, the physical Ctrl key sends ⌘ ("@" below), so
# Ctrl+arrow etc. arrive as ⌘+arrow and are rebound to the Windows behaviour.
keybindings() {
  cat <<EOF
$KEYBIND_MARK
/* Windows-style text navigation in native Mac apps. Remove with: winkeys undo */
{
    "\\UF729"   = moveToBeginningOfLine:;                        /* Home */
    "\\UF72B"   = moveToEndOfLine:;                              /* End */
    "\$\\UF729"  = moveToBeginningOfLineAndModifySelection:;     /* Shift+Home */
    "\$\\UF72B"  = moveToEndOfLineAndModifySelection:;           /* Shift+End */
    "@\\UF729"  = moveToBeginningOfDocument:;                    /* Ctrl+Home */
    "@\\UF72B"  = moveToEndOfDocument:;                          /* Ctrl+End */
    "@\$\\UF729" = moveToBeginningOfDocumentAndModifySelection:; /* Ctrl+Shift+Home */
    "@\$\\UF72B" = moveToEndOfDocumentAndModifySelection:;       /* Ctrl+Shift+End */
    "@\\UF702"  = moveWordLeft:;                                 /* Ctrl+Left */
    "@\\UF703"  = moveWordRight:;                                /* Ctrl+Right */
    "@\$\\UF702" = moveWordLeftAndModifySelection:;              /* Ctrl+Shift+Left */
    "@\$\\UF703" = moveWordRightAndModifySelection:;             /* Ctrl+Shift+Right */
    "@\\U007F"  = deleteWordBackward:;                           /* Ctrl+Backspace */
    "@\\UF728"  = deleteWordForward:;                            /* Ctrl+Delete */
}
EOF
}

install_swap() {
  local quiet=${1:-}
  remove_karabiner quiet
  save_mode swap

  # 1) Swap Ctrl and ⌘ now, and on every login via a LaunchAgent.
  mkdir -p "$(dirname "$AGENT_PLIST")"
  cat > "$AGENT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$AGENT_LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>/usr/bin/hidutil</string>
        <string>property</string>
        <string>--set</string>
        <string>$SWAP_MAP</string>
    </array>
    <key>RunAtLoad</key><true/>
</dict>
</plist>
EOF
  run /usr/bin/hidutil property --set "$SWAP_MAP" >/dev/null
  run launchctl bootout "gui/$(id -u)/$AGENT_LABEL" 2>/dev/null || true
  run launchctl bootstrap "gui/$(id -u)" "$AGENT_PLIST" 2>/dev/null || true
  ok "Swapped Ctrl and ⌘ on all keyboards (stays on after restart)."

  # 2) Windows-style Home/End and word navigation in text fields.
  mkdir -p "$(dirname "$KEYBIND_FILE")"
  if [[ -f $KEYBIND_FILE ]] && ! grep -qF "$KEYBIND_MARK" "$KEYBIND_FILE"; then
    cp "$KEYBIND_FILE" "$KEYBIND_FILE.winkeys-backup"
    warn "Backed up your existing DefaultKeyBinding.dict to DefaultKeyBinding.dict.winkeys-backup."
  fi
  keybindings > "$KEYBIND_FILE"
  ok "Set Home/End and Ctrl+arrow behaviour (quit and reopen apps to pick it up)."
  [[ $quiet == quiet ]] && return 0

  echo
  echo "${B}You now have:${N}"
  echo "  The Ctrl key does what ⌘ does: Ctrl+C / V / X / Z / A / S / F / T / W …"
  echo "  Home / End, Ctrl+Home / End, Ctrl+←/→, Ctrl+Backspace in native Mac apps"
  echo "${D}Trade-offs: the key beside the space bar is now Ctrl, so \"Alt+Tab\" there switches${N}"
  echo "${D}browser tabs; switch apps with the far-left Ctrl key + Tab instead.${N}"
  echo "${D}In Terminal, interrupt with the key beside the space bar + C.${N}"
  echo "${D}This replaces any other key remapping set with hidutil.${N}"
  if [[ -f $KARABINER_CFG ]] && grep -qF "[finder-cut]" "$KARABINER_CFG"; then
    warn "finder-cut doesn't work in this mode. Turn it off with: finder-cut.command off"
  fi
  echo
  echo "${B}To use normal Mac shortcuts for a while, run winkeys and pick 3.${N}"
}

remove_swap() {
  local did=0
  if [[ -f $AGENT_PLIST ]]; then
    run launchctl bootout "gui/$(id -u)/$AGENT_LABEL" 2>/dev/null || true
    rm -f "$AGENT_PLIST"
    run /usr/bin/hidutil property --set '{"UserKeyMapping":[]}' >/dev/null
    did=1
  fi
  if [[ -f $KEYBIND_FILE ]] && grep -qF "$KEYBIND_MARK" "$KEYBIND_FILE"; then
    rm -f "$KEYBIND_FILE"
    if [[ -f $KEYBIND_FILE.winkeys-backup ]]; then
      mv "$KEYBIND_FILE.winkeys-backup" "$KEYBIND_FILE"
    fi
    did=1
  fi
  [[ ${1:-} == quiet || $did == 0 ]] || ok "Restored the normal Ctrl/⌘ keys and text navigation."
}

# ───────────────────────── switching / status / undo / menu ─────────────────────────
save_mode() { mkdir -p "$STATE_DIR"; printf '%s\n' "$1" > "$MODE_FILE"; }

# karabiner | swap-on | swap-paused | none
current_mode() {
  if [[ -f $KARABINER_ASSET ]] || { [[ -f $KARABINER_CFG ]] && grep -qF "$RULE_PREFIX" "$KARABINER_CFG"; }; then
    echo karabiner
  elif [[ -f $AGENT_PLIST ]]; then
    echo swap-on
  elif [[ $(cat "$MODE_FILE" 2>/dev/null) == swap ]]; then
    echo swap-paused
  else
    echo none
  fi
}

switch_to() { # switch_to mac|windows
  local v=0 label="Windows"
  [[ $1 == mac ]] && v=1 label="Mac"
  case $(current_mode) in
    karabiner)
      if karabiner_set_mac_mode "$v"; then
        ok "$label shortcuts are on."
      else
        warn "Couldn't reach Karabiner-Elements. Make sure it's open, then try again."
      fi
      echo "${D}Tip: $TOGGLE_HINT switches between Windows and Mac shortcuts instantly.${N}" ;;
    swap-on|swap-paused)
      if [[ $1 == mac ]]; then
        remove_swap quiet
        ok "Mac shortcuts are on (Ctrl and ⌘ are back in their usual places)."
        echo "${D}To get Windows shortcuts back, run winkeys and pick 4.${N}"
      else
        install_swap quiet
        ok "Windows shortcuts are on."
      fi ;;
    none)
      warn "Windows shortcuts aren't set up yet. Pick option 1 or 2 first." ;;
  esac
}

status() {
  case $(current_mode) in
    karabiner)
      if [[ -f $KARABINER_CFG ]] && grep -qF "$RULE_PREFIX" "$KARABINER_CFG"; then
        ok "Karabiner mode is set up (precise Windows shortcuts)."
        echo "  Press $TOGGLE_HINT to switch between Windows and Mac shortcuts."
      else
        warn "Karabiner rules are saved but not turned on. Enable them under Complex Modifications."
      fi ;;
    swap-on)     ok "No-install mode: Windows shortcuts are on (Ctrl and ⌘ swapped)." ;;
    swap-paused) ok "No-install mode is set up, but Mac shortcuts are on right now (pick 4 to switch back)." ;;
    none)        echo "Nothing set up yet: your Mac uses its normal shortcuts." ;;
  esac
  if [[ -d $KARABINER_APP ]]; then echo "${D}Karabiner-Elements: installed${N}"; else echo "${D}Karabiner-Elements: not installed${N}"; fi
}

undo() {
  remove_karabiner
  remove_swap
  rm -rf "$STATE_DIR"
  ok "Your Mac is back to its normal shortcuts."
}

menu() {
  local kstate="not installed yet"
  [[ -d $KARABINER_APP ]] && kstate="installed"
  echo
  echo "${B}winkeys${N} ${D}$VERSION${N} — Windows-style shortcuts for your Mac"
  echo
  echo "  ${B}1${N}) Recommended: Windows shortcuts, done properly"
  echo "     ${D}Ctrl+C/V/Z…, Home/End, Ctrl+arrows, Alt+F4. Terminals keep real Ctrl.${N}"
  echo "     ${D}Uses the free Karabiner-Elements app ($kstate).${N}"
  echo "  ${B}2${N}) No-install: swap the Ctrl and ⌘ keys + Home/End fixes"
  echo "     ${D}Built into macOS. Simpler, but every Ctrl becomes ⌘ everywhere.${N}"
  echo "  ${B}3${N}) Switch to Mac shortcuts for now"
  echo "  ${B}4${N}) Switch back to Windows shortcuts"
  echo "  ${B}5${N}) Show what's set up"
  echo "  ${B}6${N}) Undo everything"
  echo "  ${B}q${N}) Quit"
  echo
  ask "Choose: " c
  echo
  case $c in
    1) install_karabiner || true ;;
    2) install_swap ;;
    3) switch_to mac ;;
    4) switch_to windows ;;
    5) status ;;
    6) undo ;;
    *) exit 0 ;;
  esac
}

case ${1:-menu} in
  menu)                  menu ;;
  karabiner|k)           install_karabiner ;;
  swap|s)                install_swap ;;
  mac|m)                 switch_to mac ;;
  windows|win|w)         switch_to windows ;;
  toggle|t)              case $(current_mode) in
                           swap-on) switch_to mac ;;
                           swap-paused) switch_to windows ;;
                           karabiner) echo "Press $TOGGLE_HINT to switch, or use: winkeys mac / winkeys windows" ;;
                           *) switch_to windows ;;
                         esac ;;
  status)                status ;;
  undo|uninstall|reset)  undo ;;
  rules)                 karabiner_rules_json ;;
  -h|--help|help)        usage ;;
  *)                     die "Unknown command: $1 (try --help)" ;;
esac
