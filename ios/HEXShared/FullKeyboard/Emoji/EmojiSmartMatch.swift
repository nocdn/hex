import Foundation

/// Curated aliases, 2-word emoji names, and generic-prose guards that complement the bundled
/// CLDR `EmojiLibrary` without modifying the generated index files.
nonisolated enum EmojiSmartMatch {
    /// Single-word emoji synonyms and improved top picks for common words whose CLDR weights
    /// sit below `EmojiSuggester.strongWeight` or rank an obscure variant first.
    static let wordAliases: [String: [String]] = [
        // Strength / fitness
        "muscle": ["💪"],
        "muscles": ["💪"],
        "bicep": ["💪"],
        "biceps": ["💪"],
        "flex": ["💪"],
        "flexing": ["💪"],
        "flexed": ["💪"],
        "gains": ["💪"],
        "swole": ["💪"],
        "buff": ["💪"],
        "jacked": ["💪"],
        "weightlift": ["🏋️", "💪"],
        "lifting": ["🏋️", "💪"],

        // Celebration / party
        "celebration": ["🎉", "🥳", "🎊"],
        "celebrations": ["🎉", "🥳", "🎊"],
        "celebrating": ["🎉", "🥳", "🎊"],
        "celebrated": ["🎉", "🥳", "🎊"],
        "confetti": ["🎊", "🎉"],
        "popper": ["🎉"],
        "tada": ["🎉"],
        "balloon": ["🎈"],
        "balloons": ["🎈"],

        // Reactions / faces / gestures
        "salute": ["🫡", "🖖"],
        "saluting": ["🫡", "🖖"],
        "wave": ["👋", "🌊"],
        "waving": ["👋"],
        "shrug": ["🤷"],
        "shrugging": ["🤷"],
        "clap": ["👏"],
        "clapping": ["👏"],
        "applause": ["👏"],
        "facepalm": ["🤦"],
        "facepalming": ["🤦"],
        "eyeroll": ["🙄"],
        "yawn": ["🥱", "😴"],
        "yawning": ["🥱", "😴"],
        "smirk": ["😏"],
        "smirking": ["😏"],
        "melting": ["🫠"],
        "melt": ["🫠"],
        "angel": ["😇", "👼"],
        "devil": ["😈", "👿"],
        "clown": ["🤡"],
        "nerd": ["🤓"],
        "nerdy": ["🤓"],
        "poop": ["💩"],
        "poo": ["💩"],
        "puke": ["🤮", "🤢"],
        "vomit": ["🤮", "🤢"],
        "barf": ["🤮", "🤢"],
        "scream": ["😱"],
        "screaming": ["😱"],
        "blush": ["😊", "😳"],
        "blushing": ["😊", "😳"],
        "giggle": ["🤭", "😆"],
        "giggling": ["🤭", "😆"],
        "shush": ["🤫"],
        "shh": ["🤫"],
        "sneeze": ["🤧"],
        "sneezing": ["🤧"],
        "sweat": ["😅", "💦"],
        "sweating": ["😅", "💦"],
        "drool": ["🤤"],
        "drooling": ["🤤"],
        "woozy": ["🥴"],
        "drunk": ["🥴", "🍻"],
        "dizzy": ["😵‍💫", "💫"],
        "pleading": ["🥺"],
        "relieved": ["😌", "😮‍💨"],
        "phew": ["😮‍💨", "😅"],
        "tears": ["😭", "😂"],
        "sobbing": ["😭"],
        "lmfao": ["🤣", "😂"],
        "sus": ["🤨", "🧐", "👀"],
        "suspicious": ["🤨", "🧐"],
        "doubt": ["🤨", "🤔"],
        "cap": ["🧢", "🤥"],
        "lying": ["🤥", "🧢"],
        "handshake": ["🤝"],
        "fistbump": ["👊", "🤜"],
        "thumbsup": ["👍"],
        "thumbsdown": ["👎"],
        "upvote": ["👍", "⬆️"],
        "downvote": ["👎", "⬇️"],
        "middlefinger": ["🖕"],
        "heartbreak": ["💔"],
        "ded": ["💀"],
        "skull": ["💀"],

        // Weather / nature / symbols
        "lightning": ["⚡", "🌩️", "⛈️"],
        "bolt": ["⚡"],
        "zap": ["⚡"],
        "thunder": ["⛈️", "🌩️"],
        "flame": ["🔥"],
        "flames": ["🔥"],
        "sparkle": ["✨"],
        "sparkles": ["✨"],
        "boom": ["💥", "🤯"],
        "explosion": ["💥", "💣"],
        "explode": ["🤯", "💥"],
        "clover": ["🍀"],
        "cherry": ["🍒", "🌸"],
        "cherries": ["🍒"],
        "checkmark": ["✅", "✔️"],
        "tick": ["✅", "✔️"],
        "warning": ["⚠️", "🚨"],
        "alert": ["🚨", "⚠️"],
        "hundred": ["💯"],
        "pin": ["📌", "📍"],
        "pinned": ["📌", "📍"],

        // Food & objects
        "burger": ["🍔"],
        "cheeseburger": ["🍔"],
        "donut": ["🍩"],
        "doughnut": ["🍩"],
        "fries": ["🍟"],
        "pasta": ["🍝"],
        "spaghetti": ["🍝"],
        "ramen": ["🍜"],
        "noodles": ["🍜"],
        "pancake": ["🥞"],
        "pancakes": ["🥞"],
        "chocolate": ["🍫"],
        "apple": ["🍎", "🍏"],
        "salad": ["🥗"],
        "juice": ["🧃", "🥤"],
        "soda": ["🥤"],
        "whiskey": ["🥃"],
        "whisky": ["🥃"],
        "lightbulb": ["💡"],
        "bulb": ["💡"],
        "trash": ["🗑️"],
        "garbage": ["🗑️"],
        "target": ["🎯"],
        "bullseye": ["🎯"],
        "dart": ["🎯"],
        "dice": ["🎲"],
        "gem": ["💎"],
        "diamond": ["💎"],
        "piano": ["🎹"],
        "puzzle": ["🧩"],
        "teddy": ["🧸"],
        "couch": ["🛋️"],
        "chess": ["♟️"],
        "cash": ["💵", "💰", "💸"],
        "wrench": ["🔧", "🛠️"],
        "wizard": ["🧙", "🪄"],
    ]

    /// Natural 2-word emoji names & expressions (space-separated folded words) that users type
    /// specifically to pick an emoji. Conversational clauses ("love you", "thank you") are
    /// deliberately omitted so tapping an emoji doesn't erase normal sentence phrasing.
    static let phraseAliases: [String: [String]] = [
        // Laughing / crying
        "cry laugh": ["😂", "🤣"],
        "crying laugh": ["😂", "🤣"],
        "crying laughing": ["😂", "🤣"],
        "laugh cry": ["😂", "🤣"],
        "laughing cry": ["😂", "🤣"],
        "laughing crying": ["😂", "🤣"],
        "laugh tears": ["😂", "🤣"],
        "tears joy": ["😂", "🤣"],
        "happy tears": ["🥹", "😂"],
        "rolling laugh": ["🤣", "😂"],
        "rolling laughing": ["🤣", "😂"],
        "floor laughing": ["🤣", "😂"],
        "skull laugh": ["💀", "😂"],
        "dead laugh": ["💀", "😂"],
        "nervous laugh": ["😅"],
        "sweat smile": ["😅"],
        "sweat laugh": ["😅"],

        // Strength / celebration
        "muscle arm": ["💪"],
        "strong arm": ["💪"],
        "bicep flex": ["💪"],
        "biceps flex": ["💪"],
        "flex bicep": ["💪"],
        "flex biceps": ["💪"],
        "flex muscle": ["💪"],
        "flexed bicep": ["💪"],
        "flexed biceps": ["💪"],
        "bicep muscle": ["💪"],
        "party popper": ["🎉", "🎊"],
        "confetti popper": ["🎉", "🎊"],
        "confetti party": ["🎊", "🎉"],
        "party confetti": ["🎊", "🎉"],
        "celebration confetti": ["🎊", "🎉"],
        "confetti ball": ["🎊", "🎉"],

        // Gestures & expressions
        "thumbs up": ["👍"],
        "thumb up": ["👍"],
        "thumbs down": ["👎"],
        "thumb down": ["👎"],
        "mind blown": ["🤯"],
        "head explode": ["🤯"],
        "brain explode": ["🤯"],
        "high five": ["🙌", "🙏"],
        "fingers crossed": ["🤞"],
        "finger crossed": ["🤞"],
        "cross fingers": ["🤞"],
        "crossed fingers": ["🤞"],
        "eye roll": ["🙄"],
        "eyes roll": ["🙄"],
        "roll eyes": ["🙄"],
        "rolling eyes": ["🙄"],
        "face palm": ["🤦"],
        "fist bump": ["👊", "🤜"],
        "hand shake": ["🤝"],
        "shake hands": ["🤝"],
        "peace sign": ["✌️"],
        "ok hand": ["👌"],
        "okay hand": ["👌"],
        "chef kiss": ["🤌", "😘"],
        "chefs kiss": ["🤌", "😘"],
        "pinched fingers": ["🤌"],
        "side eye": ["😒", "👀"],
        "heart eyes": ["😍"],
        "star eyes": ["🤩"],
        "star struck": ["🤩"],
        "puppy eyes": ["🥺"],
        "upside down": ["🙃"],
        "clap hands": ["👏"],
        "clapping hands": ["👏"],
        "pray hands": ["🙏"],
        "praying hands": ["🙏"],
        "folded hands": ["🙏"],
        "raising hands": ["🙌"],
        "raise hands": ["🙌"],
        "hands up": ["🙌"],
        "waving hand": ["👋"],
        "wave hand": ["👋"],
        "middle finger": ["🖕"],
        "rock on": ["🤘"],
        "metal hand": ["🤘"],
        "call me": ["🤙"],
        "pinky promise": ["🤙", "🤝"],

        // Faces
        "happy face": ["😊", "😀"],
        "smile face": ["😊", "🙂"],
        "smiling face": ["😊", "😀"],
        "sad face": ["😢", "😔"],
        "cry face": ["😭", "😢"],
        "crying face": ["😭", "😢"],
        "angry face": ["😡", "😠"],
        "mad face": ["😡", "😠"],
        "shocked face": ["😱", "😮"],
        "thinking face": ["🤔"],
        "think face": ["🤔"],
        "sleeping face": ["😴"],
        "sleepy face": ["😪", "😴"],
        "sick face": ["🤒", "🤢"],
        "cold face": ["🥶"],
        "hot face": ["🥵"],
        "cool face": ["😎"],
        "sunglasses face": ["😎"],
        "party face": ["🥳"],
        "partying face": ["🥳"],
        "wink face": ["😉"],
        "winking face": ["😉"],
        "kiss face": ["😘"],
        "blowing kiss": ["😘"],
        "blushing face": ["😊", "😳"],
        "melting face": ["🫠"],
        "saluting face": ["🫡"],
        "salute face": ["🫡"],
        "clown face": ["🤡"],
        "nerd face": ["🤓"],
        "skull face": ["💀"],
        "devil face": ["😈", "👿"],
        "angel face": ["😇"],
        "poop face": ["💩"],

        // Symbols, objects & hearts
        "red flag": ["🚩"],
        "green flag": ["🟢", "✅"],
        "green check": ["✅"],
        "check mark": ["✅", "✔️"],
        "check box": ["☑️", "✅"],
        "fire heart": ["❤️‍🔥"],
        "burning heart": ["❤️‍🔥"],
        "gold medal": ["🥇", "🏅"],
        "silver medal": ["🥈"],
        "bronze medal": ["🥉"],
        "first place": ["🥇"],
        "second place": ["🥈"],
        "third place": ["🥉"],
        "coffee cup": ["☕"],
        "rocket ship": ["🚀"],
        "light bulb": ["💡"],
        "money bag": ["💰"],
        "shooting star": ["🌠"],
        "four leaf": ["🍀"],
        "lightning bolt": ["⚡"],
        "french fries": ["🍟"],
        "ice cream": ["🍦", "🍨"],
        "hot dog": ["🌭"],
        "birthday cake": ["🎂"],
    ]

    /// Everyday generic English prose words that happen to appear in 1–2 CLDR keyword entries
    /// (e.g. "come" → 🫴, "hard" → 🦻, "real" → 🫀, "long" → 🪘) and must not trigger
    /// fallback single-word or loose 2-word emoji matches.
    static let genericProseWords: Set<String> = [
        "come", "tell", "keep", "help", "send", "turn", "mean", "hard", "real", "long",
        "side", "part", "line", "name", "case", "way", "first", "last", "next", "end",
        "second", "free", "low", "soft", "empty", "back", "day", "open", "close", "closed",
        "big", "small", "large", "high", "fast", "slow", "full", "best", "worst", "fine",
        "kind", "play", "live", "move", "hold", "give", "take", "talk", "ask", "feel",
        "try", "leave", "hear", "read", "word", "point", "place", "world", "life", "room",
        "week", "month", "year", "hour", "minute", "good", "bad", "new", "old", "nice", "happy",
        "great", "make", "want", "need", "know", "think", "look", "thing", "things", "time",
        "work", "people", "person", "man", "woman", "going", "really", "pretty", "super",
        "extra", "total", "whole", "half", "right", "left", "little", "different", "same",
        "other", "today", "tomorrow", "yesterday", "always", "never", "maybe", "probably",
        "actually", "literally", "better", "less", "start", "face", "hand", "hands",
        "button", "square", "circle", "red", "blue", "green", "yellow", "black", "white",
        "orange", "purple", "pink", "brown", "grey", "gray",
    ]

    /// Resolves curated emoji strings to entry indices in `library`, one per family.
    static func resolve(
        _ emojis: [String],
        in library: EmojiLibrary,
        limit: Int
    ) -> [Int] {
        var picked: [Int] = []
        var families: Set<Int32> = []
        for emoji in emojis where picked.count < limit {
            guard let entry = library.entryByEmoji[emoji], !picked.contains(entry) else { continue }
            let family = library.family(of: entry)
            guard family < 0 || families.insert(family).inserted else { continue }
            picked.append(entry)
        }
        return picked
    }

    /// Prefix lookup across curated aliases for colon shortcode search (`:face_p` → 🤦).
    static func prefixMatches(
        for query: String,
        in library: EmojiLibrary,
        limit: Int
    ) -> [Int] {
        guard query.count >= 2 else { return [] }
        let table = query.contains(" ") ? phraseAliases : wordAliases
        let keys = table.keys.filter { $0.hasPrefix(query) }.sorted {
            if $0.count != $1.count { return $0.count < $1.count }
            return $0 < $1
        }
        var picked: [Int] = []
        var families: Set<Int32> = []
        for key in keys where picked.count < limit {
            guard let emojis = table[key] else { continue }
            for entry in resolve(emojis, in: library, limit: limit - picked.count) {
                guard !picked.contains(entry) else { continue }
                let family = library.family(of: entry)
                guard family < 0 || families.insert(family).inserted else { continue }
                picked.append(entry)
            }
        }
        return picked
    }
}
