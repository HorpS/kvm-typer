using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;

namespace KVMTyper;

/// Shows a dimmed picture of the screens, to drag a box around something in it.
class SelectWindow : Window
{
    readonly RectangleGeometry hole = new();
    Point? start;
    Rect box;

    SelectWindow(Picture screens)
    {
        Title = "Select text";
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.NoResize;
        ShowInTaskbar = false;
        Topmost = true;
        Cursor = Cursors.Cross;
        Left = SystemParameters.VirtualScreenLeft;
        Top = SystemParameters.VirtualScreenTop;
        Width = SystemParameters.VirtualScreenWidth;
        Height = SystemParameters.VirtualScreenHeight;

        var everything = new RectangleGeometry(new Rect(0, 0, Width, Height));
        var grid = new Grid();
        grid.Children.Add(new Image { Source = screens.ToImage(), Stretch = Stretch.Fill });
        grid.Children.Add(new System.Windows.Shapes.Path
        {
            Data = new CombinedGeometry(GeometryCombineMode.Exclude, everything, hole),
            Fill = new SolidColorBrush(Color.FromArgb(110, 0, 0, 0)),
        });
        grid.Children.Add(new System.Windows.Shapes.Path { Data = hole, Stroke = Brushes.White, StrokeThickness = 1.5 });
        Content = grid;

        Loaded += (_, _) => Activate();
        KeyDown += (_, e) => { if (e.Key == Key.Escape) DialogResult = false; };
        MouseRightButtonDown += (_, _) => DialogResult = false;
        MouseLeftButtonDown += (_, e) => { start = e.GetPosition(this); CaptureMouse(); };
        MouseMove += (_, e) => { if (start is Point from) hole.Rect = box = new Rect(from, e.GetPosition(this)); };
        MouseLeftButtonUp += (_, _) =>
        {
            if (start == null) return;
            start = null;
            ReleaseMouseCapture();
            if (box.Width > 4 && box.Height > 4) DialogResult = true; // otherwise just a click
        };
    }

    /// The part of the screen the user picked, or null if they cancelled.
    public static Picture? Pick(Picture screens)
    {
        var window = new SelectWindow(screens);
        if (window.ShowDialog() != true) return null;
        double across = screens.Width / window.Width, down = screens.Height / window.Height;
        int left = Math.Clamp((int)(window.box.Left * across), 0, screens.Width - 1), top = Math.Clamp((int)(window.box.Top * down), 0, screens.Height - 1);
        return screens.Cropped(left, top,
            Math.Clamp((int)(window.box.Width * across), 1, screens.Width - left), Math.Clamp((int)(window.box.Height * down), 1, screens.Height - top));
    }
}
