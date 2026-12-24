// Where each character sits on the server's keyboard. Read out of Windows and Linux; both agree on these keys.
import CoreGraphics

struct Layout: Identifiable {
    let id: String, name: String
    /// The characters on each key without a modifier, with Shift, and with AltGr. A space means the key has none.
    let plain: String, shift: String, altGr: String
    var shiftAltGr = ""
    /// Accent keys: they wait for the next key, so Space has to follow.
    var dead = ""

    struct Stroke {
        let key: CGKeyCode
        var modifiers: [Modifier] = []
        var dead = false
    }

    var strokes: [Character: Stroke] {
        var all: [Character: Stroke] = [" ": Stroke(key: 49), "\t": Stroke(key: 48), "\n": Stroke(key: 36)]
        for (characters, modifiers) in [(plain, []), (shift, [Modifier.shift]), (altGr, [.altGr]), (shiftAltGr, [.shift, .altGr])] {
            for (key, c) in zip(Self.keys, characters) where c != " " {
                all[c] = Stroke(key: key, modifiers: modifiers, dead: dead.contains(c))
            }
        }
        return all
    }

    static func named(_ id: String) -> Layout { all.first { $0.id == id } ?? all[0] }

    /// The key codes, row by row: ` to =, Q to ], A to ', \, the extra key next to the left Shift, Z to /.
    private static let keys: [CGKeyCode] = [50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24, 12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39, 42, 10, 6, 7, 8, 9, 11, 45, 46, 43, 47, 44]

    static let all: [Layout] = [
        Layout(id: "us", name: "English (US)",
               plain: ##"`1234567890-=qwertyuiop[]asdfghjkl;'\ zxcvbnm,./"##,
               shift: ##"~!@#$%^&*()_+QWERTYUIOP{}ASDFGHJKL:"| ZXCVBNM<>?"##,
               altGr: ##""##),
        Layout(id: "gb", name: "English (UK)",
               plain: ##"`1234567890-=qwertyuiop[]asdfghjkl;'#\zxcvbnm,./"##,
               shift: ##"¬!"£$%^&*()_+QWERTYUIOP{}ASDFGHJKL:@~|ZXCVBNM<>?"##,
               altGr: ##""##),
        Layout(id: "be", name: "Belgian",
               plain: ##"²&é"'(§è!çà)-azertyuiop $qsdfghjklmùµ<wxcvbn,;:="##,
               shift: ##"³1234567890°_AZERTYUIOP *QSDFGHJKLM%£>WXCVBN?./+"##,
               altGr: ##" |@#  ^  {}            []           `\         ~"##, dead: ##"`~"##),
        Layout(id: "dk", name: "Danish",
               plain: ##"½1234567890+ qwertyuiopå asdfghjklæø'<zxcvbnm,.-"##,
               shift: ##"§!"#¤%&/()=?`QWERTYUIOPÅ^ASDFGHJKLÆØ*>ZXCVBNM;:_"##,
               altGr: ##"  @£$  {[]} |           ~            \      µ"##, dead: ##"^`~"##),
        Layout(id: "fr", name: "French",
               plain: ##"²&é"'(-è_çà)=azertyuiop $qsdfghjklmù*<wxcvbn,;:!"##,
               shift: ##" 1234567890°+AZERTYUIOP £QSDFGHJKLM%µ>WXCVBN?./§"##,
               altGr: ##"  ~#{[|`\^@]}           ¤"##),
        Layout(id: "de", name: "German",
               plain: ##"^1234567890ß qwertzuiopü+asdfghjklöä#<yxcvbnm,.-"##,
               shift: ##"°!"§$%&/()=?`QWERTZUIOPÜ*ASDFGHJKLÖÄ'>YXCVBNM;:_"##,
               altGr: ##"  ²³   {[]}\ @          ~            |      µ"##, dead: ##"^`"##),
        Layout(id: "de-nodead", name: "German (no dead keys)",
               plain: ##"^1234567890ß qwertzuiopü+asdfghjklöä#<yxcvbnm,.-"##,
               shift: ##"°!"§$%&/()=?`QWERTZUIOPÜ*ASDFGHJKLÖÄ'>YXCVBNM;:_"##,
               altGr: ##"  ²³   {[]}\ @          ~            |      µ"##),
        Layout(id: "it", name: "Italian",
               plain: ##"\1234567890'ìqwertyuiopè+asdfghjklòàù<zxcvbnm,.-"##,
               shift: ##"|!"£$%&/()=?^QWERTYUIOPé*ASDFGHJKLç°§>ZXCVBNM;:_"##,
               altGr: ##"           `~          []         @#"##,
               shiftAltGr: ##"                       {}"##),
        Layout(id: "no", name: "Norwegian",
               plain: ##"|1234567890+\qwertyuiopå asdfghjkløæ'<zxcvbnm,.-"##,
               shift: ##"§!"#¤%&/()=?`QWERTYUIOPÅ^ASDFGHJKLØÆ*>ZXCVBNM;:_"##,
               altGr: ##"  @£$  {[]}             ~                   µ"##, dead: ##"^`~"##),
        Layout(id: "br", name: "Portuguese (Brazil)",
               plain: ##"'1234567890-=qwertyuiop [asdfghjklç~]\zxcvbnm,.;"##,
               shift: ##""!@#$% &*()_+QWERTYUIOP`{ASDFGHJKLÇ^}|ZXCVBNM<>:"##,
               altGr: ##" ¹²³£¢¬     §/?°        ª           º"##, dead: ##"^`~"##),
        Layout(id: "pt", name: "Portuguese (Portugal)",
               plain: ##"\1234567890'«qwertyuiop+ asdfghjklçº~<zxcvbnm,.-"##,
               shift: ##"|!"#$%&/()=?»QWERTYUIOP*`ASDFGHJKLÇª^>ZXCVBNM;:_"##,
               altGr: ##"  @£§  {[]}"##, dead: ##"^`~"##),
        Layout(id: "es", name: "Spanish",
               plain: ##"º1234567890'¡qwertyuiop`+asdfghjklñ ç<zxcvbnm,.-"##,
               shift: ##"ª!"·$%&/()=?¿QWERTYUIOP^*ASDFGHJKLÑ Ç>ZXCVBNM;:_"##,
               altGr: ##"\|@#~ ¬                []          {}"##, dead: ##"^`"##),
        Layout(id: "se", name: "Swedish, Finnish",
               plain: ##"§1234567890+ qwertyuiopå asdfghjklöä'<zxcvbnm,.-"##,
               shift: ##"½!"#¤%&/()=?`QWERTYUIOPÅ^ASDFGHJKLÖÄ*>ZXCVBNM;:_"##,
               altGr: ##"  @£$  {[]}\            ~            |      µ"##, dead: ##"^`~"##),
        Layout(id: "ch", name: "Swiss German",
               plain: ##"§1234567890'^qwertzuiopü asdfghjklöä$<yxcvbnm,.-"##,
               shift: ##"°+"*ç%&/()=?`QWERTZUIOPè!ASDFGHJKLéà£>YXCVBNM;:_"##,
               altGr: ##"  @#  ¬|¢   ~          []          {}\"##, dead: ##"^`~"##),
    ]
}
