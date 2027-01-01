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
    HotKey? stopKey, nextKey, quickKey;
    readonly SnippetStore snippets = new();
    bool ready;

    public MainWindow()
    {
        InitializeComponent();

        KeyDelaySlider.Value = settings.KeyDelay;
        LineDelaySlider.Value = settings.LineDelay;
        CountdownSlider.Value = settings.Countdown;
        FinalEnterBox.IsChecked = settings.FinalEnter;
        LineByLineBox.IsChecked = settings.LineByLine;
        CheckLinesBox.IsChecked = settings.CheckLines;
        KeySender.UseLayout(settings.Layout);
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
            var handle = new WindowInteropHelper(this).Handle;
            stopKey = new HotKey(handle, 1, () => cts?.Cancel());
            nextKey = new HotKey(handle, 2, nextRequested.Set);
            quickKey = new HotKey(handle, 3, TypeClipboard);
            UpdateQuickKey();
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
            Start(StartAt.WhereStopped); e.Handled = true;
        }
        else if (ctrl && e.Key == Key.Enter && LineDonePanel.Visibility == Visibility.Visible)
        {
            Next(); e.Handled = true;
        }
        else if (ctrl && e.Key == Key.V && hidden && cts == null)
        {
            Paste(); e.Handled = true;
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
                                                   LineDelayLabel, LineDelaySlider, LineDelayText, FinalEnterBox, CheckLinesBox, LineByLineBox })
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
        UpdateStartButton();
        UpdateCapsLock();
        UpdateSliderLabels();
    }

    // ---- Text box ----

    void Paste_Click(object sender, RoutedEventArgs e) => Paste();

    void Paste()
    {
        if (Clipboard.ContainsText()) Input.Text = Clipboard.GetText();
    }

    void Clear_Click(object sender, RoutedEventArgs e) => Input.Clear();

    void Input_TextChanged(object sender, TextChangedEventArgs e) => ForgetUnfinished();

    void UpdateTextInfo()
    {
        if (!ready) return;
        string text = Input.Text;
        Placeholder.Visibility = text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        Placeholder.Text = hidden ? "Click Paste. The text stays hidden." : "Paste your commands here";
        string plain = KeySender.Normalize(text);
        HiddenText.Text = hidden ? new string([.. plain.Select(c => c == '\n' ? c : '•')]) : "";

        // A line break at the very end doesn't start another line.
        int lines = plain.Length == 0 ? 0 : plain.Split('\n').Length - (plain.EndsWith('\n') ? 1 : 0);
        var steps = Prepared();
        int keys = steps.Count(s => s.IsSpecial);
        double ms = steps.Sum(s => s.Cost((int)KeyDelaySlider.Value, (int)LineDelaySlider.Value));
        // Special keys are named, so it's clear that {F2} won't be typed as text.
        CountText.Text = (lines == 1 ? "1 line" : $"{lines} lines")
            + (keys == 0 ? $" · {plain.Length} characters" : keys == 1 ? " · 1 special key" : $" · {keys} special keys")
            + (steps.Length > 0 ? $" · about {TimeText(ms / 1000)}" : "");

        var bad = plain.Where(c => !KeySender.CanType(c)).Distinct().Take(10).ToArray();
        WarningText.Text = bad.Length == 0 ? "" : hidden ? "⚠ Skips some" : "⚠ Skips " + new string(bad);
        StartButton.IsEnabled = RepeatMode || steps.Length > 0;
        ClearButton.IsEnabled = text.Length > 0;
    }

    /// Everything that will actually be sent.
    Step[] Prepared() => Step.For(Input.Text, settings.SpecialKeys, FinalEnterBox.IsChecked == true);

    // ---- The "more" menu: special keys, server keyboard, hidden text ----

    bool hidden;

    void ShowText_Click(object sender, RoutedEventArgs e) => SetHidden(false);

    void SetHidden(bool hide)
    {
        hidden = hide;
        Input.Visibility = hide ? Visibility.Collapsed : Visibility.Visible;
        HiddenView.Visibility = ShowTextButton.Visibility = hide ? Visibility.Visible : Visibility.Collapsed;
        UpdateTextInfo();
    }

    static MenuItem Item(string text, Action? click = null, bool enabled = true, bool? on = null)
    {
        var item = new MenuItem { Header = text.Replace("_", "__"), IsEnabled = enabled };
        if (on is bool check) { item.IsCheckable = true; item.IsChecked = check; }
        if (click != null) item.Click += (_, _) => click();
        return item;
    }

    static ContextMenu MenuAbove(Button button) =>
        new() { PlacementTarget = button, Placement = System.Windows.Controls.Primitives.PlacementMode.Top };

    /// The user's own saved commands.
    void Snippets_Click(object sender, RoutedEventArgs e)
    {
        var menu = MenuAbove(SnippetsButton);
        bool any = snippets.All.Count > 0;
        if (!any) menu.Items.Add(Item("No snippets yet", enabled: false));
        foreach (var snippet in snippets.All) menu.Items.Add(Item(snippet.Name, () => Use(snippet)));
        menu.Items.Add(new Separator());
        menu.Items.Add(Item("Save text as snippet…", SaveSnippet, Input.Text.Length > 0 && !hidden));
        var edit = Item("Edit snippet", enabled: any);
        foreach (var snippet in snippets.All) edit.Items.Add(Item(snippet.Name + "…", () => EditSnippet(snippet)));
        menu.Items.Add(edit);
        menu.Items.Add(new Separator());
        menu.Items.Add(Item("Import snippets…", ImportSnippets));
        menu.Items.Add(Item("Export snippets…", ExportSnippets, any));
        menu.IsOpen = true;
    }

    void More_Click(object sender, RoutedEventArgs e)
    {
        var menu = MenuAbove(MoreButton);
        var insert = Item("Insert key", enabled: !hidden);
        foreach (var group in SpecialKeys.Menu)
        {
            if (insert.Items.Count > 0) insert.Items.Add(new Separator());
            foreach (var key in group) insert.Items.Add(Item(key, () => InsertKey(key)));
        }
        menu.Items.Add(insert);
        menu.Items.Add(Item("Press keys written like {F2}", () => SetSpecialKeys(!settings.SpecialKeys), on: settings.SpecialKeys));
        menu.Items.Add(new Separator());
        menu.Items.Add(Item("Copy text from the console…", CopyFromScreen));
        var keyboard = Item("Server keyboard");
        keyboard.Items.Add(Item("Same as this PC", () => SetLayout(""), on: settings.Layout == ""));
        keyboard.Items.Add(new Separator());
        foreach (var layout in Layout.All) keyboard.Items.Add(Item(layout.Name, () => SetLayout(layout.Id), on: settings.Layout == layout.Id));
        menu.Items.Add(keyboard);
        menu.Items.Add(Item("Type the clipboard with Ctrl+Alt+V", () => { settings.QuickType = !settings.QuickType; UpdateQuickKey(); }, on: settings.QuickType));
        menu.Items.Add(new Separator());
        menu.Items.Add(Item("Hide text", () => SetHidden(!hidden), on: hidden));
        menu.IsOpen = true;
    }

    void SetSpecialKeys(bool on)
    {
        settings.SpecialKeys = on;
        ForgetUnfinished();
    }

    /// Puts a special key where the cursor is.
    void InsertKey(string key)
    {
        SetSpecialKeys(true);
        Input.SelectedText = key;
        Input.Select(Input.SelectionStart + key.Length, 0);
        Input.Focus();
    }

    void SetLayout(string id)
    {
        settings.Layout = id;
        KeySender.UseLayout(id);
        ForgetUnfinished();
    }

    void UpdateQuickKey()
    {
        quickKey?.Disable();
        if (settings.QuickType && quickKey?.Enable('V', HotKey.Control | HotKey.Alt) == false) ShowResult("Ctrl+Alt+V is already used by another app");
    }

    // ---- Reading the screen ----

    /// Lets the user draw a box on the screen and shows the text in it.
    async void CopyFromScreen()
    {
        if (cts != null || !CanRead()) return;
        Hide(); // out of the way of the console
        List<string>? rows = null;
        try
        {
            await Task.Delay(350);
            if (ScreenText.OfScreens() is { } screens && SelectWindow.Pick(screens) is { } picked)
                // Recognition can skip words, and skips other ones in another size, so the fullest result counts.
                rows = await Task.Run(() => new[] { 2, 1, 1.5, 3 }
                    .Where(size => size == 1 || picked.Width * size < 6000)
                    .Select(size => ScreenText.Read(size == 1 ? picked : picked.Resized(size)))
                    .MaxBy(found => found.Sum(row => row.Count(char.IsLetterOrDigit))));
        }
        finally { Show(); Activate(); }
        if (rows == null) return; // cancelled
        if (rows.Count == 0) ShowResult("No text found there");
        else
        {
            string text = string.Join(Environment.NewLine, rows);
            // A zero with a stroke is read as ø, which only Danish and Norwegian servers really show.
            bool nordic = settings.Layout is "dk" or "no" ||
                (settings.Layout == "" && System.Globalization.CultureInfo.CurrentCulture.TwoLetterISOLanguageName is "da" or "nb" or "nn" or "no");
            CopiedWindow.Show(this, nordic ? text : text.Replace('ø', '0').Replace('Ø', '0'));
        }
    }

    bool CanRead()
    {
        if (ScreenText.Available) return true;
        MessageBox.Show(this, "Windows has no text recognition for your language yet. Add English under Settings → Time & language → Language & region, then try again.", "KVM Typer");
        return false;
    }

    void CheckLines_Click(object sender, RoutedEventArgs e)
    {
        if (CheckLinesBox.IsChecked == true && !CanRead()) CheckLinesBox.IsChecked = false;
    }

    /// Compares the line just typed with what the KVM window shows. Returns null if it looks right.
    static LineCheck.Result? CheckLine(string line, IntPtr target, CancellationToken token)
    {
        var clock = Stopwatch.StartNew();
        var worst = LineCheck.Result.NotFound;
        // The console can be a moment behind, so look again before raising the alarm.
        while (!token.IsCancellationRequested)
        {
            if (ScreenText.OfWindow(target) is { } picture)
            {
                worst = LineCheck.Result.NotFound;
                foreach (double size in new[] { 2, 1, 1.5, 3 })
                {
                    if (token.IsCancellationRequested) return null;
                    var result = LineCheck.Compare(line, ScreenText.Read(size == 1 ? picture : picture.Resized(size)));
                    if (result == LineCheck.Result.Same) return null;
                    if (result == LineCheck.Result.Different) worst = result;
                }
            }
            if (clock.ElapsedMilliseconds > 2000) return worst;
            token.WaitHandle.WaitOne(200);
        }
        return null;
    }

    void Use(Snippet snippet)
    {
        string text = snippet.Text;
        if (snippet.Blanks() is { Length: > 0 } blanks)
        {
            if (AskWindow.Ask(this, snippet.Name, null, blanks, "Insert") is not { } values) return;
            text = snippet.Filled(values);
        }
        // Goes below what is already there.
        string now = KeySender.Normalize(Input.Text);
        Input.Text = (now.Length == 0 || now.EndsWith('\n') ? now : now + "\n") + text;
    }

    void SaveSnippet()
    {
        var answer = AskWindow.Ask(this, "Save as snippet",
            "Write a part that changes in capitals, like {IP}, and KVM Typer asks for it each time.\n\n"
            + "Snippets are saved as plain text on this PC, so don't put passwords in them.", ["Name"], "Save", required: true);
        if (answer != null) Try(() => snippets.Add(answer["Name"].Trim(), KeySender.Normalize(Input.Text)));
    }

    void EditSnippet(Snippet snippet)
    {
        var window = new EditSnippetWindow(this, snippet);
        if (window.ShowDialog() != true) return;
        Try(() =>
        {
            if (window.Deleted) snippets.Delete(snippet);
            else snippets.Replace(snippet, window.SnippetName, KeySender.Normalize(window.SnippetText));
        });
    }

    static string Counted(int n) => $"{n} snippet{(n == 1 ? "" : "s")}";

    const string SnippetFiles = "Snippets (*.json)|*.json";

    void ExportSnippets()
    {
        var dialog = new SaveFileDialog { FileName = "KVM Typer snippets.json", Filter = SnippetFiles };
        if (dialog.ShowDialog(this) == true) Try(() =>
        {
            snippets.Export(dialog.FileName);
            ShowResult($"Exported {Counted(snippets.All.Count)}");
        }, "exported");
    }

    void ImportSnippets()
    {
        var dialog = new OpenFileDialog { Title = "Import snippets (they are added to yours)", Filter = SnippetFiles };
        if (dialog.ShowDialog(this) != true) return;
        Try(() =>
        {
            int? added = snippets.Import(dialog.FileName);
            ShowResult(added == null ? "This file has no KVM Typer snippets in it" : added == 0 ? "No new snippets in this file" : $"Added {Counted(added.Value)}");
        }, "imported");
    }

    void Try(Action action, string what = "saved")
    {
        try { action(); }
        catch (Exception e) { MessageBox.Show(this, $"The snippets couldn't be {what}: {e.Message}", "KVM Typer"); }
    }

    // ---- Going on after a stop ----

    /// What was left when typing stopped, so it can go on from there.
    record Unfinished(Step[] Steps, int Next)
    {
        public int Line => Steps[Next].Line;
        /// Where the interrupted line starts.
        public int LineStart => Array.FindIndex(Steps, s => s.Line == Line);
    }

    enum StartAt { Beginning, WhereStopped, InterruptedLine }

    Unfinished? unfinished;

    /// The text or how it's read has changed, so there is nothing to continue.
    void ForgetUnfinished()
    {
        if (!ready) return;
        unfinished = null;
        UpdateStartButton();
        UpdateTextInfo();
    }

    void UpdateStartButton()
    {
        bool resume = unfinished != null && !RepeatMode;
        ResumeRow.Visibility = resume ? Visibility.Visible : Visibility.Collapsed;
        RetypeButton.Visibility = resume && unfinished!.LineStart != unfinished.Next ? Visibility.Visible : Visibility.Collapsed;
        if (resume) RetypeButton.Content = $"Retype line {unfinished!.Line}";
        StartButton.Content = RepeatMode ? $"Keep pressing {SelectedKey.Name}" : resume ? "Continue where it stopped" : "Type into KVM";
    }

    void Retype_Click(object sender, RoutedEventArgs e) => Start(StartAt.InterruptedLine);

    void StartOver_Click(object sender, RoutedEventArgs e) => Start(StartAt.Beginning);

    /// "12 s", "2 min 5 s"
    static string TimeText(double seconds)
    {
        int s = Math.Max(1, (int)Math.Ceiling(seconds));
        if (s < 60) return $"{s} s";
        return s % 60 == 0 ? $"{s / 60} min" : $"{s / 60} min {s % 60} s";
    }

    // ---- Settings ----

    void FinalEnter_Click(object sender, RoutedEventArgs e) => ForgetUnfinished();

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
        settings.LineByLine = LineByLineBox.IsChecked == true;
        settings.CheckLines = CheckLinesBox.IsChecked == true;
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
        // A single key on purpose: holding Ctrl or Alt would mix into the typed text.
        // Also with Shift, which KVM Typer itself holds for a moment while typing capitals.
        if (on) works = stopKey?.Enable(StopKeyName == "Esc" ? 0x1Bu : 0x20u, 0, HotKey.Shift) == true;
        else { stopKey?.Disable(); nextKey?.Disable(); }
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

    void Start_Click(object sender, RoutedEventArgs e) => Start(StartAt.WhereStopped);

    void Stop_Click(object sender, RoutedEventArgs e) => cts?.Cancel();

    enum Phase { Idle, Countdown, Typing, LineDone }

    void SetPhase(Phase p)
    {
        IdlePanel.Visibility = p == Phase.Idle ? Visibility.Visible : Visibility.Collapsed;
        CountdownPanel.Visibility = p == Phase.Countdown ? Visibility.Visible : Visibility.Collapsed;
        TypingPanel.Visibility = p == Phase.Typing ? Visibility.Visible : Visibility.Collapsed;
        LineDonePanel.Visibility = p == Phase.LineDone ? Visibility.Visible : Visibility.Collapsed;
        bool idle = p == Phase.Idle;
        Input.IsReadOnly = !idle;
        PasteButton.IsEnabled = idle;
        SnippetsButton.IsEnabled = MoreButton.IsEnabled = idle;
        ClearButton.IsEnabled = idle && Input.Text.Length > 0;
        SettingsGrid.IsEnabled = idle;
        ModeButton.IsEnabled = idle;
        KeyGrid.IsEnabled = idle;
        StatusText.Text = p switch { Phase.Countdown => "Starting", Phase.Typing => RepeatMode ? "Pressing" : "Typing", Phase.LineDone => "Paused", _ => "Ready" };
    }

    async void Start(StartAt at)
    {
        bool repeat = RepeatMode;
        bool resume = unfinished != null && at != StartAt.Beginning;
        Step[] steps = resume ? unfinished!.Steps : Prepared();
        int first = !resume ? 0 : at == StartAt.WhereStopped ? unfinished!.Next : unfinished!.LineStart;
        if (!repeat && steps.Length == 0) return;
        await Run((int)CountdownSlider.Value, "click into the KVM window during the countdown",
            (target, token) => repeat ? RepeatAsync(SelectedKey, target, token) : TypeAsync(steps, first, target, token));
    }

    /// The shortcut: types the clipboard into the window in front, without a countdown.
    /// It doesn't press Enter at the end, because the text hasn't been looked at here.
    async void TypeClipboard()
    {
        if (cts != null) return;
        string text = "";
        try { text = Clipboard.GetText(); } catch (System.Runtime.InteropServices.COMException) { /* another app is holding it */ }
        var steps = Step.For(text, settings.SpecialKeys, finalEnter: false);
        if (steps.Length == 0) { ShowResult("The clipboard has no text"); return; }
        ModeButton.IsChecked = false;
        await Run(0, "click into the KVM window first", (target, token) => TypeAsync(steps, 0, target, token));
    }

    void ShowResult(string text)
    {
        ResultText.Text = text;
        ResultText.Visibility = Visibility.Visible;
    }

    /// Runs the countdown and then `work`, for the window that is in front by then.
    async Task Run(int countdown, string hint, Func<IntPtr, CancellationToken, Task<string>> work)
    {
        if (cts != null) return;
        SaveSettings();
        cts = new CancellationTokenSource();
        var token = cts.Token;
        ResultText.Visibility = Visibility.Collapsed;
        string result = "Stopped";
        UpdateCapsLock();
        EnableStopKey(true);

        try
        {
            if (countdown > 0) SetPhase(Phase.Countdown);
            for (int i = countdown; i > 0; i--)
            {
                CountdownNumber.Text = i.ToString();
                await Task.Delay(1000, token);
            }
            var target = TargetWindow.InFront();
            result = target == IntPtr.Zero ? "Not started: " + hint : await work(target, token);
        }
        catch (OperationCanceledException) { /* cancelled during the countdown */ }
        finally
        {
            cts.Dispose();
            cts = null;
            paused = false;
            EnableStopKey(false);
            SetPhase(Phase.Idle);
            UpdateStartButton();
        }
        ShowResult(result);
    }

    async Task<string> TypeAsync(Step[] steps, int first, IntPtr target, CancellationToken token)
    {
        int keyDelay = (int)KeyDelaySlider.Value, lineDelay = (int)LineDelaySlider.Value;
        bool lineByLine = LineByLineBox.IsChecked == true, check = CheckLinesBox.IsChecked == true && ScreenText.Available;
        double estimate = steps.Skip(first).Sum(s => s.Cost(keyDelay, lineDelay));
        int lines = steps[^1].Line;

        TypingTitle.Text = runningTitle = "Typing…";
        TypingProgress.IsIndeterminate = false;
        TypingProgress.Maximum = steps.Length;
        IProgress<(int Sent, double LeftMs)> report = new Progress<(int Sent, double LeftMs)>(p =>
        {
            TypingProgress.Value = p.Sent;
            if (!paused) ProgressText.Text = $"{p.Sent} / {steps.Length} · {TimeText(p.LeftMs / 1000)} left";
        });
        report.Report((first, estimate));
        SetPhase(Phase.Typing);
        currentTarget = target;

        var (sent, reason) = await Task.Run(() =>
        {
            var clock = Stopwatch.StartNew();
            double expected = 0, left = estimate;
            for (int i = first; i < steps.Length; i++)
            {
                var step = steps[i];
                if (check && step.IsEnter && Step.TypedLine(steps, i) is { } typed)
                {
                    clock.Stop();
                    if (CheckLine(typed, target, token) is { } problem && WaitForNext(target, step.Line, token, problem) is string stopped) return (i, stopped);
                    if (token.IsCancellationRequested) return (i, "");
                }
                if (TargetWindow.InFront() != target || CapsLock.IsOn) clock.Stop(); // a pause doesn't count for the time left
                if (WaitUntilSafe(target, true, token) is string stop) return (i, stop);
                clock.Start();
                if (step.WaitSeconds > 0)
                {
                    if (!WaitStep(step.WaitSeconds, gone => report.Report((i, Math.Max(0, left - gone))), token)) return (i, "");
                }
                else
                {
                    if (step.Key != null) PressStep(step); else KeySender.Type(step.Char);
                    token.WaitHandle.WaitOne(step.IsEnter ? lineDelay : keyDelay); // Stop ends the wait early
                }
                expected += step.Cost(keyDelay, lineDelay);
                // Correct the estimate by how fast it has really been going.
                double pace = clock.ElapsedMilliseconds > 1000 ? clock.ElapsedMilliseconds / expected : 1;
                left = Math.Max(0, (estimate - expected) * pace);
                if (i % 4 == 0 || i == steps.Length - 1 || step.IsSpecial || step.IsEnter) report.Report((i + 1, left));

                bool lineEnds = i + 1 < steps.Length && steps[i + 1].Line != step.Line;
                bool emptyLine = step.IsEnter && (i == 0 || steps[i - 1].Line != step.Line); // has no result to look at
                if (lineByLine && lineEnds && !emptyLine)
                {
                    clock.Stop();
                    if (WaitForNext(target, step.Line, token) is string end) return (i + 1, end);
                    clock.Start();
                }
            }
            // Without Enter at the end, the last line is still waiting to be looked at.
            bool differs = check && !steps[^1].IsEnter && Step.TypedLine(steps, steps.Length) is { } last
                && CheckLine(last, target, token) == LineCheck.Result.Different;
            return (steps.Length, differs ? $"Line {lines} looks different on screen. Check it before pressing Enter" : "");
        });
        unfinished = sent > 0 && sent < steps.Length ? new Unfinished(steps, sent) : null;
        return sent < steps.Length
            ? $"Stopped in line {steps[sent].Line} of {lines}{reason}"
            : reason != "" ? reason
            : $"✓ Done, {(lines == 1 ? "1 line" : $"{lines} lines")} typed";
    }

    void PressStep(Step step)
    {
        // The stop key would react to our own Esc.
        bool ownEsc = step.Key!.Code == SpecialKeys.Escape;
        if (ownEsc) Dispatcher.Invoke(() => stopKey?.Disable());
        KeySender.Press(step.Key, step.Modifiers!);
        if (ownEsc)
        {
            Thread.Sleep(80);
            Dispatcher.Invoke(() => EnableStopKey(true));
        }
    }

    /// Waits for {WAIT 5}. Returns false if stopped.
    bool WaitStep(int seconds, Action<double> report, CancellationToken token)
    {
        Dispatcher.Invoke(() => TypingTitle.Text = "Waiting…");
        var clock = Stopwatch.StartNew();
        while (!token.IsCancellationRequested && clock.Elapsed.TotalSeconds < seconds)
        {
            report(clock.Elapsed.TotalMilliseconds);
            token.WaitHandle.WaitOne((int)Math.Clamp(seconds * 1000 - clock.ElapsedMilliseconds, 1, 500));
        }
        Dispatcher.Invoke(() => TypingTitle.Text = runningTitle);
        return !token.IsCancellationRequested;
    }

    // ---- Line by line ----

    readonly ManualResetEventSlim nextRequested = new();
    volatile bool comingBack;
    IntPtr currentTarget;

    void Next_Click(object sender, RoutedEventArgs e) => Next();

    /// Goes on with the next line; the button brings the KVM window back to the front.
    void Next()
    {
        comingBack = true;
        TargetWindow.Activate(currentTarget);
        nextRequested.Set();
    }

    /// Waits after a finished line until the user goes on. The keys only work while the KVM window
    /// is in front, so they stay free in every other window. Returns why to stop, or null to go on.
    string? WaitForNext(IntPtr target, int line, CancellationToken token, LineCheck.Result? problem = null)
    {
        nextRequested.Reset();
        comingBack = false;
        Dispatcher.Invoke(() =>
        {
            LineDoneTitle.Text = problem switch { null => $"Line {line} done", LineCheck.Result.Different => $"Line {line} looks different", _ => $"Can't see line {line}" };
            LineDoneHint.Text = problem switch { null => "Check it, then Ctrl+Enter", LineCheck.Result.Different => "Check it on the screen", _ => "Normal for a password" };
            NextButton.Content = problem == null ? "Next line" : "Press Enter";
            if (problem != null)
            {
                System.Media.SystemSounds.Exclamation.Play();
                TargetWindow.Flash(new WindowInteropHelper(this).Handle);
            }
            SetPhase(Phase.LineDone);
            EnableStopKey(false);
        });
        bool keysOn = false;
        while (!token.IsCancellationRequested && !nextRequested.IsSet)
        {
            if (!TargetWindow.Exists(target)) return ": the KVM window was closed";
            bool inFront = TargetWindow.InFront() == target;
            if (inFront != keysOn)
            {
                keysOn = inFront;
                Dispatcher.Invoke(() =>
                {
                    EnableStopKey(inFront);
                    if (inFront) nextKey?.Enable(0x0D, HotKey.Control);
                });
            }
            token.WaitHandle.WaitOne(50);
        }
        if (token.IsCancellationRequested) return "";
        Dispatcher.Invoke(() =>
        {
            EnableStopKey(false);
            EnableStopKey(true);
            SetPhase(Phase.Typing);
        });
        if (comingBack)
        {
            // A window that has just come to the front can miss the first keys, so let it settle.
            var asked = Stopwatch.StartNew();
            var inFront = new Stopwatch();
            while (!token.IsCancellationRequested && asked.ElapsedMilliseconds < 3000 && inFront.ElapsedMilliseconds <= 700)
            {
                if (TargetWindow.InFront() == target) inFront.Start(); else inFront.Reset();
                token.WaitHandle.WaitOne(50);
            }
        }
        return token.IsCancellationRequested ? "" : null;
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
                KeySender.Press(new SpecialKeys.Key(key.Code, key.Extended));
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
