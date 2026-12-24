# KVM Typer

Copy-paste for KVM consoles that don't support it. Paste your commands into KVM Typer, click into the remote console (iDRAC, iLO, IPMI, Supermicro and other Java-based viewers), and it types them for you, key by key. It can also keep pressing one key, like F11 or Del, so you don't miss the boot menu while a server restarts.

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

Free and open source. Nothing to install besides the app itself. Need an older version? Every release stays available on the [releases page](https://github.com/HorpS/kvm-typer/releases).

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

Under the text box you can see about how long the typing will take. While it types, you see the time left.

Tip: click the **pin** button to keep KVM Typer above other windows while you work in the console.

### Catch a boot menu or BIOS setup

1. Click the small **repeat** button (two arrows) next to the pin and choose the key. Click it again to go back to typing text.
2. Click **Keep pressing …**, then click inside the KVM console window before the countdown ends.
3. Restart the server. KVM Typer keeps pressing the key until you click **Stop** or the **Stop after** time runs out.

It pauses while KVM Typer itself is the window in front, so click back into the console if you leave it.

Common keys (they can differ between models, so check what the server shows on screen):

| Server | BIOS setup | Boot menu |
| --- | --- | --- |
| Supermicro | Del | F11 |
| Dell | F2 | F11 |
| HPE | F9 | F11 |
| Lenovo | F1 | F12 |
| Intel | F2 | F6 |

### Settings

- **Key delay**: pause between key presses. If letters go missing or appear twice, raise it to 50–100 ms.
- **After Enter**: pause after each line. Raise it if commands need time to finish before the next one.
- **Countdown**: how many seconds you have to click into the console.
- **Press Enter after the last line**: turn off to type the last command without running it, so you can check it first.
- **Press every** and **Stop after** (Repeat a key): how often the key is pressed, and when it stops by itself.

### If something goes wrong

- **Wrong symbols** (like `|`, `"`, `@` or `\`): switch your computer's keyboard layout to English (US) before typing. The server's layout should be US too.
- **Some characters are skipped:** only English letters, digits and standard symbols can be typed. The app shows which characters it will skip.
- **Nothing is typed (Windows):** if the KVM viewer runs as administrator, right-click KVM Typer and choose **Run as administrator**.
- **Nothing is typed (Mac):** check the Accessibility switch for KVM Typer in System Settings, then quit and reopen the app.

> **Be careful where you click during the countdown.** The text goes into whichever window is in front. If that's a terminal on your own computer, the commands run there.

## Privacy

KVM Typer works fully offline and never sends anything anywhere. It doesn't save the text you paste; it only remembers its settings. It reads the clipboard only when you click **Paste**, and presses keys only after you start it.

## For developers

The two versions are separate apps with the same features:

- [`macos/`](macos): Swift and SwiftUI. Build with Xcode Command Line Tools: `cd macos && ./build.sh --install`.
- [`windows/`](windows): C# and WPF (.NET 10). Build with the .NET 10 SDK: `cd windows && dotnet publish -c Release -r win-x64 --self-contained -p:PublishSingleFile=true -o out`.

[GitHub Actions](.github/workflows/build.yml) builds both on every change.

**Making a release:** set the new version in `macos/Info.plist` and `windows/KVMTyper.csproj`, then push a tag like `v1.2.0`. GitHub builds both apps and publishes the release once both are ready.

**Mac signing:** every release is signed with the same self-made certificate, so macOS keeps the Accessibility permission after an update. It was created once with `macos/setup_signing.sh`. If it is ever lost and replaced, users have to allow the app again.

## License

[MIT](LICENSE): free to use, change and share.
