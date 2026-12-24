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
}

static class CapsLock
{
    [DllImport("user32.dll")]
    static extern short GetKeyState(int key);

    public static bool IsOn => (GetKeyState(0x14) & 1) != 0;
}

/// A key that stops KVM Typer from any window. It is only taken while keys are being sent,
/// and it is a single key on purpose: holding Ctrl or Alt would mix into the typed text.
class StopKey
{
    const uint MOD_SHIFT = 0x0004, MOD_NOREPEAT = 0x4000;
    const int WM_HOTKEY = 0x0312;

    [DllImport("user32.dll", SetLastError = true)]
    static extern bool RegisterHotKey(IntPtr window, int id, uint modifiers, uint key);

    [DllImport("user32.dll")]
    static extern bool UnregisterHotKey(IntPtr window, int id);

    readonly IntPtr window;

    public StopKey(IntPtr window, Action pressed)
    {
        this.window = window;
        HwndSource.FromHwnd(window).AddHook((IntPtr _, int message, IntPtr _, IntPtr _, ref bool handled) =>
        {
            if (message == WM_HOTKEY) { pressed(); handled = true; }
            return IntPtr.Zero;
        });
    }

    /// Returns false if another app already uses the key.
    public bool Enable(uint key)
    {
        Disable();
        // Also with Shift, which KVM Typer itself holds for a moment while typing capitals.
        bool plain = RegisterHotKey(window, 1, MOD_NOREPEAT, key);
        return RegisterHotKey(window, 2, MOD_NOREPEAT | MOD_SHIFT, key) && plain;
    }

    public void Disable()
    {
        UnregisterHotKey(window, 1);
        UnregisterHotKey(window, 2);
    }
}
