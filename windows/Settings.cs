using System.IO;
using System.Text.Json;

namespace KVMTyper;

/// User preferences, saved to %APPDATA%\KVMTyper\settings.json. The typed text is never saved.
public class Settings
{
    public double KeyDelay { get; set; } = 30;
    public double LineDelay { get; set; } = 300;
    public double Countdown { get; set; } = 5;
    public bool FinalEnter { get; set; } = true;
    public bool LineByLine { get; set; }
    public bool SpecialKeys { get; set; } = true;
    /// The server's keyboard; empty means the same as this PC.
    public string Layout { get; set; } = "";
    public bool CheckLines { get; set; }
    public bool QuickType { get; set; }
    public string RepeatKey { get; set; } = "Del";
    public double RepeatEvery { get; set; } = 300;
    public double RepeatMinutes { get; set; } = 5;
    public bool Pinned { get; set; }
    public bool ShowSettings { get; set; } = true;

    static string FilePath => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "KVMTyper", "settings.json");

    public static Settings Load()
    {
        try { return JsonSerializer.Deserialize<Settings>(File.ReadAllText(FilePath)) ?? new(); }
        catch { return new(); }
    }

    public void Save()
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
            File.WriteAllText(FilePath, JsonSerializer.Serialize(this));
        }
        catch { /* settings are optional */ }
    }
}
