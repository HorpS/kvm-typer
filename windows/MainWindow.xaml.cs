using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Shell;
using System.Windows.Threading;
using Microsoft.Win32;

namespace KVMTyper;

public partial class MainWindow : Window
{
    readonly Settings settings = Settings.Load();
    CancellationTokenSource? cts;
    StopKey? stopKey;
    bool ready;

    public MainWindow()
    {
        InitializeComponent();

        KeyDelaySlider.Value = settings.KeyDelay;
        LineDelaySlider.Value = settings.LineDelay;
        CountdownSlider.Value = settings.Countdown;
        FinalEnterBox.IsChecked = settings.FinalEnter;
        RepeatEverySlider.Value = settings.RepeatEvery;
        RepeatMinutesSlider.Value = settings.RepeatMinutes;
        AddKeyButtons();
        ShowSettings(settings.ShowSettings);
        SetPinned(settings.Pinned);

        ready = true;
        UpdateMode();
        Input.Focus();

        PreviewKeyDown += OnPreviewKeyDown;
        Closing += (_, _) => { cts?.Cancel(); SaveSettings(); };

        // See-through window on Windows 11; follow light/dark changes while running.
        SourceInitialized += (_, _) =>
        {
            Backdrop.Apply(this);
            stopKey = new StopKey(new WindowInteropHelper(this).Handle, () => cts?.Cancel());
        };
        UserPreferenceChangedEventHandler onTheme = (_, e) =>
        {
            if (e.Category == UserPreferenceCategory.General) Dispatcher.BeginInvoke(() => Backdrop.Apply(this));
        };
        SystemEvents.UserPreferenceChanged += onTheme;
        Closed += (_, _) => SystemEvents.UserPreferenceChanged -= onTheme;

        // The content runs up into the title bar only where the see-through backdrop exists;
        // elsewhere a solid background would cover the minimize / maximize / close buttons.
        if (!Backdrop.Supported) WindowChrome.SetWindowChrome(this, null);
        UpdateMargin();
        StateChanged += (_, _) => UpdateMargin();

        var capsTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(400) };
        capsTimer.Tick += (_, _) => UpdateCapsLock();
        capsTimer.Start();
    }

    void UpdateMargin()
    {
        if (!Backdrop.Supported) { Root.Margin = new Thickness(20, 12, 20, 20); return; }
        // A maximized window hangs a few pixels past the screen edge; keep the content inside it.
        Root.Margin = WindowState == WindowState.Maximized
            ? new Thickness(28, 22, 28, 28)
            : new Thickness(20, 14, 20, 20);
    }

    void Header_MouseDown(object sender, MouseButtonEventArgs e)
    {
        if (e.ClickCount == 2)
            WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized;
        else if (e.ButtonState == MouseButtonState.Pressed)
            DragMove();
    }

    // ---- Keyboard shortcuts: Ctrl+Enter starts, Ctrl+P pins, Ctrl+R switches mode, Esc stops ----

    void OnPreviewKeyDown(object sender, KeyEventArgs e)
    {
        bool ctrl = Keyboard.Modifiers.HasFlag(ModifierKeys.Control);
        if (ctrl && e.Key == Key.Enter && StartButton.IsEnabled && IdlePanel.Visibility == Visibility.Visible)
        {
            Start(); e.Handled = true;
        }
        else if (ctrl && e.Key == Key.P)
        {
            SetPinned(!Topmost); e.Handled = true;
        }
        else if (ctrl && e.Key == Key.R && cts == null)
        {
            ModeButton.IsChecked = !RepeatMode; e.Handled = true;
        }
        else if (e.Key == Key.Escape && cts != null)
        {
            cts.Cancel(); e.Handled = true;
        }
    }

    // ---- Pin on top ----

    void PinButton_Toggled(object sender, RoutedEventArgs e) => SetPinned(PinButton.IsChecked == true);

    void SetPinned(bool pinned)
    {
        Topmost = pinned;
        PinButton.IsChecked = pinned;
        PinGlyph.Text = pinned ? "\uE841" : "\uE718"; // PinFill / Pin
        PinButton.ToolTip = pinned
            ? "Unpin: stop keeping KVM Typer above other windows (Ctrl+P)"
            : "Pin: keep KVM Typer above other windows (Ctrl+P)";
        settings.Pinned = pinned;
    }

    // ---- Mode: type text, or repeat one key ----

    // Not remembered: the app always opens ready for text.
    bool RepeatMode => ModeButton.IsChecked == true;
    RepeatKey SelectedKey => RepeatKey.Find(settings.RepeatKey);

    void AddKeyButtons()
    {
        foreach (var key in RepeatKey.All)
        {
            var button = new RadioButton
            {
                Content = key.Name, GroupName = "Key", Height = 32, Margin = new Thickness(3), Padding = new Thickness(0),
                Style = (Style)FindResource("Pill"),
                IsChecked = key == SelectedKey,
                ToolTip = key.Hint.Length > 0 ? key.Hint : null,
            };
            button.Checked += (_, _) => { settings.RepeatKey = key.Name; UpdateMode(); };
            KeyGrid.Children.Add(button);
        }
    }

    void ModeButton_Toggled(object sender, RoutedEventArgs e) => UpdateMode();

    void UpdateMode()
    {
        if (!ready) return;
        var text = RepeatMode ? Visibility.Collapsed : Visibility.Visible;
        var repeat = RepeatMode ? Visibility.Visible : Visibility.Collapsed;
        foreach (UIElement el in new UIElement[] { TextCard, KeyDelayLabel, KeyDelaySlider, KeyDelayText,
                                                   LineDelayLabel, LineDelaySlider, LineDelayText, FinalEnterBox })
            el.Visibility = text;
        foreach (UIElement el in new UIElement[] { KeyCard, RepeatEveryLabel, RepeatEverySlider, RepeatEveryText,
                                                   RepeatMinutesLabel, RepeatMinutesSlider, RepeatMinutesText })
            el.Visibility = repeat;

        ModeButton.ToolTip = RepeatMode
            ? "Back to typing text (Ctrl+R)"
            : "Repeat a key, for boot menus and BIOS setup (Ctrl+R)";
        Subtitle.Text = RepeatMode ? "Keeps pressing one key in a remote console" : "Types your text into a remote console";

        var key = SelectedKey;
        KeyHint.Text = key.Hint.Length > 0 ? $"{key.Name}: {key.Hint}" : " ";
        StartButton.Content = RepeatMode ? $"Keep pressing {key.Name}" : "Type into KVM";
        UpdateCapsLock();
        UpdateSliderLabels();
    }

    // ---- Text box ----

    void Paste_Click(object sender, RoutedEventArgs e)
    {
        if (Clipboard.ContainsText()) Input.Text = Clipboard.GetText();
    }

    void Clear_Click(object sender, RoutedEventArgs e) => Input.Clear();

    void Input_TextChanged(object sender, TextChangedEventArgs e) => UpdateTextInfo();

    void UpdateTextInfo()
    {
        if (!ready) return;
        string text = Input.Text;
        Placeholder.Visibility = text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        int lines = text.Length == 0 ? 0 : KeySender.Normalize(text).Split('\n').Length;
        int chars = KeySender.Normalize(text).Length;
        var typed = Prepared();
        double ms = typed.Sum(c => KeySender.Cost(c, (int)KeyDelaySlider.Value, (int)LineDelaySlider.Value));
        CountText.Text = $"{lines} lines · {chars} characters" + (typed.Length > 0 ? $" · about {TimeText(ms / 1000)}" : "");

        var bad = KeySender.Normalize(text).Where(c => !KeySender.CanType(c)).Distinct().Take(10).ToArray();
        WarningText.Text = bad.Length > 0 ? "⚠ Skips " + new string(bad) : "";
        StartButton.IsEnabled = RepeatMode || text.Length > 0;
        ClearButton.IsEnabled = text.Length > 0;
    }

    /// The characters that will actually be typed.
    char[] Prepared()
    {
        string text = KeySender.Normalize(Input.Text);
        if (FinalEnterBox.IsChecked != true) text = text.TrimEnd('\n');
        return text.Where(KeySender.CanType).ToArray();
    }

    /// "12 s", "2 min 5 s"
    static string TimeText(double seconds)
    {
        int s = Math.Max(1, (int)Math.Ceiling(seconds));
        if (s < 60) return $"{s} s";
        return s % 60 == 0 ? $"{s / 60} min" : $"{s / 60} min {s % 60} s";
    }

    // ---- Settings ----

    void FinalEnter_Click(object sender, RoutedEventArgs e) => UpdateTextInfo();

    void Slider_Changed(object sender, RoutedPropertyChangedEventArgs<double> e) => UpdateSliderLabels();

    void SettingsHeader_Click(object sender, RoutedEventArgs e) =>
        ShowSettings(SettingsGrid.Visibility != Visibility.Visible);

    void ShowSettings(bool show)
    {
        SettingsGrid.Visibility = show ? Visibility.Visible : Visibility.Collapsed;
        SettingsSummary.Visibility = show ? Visibility.Collapsed : Visibility.Visible;
        ChevronRotate.Angle = show ? 0 : -90;
        settings.ShowSettings = show;
    }

    void UpdateSliderLabels()
    {
        if (!ready) return;
        KeyDelayText.Text = $"{KeyDelaySlider.Value:0} ms";
        LineDelayText.Text = $"{LineDelaySlider.Value:0} ms";
        CountdownText.Text = $"{CountdownSlider.Value:0} s";
        RepeatEveryText.Text = $"{RepeatEverySlider.Value:0} ms";
        RepeatMinutesText.Text = $"{RepeatMinutesSlider.Value:0} min";
        SettingsSummary.Text = RepeatMode
            ? $"{RepeatEveryText.Text} · {RepeatMinutesText.Text} · {CountdownText.Text}"
            : $"{KeyDelayText.Text} · {LineDelayText.Text} · {CountdownText.Text}";
        UpdateTextInfo(); // the time estimate depends on the delays
    }

    void SaveSettings()
    {
        settings.KeyDelay = KeyDelaySlider.Value;
        settings.LineDelay = LineDelaySlider.Value;
        settings.Countdown = CountdownSlider.Value;
        settings.FinalEnter = FinalEnterBox.IsChecked == true;
        settings.RepeatEvery = RepeatEverySlider.Value;
        settings.RepeatMinutes = RepeatMinutesSlider.Value;
        settings.Save();
    }

    // ---- Safety ----

    /// Esc, unless Esc is the very key being repeated.
    string StopKeyName => RepeatMode && SelectedKey.Name == "Esc" ? "Space" : "Esc";

    void EnableStopKey(bool on)
    {
        bool works = false;
        if (on) works = stopKey?.Enable(StopKeyName == "Esc" ? 0x1Bu : 0x20u) == true;
        else stopKey?.Disable();
        CancelKeyText.Text = StopKeyText.Text = works ? StopKeyName : "";
        CancelKeyText.Visibility = StopKeyText.Visibility = works ? Visibility.Visible : Visibility.Collapsed;
        StopButton.ToolTip = works ? $"Or press {StopKeyName} in any window" : null;
    }

    void UpdateCapsLock()
    {
        bool warn = !RepeatMode && CapsLock.IsOn;
        CapsLockText.Visibility = warn ? Visibility.Visible : Visibility.Collapsed;
        CountdownHint.Text = warn ? "Caps Lock is on, please turn it off"
            : RepeatMode ? $"{SelectedKey.Name} is pressed when the timer ends"
            : "Typing starts when the timer ends";
    }

    const string OtherWindow = "Click back into the KVM window", CapsLockOn = "Turn off Caps Lock to go on",
        ModifierHeld = "Let go of Ctrl, Alt and Windows";

    /// Waits while another window is in front, a modifier key is held or, for text, Caps Lock is on (or until `expired`).
    /// Returns null when it's safe to press the next key, otherwise why to stop. Runs in the background.
    string? WaitUntilSafe(IntPtr target, bool text, CancellationToken token, Func<bool>? expired = null)
    {
        string? Problem() =>
            TargetWindow.InFront() != target ? OtherWindow
            : UserInput.HoldingModifier ? ModifierHeld
            : text && CapsLock.IsOn ? CapsLockOn : null;

        // Hold the next key back for a moment around a click or shortcut, until it's clear which window it leads to.
        var noticed = Stopwatch.StartNew();
        long quietSince = -150;
        while (!token.IsCancellationRequested && noticed.ElapsedMilliseconds < 1000)
        {
            if (UserInput.Clicking | UserInput.HoldingModifier) quietSince = noticed.ElapsedMilliseconds;
            if (noticed.ElapsedMilliseconds - quietSince >= 150) break;
            token.WaitHandle.WaitOne(10);
        }
        if (token.IsCancellationRequested) return "";
        string? current = Problem();
        if (current == null) return null;
        ShowPause(current);
        Stopwatch? safe = null;
        while (!token.IsCancellationRequested && expired?.Invoke() != true)
        {
            if (!TargetWindow.Exists(target)) return ": the KVM window was closed";
            string? now = Problem();
            if (now != null)
            {
                safe = null;
                if (now != current) { current = now; ShowPause(now); }
            }
            else if (safe == null) safe = Stopwatch.StartNew();
            else if (safe.ElapsedMilliseconds > 700) // the window has settled in front again
            {
                ShowPause(null);
                return null;
            }
            token.WaitHandle.WaitOne(50);
        }
        return "";
    }

    string runningTitle = "";
    bool paused;

    /// Shows or hides the pause. Esc belongs to the other window while typing is paused.
    void ShowPause(string? reason) => Dispatcher.Invoke(() =>
    {
        paused = reason != null;
        TypingTitle.Text = paused ? "Paused" : runningTitle;
        StatusText.Text = paused ? "Paused" : RepeatMode ? "Pressing" : "Typing";
        if (paused) ProgressText.Text = reason;
        TypingProgress.IsIndeterminate = !paused && RepeatMode;
        EnableStopKey(!paused);
    });

    // ---- Typing ----

    void Start_Click(object sender, RoutedEventArgs e) => Start();

    void Stop_Click(object sender, RoutedEventArgs e) => cts?.Cancel();

    enum Phase { Idle, Countdown, Typing }

    void SetPhase(Phase p)
    {
        IdlePanel.Visibility = p == Phase.Idle ? Visibility.Visible : Visibility.Collapsed;
        CountdownPanel.Visibility = p == Phase.Countdown ? Visibility.Visible : Visibility.Collapsed;
        TypingPanel.Visibility = p == Phase.Typing ? Visibility.Visible : Visibility.Collapsed;
        bool idle = p == Phase.Idle;
        Input.IsReadOnly = !idle;
        PasteButton.IsEnabled = idle;
        ClearButton.IsEnabled = idle && Input.Text.Length > 0;
        SettingsGrid.IsEnabled = idle;
        ModeButton.IsEnabled = idle;
        KeyGrid.IsEnabled = idle;
        StatusText.Text = p switch { Phase.Countdown => "Starting", Phase.Typing => RepeatMode ? "Pressing" : "Typing", _ => "Ready" };
    }

    async void Start()
    {
        if (cts != null) return;
        bool repeat = RepeatMode;
        char[] chars = Prepared();
        if (!repeat && chars.Length == 0) return;

        SaveSettings();
        int countdown = (int)CountdownSlider.Value;
        cts = new CancellationTokenSource();
        var token = cts.Token;
        ResultText.Visibility = Visibility.Collapsed;
        string result = "Stopped";
        UpdateCapsLock();
        EnableStopKey(true);

        try
        {
            SetPhase(Phase.Countdown);
            for (int i = countdown; i > 0; i--)
            {
                CountdownNumber.Text = i.ToString();
                await Task.Delay(1000, token);
            }
            var target = TargetWindow.InFront();
            result = target == IntPtr.Zero ? "Not started: click into the KVM window during the countdown"
                : repeat ? await RepeatAsync(SelectedKey, target, token) : await TypeAsync(chars, target, token);
        }
        catch (OperationCanceledException) { /* cancelled during the countdown */ }
        finally
        {
            cts.Dispose();
            cts = null;
            paused = false;
            EnableStopKey(false);
            SetPhase(Phase.Idle);
        }

        ResultText.Text = result;
        ResultText.Visibility = Visibility.Visible;
    }

    async Task<string> TypeAsync(char[] chars, IntPtr target, CancellationToken token)
    {
        int keyDelay = (int)KeyDelaySlider.Value, lineDelay = (int)LineDelaySlider.Value;
        double estimate = chars.Sum(c => KeySender.Cost(c, keyDelay, lineDelay));

        TypingTitle.Text = runningTitle = "Typing…";
        TypingProgress.IsIndeterminate = false;
        TypingProgress.Maximum = chars.Length;
        IProgress<(int Typed, double LeftMs)> report = new Progress<(int Typed, double LeftMs)>(p =>
        {
            TypingProgress.Value = p.Typed;
            if (!paused) ProgressText.Text = $"{p.Typed} / {chars.Length} · {TimeText(p.LeftMs / 1000)} left";
        });
        report.Report((0, estimate));
        SetPhase(Phase.Typing);

        var (typed, reason) = await Task.Run(() =>
        {
            var clock = Stopwatch.StartNew();
            double expected = 0;
            for (int i = 0; i < chars.Length; i++)
            {
                if (TargetWindow.InFront() != target || CapsLock.IsOn) clock.Stop(); // a pause doesn't count for the time left
                if (WaitUntilSafe(target, true, token) is string stop) return (i, stop);
                clock.Start();
                KeySender.Type(chars[i]);
                token.WaitHandle.WaitOne(chars[i] == '\n' ? lineDelay : keyDelay); // Stop ends the wait early
                expected += KeySender.Cost(chars[i], keyDelay, lineDelay);
                if (i % 4 == 0 || i == chars.Length - 1)
                {
                    // Correct the estimate by how fast it has really been going.
                    double pace = clock.ElapsedMilliseconds > 1000 ? clock.ElapsedMilliseconds / expected : 1;
                    report.Report((i + 1, Math.Max(0, (estimate - expected) * pace)));
                }
            }
            return (chars.Length, "");
        });
        return typed < chars.Length
            ? $"Stopped after {typed} of {chars.Length} characters{reason}"
            : $"✓ Done, {typed} characters typed";
    }

    async Task<string> RepeatAsync(RepeatKey key, IntPtr target, CancellationToken token)
    {
        int every = (int)RepeatEverySlider.Value;
        var limit = TimeSpan.FromMinutes(RepeatMinutesSlider.Value);

        TypingTitle.Text = runningTitle = $"Pressing {key.Name}";
        TypingProgress.IsIndeterminate = true;
        IProgress<(int Presses, double Left)> report = new Progress<(int Presses, double Left)>(p =>
        {
            if (!paused) ProgressText.Text = $"{p.Presses} times · stops in {TimeText(p.Left)}";
        });
        report.Report((0, limit.TotalSeconds));
        SetPhase(Phase.Typing);

        var (presses, finished, reason) = await Task.Run(() =>
        {
            var clock = Stopwatch.StartNew();
            int n = 0;
            while (clock.Elapsed < limit)
            {
                if (WaitUntilSafe(target, false, token, () => clock.Elapsed >= limit) is string stop)
                    return (n, clock.Elapsed >= limit, stop);
                KeySender.Press(key);
                n++;
                report.Report((n, Math.Max(0, (limit - clock.Elapsed).TotalSeconds)));
                token.WaitHandle.WaitOne(every);
            }
            return (n, true, "");
        });
        TypingProgress.IsIndeterminate = false;
        string times = presses == 1 ? "once" : $"{presses} times";
        return finished ? $"✓ Done, pressed {key.Name} {times}" : $"Stopped after pressing {key.Name} {times}{reason}";
    }
}
