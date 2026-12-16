using System.Windows;
using System.Windows.Input;
using System.Windows.Shell;
using Microsoft.Win32;

namespace KVMTyper;

public partial class MainWindow : Window
{
    readonly Settings settings = Settings.Load();
    CancellationTokenSource? cts;
    bool ready;

    public MainWindow()
    {
        InitializeComponent();

        KeyDelaySlider.Value = settings.KeyDelay;
        LineDelaySlider.Value = settings.LineDelay;
        CountdownSlider.Value = settings.Countdown;
        FinalEnterBox.IsChecked = settings.FinalEnter;
        ShowSettings(settings.ShowSettings);
        SetPinned(settings.Pinned);

        ready = true;
        UpdateSliderLabels();
        UpdateTextInfo();
        Input.Focus();

        PreviewKeyDown += OnPreviewKeyDown;
        Closing += (_, _) => { cts?.Cancel(); SaveSettings(); };

        // See-through window on Windows 11; follow light/dark changes while running.
        SourceInitialized += (_, _) => Backdrop.Apply(this);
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
    }

    void UpdateMargin()
    {
        if (!Backdrop.Supported) { Root.Margin = new Thickness(20, 12, 20, 20); return; }
        // A maximized window hangs a few pixels past the screen edge; keep the content inside it.
        Root.Margin = WindowState == WindowState.Maximized
            ? new Thickness(28, 44, 28, 28)
            : new Thickness(20, 36, 20, 20);
    }

    void Header_MouseDown(object sender, MouseButtonEventArgs e)
    {
        if (e.ClickCount == 2)
            WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized;
        else if (e.ButtonState == MouseButtonState.Pressed)
            DragMove();
    }

    // ---- Keyboard shortcuts: Ctrl+Enter starts, Ctrl+P pins, Esc stops ----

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
        else if (e.Key == Key.Escape && cts != null)
        {
            cts.Cancel(); e.Handled = true;
        }
    }

    // ---- Pin on top ----

    void PinButton_Click(object sender, RoutedEventArgs e) => SetPinned(PinButton.IsChecked == true);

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

    // ---- Text box ----

    void Paste_Click(object sender, RoutedEventArgs e)
    {
        if (Clipboard.ContainsText()) Input.Text = Clipboard.GetText();
    }

    void Clear_Click(object sender, RoutedEventArgs e) => Input.Clear();

    void Input_TextChanged(object sender, System.Windows.Controls.TextChangedEventArgs e) => UpdateTextInfo();

    void UpdateTextInfo()
    {
        if (!ready) return;
        string text = Input.Text;
        Placeholder.Visibility = text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        int lines = text.Length == 0 ? 0 : KeySender.Normalize(text).Split('\n').Length;
        int chars = KeySender.Normalize(text).Length;
        CountText.Text = $"{lines} lines · {chars} characters";

        var bad = KeySender.Normalize(text).Where(c => !KeySender.CanType(c)).Distinct().Take(10).ToArray();
        WarningText.Text = bad.Length > 0 ? "⚠ Skips " + new string(bad) : "";
        StartButton.IsEnabled = text.Length > 0;
        ClearButton.IsEnabled = text.Length > 0;
    }

    // ---- Settings ----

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
        SettingsSummary.Text = $"{KeyDelaySlider.Value:0} ms · {LineDelaySlider.Value:0} ms · {CountdownSlider.Value:0} s";
    }

    void SaveSettings()
    {
        settings.KeyDelay = KeyDelaySlider.Value;
        settings.LineDelay = LineDelaySlider.Value;
        settings.Countdown = CountdownSlider.Value;
        settings.FinalEnter = FinalEnterBox.IsChecked == true;
        settings.Save();
    }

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
        StatusText.Text = p switch { Phase.Countdown => "Starting", Phase.Typing => "Typing", _ => "Ready" };
    }

    async void Start()
    {
        string text = KeySender.Normalize(Input.Text);
        if (FinalEnterBox.IsChecked != true) text = text.TrimEnd('\n');
        char[] chars = text.Where(KeySender.CanType).ToArray();
        if (chars.Length == 0) return;

        SaveSettings();
        int keyDelay = (int)KeyDelaySlider.Value;
        int lineDelay = (int)LineDelaySlider.Value;
        int countdown = (int)CountdownSlider.Value;

        cts = new CancellationTokenSource();
        var token = cts.Token;
        ResultText.Visibility = Visibility.Collapsed;
        bool stopped = false;

        try
        {
            SetPhase(Phase.Countdown);
            for (int i = countdown; i > 0; i--)
            {
                CountdownNumber.Text = i.ToString();
                await Task.Delay(1000, token);
            }

            SetPhase(Phase.Typing);
            TypingProgress.Maximum = chars.Length;
            TypingProgress.Value = 0;
            ProgressText.Text = $"0 / {chars.Length}";

            var progress = new Progress<int>(n =>
            {
                TypingProgress.Value = n;
                ProgressText.Text = $"{n} / {chars.Length}";
            });
            IProgress<int> report = progress;

            await Task.Run(() =>
            {
                for (int i = 0; i < chars.Length; i++)
                {
                    if (token.IsCancellationRequested) return;
                    KeySender.Type(chars[i]);
                    if (i % 4 == 0 || i == chars.Length - 1) report.Report(i + 1);
                    Thread.Sleep(chars[i] == '\n' ? lineDelay : keyDelay);
                }
            });
            stopped = token.IsCancellationRequested;
        }
        catch (OperationCanceledException)
        {
            stopped = true;
        }
        finally
        {
            cts.Dispose();
            cts = null;
            SetPhase(Phase.Idle);
        }

        ResultText.Text = stopped ? "Stopped" : $"✓ Done, {chars.Length} characters typed";
        ResultText.Visibility = Visibility.Visible;
    }
}
