# KVM Typer

A small app for macOS and Windows that types text into a remote KVM console (iDRAC, iLO, IPMI and other Java-based viewers) as real key presses, for consoles where copy-paste doesn't work and SSH isn't available.

<p align="center"><img src="docs/screenshot.png" alt="KVM Typer window on macOS" width="400"></p>

## Usage

1. Paste your commands into the text box.
2. Click **Type into KVM** (⌘↩ on Mac, Ctrl+Enter on Windows).
3. During the countdown, click inside the KVM console window.
4. The text is typed key by key; each line ends with Enter. Click **Stop** to abort (Esc on Windows).

Click the pin button (⌘P / Ctrl+P) to keep KVM Typer above other windows, so it stays visible while you work in the KVM console.

Settings:

- **Key delay**: pause between key presses. Raise it if characters get lost or doubled.
- **After Enter**: pause after each line, for commands that take a while.
- **Countdown**: how long you have to click into the KVM window.
- **Press Enter after the last line**: turn off to type the last command without running it.

Limits on both systems:

- Set your computer's keyboard layout to English (US) while typing, and make sure the server uses a US layout too. Otherwise symbols like `|`, `"`, `@` and `\` can come out wrong.
- Only English letters, digits and standard symbols can be typed. Smart quotes and dashes are converted to plain ones; other characters are skipped (the app warns you first).

## macOS

Files are in [`macos/`](macos).

- Requires macOS 26 (Tahoe) or later. The interface uses Liquid Glass.
- Needs **Accessibility** permission (System Settings → Privacy & Security → Accessibility) to send key presses. After rebuilding the app, remove its old entry there and add it again.

Build it with Xcode Command Line Tools (`xcode-select --install`):

```bash
cd macos
./build.sh            # builds "KVM Typer.app" in this folder
./build.sh --install  # builds and copies it to ~/Applications
```

## Windows

Files are in [`windows/`](windows). It's a WPF app (.NET 10) with the Windows 11 Fluent look; it follows your light/dark setting.

- Works on Windows 10 and 11 (64-bit). No install and no permissions needed: it's a single `KVMTyper.exe`.
- Windows doesn't let a normal app type into a window that runs as administrator. If your KVM viewer runs elevated, run KVM Typer as administrator too.

**Download:** every push builds `KVMTyper.exe` on GitHub Actions. Get it from the latest [release](../../releases) if there is one, or from the latest successful run under [Actions → Windows build](../../actions/workflows/windows.yml) (artifact `KVMTyper-windows-x64`, requires a GitHub login).

Windows SmartScreen may warn that the app is from an unknown publisher, because it isn't code-signed. Choose **More info → Run anyway** if you trust the build.

**Build it yourself** with the [.NET 10 SDK](https://dotnet.microsoft.com/download):

```bash
cd windows
dotnet publish -c Release -r win-x64 --self-contained -p:PublishSingleFile=true -o out
```

## Privacy and safety

- The app has no network access and sends nothing anywhere. It doesn't save your text; only the slider and toggle settings are remembered.
- It reads the clipboard only when you click **Paste**.
- It presses keys in other apps only after you click **Type into KVM**, and only for the text in its box.
- **Watch where you click during the countdown.** The text is typed into whichever window is in front. If that's a local terminal instead of the KVM console, your commands will run on your own computer.
- Build the app from this source yourself, or use the builds from this repository's GitHub Actions, rather than running a copy from someone else. On macOS, any app you grant Accessibility access to can control your keyboard.

## License

MIT, see [LICENSE](LICENSE).
