# KVM Typer

A small macOS app that types text into a remote KVM console (iDRAC, iLO, IPMI and other Java-based viewers) as real key presses, for consoles where copy-paste doesn't work and SSH isn't available.

<p align="center"><img src="docs/screenshot.png" alt="KVM Typer window" width="400"></p>

## Usage

1. Paste your commands into the text box.
2. Click **Type into KVM** (or press ⌘↩).
3. During the countdown, click inside the KVM console window.
4. The text is typed key by key; each line ends with Enter. Click **Stop** to abort.

Click the pin button (or press ⌘P) to keep KVM Typer above other windows, so it stays visible while you work in the KVM console.

Settings:

- **Key delay**: pause between key presses. Raise it if characters get lost or doubled.
- **After Enter**: pause after each line, for commands that take a while.
- **Countdown**: how long you have to click into the KVM window.
- **Press Enter after the last line**: turn off to type the last command without running it.

## Requirements and limits

- macOS 26 (Tahoe) or later — the interface uses Liquid Glass.
- The app needs **Accessibility** permission (System Settings → Privacy & Security → Accessibility) to send key presses. After rebuilding the app, remove its old entry there and add it again.
- Keys are sent using the US keyboard layout. Set your Mac's input source to English (US/ABC) and make sure the server uses a US layout too.
- Only English letters, digits and standard symbols can be typed. Smart quotes and dashes are converted to plain ones; other characters are skipped (the app warns you first).

## Building

Requires Xcode Command Line Tools (`xcode-select --install`).

```bash
./build.sh            # builds "KVM Typer.app" in this folder
./build.sh --install  # builds and copies it to ~/Applications
```

## Files

- `KVMTyper.swift`: the whole app (SwiftUI).
- `make_icon.swift`: draws the app icon.
- `Info.plist`: app bundle settings.
- `build.sh`: build script.

## License

MIT, see [LICENSE](LICENSE).

## Privacy and safety

- The app has no network access and sends nothing anywhere. It doesn't save your text; only the slider and toggle settings are remembered.
- It reads the clipboard only when you click **Paste**.
- It needs Accessibility permission, which lets it press keys in other apps. It only does that after you click **Type into KVM**, and only for the text in its box.
- **Watch where you click during the countdown.** The text is typed into whichever window is in front. If that's a local Terminal instead of the KVM console, your commands will run on your Mac.
- Build the app from this source yourself rather than running a prebuilt copy from someone else, since any app you grant Accessibility access to can control your keyboard.
