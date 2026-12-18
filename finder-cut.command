#!/usr/bin/env bash
# finder-cut — cut and paste files in Finder, like in Windows File Explorer.
# https://github.com/agopaluni/winkeys
#
# In Finder:  ⌘X on files  → marks them as cut (they're copied, nothing moves yet)
#             ⌘V           → moves them here (Finder's own "Move Item Here")
#             Esc or ⌘C    → cancels the cut
# With winkeys turned on, Ctrl+X / Ctrl+V do the same.
#
# Only active in Finder. Uses Karabiner-Elements (free). Undo removes everything.
#
#   ./finder-cut.command          menu
#   ./finder-cut.command on       turn it on
#   ./finder-cut.command status   show whether it's on
#   ./finder-cut.command off      remove it
#
# Or without downloading anything:
#   bash <(curl -fsSL https://raw.githubusercontent.com/agopaluni/winkeys/main/finder-cut.command)

set -euo pipefail

VERSION="1.0.0"
RULE_PREFIX="[finder-cut]"
WINKEYS_PREFIX="[winkeys]"
CUT_VAR="finder_cut_pending"
WINKEYS_MAC_VAR="winkeys_mac_mode"
KARABINER_APP="/Applications/Karabiner-Elements.app"
KARABINER_DIR="$HOME/.config/karabiner"
KARABINER_CFG="$KARABINER_DIR/karabiner.json"
KARABINER_ASSET="$KARABINER_DIR/assets/complex_modifications/finder-cut.json"
WINKEYS_ASSET="$KARABINER_DIR/assets/complex_modifications/winkeys-windows-shortcuts.json"
WINKEYS_SWAP_AGENT="$HOME/Library/LaunchAgents/com.winkeys.modifier-swap.plist"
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
ask()  {
  local reply=""
  if [[ -r /dev/tty ]]; then read -r -p "$1" reply </dev/tty || true; else read -r -p "$1" reply || true; fi
  printf -v "$2" '%s' "$reply"
}

usage() {
  cat <<'EOF'
finder-cut — cut and paste files in Finder, like in Windows File Explorer

  finder-cut.command          menu
  finder-cut.command on       turn it on
  finder-cut.command status   show whether it's on
  finder-cut.command off      remove it

In Finder: ⌘X cuts files, ⌘V moves them, Esc cancels.
With winkeys on, Ctrl+X / Ctrl+V do the same.
EOF
}

[[ $(uname) == Darwin ]] || die "finder-cut only runs on macOS."

winkeys_karabiner_on() {
  [[ -f $WINKEYS_ASSET ]] || { [[ -f $KARABINER_CFG ]] && grep -qF "$WINKEYS_PREFIX" "$KARABINER_CFG"; }
}

# ───────────────────────── Karabiner rule ─────────────────────────
FINDER='{"type":"frontmost_application_if","bundle_identifiers":["^com\\.apple\\.finder$"]}'
NOTE_ON='{"set_notification_message":{"id":"finder-cut","text":"✂︎ Cut — paste in another folder to move it there (Esc cancels)"}}'
NOTE_OFF='{"set_notification_message":{"id":"finder-cut","text":""}}'
setvar() { printf '{"set_variable":{"name":"%s","value":%s}}' "$CUT_VAR" "$1"; }

# m KEY MODIFIER EXTRA_CONDITIONS TO_JSON
m() {
  printf '{"type":"basic","from":{"key_code":"%s","modifiers":{"mandatory":%s}},"conditions":[%s%s],"to":[%s]}' \
    "$1" "$2" "$FINDER" "$3" "$4"
}

# The cut / paste / cancel trio for one modifier (⌘, or Ctrl when winkeys is on).
trio() { # trio MODIFIER EXTRA_CONDITIONS
  local mod=$1 extra=$2 pending
  pending=",{\"type\":\"variable_if\",\"name\":\"$CUT_VAR\",\"value\":1}"
  # Cut: copy the files and remember that this was a cut.
  m x "[\"$mod\"]" "$extra" "{\"key_code\":\"c\",\"modifiers\":[\"command\"]},$(setvar 1),$NOTE_ON"
  printf ','
  # Paste after a cut: Finder's "Move Item Here" (⌘⌥V).
  m v "[\"$mod\"]" "$extra$pending" "{\"key_code\":\"v\",\"modifiers\":[\"command\",\"option\"]},$(setvar 0),$NOTE_OFF"
  printf ','
  # A normal copy cancels a pending cut.
  m c "[\"$mod\"]" "$extra" "{\"key_code\":\"c\",\"modifiers\":[\"command\"]},$(setvar 0),$NOTE_OFF"
}

rules_json() { # rules_json with_ctrl(0|1)
  local manips esc
  manips=$(trio command "")
  if [[ $1 == 1 ]]; then
    # Ctrl versions only while winkeys is in Windows mode.
    manips+=",$(trio control ",{\"type\":\"variable_unless\",\"name\":\"$WINKEYS_MAC_VAR\",\"value\":1}")"
  fi
  esc=$(m escape '[]' ",{\"type\":\"variable_if\",\"name\":\"$CUT_VAR\",\"value\":1}" "{\"key_code\":\"escape\"},$(setvar 0),$NOTE_OFF")
  local desc="Cut and paste files in Finder (⌘X then ⌘V"
  [[ $1 == 1 ]] && desc+=", or Ctrl+X then Ctrl+V"
  desc+=")"
  printf '{"title":"Cut and paste files in Finder (finder-cut)","rules":[{"description":"%s %s","manipulators":[%s,%s]}]}\n' \
    "$RULE_PREFIX" "$desc" "$manips" "$esc"
}

# Adds our rule at the TOP of the selected profile (so it wins over winkeys'
# Ctrl+X → ⌘X), or removes it from every profile.
karabiner_merge() { # add|remove
  local js; js=$(mktemp -t finder-cut).js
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
    prof.complex_modifications.rules.unshift(...JSON.parse(read(assetPath)).rules);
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

# ───────────────────────── commands ─────────────────────────
turn_on() {
  if [[ -f $WINKEYS_SWAP_AGENT ]]; then
    warn "winkeys is in no-install mode (Ctrl and ⌘ swapped), which finder-cut can't work with."
    echo "  Switch winkeys to option 1 (Karabiner) first, then run finder-cut again."
    return 1
  fi
  if [[ ! -d $KARABINER_APP && -z ${WINKEYS_SKIP_APP_CHECK:-} ]]; then
    warn "finder-cut needs Karabiner-Elements, a free keyboard app."
    if command -v brew >/dev/null; then
      ask "Install it now with Homebrew? [y/N] " a
      [[ $a =~ ^[Yy] ]] && brew install --cask karabiner-elements
    fi
    if [[ ! -d $KARABINER_APP ]]; then
      echo
      echo "${B}Opening the Karabiner-Elements website for you. Then:${N}"
      echo "  1. Click Download, open the downloaded file and install it."
      echo "  2. Open Karabiner-Elements and allow every permission it asks for."
      echo "  3. Run finder-cut again."
      run open "https://karabiner-elements.pqrs.org/" 2>/dev/null || true
      return 1
    fi
  fi

  local with_ctrl=0
  winkeys_karabiner_on && with_ctrl=1

  mkdir -p "$(dirname "$KARABINER_ASSET")"
  rules_json "$with_ctrl" > "$KARABINER_ASSET"

  if [[ ! -f $KARABINER_CFG ]]; then
    run open -a "Karabiner-Elements" 2>/dev/null || true
    warn "Karabiner hasn't created its settings yet. Open Karabiner-Elements, allow its"
    echo "  permissions, then go to Complex Modifications → Add predefined rule and"
    echo "  enable \"Cut and paste files in Finder (finder-cut)\"."
    return 0
  fi

  cp "$KARABINER_CFG" "$KARABINER_CFG.finder-cut-backup"
  local res; res=$(karabiner_merge add)
  case $res in
    OK:*) ok "Cut and paste is on in Finder (Karabiner profile \"${res#OK:}\").";;
    *)    warn "Couldn't turn it on automatically ($res)."
          echo "  In Karabiner-Elements: Complex Modifications → Add predefined rule → finder-cut."
          return 1;;
  esac
  echo
  echo "${B}In Finder:${N}"
  if [[ $with_ctrl == 1 ]]; then
    echo "  Ctrl+X (or ⌘X) on files     cut them"
    echo "  Ctrl+V (or ⌘V) in a folder  move them there"
  else
    echo "  ⌘X on files     cut them"
    echo "  ⌘V in a folder  move them there"
  fi
  echo "  Esc             cancel the cut"
  echo "${D}A small message shows while something is cut. Nothing moves until you paste.${N}"
  echo "${D}While renaming a file, X copies the text instead of cutting it.${N}"
  if [[ $with_ctrl == 0 ]]; then
    echo "${D}If you set up winkeys later, run finder-cut again to add Ctrl+X / Ctrl+V.${N}"
  fi
}

turn_off() {
  local did=0
  if [[ -f $KARABINER_ASSET ]]; then rm -f "$KARABINER_ASSET"; did=1; fi
  if [[ -f $KARABINER_CFG ]] && grep -qF "$RULE_PREFIX" "$KARABINER_CFG"; then
    cp "$KARABINER_CFG" "$KARABINER_CFG.finder-cut-backup"
    local res; res=$(karabiner_merge remove)
    [[ $res == OK:* ]] || warn "Couldn't edit karabiner.json ($res); remove the [finder-cut] rule in Karabiner."
    did=1
  fi
  if [[ $did == 1 ]]; then ok "finder-cut is off. ⌘X and ⌘V in Finder work as usual again."
  else echo "finder-cut isn't on, so there's nothing to remove."; fi
}

status() {
  if [[ -f $KARABINER_CFG ]] && grep -qF "$RULE_PREFIX" "$KARABINER_CFG"; then
    if grep -qF "Ctrl+X then Ctrl+V" "$KARABINER_CFG"; then
      ok "finder-cut is on: ⌘X or Ctrl+X cuts files in Finder, ⌘V or Ctrl+V moves them."
    else
      ok "finder-cut is on: ⌘X cuts files in Finder, ⌘V moves them."
      winkeys_karabiner_on && warn "winkeys is on too: run finder-cut again to add Ctrl+X / Ctrl+V."
    fi
  elif [[ -f $KARABINER_ASSET ]]; then
    warn "finder-cut is saved but not turned on. Enable it in Karabiner under Complex Modifications."
  else
    echo "finder-cut is off."
  fi
  [[ -f $WINKEYS_SWAP_AGENT ]] && warn "winkeys is in no-install mode, which finder-cut can't work with."
  return 0
}

menu() {
  echo
  echo "${B}finder-cut${N} ${D}$VERSION${N} — cut and paste files in Finder, like Windows"
  echo
  echo "  ${B}1${N}) Turn on"
  echo "  ${B}2${N}) Show whether it's on"
  echo "  ${B}3${N}) Turn off"
  echo "  ${B}q${N}) Quit"
  echo
  ask "Choose: " c
  echo
  case $c in
    1) turn_on || true ;;
    2) status ;;
    3) turn_off ;;
    *) exit 0 ;;
  esac
}

case ${1:-menu} in
  menu)                       menu ;;
  on|install)                 turn_on ;;
  off|undo|uninstall)         turn_off ;;
  status)                     status ;;
  rules)                      rules_json "${2:-0}" ;;
  -h|--help|help)             usage ;;
  *)                          die "Unknown command: $1 (try --help)" ;;
esac
