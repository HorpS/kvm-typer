using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;

namespace KVMTyper;

/// A small dialog with an OK button and a Cancel button.
abstract class DialogWindow : Window
{
    protected readonly StackPanel Panel = new() { Margin = new Thickness(20) };
    protected readonly Button Ok = new() { IsDefault = true, MinWidth = 90 };

    protected DialogWindow(Window owner, string title, double width, string ok)
    {
        Owner = owner;
        Topmost = owner.Topmost;
        Title = title;
        Width = width;
        SizeToContent = SizeToContent.Height;
        ResizeMode = ResizeMode.NoResize;
        ShowInTaskbar = false;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        FontFamily = new FontFamily("Segoe UI Variable Text, Segoe UI");
        FontSize = 14;
        Content = Panel;
        Ok.Content = ok;
        Ok.Click += (_, _) => DialogResult = true;
    }

    protected void AddNote(string text) => Panel.Children.Add(new TextBlock
    {
        Text = text, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 14), Opacity = 0.8, FontSize = 13,
    });

    /// `left` is an extra button on the other side.
    protected void AddButtons(Button? left = null)
    {
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 8, 0, 0) };
        buttons.Children.Add(new Button { Content = "Cancel", IsCancel = true, MinWidth = 90, Margin = new Thickness(0, 0, 8, 0) });
        buttons.Children.Add(Ok);
        var row = new Grid();
        if (left != null) { left.Margin = buttons.Margin; row.Children.Add(left); }
        row.Children.Add(buttons);
        Panel.Children.Add(row);
    }
}

/// A dialog with one text box per question.
class AskWindow : DialogWindow
{
    readonly Dictionary<string, TextBox> boxes = [];

    AskWindow(Window owner, string title, string? note, string[] questions, string ok, bool required) : base(owner, title, 400, ok)
    {
        Ok.IsEnabled = !required;
        if (note != null) AddNote(note);
        foreach (var question in questions)
        {
            var box = new TextBox { Margin = new Thickness(0, 4, 0, 12) };
            AutomationProperties.SetName(box, question);
            if (required) box.TextChanged += (_, _) => Ok.IsEnabled = boxes.Values.All(b => b.Text.Trim().Length > 0);
            boxes[question] = box;
            Panel.Children.Add(new TextBlock { Text = question, FontSize = 13 });
            Panel.Children.Add(box);
        }
        AddButtons();
        Loaded += (_, _) => boxes.Values.First().Focus();
    }

    /// The answers by question, or null if cancelled.
    public static Dictionary<string, string>? Ask(Window owner, string title, string? note, string[] questions, string ok, bool required = false)
    {
        var window = new AskWindow(owner, title, note, questions, ok, required);
        return window.ShowDialog() == true ? window.boxes.ToDictionary(b => b.Key, b => b.Value.Text) : null;
    }
}

/// Changes the name or text of a snippet, or deletes it.
class EditSnippetWindow : DialogWindow
{
    readonly TextBox name, text;
    public bool Deleted { get; private set; }
    public string SnippetName => name.Text;
    public string SnippetText => text.Text;

    public EditSnippetWindow(Window owner, Snippet snippet) : base(owner, "Edit snippet", 460, "Save")
    {
        name = new TextBox { Text = snippet.Name, Margin = new Thickness(0, 0, 0, 12) };
        text = new TextBox
        {
            Text = snippet.Text.ReplaceLineEndings(), AcceptsReturn = true, Height = 170, Margin = new Thickness(0, 0, 0, 12),
            FontFamily = new FontFamily("Cascadia Mono, Consolas"), FontSize = 13,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
        };
        AutomationProperties.SetName(name, "Name");
        AutomationProperties.SetName(text, "Text");
        name.TextChanged += (_, _) => Ok.IsEnabled = name.Text.Trim().Length > 0 && text.Text.Length > 0;
        text.TextChanged += (_, _) => Ok.IsEnabled = name.Text.Trim().Length > 0 && text.Text.Length > 0;
        Panel.Children.Add(name);
        Panel.Children.Add(text);

        var delete = new Button { Content = "Delete…", HorizontalAlignment = HorizontalAlignment.Left };
        delete.Click += (_, _) =>
        {
            if (MessageBox.Show(this, $"Delete “{snippet.Name}”? This can't be undone.", "Delete snippet",
                    MessageBoxButton.OKCancel, MessageBoxImage.Warning, MessageBoxResult.Cancel) != MessageBoxResult.OK) return;
            Deleted = true;
            DialogResult = true;
        };
        AddButtons(delete);
        Loaded += (_, _) => { name.Focus(); name.SelectAll(); };
    }
}

/// The text found on the screen, to look over before copying it.
class CopiedWindow : DialogWindow
{
    CopiedWindow(Window owner, string text) : base(owner, "Text from the console", 520, "Copy")
    {
        var box = new TextBox
        {
            Text = text, AcceptsReturn = true, Height = 200, Margin = new Thickness(0, 0, 0, 12),
            FontFamily = new FontFamily("Cascadia Mono, Consolas"), FontSize = 13,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
        };
        AutomationProperties.SetName(box, "Text from the console");
        Panel.Children.Add(box);
        AddNote("Look it over first: 0 and O, 1 and l, and small symbols are easy to mix up.");
        AddButtons();
        Ok.Click += (_, _) => { try { Clipboard.SetText(box.Text); } catch (COMException) { /* another app is holding the clipboard */ } };
    }

    public static void Show(Window owner, string text) => new CopiedWindow(owner, text).ShowDialog();
}
