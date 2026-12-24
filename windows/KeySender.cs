using System.Runtime.InteropServices;

namespace KVMTyper;

/// Sends text as real key presses (virtual key + scan code) with SendInput,
/// which Java KVM consoles accept even when clipboard paste doesn't work.
static class KeySender
{
    const uint INPUT_KEYBOARD = 1;
    const uint KEYEVENTF_EXTENDEDKEY = 0x0001;
    const uint KEYEVENTF_KEYUP = 0x0002;
    const ushort VK_SHIFT = 0x10, VK_RETURN = 0x0D, VK_TAB = 0x09;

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

    /// True for characters that can be typed with the current layout without Ctrl/Alt.
    public static bool CanType(char c)
    {
        if (c == '\n' || c == '\t') return true;
        if (c < 32 || c > 126) return false;
        short ks = VkKeyScanW(c);
        if (ks == -1) return false;
        int mods = (ks >> 8) & 0xFF;
        return (mods & ~1) == 0; // Shift only
    }

    static void Send(ushort vk, bool up, bool extended = false)
    {
        var input = new INPUT { type = INPUT_KEYBOARD };
        input.U.ki = new KEYBDINPUT
        {
            wVk = vk,
            wScan = (ushort)MapVirtualKeyW(vk, 0),
            dwFlags = (up ? KEYEVENTF_KEYUP : 0) | (extended ? KEYEVENTF_EXTENDEDKEY : 0),
        };
        SendInput(1, [input], Marshal.SizeOf<INPUT>());
    }

    public static void Type(char c)
    {
        ushort vk; bool shift = false;
        if (c == '\n') vk = VK_RETURN;
        else if (c == '\t') vk = VK_TAB;
        else
        {
            short ks = VkKeyScanW(c);
            if (ks == -1) return;
            vk = (ushort)(ks & 0xFF);
            shift = ((ks >> 8) & 1) != 0;
        }
        if (shift) { Send(VK_SHIFT, false); Thread.Sleep(5); }
        Send(vk, false);
        Thread.Sleep(5);
        Send(vk, true);
        if (shift) { Thread.Sleep(5); Send(VK_SHIFT, true); }
    }

    /// The key for a character, and whether it needs Shift.
    public static (ushort Code, bool Shift) KeyFor(char c)
    {
        short ks = VkKeyScanW(c);
        return ((ushort)(ks & 0xFF), ((ks >> 8) & 1) != 0);
    }

    /// Presses one key, held long enough for a booting server to notice.
    public static void Press(ushort code, bool extended, params ushort[] modifiers)
    {
        foreach (var m in modifiers) { Send(m, false); Thread.Sleep(10); }
        Send(code, false, extended);
        Thread.Sleep(50);
        Send(code, true, extended);
        foreach (var m in modifiers.Reverse()) { Thread.Sleep(10); Send(m, true); }
    }

    public static double PressCost(int modifiers, int keyDelay) => Slept(50) + Slept(10) * 2 * modifiers + Slept(keyDelay);

    /// Roughly how long typing one character takes, in milliseconds.
    public static double Cost(char c, int keyDelay, int lineDelay)
    {
        bool shift = c >= ' ' && ((VkKeyScanW(c) >> 8) & 1) != 0;
        return Slept(5) * (shift ? 3 : 1) + Slept(c == '\n' ? lineDelay : keyDelay);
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
