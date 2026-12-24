using System.Globalization;

namespace KVMTyper;

/// One thing to send: a character, a special key like {F2} or {CTRL+C}, or a pause like {WAIT 5}.
record Step(int Line, char Char = '\0', SpecialKeys.Key? Key = null, ushort[]? Modifiers = null, int WaitSeconds = 0)
{
    public bool IsEnter => Char == '\n';
    public bool IsSpecial => Char == '\0';

    /// Roughly how long this takes, in milliseconds.
    public double Cost(int keyDelay, int lineDelay) =>
        WaitSeconds > 0 ? WaitSeconds * 1000
        : Key != null ? KeySender.PressCost(Modifiers!.Length, keyDelay)
        : KeySender.Cost(Char, keyDelay, lineDelay);

    /// The steps for `text`. Each line ends with Enter, except lines made only of special keys:
    /// there, {ENTER} says when Enter is wanted.
    public static Step[] For(string text, bool specialKeys, bool finalEnter)
    {
        text = KeySender.Normalize(text);
        if (!finalEnter) text = text.TrimEnd('\n');
        else if (text.Length > 0 && !text.EndsWith('\n')) text += '\n';

        var steps = new List<Step>();
        var lines = text.Split('\n');
        for (int i = 0; i < lines.Length; i++)
        {
            var own = specialKeys ? SpecialKeys.Read(lines[i], i + 1) : lines[i].Select(c => new Step(i + 1, c)).ToList();
            steps.AddRange(own.Where(s => s.IsSpecial || KeySender.CanType(s.Char)));
            bool onlySpecial = own.Count > 0 && own.All(s => s.IsSpecial);
            if (i < lines.Length - 1 && !onlySpecial) steps.Add(new Step(i + 1, '\n'));
        }
        return [.. steps];
    }

    /// The text typed in the line that ends at `end`, if it can be compared with the screen:
    /// special keys and Tab change the line in ways that can't be foreseen.
    public static string? TypedLine(Step[] steps, int end)
    {
        if (end <= 0) return null;
        int first = end;
        while (first > 0 && steps[first - 1].Line == steps[end - 1].Line) first--;
        var own = steps[first..end];
        if (own.Any(s => s.Key != null || s.Char == '\t')) return null;
        string line = string.Concat(own.Where(s => !s.IsSpecial).Select(s => s.Char));
        return LineCheck.CanCheck(line) ? line : null;
    }
}

static class SpecialKeys
{
    /// Extended marks the keys that would otherwise arrive as numeric keypad keys.
    public record Key(ushort Code, bool Extended = false, ushort Scan = 0);

    public const ushort Shift = 0x10, Ctrl = 0x11, Alt = 0x12, AltGr = 0xA5, Escape = 0x1B;

    static readonly Dictionary<string, ushort> ModifierCodes = new() { ["CTRL"] = Ctrl, ["ALT"] = Alt, ["SHIFT"] = Shift };

    static readonly Dictionary<string, Key> Keys = new()
    {
        ["F1"] = new(0x70), ["F2"] = new(0x71), ["F3"] = new(0x72), ["F4"] = new(0x73), ["F5"] = new(0x74), ["F6"] = new(0x75),
        ["F7"] = new(0x76), ["F8"] = new(0x77), ["F9"] = new(0x78), ["F10"] = new(0x79), ["F11"] = new(0x7A), ["F12"] = new(0x7B),
        ["DEL"] = new(0x2E, true), ["INS"] = new(0x2D, true), ["ESC"] = new(Escape), ["ENTER"] = new(0x0D), ["TAB"] = new(0x09),
        ["SPACE"] = new(0x20), ["BACKSPACE"] = new(0x08), ["UP"] = new(0x26, true), ["DOWN"] = new(0x28, true),
        ["LEFT"] = new(0x25, true), ["RIGHT"] = new(0x27, true), ["HOME"] = new(0x24, true), ["END"] = new(0x23, true),
        ["PGUP"] = new(0x21, true), ["PGDN"] = new(0x22, true),
    };

    /// Offered in the menu, grouped the way they are shown.
    public static readonly string[][] Menu =
    [
        ["{UP}", "{DOWN}", "{LEFT}", "{RIGHT}"],
        ["{ENTER}", "{ESC}", "{TAB}", "{SPACE}", "{BACKSPACE}", "{DEL}"],
        ["{F1}", "{F2}", "{F10}", "{F11}", "{F12}"],
        ["{CTRL+C}", "{CTRL+D}", "{CTRL+ALT+F2}"],
        ["{WAIT 5}"],
    ];

    /// Splits a line into characters and special keys. Anything in braces that isn't exactly
    /// a known key, and anything after a $ (like ${HOME}), is typed as it is.
    public static List<Step> Read(string line, int number)
    {
        var steps = new List<Step>();
        for (int i = 0; i < line.Length; i++)
        {
            if (line[i] == '{' && (i == 0 || line[i - 1] != '$'))
            {
                int end = line.IndexOf('}', i, Math.Min(24, line.Length - i));
                if (end > 0 && Parse(line[(i + 1)..end], number) is { } found)
                {
                    steps.AddRange(found);
                    i = end;
                    continue;
                }
            }
            steps.Add(new Step(number, line[i]));
        }
        return steps;
    }

    /// "F2", "DOWN 3", "CTRL+ALT+DEL", "WAIT 5"; null for anything else.
    public static Step[]? Parse(string name, int line = 1)
    {
        var words = name.Split(' ');
        if (words.Length > 2) return null;
        int number = 1;
        if (words.Length == 2 && !int.TryParse(words[1], NumberStyles.None, CultureInfo.InvariantCulture, out number)) return null;
        if (words[0] == "WAIT") return words.Length == 2 && number is >= 1 and <= 600 ? [new Step(line, WaitSeconds: number)] : null;
        if (number is < 1 or > 50) return null;

        var parts = words[0].Split('+');
        var modifiers = new List<ushort>();
        foreach (var part in parts[..^1])
        {
            if (!ModifierCodes.TryGetValue(part, out ushort code) || modifiers.Contains(code)) return null;
            modifiers.Add(code);
        }
        string last = parts[^1];
        if (!Keys.TryGetValue(last, out var key))
        {
            // A single letter, digit or symbol only makes sense together with Ctrl, Alt or Shift.
            if (modifiers.Count == 0 || last.Length != 1 || KeySender.Find(char.ToLowerInvariant(last[0])) is not { Dead: false } stroke) return null;
            modifiers.AddRange(stroke.Modifiers.Except(modifiers).ToArray());
            key = stroke.Key;
        }
        return [.. Enumerable.Repeat(new Step(line, Key: key, Modifiers: [.. modifiers]), number)];
    }
}
