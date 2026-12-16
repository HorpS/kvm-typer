# KVM Typer

Copy-paste for KVM consoles that don't support it. Paste your commands into KVM Typer, click into the remote console (iDRAC, iLO, IPMI, Supermicro and other Java-based viewers), and it types them for you, key by key.

<table align="center">
  <tr>
    <td align="center"><img src="docs/screenshot-windows.png" alt="KVM Typer on Windows 11" width="300"></td>
    <td align="center"><img src="docs/screenshot-macos.png" alt="KVM Typer on macOS" width="300"></td>
  </tr>
  <tr>
    <td align="center"><b>Windows</b></td>
    <td align="center"><b>macOS</b></td>
  </tr>
</table>

## Download

| Your computer | Download |
| --- | --- |
| **Windows** 10 or 11 | [**KVM-Typer-Windows.exe**](https://github.com/HorpS/kvm-typer/releases/latest/download/KVM-Typer-Windows.exe) |
| **Mac** with macOS 26 (Tahoe) or later | [**KVM-Typer-macOS.zip**](https://github.com/HorpS/kvm-typer/releases/latest/download/KVM-Typer-macOS.zip) |

Free and open source. Nothing to install besides the app itself.

### First start on Windows

1. Click the Windows link above. If your browser says the file "isn't commonly downloaded", choose **Keep** (in Edge: **…** → **Keep** → **Show more** → **Keep anyway**).
2. Move `KVM-Typer-Windows.exe` somewhere handy, like your Desktop, and double-click it.
3. If a blue **"Windows protected your PC"** box appears, click **More info**, then **Run anyway**. This appears because the app isn't signed with a paid certificate, and only happens the first time.

### First start on Mac

1. Click the Mac link above, then open your Downloads folder and double-click `KVM-Typer-macOS.zip` to unpack it.
2. Drag **KVM Typer** into your **Applications** folder and double-click it.
3. macOS will say it **can't verify the app**. Click **Done**. Then open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to "KVM Typer was blocked". Confirm with your password. This appears because the app isn't signed with a paid Apple certificate, and only happens the first time.
4. KVM Typer needs permission to press keys. When macOS asks, or when the app shows **Accessibility access needed**, go to **System Settings → Privacy & Security → Accessibility**, turn on **KVM Typer**, then quit and reopen the app.

## How to use

1. Paste your commands into the big text box (or click **Paste**).
2. Click **Type into KVM**.
3. A countdown starts. **Click inside the KVM console window** before it ends.
4. KVM Typer types the text there. Each line ends with Enter, so each command runs. Click **Stop** to end early.

Tip: click the **pin** button to keep KVM Typer above other windows while you work in the console.

### Settings

- **Key delay**: pause between key presses. If letters go missing or appear twice, raise it to 50–100 ms.
- **After Enter**: pause after each line. Raise it if commands need time to finish before the next one.
- **Countdown**: how many seconds you have to click into the console.
- **Press Enter after the last line**: turn off to type the last command without running it, so you can check it first.

### If something goes wrong

- **Wrong symbols** (like `|`, `"`, `@` or `\`): switch your computer's keyboard layout to English (US) before typing. The server's layout should be US too.
- **Some characters are skipped:** only English letters, digits and standard symbols can be typed. The app shows which characters it will skip.
- **Nothing is typed (Windows):** if the KVM viewer runs as administrator, right-click KVM Typer and choose **Run as administrator**.
- **Nothing is typed (Mac):** check the Accessibility switch for KVM Typer in System Settings, then quit and reopen the app.

> **Be careful where you click during the countdown.** The text goes into whichever window is in front. If that's a terminal on your own computer, the commands run there.

## Privacy

KVM Typer works fully offline and never sends anything anywhere. It doesn't save the text you paste; it only remembers its settings. It reads the clipboard only when you click **Paste**, and presses keys only after you click **Type into KVM**.

## For developers

The two versions are separate apps with the same features:

- [`macos/`](macos): Swift and SwiftUI. Build with Xcode Command Line Tools: `cd macos && ./build.sh --install` (or `--zip` to make the release zip).
- [`windows/`](windows): C# and WPF (.NET 10). Built automatically by [GitHub Actions](.github/workflows/windows.yml) on every change; to build locally with the .NET 10 SDK: `cd windows && dotnet publish -c Release -r win-x64 --self-contained -p:PublishSingleFile=true -o out`.

Making a release: push a tag like `v1.1.0`. GitHub builds the Windows file and creates the release; then attach the Mac zip with `gh release upload v1.1.0 macos/KVM-Typer-macOS.zip`.

## License

[MIT](LICENSE): free to use, change and share.
