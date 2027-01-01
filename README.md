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
4. KVM Typer needs permission to press keys. Click **Open Settings** in the app, then, depending on your macOS version (**Apple menu → About This Mac**):
   - **macOS 27.3 or later:** open **System & App Protection Override**, click **+** and add **KVM Typer**. Click the blue **Choose Apps** button and pick only the apps that show your consoles, such as your browser. Set them to **At Any Time** (it may be called **Always**). You don't need **Override System Protections** and its red warnings.
   - **macOS 27.0 to 27.2:** open **Device Control and Data Access** and turn on **KVM Typer**.
   - **macOS 26:** open **Accessibility** and turn on **KVM Typer**.

   If the app still asks after that, quit and reopen it.

## How to use

1. Paste your commands into the big text box (or click **Paste**).
2. Click **Type into KVM**.
3. A countdown starts. **Click inside the KVM console window** before it ends.
4. KVM Typer types the text there. Each line ends with Enter, so each command runs. Press **Esc** or click **Stop** to end early.

Under the text box you can see about how long the typing will take. While it types, you see the time left.

Tip: click the **pin** button to keep KVM Typer above other windows while you work in the console.

### Catch a boot menu or BIOS setup

1. Click the small **repeat** button (two arrows) next to the pin and choose the key. Click it again to go back to typing text.
2. Click **Keep pressing …**, then click inside the KVM console window before the countdown ends.
3. Restart the server. KVM Typer keeps pressing the key until you press **Esc**, click **Stop**, or the **Stop after** time runs out. (If the key you repeat is Esc itself, **Space** stops it.)

Common keys (they can differ between models, so check what the server shows on screen):

| Server | BIOS setup | Boot menu |
| --- | --- | --- |
| Supermicro | Del | F11 |
| Dell | F2 | F11 |
| HPE | F9 | F11 |
| Lenovo | F1 | F12 |
| Intel | F2 | F6 |

### If you stop halfway

After **Esc** or **Stop**, KVM Typer remembers where it was:

- **Continue where it stopped** goes on with the very next character.
- **Retype line …** types the interrupted line again from its start. Clear the half-typed line in the console first (**Ctrl+U** or **Ctrl+C** in most shells).
- **Start over** types everything from the beginning.

Changing the text clears this.

### One line at a time

Turn on **Wait after each line** in Settings. After every command KVM Typer waits, so you can check the result. Press **Ctrl+Enter** (Mac: **⌘ Return**) in the console window for the next line, or click **Next line**.

### Check for lost keys

Slow consoles sometimes drop a key. Turn on **Check each line before pressing Enter** in Settings, and KVM Typer compares every line with what the console shows. If letters, digits or slashes are missing, it stops *before* pressing Enter, so a damaged command never runs. Look at the line, then press **Ctrl+Enter** (Mac: **⌘ Return**) to go on, or **Esc** to stop and fix it.

- It reads the screen the way a person would, so now and then it stops at a line that is fine, or misses a lost key. Other symbols, like `-` or `|`, and upper or lower case aren't checked.
- At a password prompt it says **Can't see line …**, because consoles don't show passwords.
- Very short lines, and lines with Tab or special keys, aren't checked.

### Copy text out of the console

Choose **⋯ → Copy text from the console**, then drag a box around the text, with a little space on each side. KVM Typer reads it and shows it to you, so you can correct it before copying. `0` and `O`, or `1` and `l`, are easy to mix up, so compare serial numbers and keys with the screen.

### Type the clipboard from anywhere

Turn on **⋯ → Type the clipboard with Ctrl+Alt+V** (Mac: **⌃⌥⌘V**). Then copy a command, click into the console and press the shortcut. KVM Typer only has to be open, and there is no countdown.

It doesn't press Enter at the end, so you can look at the command and press Enter yourself. If you copied several lines, the ones before the last do run.

### Servers with another keyboard

KVM Typer has to know which keyboard the *server* is set to, or symbols like `/`, `-` and `|` come out wrong. Choose it under **⋯ → Server keyboard**: English (US or UK), Belgian, Danish, French, German, Italian, Norwegian, Portuguese, Spanish, Swedish, Finnish or Swiss German.

- BIOS screens and boot menus almost always use English (US), whatever the server is set to later.
- On Windows servers with a French or Spanish keyboard, `~` (and on French also `` ` ``) is an accent key: a space right after it disappears, and `` `a `` turns into `à`. Check such lines before you press Enter.
- For Linux servers without accent keys, choose **German (no dead keys)**.
- Some console viewers translate the keyboard themselves. If the symbols are still wrong, set your own computer and the viewer to English (US) and try again.

### Special keys

Write a key in capitals inside braces, and KVM Typer presses it instead of typing it. You can also pick one from **⋯ → Insert key**.

| Write | What it does |
| --- | --- |
| `{F1}` … `{F12}`, `{ENTER}`, `{ESC}`, `{TAB}`, `{SPACE}`, `{BACKSPACE}`, `{DEL}`, `{INS}` | Presses that key |
| `{UP}`, `{DOWN}`, `{LEFT}`, `{RIGHT}`, `{HOME}`, `{END}`, `{PGUP}`, `{PGDN}` | Moves around in menus |
| `{DOWN 3}` | Presses it 3 times (up to 50) |
| `{CTRL+C}`, `{CTRL+ALT+F2}`, `{SHIFT+TAB}` | Key combinations with `CTRL`, `ALT` and `SHIFT` |
| `{WAIT 5}` | Waits 5 seconds (up to 600) |

- A line with only special keys doesn't press Enter at the end. Add `{ENTER}` where you need it.
- Everything else in braces is typed as it is, so scripts with `${HOME}`, `{a,b}` or `{print $1}` are safe. If your text really contains something like `{F2}`, turn off **⋯ → Press keys written like {F2}**.
- Some combinations are taken by your own computer before they reach the console, such as Alt+Tab, or Ctrl+Alt+Del on Windows. Use the console's own menu for those.

### Snippets

Keep your own list of commands you use often. Click the **bookmark** button next to **⋯**:

- **Save text as snippet** saves what is in the text box. Later, pick it from the same menu to use it again.
- **Edit snippet** changes its name or text, or deletes it.
- **Export snippets** and **Import snippets** share the list with a colleague or another computer, also between Windows and Mac. Importing adds to your list and never replaces anything. Look over commands you got from someone else before you type them.

Write the parts that change in capitals, like `ip addr add {IP}/24 dev {INTERFACE}`, and KVM Typer asks for them each time.

Snippets are saved as plain text on your computer, and stay there when you update KVM Typer. Don't put passwords in them.

### Hide what you paste

**⋯ → Hide text** shows dots instead of the text, for example for a password while you share your screen. The console may still show what's typed there.

### Built-in safety

- **Only the window you chose:** KVM Typer remembers which window is in front when the countdown ends and types only there. If another window comes to the front, it pauses, and goes on about a second after you click back into the console. If the console closes, it stops. (Very rarely, a key sent at the exact moment you click away gets lost, so glance at the current line before you go back.)
- **Esc stops it from any window.** While KVM Typer is typing, Esc goes to KVM Typer and not to the server. The rest of the time, Esc works as usual.
- **Caps Lock:** it can swap upper and lower case in your commands, so KVM Typer warns you and waits until you turn it off.
- **Your own keys:** it also waits while you hold Ctrl, Alt, Cmd or the Windows key, so they can't mix with what it types.

If your console runs in a browser, stay on its tab: KVM Typer can tell windows apart, but not tabs inside one window.

### Settings

- **Key delay**: pause between key presses. If letters go missing or appear twice, raise it to 50–100 ms.
- **After Enter**: pause after each line. Raise it if commands need time to finish before the next one.
- **Countdown**: how many seconds you have to click into the console.
- **Press Enter after the last line**: turn off to type the last command without running it, so you can check it first.
- **Check each line before pressing Enter**: see [Check for lost keys](#check-for-lost-keys).
- **Wait after each line**: see [One line at a time](#one-line-at-a-time).
- **Press every** and **Stop after** (Repeat a key): how often the key is pressed, and when it stops by itself.

### If something goes wrong

- **It says "Paused":** click back into the console window, or turn off Caps Lock, depending on what the message says.
- **Wrong symbols** (like `|`, `"`, `@` or `\`): choose the server's keyboard under **⋯ → Server keyboard**. If that doesn't help, switch your own computer to English (US) before typing.
- **Some characters are skipped:** the chosen keyboard has no key for them. The app shows which characters it will skip.
- **Screen Recording access needed (Mac):** checking lines and copying text need to see the console. Turn on KVM Typer in **System Settings → Privacy & Security → Screen & System Audio Recording**, then quit and reopen the app. macOS may ask you to confirm this again from time to time.
- **Windows has no text recognition for your language:** add English under **Settings → Time & language → Language & region**.
- **Nothing is typed (Windows):** if the KVM viewer runs as administrator, right-click KVM Typer and choose **Run as administrator**.
- **It says an app "isn't allowed yet" (Mac, macOS 27.3 or later):** that app isn't on KVM Typer's list. If macOS asks, allow it. Otherwise go to **System Settings → Privacy & Security → System & App Protection Override**, click **ⓘ** next to KVM Typer and add the app. Then start again. If your console's app can't be picked there, the only other way is **Override System Protections**, which gives KVM Typer much wider access than it needs.
- **It asks for permission although the switch is on (Mac, before macOS 27.3):** the switch still belongs to an older version. Click **Open Settings** in KVM Typer, then turn the switch on again. If that doesn't help, select KVM Typer in that list, remove it with **−**, and reopen the app.

> **Be careful where you click during the countdown.** The text goes into whichever window is in front when it ends. If that's a terminal on your own computer, the commands run there.

## Privacy

KVM Typer works fully offline and never sends anything anywhere. It doesn't save the text you paste, only its settings and the snippets you choose to save. It reads the clipboard only when you click **Paste** or press the shortcut, and presses keys only after you start it.

It looks at the screen only when you copy text from the console or have line checking turned on. The text is recognized on your own computer, and the pictures aren't kept.

## For developers

The two versions are separate apps with the same features:

- [`macos/`](macos): Swift and SwiftUI. Build with Xcode Command Line Tools: `cd macos && ./build.sh --install`.
- [`windows/`](windows): C# and WPF (.NET 10). Build with the .NET 10 SDK: `cd windows && dotnet publish -c Release -r win-x64 --self-contained -p:PublishSingleFile=true -o out`.

[GitHub Actions](.github/workflows/build.yml) builds both on every change.

**Making a release:** set the new version in `macos/Info.plist` and `windows/KVMTyper.csproj`, then push a tag like `v1.2.0`. GitHub builds both apps and publishes the release once both are ready.

**Mac signing:** every release is signed with the same self-made certificate, so macOS keeps the Accessibility permission after an update. It was created once with `macos/setup_signing.sh`. If it is ever lost and replaced, users have to allow the app again.

## License

[MIT](LICENSE): free to use, change and share.
