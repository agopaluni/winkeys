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
#   ./winkeys.command keyboard     make a separate keyboard (Logitech etc.) match the Mac's
#   ./winkeys.command status       show what is set up
#   ./winkeys.command undo         remove everything winkeys set up
#
# Or without downloading anything:
#   bash <(curl -fsSL https://raw.githubusercontent.com/agopaluni/winkeys/main/winkeys.command)
#
# Set WINKEYS_DRY_RUN=1 to print system commands (hidutil, launchctl) instead of running them.
# Tests can also set WINKEYS_FAKE_KEYBOARDS ("vendor product name" lines), WINKEYS_FAKE_KEY
# (option|command|none) and WINKEYS_FAKE_KARABINER_DEVICES (karabiner_cli JSON).

set -euo pipefail

VERSION="1.1.0"

usage() {
  cat <<'EOF'
winkeys — Windows-style keyboard shortcuts for macOS

  winkeys.command              interactive menu
  winkeys.command karabiner    precise Windows shortcuts (needs Karabiner-Elements)
  winkeys.command swap         no-install mode: swap Ctrl/⌘ + Home/End fixes
  winkeys.command mac          switch to normal Mac shortcuts for now
  winkeys.command windows      switch back to Windows shortcuts
  winkeys.command keyboard     make a separate keyboard (Logitech etc.) match the Mac's
  winkeys.command status       show what is set up
  winkeys.command undo         remove everything winkeys set up
EOF
}

# Read answers from the keyboard even when the script itself arrives on stdin
# (curl … | bash).
ask() { # ask PROMPT VAR
  local reply=""
  if [[ -n ${WINKEYS_NO_PROMPT:-} ]]; then printf '%s\n' "$1"   # tests: take the default answer
  else { read -r -p "$1" reply </dev/tty; } 2>/dev/null || read -r -p "$1" reply || true; fi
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
KBD_FILE="$STATE_DIR/keyboard"              # pc = separate keyboard has Windows-order keys
KDEV_STATE="$STATE_DIR/karabiner-devices.json"
SWAP_HELPER="$STATE_DIR/apply-swap.sh"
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

# ───────────────────────── Separate keyboards ─────────────────────────
# On a Mac keyboard the key left of the space bar is ⌘. Windows-style keyboards
# (and Logitech MX Keys in its PC layout) put Alt there, which sends Option, and
# the Windows key sends ⌘. winkeys checks which kind is connected and, for the
# Windows kind, swaps Option and ⌘ on it so both keyboards behave the same.

# Prints "VENDOR PRODUCT NAME" for each connected keyboard that isn't built in
# or made by Apple. Skips mice that also report a keyboard (Logitech MX Master…).
KBD_FILTER='mouse|master|anywhere|ergo|lift|trackball|trackpad|karabiner'
KBD_AWK='/^Services:/{s=1;next} /^Devices:/{s=0}
s && $1 ~ /^0x/ { if ($NF=="1" || $1=="0x5ac" || $1=="0x4c") next
  n=""; for (i=9; i<=NF-2; i++) n=n (i>9?" ":"") $i
  if (tolower(n) ~ /'"$KBD_FILTER"'/) next
  k=$1" "$2; if (!(k in seen)) { seen[k]=1; print $1, $2, n } }'
external_keyboards() {
  if [[ -n ${WINKEYS_FAKE_KEYBOARDS+set} ]]; then
    [[ -n $WINKEYS_FAKE_KEYBOARDS ]] && printf '%s\n' "$WINKEYS_FAKE_KEYBOARDS"
    return 0
  fi
  /usr/bin/hidutil list --matching '{"PrimaryUsagePage":1,"PrimaryUsage":6}' 2>/dev/null | awk "$KBD_AWK" || true
}

# Waits up to $1 seconds for a modifier key and prints option, command, control or none.
read_layout_key() {
  if [[ -n ${WINKEYS_FAKE_KEY:-} ]]; then echo "$WINKEYS_FAKE_KEY"; return; fi
  osascript -l JavaScript - "$1" <<'JS' 2>/dev/null || echo none
ObjC.import('AppKit');
function run(argv) {
  const end = Date.now() + Number(argv[0]) * 1000;
  while (Date.now() < end) {
    const f = Number($.NSEvent.modifierFlags);
    if (f & (1 << 20)) return 'command';
    if (f & (1 << 19)) return 'option';
    if (f & (1 << 18)) return 'control';
    delay(0.05);
  }
  return 'none';
}
JS
}

keyboard_layout() { cat "$KBD_FILE" 2>/dev/null || true; }

# keyboard_check karabiner|swap|none: finds a separate keyboard and asks for one
# key press to learn its layout. Saves pc or mac in $KBD_FILE. Returns 1 if no
# separate keyboard is connected.
keyboard_check() {
  local mode=$1 kbs names a key
  kbs=$(external_keyboards)
  [[ -n $kbs ]] || return 1
  names=$(cut -d' ' -f3- <<<"$kbs" | sort -u | paste -sd, - | sed 's/,/, /g')
  echo
  echo "${B}Found a separate keyboard: $names${N}"
  echo "winkeys can set it up so the same keys do the same thing as on your Mac's own keyboard."
  ask "Set it up now? [Y/n] " a
  [[ $a =~ ^[Nn] ]] && return 0

  # Read the key as the keyboard really sends it, without winkeys' own changes.
  case $mode in
    karabiner) run "$KARABINER_CLI" --set-variables "{\"$CHECK_VAR\":1}" >/dev/null 2>&1 || true ;;
    swap)      swap_clear_mappings ;;
  esac
  echo
  echo "  On the ${B}separate keyboard${N}, press and hold the key just ${B}left of the space bar${N}"
  echo "  ${D}(the one you'd use for Alt+Tab). Waiting up to 20 seconds…${N}"
  key=$(read_layout_key 20)
  [[ $mode == karabiner ]] && { run "$KARABINER_CLI" --set-variables "{\"$CHECK_VAR\":0}" >/dev/null 2>&1 || true; }

  mkdir -p "$STATE_DIR"
  case $key in
    option)
      echo pc > "$KBD_FILE"
      ok "Got it, you can let go. That key will now act like the Mac's ⌘ key (and the"
      echo "  Windows key like Option), so both keyboards work the same way." ;;
    command|control)
      echo mac > "$KBD_FILE"
      ok "Got it, you can let go. This keyboard already matches the Mac, nothing to change." ;;
    *)
      warn "No key press seen, so this keyboard was left as it is."
      echo "  To try again later: run winkeys and pick 7." ;;
  esac
  return 0
}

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
# Set to 1 for a moment while winkeys reads a key, so its own changes don't get in the way.
CHECK_VAR="winkeys_keyboard_check"

# layout_manip FROM TO: on separate non-Apple keyboards only.
layout_manip() {
  printf '{"type":"basic","from":{"key_code":"%s","modifiers":{"optional":["any"]}},"to":[{"key_code":"%s"}],"conditions":[{"type":"device_unless","identifiers":[{"is_built_in_keyboard":true},{"vendor_id":1452},{"vendor_id":76}]},{"type":"variable_unless","name":"%s","value":1}]}' \
    "$1" "$2" "$CHECK_VAR"
}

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

  local r8=""
  if [[ $(keyboard_layout) == pc ]]; then
    r8=,$(rule "Separate keyboard: Alt acts as ⌘ and the Windows key as Option, like on the Mac's own keyboard" \
      "$(layout_manip left_option left_command)" \
      "$(layout_manip left_command left_option)" \
      "$(layout_manip right_option right_command)" \
      "$(layout_manip right_command right_option)")
  fi

  printf '{"title":"Windows-style shortcuts (winkeys)","rules":[%s,%s,%s,%s,%s,%s,%s,%s%s]}\n' \
    "$r0" "$r1" "$r2" "$r3" "$r4" "$r5" "$r6" "$r7" "$r8"
}

# Karabiner's view of connected devices (karabiner_cli --list-connected-devices).
karabiner_devices_json() {
  if [[ -n ${WINKEYS_FAKE_KARABINER_DEVICES+set} ]]; then printf '%s' "$WINKEYS_FAKE_KARABINER_DEVICES"; return; fi
  if [[ -x $KARABINER_CLI ]]; then "$KARABINER_CLI" --list-connected-devices 2>/dev/null || echo '[]'; else echo '[]'; fi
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
function write(p, s) {
  return $(s).writeToFileAtomicallyEncodingError(p, true, $.NSUTF8StringEncoding, null);
}
// Same identifiers regardless of key order.
function key(o) {
  return JSON.stringify(Object.keys(o || {}).sort().reduce((a, k) => (a[k] = o[k], a), {}));
}
function run(argv) {
  const [cfgPath, assetPath, prefix, mode, devicesPath, statePath, skipRe] = argv;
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

  // Undo earlier device changes: remove entries winkeys added, restore ones it switched on.
  let state = [];
  try { state = JSON.parse(read(statePath) || '[]'); } catch (e) {}
  for (const p of profiles) {
    if (!p.devices) continue;
    for (const s of state) {
      const i = p.devices.findIndex(d => key(d.identifiers) === key(s.identifiers));
      if (i < 0) continue;
      if (s.prev === null) p.devices.splice(i, 1); else p.devices[i].ignore = s.prev;
    }
  }
  state = [];

  let name = '', enabled = [];
  if (mode === 'add') {
    const prof = profiles.find(p => p.selected) || profiles[0];
    prof.complex_modifications = prof.complex_modifications || {};
    prof.complex_modifications.rules = prof.complex_modifications.rules || [];
    prof.complex_modifications.rules.push(...JSON.parse(read(assetPath)).rules);
    name = prof.name || 'Default profile';

    // Karabiner leaves keyboards that also report a mouse (Logitech receivers, MX Keys)
    // untouched by default. Switch "Modify events" on for each separate keyboard.
    let devices = [];
    try { devices = JSON.parse(read(devicesPath) || '[]'); } catch (e) {}
    const skip = new RegExp(skipRe, 'i');
    for (const d of Array.isArray(devices) ? devices : []) {
      const ids = d.device_identifiers;
      if (!ids || !ids.is_keyboard || ids.is_virtual_device || d.is_built_in_keyboard || d.is_apple) continue;
      if (skip.test(d.product || '')) continue;
      prof.devices = prof.devices || [];
      const e = prof.devices.find(x => key(x.identifiers) === key(ids));
      if (!e) { prof.devices.push({ identifiers: ids, ignore: false }); state.push({ identifiers: ids, prev: null }); }
      else if (e.ignore === true) { e.ignore = false; state.push({ identifiers: ids, prev: true }); }
      enabled.push(d.product || 'keyboard');
    }
  }
  if (!write(cfgPath, JSON.stringify(cfg, null, 4) + '\n')) return 'WRITEFAIL';
  if (state.length) write(statePath, JSON.stringify(state)); else $.NSFileManager.defaultManager.removeItemAtPathError(statePath, null);
  return 'OK:' + name + '|' + [...new Set(enabled)].join(', ');
}
JS
  local out devs; devs=$(mktemp -t winkeys-devices)
  [[ $1 == add ]] && karabiner_devices_json > "$devs"
  mkdir -p "$STATE_DIR"
  out=$(osascript -l JavaScript "$js" "$KARABINER_CFG" "$KARABINER_ASSET" "$RULE_PREFIX" "$1" \
        "$devs" "$KDEV_STATE" "$KBD_FILTER" 2>&1) || out="ERROR: $out"
  rm -f "$js" "$devs"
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
  keyboard_check karabiner || true
  echo
  karabiner_apply || return 0

  echo
  echo "${B}You now have:${N}"
  echo "  Ctrl+C / V / X / Z / Y / A / S / F / T / W / N / P …   like on Windows"
  echo "  Home / End, Ctrl+Home / End, Ctrl+←/→, Ctrl+Backspace     like on Windows"
  echo "  Alt+F4 quits, Ctrl+Shift+Esc force-quits, Print Screen takes a screenshot"
  echo "  Alt+Tab already works: on a Mac keyboard ⌘ sits where Alt is."
  [[ $(keyboard_layout) == pc ]] && echo "  The same on your separate keyboard: its Alt key now acts as ⌘."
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

# Writes the rules and turns them (and separate keyboards) on in Karabiner.
# Returns 1 if Karabiner has no settings file yet.
karabiner_apply() {
  mkdir -p "$(dirname "$KARABINER_ASSET")"
  karabiner_rules_json > "$KARABINER_ASSET"
  ok "Saved the rules to Karabiner's rule library."

  if [[ ! -f $KARABINER_CFG ]]; then
    run open -a "Karabiner-Elements" 2>/dev/null || true
    warn "Karabiner hasn't created its settings yet. Open Karabiner-Elements, allow its"
    echo "  permissions, then go to Complex Modifications → Add predefined rule and"
    echo "  enable everything under \"Windows-style shortcuts (winkeys)\". Then run winkeys again."
    return 1
  fi

  cp "$KARABINER_CFG" "$KARABINER_CFG.winkeys-backup"
  local res profile devs; res=$(karabiner_merge add)
  case $res in
    OK:*) profile=${res#OK:}; devs=${profile#*|}; profile=${profile%%|*}
          ok "Turned the rules on in Karabiner profile \"$profile\" (backup: karabiner.json.winkeys-backup)."
          if [[ -n $devs ]]; then
            ok "Karabiner now works on: $devs"
          elif [[ -n $(external_keyboards) ]]; then
            warn "Couldn't check your separate keyboard in Karabiner. Open Karabiner-Elements →"
            echo "  Devices and make sure the switch next to it (\"Modify events\") is on."
          fi ;;
    *)    warn "Couldn't turn the rules on automatically ($res)."
          echo "  In Karabiner-Elements: Complex Modifications → Add predefined rule → winkeys." ;;
  esac
}

# Sets the toggle variable directly (same effect as pressing the shortcut).
karabiner_set_mac_mode() { # 1 = Mac shortcuts, 0 = Windows shortcuts
  [[ -x $KARABINER_CLI || $DRY_RUN == 1 ]] || return 1
  run "$KARABINER_CLI" --set-variables "{\"$TOGGLE_VAR\":$1}"
}

remove_karabiner() {
  local did=0
  if [[ -f $KARABINER_ASSET ]]; then rm -f "$KARABINER_ASSET"; did=1; fi
  if [[ -f $KARABINER_CFG ]] && { grep -qF "$RULE_PREFIX" "$KARABINER_CFG" || [[ -f $KDEV_STATE ]]; }; then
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
# For a Windows-order separate keyboard (Option E2/E6 = Alt): Ctrl → ⌘, Windows
# key → Option, Alt → Ctrl. Its keys then line up with the Mac's swapped keys.
PC_SWAP_MAP='{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":0x7000000E0,"HIDKeyboardModifierMappingDst":0x7000000E3},{"HIDKeyboardModifierMappingSrc":0x7000000E3,"HIDKeyboardModifierMappingDst":0x7000000E2},{"HIDKeyboardModifierMappingSrc":0x7000000E2,"HIDKeyboardModifierMappingDst":0x7000000E0},{"HIDKeyboardModifierMappingSrc":0x7000000E4,"HIDKeyboardModifierMappingDst":0x7000000E7},{"HIDKeyboardModifierMappingSrc":0x7000000E7,"HIDKeyboardModifierMappingDst":0x7000000E6},{"HIDKeyboardModifierMappingSrc":0x7000000E6,"HIDKeyboardModifierMappingDst":0x7000000E4}]}'
EMPTY_MAP='{"UserKeyMapping":[]}'

# The login item runs this every 10 seconds. It only does something when the set
# of connected keyboards changes (a keyboard is plugged in, wakes up or reconnects
# over Bluetooth), so keyboards connected later get the swap too.
swap_helper() { # swap_helper pc|mac
  cat <<EOF
#!/bin/bash
# winkeys: keeps Ctrl and ⌘ swapped on every keyboard, including ones connected
# later. Remove it with: winkeys.command undo
SWAP_MAP='$SWAP_MAP'
PC_SWAP_MAP='$PC_SWAP_MAP'
PC_KEYBOARD=$([[ $1 == pc ]] && echo 1 || echo 0)
SEEN="\$HOME/.config/winkeys/.keyboards-seen"
list() { /usr/bin/hidutil list --matching '{"PrimaryUsagePage":1,"PrimaryUsage":6}' 2>/dev/null; }
# Boot time + connected keyboards: a restart or any keyboard change triggers a re-apply.
now="\$(/usr/sbin/sysctl -n kern.boottime) \$(list | awk '/^Services:/{s=1;next} /^Devices:/{s=0} s && \$1 ~ /^0x/ {print \$6}' | sort | tr '\n' ' ')"
[[ \${1:-} != --force && \$now == "\$(cat "\$SEEN" 2>/dev/null)" ]] && exit 0
/usr/bin/hidutil property --set "\$SWAP_MAP" >/dev/null
if [[ \$PC_KEYBOARD == 1 ]]; then
  list | awk '$KBD_AWK' | while read -r v p _; do
    /usr/bin/hidutil property --matching "{\"VendorID\":\$v,\"ProductID\":\$p}" --set "\$PC_SWAP_MAP" >/dev/null
  done
fi
printf '%s' "\$now" > "\$SEEN"
EOF
}

# Clears winkeys' key swaps on every keyboard (used while reading a key, and by undo).
swap_clear_mappings() {
  local v p _
  run /usr/bin/hidutil property --set "$EMPTY_MAP" >/dev/null
  while read -r v p _; do
    [[ -n $v ]] && run /usr/bin/hidutil property --matching "{\"VendorID\":$v,\"ProductID\":$p}" --set "$EMPTY_MAP" >/dev/null
  done < <(external_keyboards)
  rm -f "$STATE_DIR/.keyboards-seen"
}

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
  [[ $quiet == quiet ]] || keyboard_check swap || true
  [[ $quiet == quiet ]] || echo

  # 1) Swap Ctrl and ⌘ now, and keep them swapped (after restarts, and on
  #    keyboards connected later) with a small login item.
  mkdir -p "$(dirname "$AGENT_PLIST")" "$STATE_DIR"
  swap_helper "$(keyboard_layout)" > "$SWAP_HELPER"
  chmod +x "$SWAP_HELPER"
  cat > "$AGENT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$AGENT_LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>$SWAP_HELPER</string>
    </array>
    <key>RunAtLoad</key><true/>
    <key>StartInterval</key><integer>10</integer>
</dict>
</plist>
EOF
  run /bin/bash "$SWAP_HELPER" --force
  run launchctl bootout "gui/$(id -u)/$AGENT_LABEL" 2>/dev/null || true
  run launchctl bootstrap "gui/$(id -u)" "$AGENT_PLIST" 2>/dev/null || true
  ok "Swapped Ctrl and ⌘ on all keyboards, including ones you connect later (stays on after restart)."
  [[ $(keyboard_layout) == pc ]] && ok "Your separate keyboard's Alt key now acts like the Mac's key next to the space bar."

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
    rm -f "$AGENT_PLIST" "$SWAP_HELPER"
    swap_clear_mappings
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
  case $(keyboard_layout) in
    pc)  echo "  Separate keyboard: its Alt key acts as ⌘ and its Windows key as Option, to match the Mac's." ;;
    mac) echo "  Separate keyboard: already matches the Mac, no change needed." ;;
  esac
  if [[ -d $KARABINER_APP ]]; then echo "${D}Karabiner-Elements: installed${N}"; else echo "${D}Karabiner-Elements: not installed${N}"; fi
}

# Menu 7: (re)check the separate keyboard and apply the result to the current mode.
keyboard_setup() {
  local mode; mode=$(current_mode)
  local check=$mode; [[ $mode == karabiner ]] || check=none
  [[ $mode == swap-on ]] && check=swap
  if ! keyboard_check "$check"; then
    warn "No separate keyboard found. Plug it in or turn it on (for Bluetooth, press a key"
    echo "  to wake it up), then run winkeys again and pick 7."
    return 0
  fi
  [[ -n $(keyboard_layout) ]] || return 0
  echo
  case $mode in
    karabiner)   karabiner_apply || true ;;
    swap-on)     install_swap quiet ;;
    swap-paused) echo "${D}This will apply when you switch back to Windows shortcuts (pick 4).${N}" ;;
    none)        echo "${D}Saved. Now pick option 1 or 2 to set up Windows shortcuts.${N}" ;;
  esac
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
  echo "  ${B}7${N}) Set up a separate keyboard (like a Logitech MX Keys) to match the Mac's"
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
    7) keyboard_setup ;;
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
  keyboard|kb)           keyboard_setup ;;
  status)                status ;;
  undo|uninstall|reset)  undo ;;
  rules)                 karabiner_rules_json ;;
  -h|--help|help)        usage ;;
  *)                     die "Unknown command: $1 (try --help)" ;;
esac
