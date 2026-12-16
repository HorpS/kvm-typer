using System.Runtime.InteropServices;

namespace KVMTyper;

/// Sends text as real key presses (virtual key + scan code) with SendInput,
/// which Java KVM consoles accept even when clipboard paste doesn't work.
static class KeySender
{
    const uint INPUT_KEYBOARD = 1;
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

    static void Send(ushort vk, bool up)
    {
        var input = new INPUT { type = INPUT_KEYBOARD };
        input.U.ki = new KEYBDINPUT
        {
            wVk = vk,
            wScan = (ushort)MapVirtualKeyW(vk, 0),
            dwFlags = up ? KEYEVENTF_KEYUP : 0,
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
}
