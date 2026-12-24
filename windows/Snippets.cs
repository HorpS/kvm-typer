using System.IO;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace KVMTyper;

/// A saved command, with blanks like {IP} that are filled in when it's used.
record Snippet(string Name, string Text)
{
    static readonly Regex Blank = new(@"\$?\{([A-Z][A-Z0-9_]*)\}");

    /// Names in capitals inside braces, like {IP} or {HOSTNAME}. Not special keys, and not ${VARIABLES}.
    public string[] Blanks() => [.. Blank.Matches(Text)
        .Where(m => !m.Value.StartsWith('$')).Select(m => m.Groups[1].Value)
        .Where(name => SpecialKeys.Parse(name) == null).Distinct()];

    /// The text with the blanks filled in; blanks without a value stay as they are.
    public string Filled(Dictionary<string, string> values) => Blank.Replace(Text, m =>
        !m.Value.StartsWith('$') && values.TryGetValue(m.Groups[1].Value, out var value) && value.Length > 0 ? value : m.Value);
}

/// Saved in %APPDATA%\KVMTyper\snippets.json.
class SnippetStore
{
    static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web) { WriteIndented = true };
    static string FilePath => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "KVMTyper", "snippets.json");

    public List<Snippet> All { get; private set; } = [];

    public SnippetStore()
    {
        if (!File.Exists(FilePath)) return;
        try
        {
            All = [.. JsonSerializer.Deserialize<List<Snippet>>(File.ReadAllText(FilePath), Json)!
                .Where(s => s is { Name: not null, Text: not null })];
        }
        catch
        {
            // Keep a file that can't be read, instead of overwriting it with the next save.
            try { File.Move(FilePath, Path.ChangeExtension(FilePath, $"damaged-{DateTime.Now:yyyyMMddHHmmss}.json")); } catch { }
        }
    }

    public void Add(string name, string text)
    {
        // Never replaces another snippet: a second "Network" becomes "Network 2".
        string unique = name;
        for (int n = 2; All.Any(s => s.Name == unique); n++) unique = $"{name} {n}";
        Save([.. All.Append(new Snippet(unique, text)).OrderBy(s => s.Name, StringComparer.CurrentCultureIgnoreCase)]);
    }

    public void Delete(Snippet snippet) => Save([.. All.Where(s => s != snippet)]);

    void Save(List<Snippet> snippets)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
        File.WriteAllText(FilePath + ".new", JsonSerializer.Serialize(snippets, Json));
        File.Move(FilePath + ".new", FilePath, overwrite: true);
        All = snippets;
    }
}
