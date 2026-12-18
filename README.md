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

## Using a separate keyboard (like a Logitech MX Keys)

winkeys makes a separate keyboard work exactly like the Mac's own one, so the same keys do the same
thing on both.

1. Connect the keyboard (for Bluetooth, press any key to wake it up).
2. Run winkeys and pick option 1 or 2 as usual. It notices the keyboard and asks you to **press and
   hold the key just left of the space bar** on it. That's all.

If you connect the keyboard later, run winkeys and pick **7) Set up a separate keyboard**.

What winkeys does with that one key press:

- **The key left of the space bar is ⌘** (a Mac-style keyboard): nothing needs changing.
- **It's Alt** (a Windows-style keyboard, or an MX Keys in its PC layout): winkeys makes that Alt
  key act as ⌘ and the Windows key act as Option, only on that keyboard. Alt+Tab, Alt+F4 and every
  other shortcut then work the same on both keyboards. The Mac's own keyboard isn't changed.
- **Option 1** also switches Karabiner on for the keyboard. By default Karabiner skips keyboards that
  also report themselves as a mouse, which many Logitech keyboards and receivers do, so winkeys'
  shortcuts would otherwise do nothing on them.
- **Option 2** re-checks every few seconds, so the swap still works after the keyboard sleeps,
  reconnects over Bluetooth or is plugged into a different port.

If you later change the MX Keys' own layout (holding Fn + O switches it to Mac, Fn + P to PC), run
winkeys and pick 7 again.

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
- **Logitech Options+:** with option 1, Karabiner takes over the keyboard, so a few Logitech-only keys
  set up in Logi Options+ may stop working.

## For the curious

```bash
./winkeys.command karabiner  # option 1
./winkeys.command swap       # option 2
./winkeys.command mac        # normal Mac shortcuts for now
./winkeys.command windows    # Windows shortcuts again
./winkeys.command keyboard   # set up a separate keyboard to match the Mac's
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
  A separate Windows-style keyboard gets one more rule (Option ⇄ ⌘, only on non-Apple, non-built-in
  keyboards), and Karabiner's "Modify events" is switched on for it. Undo restores both.
- **Option 2** swaps the keys with macOS's built-in `hidutil`, adds a login item at
  `~/Library/LaunchAgents/com.winkeys.modifier-swap.plist` that runs `~/.config/winkeys/apply-swap.sh`
  at login and every 10 seconds (it only acts when a keyboard connects or reconnects), and writes
  `~/Library/KeyBindings/DefaultKeyBinding.dict`. Switching to Mac shortcuts removes all of it.
- winkeys records which option you picked in `~/.config/winkeys/`.
