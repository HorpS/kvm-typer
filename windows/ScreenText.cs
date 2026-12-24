using System.Runtime.InteropServices;
using System.Runtime.InteropServices.WindowsRuntime;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Windows.Globalization;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;

namespace KVMTyper;

/// A picture from the screen, 4 bytes per pixel (blue, green, red, unused).
record Picture(int Width, int Height, byte[] Pixels)
{
    public BitmapSource ToImage() => BitmapSource.Create(Width, Height, 96, 96, PixelFormats.Bgr32, null, Pixels, Width * 4);

    public Picture Cropped(int left, int top, int width, int height)
    {
        var pixels = new byte[width * height * 4];
        for (int y = 0; y < height; y++) Array.Copy(Pixels, ((top + y) * Width + left) * 4, pixels, y * width * 4, width * 4);
        return new(width, height, pixels);
    }

    /// The same picture in another size, smoothed.
    public Picture Resized(double factor)
    {
        int width = (int)(Width * factor), height = (int)(Height * factor);
        var pixels = new byte[width * height * 4];
        Parallel.For(0, height, y =>
        {
            double sy = Math.Clamp((y + 0.5) / factor - 0.5, 0, Height - 1);
            int y0 = (int)sy, y1 = Math.Min(y0 + 1, Height - 1);
            for (int x = 0; x < width; x++)
            {
                double sx = Math.Clamp((x + 0.5) / factor - 0.5, 0, Width - 1), fx = sx - (int)sx, fy = sy - y0;
                int x0 = (int)sx, x1 = Math.Min(x0 + 1, Width - 1);
                for (int c = 0; c < 3; c++)
                {
                    double top = Pixels[(y0 * Width + x0) * 4 + c] * (1 - fx) + Pixels[(y0 * Width + x1) * 4 + c] * fx;
                    double bottom = Pixels[(y1 * Width + x0) * 4 + c] * (1 - fx) + Pixels[(y1 * Width + x1) * 4 + c] * fx;
                    pixels[(y * width + x) * 4 + c] = (byte)(top * (1 - fy) + bottom * fy);
                }
            }
        });
        return new(width, height, pixels);
    }
}

/// Reads text from the screen with the recognition built into Windows. Nothing leaves this PC.
static class ScreenText
{
    static readonly Lazy<OcrEngine?> engine = new(() =>
    {
        try { return OcrEngine.TryCreateFromLanguage(new Language("en-US")) ?? OcrEngine.TryCreateFromUserProfileLanguages(); }
        catch { return null; }
    });

    /// False if Windows has no text recognition installed for any of the user's languages.
    public static bool Available => engine.Value != null;

    /// The text in a picture, row by row from top to bottom. Not for the main thread.
    public static List<string> Read(Picture picture)
    {
        double most = OcrEngine.MaxImageDimension / (double)Math.Max(picture.Width, picture.Height);
        if (most < 1) picture = picture.Resized(most);
        using var bitmap = SoftwareBitmap.CreateCopyFromBuffer(picture.Pixels.AsBuffer(), BitmapPixelFormat.Bgra8,
            picture.Width, picture.Height, BitmapAlphaMode.Ignore);
        var result = engine.Value!.RecognizeAsync(bitmap).AsTask().GetAwaiter().GetResult();

        // Words at the same height belong to one row; wide gaps between them become spaces.
        var rows = new List<List<OcrWord>>();
        static double Middle(OcrWord w) => w.BoundingRect.Y + w.BoundingRect.Height / 2;
        foreach (var word in result.Lines.SelectMany(l => l.Words).OrderBy(Middle))
        {
            var last = rows.LastOrDefault();
            if (last != null && last.Any(w => Math.Abs(Middle(w) - Middle(word)) < Math.Max(w.BoundingRect.Height, word.BoundingRect.Height) / 2)) last.Add(word);
            else rows.Add([word]);
        }
        return [.. rows.Select(row =>
        {
            row.Sort((a, b) => a.BoundingRect.X.CompareTo(b.BoundingRect.X));
            double letter = row.Sum(w => w.BoundingRect.Width) / Math.Max(1, row.Sum(w => w.Text.Length));
            string line = "";
            double end = double.NaN;
            foreach (var word in row)
            {
                if (!double.IsNaN(end)) line += new string(' ', Math.Clamp((int)Math.Round((word.BoundingRect.X - end) / letter), 1, 40));
                line += word.Text;
                end = word.BoundingRect.X + word.BoundingRect.Width;
            }
            return line;
        })];
    }

    // ---- Pictures ----

    [StructLayout(LayoutKind.Sequential)]
    struct RECT { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    struct BITMAPINFO
    {
        public int Size, Width, Height;
        public short Planes, BitCount;
        public int Compression, SizeImage, XPerMeter, YPerMeter, ColorsUsed, ColorsImportant, Color;
    }

    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr window, out RECT rect);
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr window, IntPtr dc, uint flags);
    [DllImport("user32.dll")] static extern int GetSystemMetrics(int index);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr window);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr window, IntPtr dc);
    [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
    [DllImport("gdi32.dll")] static extern IntPtr CreateDIBSection(IntPtr dc, ref BITMAPINFO info, uint usage, out IntPtr bits, IntPtr section, uint offset);
    [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr item);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr item);
    [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
    [DllImport("gdi32.dll")] static extern bool BitBlt(IntPtr to, int x, int y, int width, int height, IntPtr from, int fromX, int fromY, uint how);

    /// A picture of one window, also when something else covers it.
    public static Picture? OfWindow(IntPtr window) =>
        GetWindowRect(window, out var r) ? Draw(r.Right - r.Left, r.Bottom - r.Top, dc => PrintWindow(window, dc, 2 /* also what the graphics card draws */)) : null;

    /// Everything on all screens.
    public static Picture? OfScreens()
    {
        int x = GetSystemMetrics(76), y = GetSystemMetrics(77), width = GetSystemMetrics(78), height = GetSystemMetrics(79);
        var screen = GetDC(IntPtr.Zero);
        try { return Draw(width, height, dc => BitBlt(dc, 0, 0, width, height, screen, x, y, 0x00CC0020 /* copy */)); }
        finally { ReleaseDC(IntPtr.Zero, screen); }
    }

    static Picture? Draw(int width, int height, Func<IntPtr, bool> draw)
    {
        if (width <= 0 || height <= 0) return null;
        var info = new BITMAPINFO { Size = 40, Width = width, Height = -height, Planes = 1, BitCount = 32 };
        var dc = CreateCompatibleDC(IntPtr.Zero);
        var bitmap = CreateDIBSection(dc, ref info, 0, out var bits, IntPtr.Zero, 0);
        if (bitmap == IntPtr.Zero) { DeleteDC(dc); return null; }
        var before = SelectObject(dc, bitmap);
        try
        {
            if (!draw(dc)) return null;
            var pixels = new byte[width * height * 4];
            Marshal.Copy(bits, pixels, 0, pixels.Length);
            return new(width, height, pixels);
        }
        finally { SelectObject(dc, before); DeleteObject(bitmap); DeleteDC(dc); }
    }
}
