namespace KVMTyper;

/// Compares a typed line with the text on the screen, to notice keys that got lost on the way.
static class LineCheck
{
    public enum Result { Same, Different, NotFound }

    const string Cyrillic = "АВЕКМНОРСТХасеорхукѕјһ", Latin = "ABEKMHOPCTXaceopxyksjh"; // look just the same

    /// Text recognition mixes these up, so they count as the same. Everything else is left out ('\0'):
    /// spaces and symbols other than / are too small to be read reliably.
    static char Key(char c)
    {
        int i = Cyrillic.IndexOf(c);
        if (i >= 0) c = Latin[i];
        return c switch
        {
            '0' or 'o' or 'O' or 'ø' or 'Ø' or 'Q' or 'D' => 'o',
            '1' or 'l' or 'I' or 'i' or 'і' or '|' or '!' => '1',
            _ => char.IsLetterOrDigit(c) || c == '/' ? char.ToLowerInvariant(c) : '\0',
        };
    }

    /// Too short to be told apart from other text on the screen.
    public static bool CanCheck(string line) => line.Count(c => Key(c) != '\0') >= 4;

    /// Looks for `line` in the rows on the screen. A long line may wrap over several rows.
    public static Result Compare(string line, IEnumerable<string> rows)
    {
        char[] want = [.. line.Select(Key).Where(c => c != '\0')];
        // A symbol that isn't in the line at all, like § or $, is a misread letter: '?' stands for any one.
        char[] screen = [.. string.Concat(rows)
            .Select(c => Key(c) is var k && k != '\0' ? k : "$§€£¢©®¥".Contains(c) && !line.Contains(c) ? '?' : '\0')
            .Where(c => c != '\0')];
        if (want.Length == 0 || screen.Length == 0) return Result.NotFound;

        // The same letter twice in a row may be a key that came twice; other extra letters are misread symbols.
        bool Twice(int k) => (k > 0 && screen[k - 1] == screen[k]) || (k + 1 < screen.Length && screen[k + 1] == screen[k]);
        // The number of changes between `want` and the part of the screen that ends at each position.
        double[] costs = new double[screen.Length + 1], ends = new double[screen.Length + 1];
        for (int i = 1; i <= want.Length; i++)
        {
            ends[0] = i;
            for (int j = 1; j <= screen.Length; j++)
            {
                char seen = screen[j - 1];
                bool same = want[i - 1] == seen || seen == '?' || (want[i - 1] == 'o' && seen == 'e'); // a zero with a stroke looks like e
                ends[j] = Math.Min(Math.Min(
                    costs[j - 1] + (same ? 0 : i == 1 ? 1 : 0.6),   // one letter may be misread
                    costs[j] + 1),                                  // a key that got lost
                    ends[j - 1] + (seen is '1' or '?' ? 0.1 : Twice(j - 1) ? 1 : 0.6));
            }
            (costs, ends) = (ends, costs);
        }
        // The line just typed is the lowest one that resembles it; an earlier copy doesn't count.
        int last = Array.FindLastIndex(costs, c => c <= want.Length * 0.35);
        if (last < 0) return Result.NotFound;
        double best = costs[Math.Max(1, last - want.Length / 2)..(last + 1)].DefaultIfEmpty(1).Min();
        return best < 1 ? Result.Same : Result.Different;
    }
}
