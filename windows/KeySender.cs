using System.Runtime.InteropServices;

namespace KVMTyper;

/// Sends text as real key presses (virtual key + scan code) with SendInput,
/// which Java KVM consoles accept even when clipboard paste doesn't work.
static class KeySender
{
    const uint INPUT_KEYBOARD = 1;
    const uint KEYEVENTF_EXTENDEDKEY = 0x0001;
    const uint KEYEVENTF_KEYUP = 0x0002;

    [StructLayout(LayoutKind.Sequential)]
    struct INPUT { public uint type; public InputUnion U; }

    [StructLayout(LayoutKind.Explicit)]
    struct InputUnion
    {
        [FieldOffset(0)] public MOUSEINPUT mi;
        [FieldOffset(0)] public KEYBDINPUT ki;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo; }

    [StructLayout(LayoutKind.Sequential)]
    struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr dwExtraInfo; }

    [DllImport("user32.dll", SetLastError = true)]
    static extern uint SendInput(uint nInputs, INPUT[] pInputs, int cbSize);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern short VkKeyScanW(char ch);

    [DllImport("user32.dll")]
    static extern uint MapVirtualKeyW(uint uCode, uint uMapType);

    static readonly (char, string)[] Smart =
    [
        ('“', "\""), ('”', "\""), ('„', "\""), ('‘', "'"), ('’', "'"),
        ('—', "-"), ('–', "-"), (' ', " "), ('…', "..."),
    ];

    /// Converts line endings and "smart" punctuation to plain characters.
    public static string Normalize(string s)
    {
        s = s.Replace("\r\n", "\n").Replace('\r', '\n');
        foreach (var (a, b) in Smart) s = s.Replace(a.ToString(), b);
        return s;
    }

    static Dictionary<char, Layout.Stroke>? strokes;

    /// Types for a server with this keyboard; an empty name means the same one as this PC.
    public static void UseLayout(string id) => strokes = Layout.All.FirstOrDefault(l => l.Id == id)?.Strokes();

    /// How a character is typed: the key, what to hold down, and whether it's an accent key that needs Space after it.
    public record Stroke(SpecialKeys.Key Key, ushort[] Modifiers, bool Dead = false);

    /// Null if the keyboard has no key for the character.
    public static Stroke? Find(char c)
    {
        if (strokes != null)
        {
            if (!strokes.TryGetValue(c, out var s)) return null;
            // The key at that place on this PC's keyboard, as if it was pressed by hand.
            var key = new SpecialKeys.Key((ushort)MapVirtualKeyW(s.Scan, 3), Scan: s.Scan);
            return new(key, (s.Shift, s.AltGr) switch
            {
                (true, true) => [SpecialKeys.Shift, SpecialKeys.AltGr],
                (true, false) => [SpecialKeys.Shift],
                (false, true) => [SpecialKeys.AltGr],
                _ => [],
            }, s.Dead);
        }
        if (c == '\n') return new(new(0x0D), []);
        if (c == '\t') return new(new(0x09), []);
        if (c < 32 || c > 126) return null;
        short ks = VkKeyScanW(c);
        int modifiers = (ks >> 8) & 0xFF;
        if (ks == -1 || (modifiers & ~1) != 0) return null; // Shift only
        return new(new((ushort)(ks & 0xFF)), modifiers == 1 ? [SpecialKeys.Shift] : []);
    }

    public static bool CanType(char c) => Find(c) != null;

    static void Send(SpecialKeys.Key key, bool up)
    {
        var input = new INPUT { type = INPUT_KEYBOARD };
        input.U.ki = new KEYBDINPUT
        {
            wVk = key.Code,
            wScan = key.Scan != 0 ? key.Scan : (ushort)MapVirtualKeyW(key.Code, 0),
            dwFlags = (up ? KEYEVENTF_KEYUP : 0) | (key.Extended ? KEYEVENTF_EXTENDEDKEY : 0),
        };
        SendInput(1, [input], Marshal.SizeOf<INPUT>());
    }

    /// AltGr is the right Alt key, which has the same scan code as the left one.
    static void SendModifier(ushort code, bool up) =>
        Send(code == SpecialKeys.AltGr ? new(code, true, 0x38) : new(code), up);

    public static void Type(char c)
    {
        if (Find(c) is not { } stroke) return;
        Press(stroke.Key, 5, 5, stroke.Modifiers);
        if (stroke.Dead) { Thread.Sleep(10); Press(new(0x20), 5, 5); }
    }

    /// Presses one key, held long enough for a booting server to notice.
    public static void Press(SpecialKeys.Key key, params ushort[] modifiers) => Press(key, 50, 10, modifiers);

    static void Press(SpecialKeys.Key key, int hold, int between, params ushort[] modifiers)
    {
        foreach (var m in modifiers) { SendModifier(m, false); Thread.Sleep(between); }
        Send(key, false);
        Thread.Sleep(hold);
        Send(key, true);
        foreach (var m in modifiers.Reverse()) { Thread.Sleep(between); SendModifier(m, true); }
    }

    public static double PressCost(int modifiers, int keyDelay) => Slept(50) + Slept(10) * 2 * modifiers + Slept(keyDelay);

    /// Roughly how long typing one character takes, in milliseconds.
    public static double Cost(char c, int keyDelay, int lineDelay)
    {
        var stroke = Find(c);
        return Slept(5) * (1 + 2 * (stroke?.Modifiers.Length ?? 0)) + (stroke?.Dead == true ? Slept(10) + Slept(5) : 0)
            + Slept(c == '\n' ? lineDelay : keyDelay);
    }

    /// Windows rounds short waits up to its ~15.6 ms clock tick.
    static double Slept(int ms) => Math.Ceiling(ms / 15.625) * 15.625;
}

/// A key that can be pressed over and over, e.g. to catch a server's boot menu.
/// Extended marks Del and Ins, which would otherwise arrive as numeric keypad keys.
record RepeatKey(string Name, ushort Code, string Hint = "", bool Extended = false)
{
    public static readonly RepeatKey[] All =
    [
        new("F1", 0x70, "Setup on Lenovo"),
        new("F2", 0x71, "BIOS setup on Dell and Intel"),
        new("F3", 0x72),
        new("F4", 0x73),
        new("F5", 0x74),
        new("F6", 0x75, "Boot menu on Intel"),
        new("F7", 0x76),
        new("F8", 0x77, "Boot menu on ASUS"),
        new("F9", 0x78, "Setup on HPE"),
        new("F10", 0x79, "Lifecycle Controller on Dell"),
        new("F11", 0x7A, "Boot menu on Supermicro, Dell and HPE"),
        new("F12", 0x7B, "Boot menu on Lenovo, network boot on many others"),
        new("Del", 0x2E, "BIOS setup on Supermicro, ASUS and many others", true),
        new("Ins", 0x2D, "", true),
        new("Esc", 0x1B),
        new("Enter", 0x0D),
        new("Space", 0x20),
        new("Tab", 0x09),
    ];

    public static RepeatKey Find(string name) => All.FirstOrDefault(k => k.Name == name) ?? All[12];
}
