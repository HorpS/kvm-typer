using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;

namespace KVMTyper;

/// A small dialog with one text box per question.
class AskWindow : Window
{
    readonly Dictionary<string, TextBox> boxes = [];

    AskWindow(Window owner, string title, string? note, string[] questions, string ok, bool required)
    {
        Owner = owner;
        Topmost = owner.Topmost;
        Title = title;
        Width = 400;
        SizeToContent = SizeToContent.Height;
        ResizeMode = ResizeMode.NoResize;
        ShowInTaskbar = false;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        FontFamily = new FontFamily("Segoe UI Variable Text, Segoe UI");
        FontSize = 14;

        var okButton = new Button { Content = ok, IsDefault = true, MinWidth = 90, IsEnabled = !required };
        okButton.Click += (_, _) => DialogResult = true;
        var panel = new StackPanel { Margin = new Thickness(20) };
        if (note != null) panel.Children.Add(new TextBlock { Text = note, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 14), Opacity = 0.8, FontSize = 13 });
        foreach (var question in questions)
        {
            var box = new TextBox { Margin = new Thickness(0, 4, 0, 12) };
            AutomationProperties.SetName(box, question);
            if (required) box.TextChanged += (_, _) => okButton.IsEnabled = boxes.Values.All(b => b.Text.Trim().Length > 0);
            boxes[question] = box;
            panel.Children.Add(new TextBlock { Text = question, FontSize = 13 });
            panel.Children.Add(box);
        }
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 8, 0, 0) };
        buttons.Children.Add(new Button { Content = "Cancel", IsCancel = true, MinWidth = 90, Margin = new Thickness(0, 0, 8, 0) });
        buttons.Children.Add(okButton);
        panel.Children.Add(buttons);
        Content = panel;
        Loaded += (_, _) => boxes.Values.First().Focus();
    }

    /// The answers by question, or null if cancelled.
    public static Dictionary<string, string>? Ask(Window owner, string title, string? note, string[] questions, string ok, bool required = false)
    {
        var window = new AskWindow(owner, title, note, questions, ok, required);
        return window.ShowDialog() == true ? window.boxes.ToDictionary(b => b.Key, b => b.Value.Text) : null;
    }
}
