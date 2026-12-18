# winkeys: Windows shortcuts on your Mac

Just switched from Windows? winkeys makes your Mac respond to the shortcuts you already know:
**Ctrl+C, Ctrl+V, Ctrl+Z, Ctrl+S, Home, End, Ctrl+arrows, Alt+F4** and more.
You can switch back to normal Mac shortcuts whenever you like, and undo everything at any time.

## Install

### Option A: paste one line (easiest)

1. Open **Terminal**. Press ⌘+Space, type `Terminal` and press Return.
2. Paste this line and press Return:

   ```bash
   bash <(curl -fsSL https://raw.githubusercontent.com/agopaluni/winkeys/main/winkeys.command)
   ```

3. Type `1` and press Return. If you'd rather not install anything, type `2` instead (see below).

### Option B: download and double-click

1. Click the green **Code** button at the top of this page, then **Download ZIP**.
2. Open the downloaded zip, then double-click **winkeys.command** in the folder it creates.
3. The first time, macOS says it can't verify the file. Click **Done**.
   Then go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to
   "winkeys.command". Double-click the file again and click **Open**.
4. Type `1` and press Return.

## Option 1 or 2?

**Option 1 (recommended)** uses [Karabiner-Elements](https://karabiner-elements.pqrs.org), a free and
widely used keyboard app. If you don't have it, winkeys opens its website. Install it, open it once,
allow the permissions it asks for, then run winkeys again and pick 1.

**Option 2** needs nothing installed. It swaps the Ctrl and ⌘ keys, which is simpler but blunter.

| | **Option 1 (Karabiner)** | **Option 2 (no install)** |
|---|---|---|
| Ctrl+C / V / X / Z / A / S / F / T / W / N / P / R / L … | ✅ | ✅ |
| Ctrl+Y redo | ✅ | — |
| Home / End, Ctrl+Home / End | ✅ every app | ✅ Apple and most Mac apps |
| Ctrl+← / → jump a word, Ctrl+Backspace delete a word | ✅ every app | ✅ Apple and most Mac apps |
| Alt+F4 quit, Ctrl+Shift+Esc force quit, Print Screen | ✅ | — |
| Alt+Tab to switch apps (key beside the space bar + Tab) | ✅ | ❌ use the far-left key + Tab |
| Terminal, VMs and Remote Desktop keep the real Ctrl key | ✅ | ❌ |
| Switch between Windows and Mac shortcuts | ✅ instantly, with **Ctrl+Option+⌘+W** | ✅ from the winkeys menu |

Picking one option turns the other off.

## Switching between Windows and Mac shortcuts

Handy if you still use a Windows PC sometimes, or someone else borrows your Mac.

- **Option 1:** press **Ctrl + Option + ⌘ + W**. A message on screen says "Mac shortcuts" or
  "Windows shortcuts". Press it again to switch back. Restarting the Mac always turns Windows shortcuts back on.
- **Option 2:** run winkeys and pick **3) Switch to Mac shortcuts** or **4) Switch back to Windows shortcuts**.
  The choice stays after a restart.

You can do the same from either mode by running winkeys with `mac` or `windows` on the end, for example:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/agopaluni/winkeys/main/winkeys.command) mac
```

## Undo

Run winkeys again (either way above) and pick **6) Undo everything**. Your Mac goes back to its normal
shortcuts. winkeys removes only what it added, and it restores any settings it backed up.

## Bonus: cut and paste files in Finder

On Windows you cut a file with Ctrl+X and paste it somewhere else to move it. Finder doesn't do that.
**finder-cut** adds it, and it works only inside Finder:

| In Finder | What happens |
|---|---|
| **⌘X** on files (or **Ctrl+X** with winkeys) | They're marked as cut and a small "✂︎ Cut" message appears. Nothing moves yet. |
| **⌘V** in another folder (or **Ctrl+V**) | They move there, using Finder's own *Move Item Here*. |
| **Esc**, or copying something else | Cancels the cut. |

Turn it on by pasting this into Terminal and picking 1:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/agopaluni/winkeys/main/finder-cut.command)
```

Or double-click **finder-cut.command** from the ZIP. To remove it, run it again and pick **3) Turn off**.

- It needs Karabiner-Elements, the same free app as winkeys option 1. Without winkeys, it adds only ⌘X / ⌘V.
- If you set up winkeys *after* finder-cut, run finder-cut again so Ctrl+X / Ctrl+V work too.
- It doesn't work alongside winkeys option 2 (the Ctrl/⌘ swap).
- While you're renaming a file, X copies the selected text instead of cutting it.

## Good to know

- **Option 1:** Ctrl+← / → no longer switch between desktops. Use Ctrl+↑ or a three-finger swipe instead.
- **Option 2:** quit and reopen your apps so Home / End take effect. It also replaces any other key
  remapping you set up with `hidutil`.
- **Using a Windows (PC) keyboard?** Also go to **System Settings → Keyboard → Keyboard Shortcuts →
  Modifier Keys**, pick that keyboard, and swap **Option** and **Command**. Alt then sits where ⌘ would be.

## For the curious

```bash
./winkeys.command karabiner  # option 1
./winkeys.command swap       # option 2
./winkeys.command mac        # normal Mac shortcuts for now
./winkeys.command windows    # Windows shortcuts again
./winkeys.command status     # what's set up
./winkeys.command undo       # back to normal
./finder-cut.command on      # Finder cut and paste (also: status, off)
./tests/test.sh              # run the tests (safe: uses a throwaway fake home folder)
./tests/test-finder-cut.sh   # finder-cut's tests
./tests/demo.sh              # try the menu without changing anything on your Mac
```

Everything is in the single file [`winkeys.command`](winkeys.command), a plain shell script you can read.
- **Option 1** writes Karabiner rules to `~/.config/karabiner/` and backs up your `karabiner.json` first.
  The switch shortcut flips a Karabiner variable (`winkeys_mac_mode`) that every rule checks.
- **Option 2** swaps the keys with macOS's built-in `hidutil`, adds a login item at
  `~/Library/LaunchAgents/com.winkeys.modifier-swap.plist` to reapply the swap after a restart, and writes
  `~/Library/KeyBindings/DefaultKeyBinding.dict`. Switching to Mac shortcuts removes all three.
- winkeys records which option you picked in `~/.config/winkeys/`.
