using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Interop;

namespace KVMTyper;

/// Which window is in front, so keys are only ever sent to the one chosen during the countdown.
static class TargetWindow
{
    [DllImport("user32.dll")]
    static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int GetClassNameW(IntPtr window, StringBuilder name, int size);

    [DllImport("user32.dll")]
    static extern bool IsWindow(IntPtr window);

    /// The window in front right now; zero for KVM Typer itself, the desktop, the taskbar or a locked screen.
    public static IntPtr InFront()
    {
        var window = GetForegroundWindow();
        if (window == IntPtr.Zero) return window;
        GetWindowThreadProcessId(window, out uint process);
        if (process == Environment.ProcessId) return IntPtr.Zero;
        var name = new StringBuilder(64);
        GetClassNameW(window, name, name.Capacity);
        return name.ToString() is "Progman" or "WorkerW" or "Shell_TrayWnd" or "Shell_SecondaryTrayWnd" ? IntPtr.Zero : window;
    }

    public static bool Exists(IntPtr window) => IsWindow(window);

    [DllImport("user32.dll")]
    static extern bool SetForegroundWindow(IntPtr window);

    [DllImport("user32.dll")]
    static extern bool FlashWindow(IntPtr window, bool on);

    /// Blinks KVM Typer's own button in the taskbar.
    public static void Flash(IntPtr window) => FlashWindow(window, true);

    /// Brings the window back to the front.
    public static void Activate(IntPtr window) => SetForegroundWindow(window);
}

/// What the user is doing with their own mouse and keyboard.
static class UserInput
{
    [DllImport("user32.dll")]
    static extern short GetAsyncKeyState(int key);

    /// Pressed now or since the last look.
    static bool Pressed(int key) => GetAsyncKeyState(key) != 0;

    /// A click may be about to bring another window to the front.
    public static bool Clicking => Pressed(0x01) | Pressed(0x02);

    /// Held down, these (Ctrl, Alt, Windows) would turn typed letters into shortcuts.
    public static bool HoldingModifier =>
        GetAsyncKeyState(0x11) < 0 || GetAsyncKeyState(0x12) < 0 || GetAsyncKeyState(0x5B) < 0 || GetAsyncKeyState(0x5C) < 0;
}

static class CapsLock
{
    [DllImport("user32.dll")]
    static extern short GetKeyState(int key);

    public static bool IsOn => (GetKeyState(0x14) & 1) != 0;
}

/// A key that KVM Typer reacts to in any window. It is only taken while it's needed.
class HotKey
{
    public const uint Alt = 0x0001, Control = 0x0002, Shift = 0x0004;
    const uint NoRepeat = 0x4000;
    const int WM_HOTKEY = 0x0312;

    [DllImport("user32.dll", SetLastError = true)]
    static extern bool RegisterHotKey(IntPtr window, int id, uint modifiers, uint key);

    [DllImport("user32.dll")]
    static extern bool UnregisterHotKey(IntPtr window, int id);

    readonly IntPtr window;
    readonly int id;
    int registered;

    public HotKey(IntPtr window, int id, Action pressed)
    {
        this.window = window;
        this.id = id * 10;
        HwndSource.FromHwnd(window).AddHook((IntPtr _, int message, IntPtr which, IntPtr _, ref bool handled) =>
        {
            if (message == WM_HOTKEY && (int)which / 10 == id) { pressed(); handled = true; }
            return IntPtr.Zero;
        });
    }

    /// Returns false if another app already uses the key.
    public bool Enable(uint key, params uint[] modifiers)
    {
        Disable();
        bool works = true;
        foreach (uint modifier in modifiers) works &= RegisterHotKey(window, id + registered++, NoRepeat | modifier, key);
        return works;
    }

    public void Disable()
    {
        while (registered > 0) UnregisterHotKey(window, id + --registered);
    }
}
