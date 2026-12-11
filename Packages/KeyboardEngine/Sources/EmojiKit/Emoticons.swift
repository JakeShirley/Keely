import Foundation

/// The ":-)" panel: text emoticons in categories. The first item of each
/// category is used as its tab label, like the reference keyboard.
public struct EmoticonCategory: Sendable, Hashable {
    public var items: [String]
    public var label: String { items.first ?? "" }
}

public enum Emoticons {
    public static let categories: [EmoticonCategory] = [
        EmoticonCategory(items: [
            "( ͡° ͜ʖ ͡°)", "(╯°□°)╯︵ ┻━┻", "ಠ_ಠ", "┻━┻ ︵ヽ(`Д´)ﾉ︵ ┻━┻", "¯\\_(ツ)_/¯", "┬─┬ノ( º _ ºノ)",
            "(ノ ゜Д゜)ノ ︵ ┻━┻", "ʕ•ᴥ•ʔ", "(づ｡◕‿‿◕｡)づ", "(☞ﾟヮﾟ)☞", "(•_•) ( •_•)>⌐■-■ (⌐■_■)", "༼ つ ◕_◕ ༽つ",
        ]),
        EmoticonCategory(items: [
            "!(^O^)!", "(＾▽＾)", "(^_^)", "(*^_^*)", "(≧▽≦)", "ヽ(´▽`)/", "(^o^)", "(◕‿◕)", "(✿◠‿◠)", "＼(^o^)／",
            ":-)", ":D", ";-)", "XD", ":P", "=)",
        ]),
        EmoticonCategory(items: [
            "\\(◎o◎)/", "(⊙_⊙)", "(°o°)", "Σ(°△°|||)", "(ﾟДﾟ;)", "w(°ｏ°)w", "(O_O)", ":-O", "o_O", "(゜゜)",
        ]),
        EmoticonCategory(items: [
            "(｡ŏ﹏ŏ)", "(ಥ﹏ಥ)", "(╥_╥)", "(T_T)", "(;_;)", "(´；ω；`)", "(っ˘̩╭╮˘̩)っ", ":-(", ":'(", "(._.)",
        ]),
        EmoticonCategory(items: [
            "(-_-メ)", "(╬ Ò﹏Ó)", "(ノಠ益ಠ)ノ彡┻━┻", "(¬_¬)", "ヽ(`⌒´メ)ノ", "(ꐦ°᷄д°᷅)", ">:(", "(｀Д´)",
        ]),
        EmoticonCategory(items: [
            "(^_^;)", "(^^ゞ", "(・_・;)", "(¯▿¯;)", "(-_-;)", "^^;", "(〃＾▽＾〃)", "(⁄ ⁄•⁄ω⁄•⁄ ⁄)",
        ]),
        EmoticonCategory(items: [
            "(´(ｪ)｀)", "(=^･ω･^=)", "ʕ •́؈•̀ ₎", "(・(ｪ)・)", "∪･ω･∪", "(=①ω①=)", "ᘛ⁐̤ᕐᐷ", "<・ )))><<",
        ]),
    ]
}
