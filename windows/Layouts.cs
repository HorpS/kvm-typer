namespace KVMTyper;

/// Where each character sits on the server's keyboard. Read out of Windows and Linux; both agree on these keys.
/// Plain, Shift, AltGr and ShiftAltGr hold the characters on each key; a space means the key has none.
/// Dead marks accent keys: they wait for the next key, so Space has to follow.
record Layout(string Id, string Name, string Plain, string Shift, string AltGr, string ShiftAltGr = "", string Dead = "")
{
    public record Stroke(ushort Scan, bool Shift = false, bool AltGr = false, bool Dead = false);

    public Dictionary<char, Stroke> Strokes()
    {
        var all = new Dictionary<char, Stroke> { [' '] = new(57), ['\t'] = new(15), ['\n'] = new(28) };
        foreach (var (characters, shift, altGr) in new[] { (Plain, false, false), (Shift, true, false), (AltGr, false, true), (ShiftAltGr, true, true) })
            for (int i = 0; i < characters.Length; i++)
                if (characters[i] != ' ') all[characters[i]] = new(Scans[i], shift, altGr, Dead.Contains(characters[i]));
        return all;
    }

    /// The scan codes, row by row: ` to =, Q to ], A to ', \, the extra key next to the left Shift, Z to /.
    static readonly ushort[] Scans = [41, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 43, 86, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53];

    public static readonly Layout[] All =
    [
        new("us", "English (US)",
            @"`1234567890-=qwertyuiop[]asdfghjkl;'\ zxcvbnm,./",
            @"~!@#$%^&*()_+QWERTYUIOP{}ASDFGHJKL:""| ZXCVBNM<>?",
            @""),
        new("gb", "English (UK)",
            @"`1234567890-=qwertyuiop[]asdfghjkl;'#\zxcvbnm,./",
            @"¬!""£$%^&*()_+QWERTYUIOP{}ASDFGHJKL:@~|ZXCVBNM<>?",
            @""),
        new("be", "Belgian",
            @"²&é""'(§è!çà)-azertyuiop $qsdfghjklmùµ<wxcvbn,;:=",
            @"³1234567890°_AZERTYUIOP *QSDFGHJKLM%£>WXCVBN?./+",
            @" |@#  ^  {}            []           `\         ~", Dead: @"`~"),
        new("dk", "Danish",
            @"½1234567890+ qwertyuiopå asdfghjklæø'<zxcvbnm,.-",
            @"§!""#¤%&/()=?`QWERTYUIOPÅ^ASDFGHJKLÆØ*>ZXCVBNM;:_",
            @"  @£$  {[]} |           ~            \      µ", Dead: @"^`~"),
        new("fr", "French",
            @"²&é""'(-è_çà)=azertyuiop $qsdfghjklmù*<wxcvbn,;:!",
            @" 1234567890°+AZERTYUIOP £QSDFGHJKLM%µ>WXCVBN?./§",
            @"  ~#{[|`\^@]}           ¤"),
        new("de", "German",
            @"^1234567890ß qwertzuiopü+asdfghjklöä#<yxcvbnm,.-",
            @"°!""§$%&/()=?`QWERTZUIOPÜ*ASDFGHJKLÖÄ'>YXCVBNM;:_",
            @"  ²³   {[]}\ @          ~            |      µ", Dead: @"^`"),
        new("de-nodead", "German (no dead keys)",
            @"^1234567890ß qwertzuiopü+asdfghjklöä#<yxcvbnm,.-",
            @"°!""§$%&/()=?`QWERTZUIOPÜ*ASDFGHJKLÖÄ'>YXCVBNM;:_",
            @"  ²³   {[]}\ @          ~            |      µ"),
        new("it", "Italian",
            @"\1234567890'ìqwertyuiopè+asdfghjklòàù<zxcvbnm,.-",
            @"|!""£$%&/()=?^QWERTYUIOPé*ASDFGHJKLç°§>ZXCVBNM;:_",
            @"           `~          []         @#",
            @"                       {}"),
        new("no", "Norwegian",
            @"|1234567890+\qwertyuiopå asdfghjkløæ'<zxcvbnm,.-",
            @"§!""#¤%&/()=?`QWERTYUIOPÅ^ASDFGHJKLØÆ*>ZXCVBNM;:_",
            @"  @£$  {[]}             ~                   µ", Dead: @"^`~"),
        new("br", "Portuguese (Brazil)",
            @"'1234567890-=qwertyuiop [asdfghjklç~]\zxcvbnm,.;",
            @"""!@#$% &*()_+QWERTYUIOP`{ASDFGHJKLÇ^}|ZXCVBNM<>:",
            @" ¹²³£¢¬     §/?°        ª           º", Dead: @"^`~"),
        new("pt", "Portuguese (Portugal)",
            @"\1234567890'«qwertyuiop+ asdfghjklçº~<zxcvbnm,.-",
            @"|!""#$%&/()=?»QWERTYUIOP*`ASDFGHJKLÇª^>ZXCVBNM;:_",
            @"  @£§  {[]}", Dead: @"^`~"),
        new("es", "Spanish",
            @"º1234567890'¡qwertyuiop`+asdfghjklñ ç<zxcvbnm,.-",
            @"ª!""·$%&/()=?¿QWERTYUIOP^*ASDFGHJKLÑ Ç>ZXCVBNM;:_",
            @"\|@#~ ¬                []          {}", Dead: @"^`"),
        new("se", "Swedish, Finnish",
            @"§1234567890+ qwertyuiopå asdfghjklöä'<zxcvbnm,.-",
            @"½!""#¤%&/()=?`QWERTYUIOPÅ^ASDFGHJKLÖÄ*>ZXCVBNM;:_",
            @"  @£$  {[]}\            ~            |      µ", Dead: @"^`~"),
        new("ch", "Swiss German",
            @"§1234567890'^qwertzuiopü asdfghjklöä$<yxcvbnm,.-",
            @"°+""*ç%&/()=?`QWERTZUIOPè!ASDFGHJKLéà£>YXCVBNM;:_",
            @"  @#  ¬|¢   ~          []          {}\", Dead: @"^`~"),
    ];
}
