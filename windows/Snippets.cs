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

    public void Add(string name, string text) => Save(Adding(new Snippet(name, text), All));

    public void Replace(Snippet old, string name, string text) => Save(Adding(new Snippet(name, text), [.. All.Where(s => s != old)]));

    public void Delete(Snippet snippet) => Save([.. All.Where(s => s != snippet)]);

    /// Never replaces another snippet: a second "Network" becomes "Network 2".
    static List<Snippet> Adding(Snippet added, List<Snippet> list)
    {
        string wanted = Tidy(added.Name), name = wanted;
        if (wanted.Length == 0) return list;
        for (int n = 2; list.Any(s => s.Name == name); n++) name = $"{wanted} {n}";
        return [.. list.Append(new Snippet(name, added.Text)).OrderBy(s => s.Name, StringComparer.CurrentCultureIgnoreCase)];
    }

    /// A name that fits on one menu line.
    static string Tidy(string name)
    {
        name = name.ReplaceLineEndings(" ").Trim();
        return name.Length > 80 ? name[..80] : name;
    }

    // ---- Sharing the list: the same file format on Mac and Windows ----

    public void Export(string path) => File.WriteAllText(path, JsonSerializer.Serialize(All, Json));

    /// Adds the snippets that aren't in the list yet, so importing the same file twice changes nothing.
    /// Returns how many were added, or null if the file has no snippets in it.
    public int? Import(string path)
    {
        List<Snippet> found;
        try { found = JsonSerializer.Deserialize<List<Snippet>>(File.ReadAllText(path), Json)!; }
        catch (JsonException) { return null; }
        if (found == null || found.Any(s => s is not { Name: not null, Text: not null })) return null;

        var list = All;
        foreach (var snippet in found.Where(s => s.Text.Length > 0))
        {
            string name = Tidy(snippet.Name), text = KeySender.Normalize(snippet.Text);
            bool known = list.Any(s => s.Text == text &&
                (s.Name == name || s.Name.StartsWith(name + " ", StringComparison.Ordinal) && int.TryParse(s.Name[(name.Length + 1)..], out _)));
            if (!known) list = Adding(new Snippet(name, text), list);
        }
        int added = list.Count - All.Count;
        if (added > 0) Save(list);
        return added;
    }

    void Save(List<Snippet> snippets)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
        File.WriteAllText(FilePath + ".new", JsonSerializer.Serialize(snippets, Json));
        File.Move(FilePath + ".new", FilePath, overwrite: true);
        All = snippets;
    }
}
