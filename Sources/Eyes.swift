import AppKit

/// What the user wants looked at, worked out on the Mac so the picture can go along with the question.
enum Eyes {
    enum Look { case me, screen }
    static func wanted(_ said: String) -> Look? {
        let s = said.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " .,!?"))
        func has(_ p: String) -> Bool { s.range(of: p, options: .regularExpression) != nil }
        if has("\\b(can|do|could) you see me\\b|\\blook at me\\b|\\bsee me (now|through|in|on|with)\\b|\\bhow many fingers\\b|\\bhow (do|does) (i|my (hair|face|outfit|shirt|tie|makeup|beard|room|background|jacket|hat|glasses)) look\\b|\\bwhat am i (wearing|holding|doing)\\b|\\bwhat('s| is) (in my hands?|behind me|on my face)\\b")
            || has("\\b(see|look|count|watch)\\b.*\\b(through|with|using|via|on|in) (the |my |your )?(camera|webcam|photo ?booth)$|\\b(see|look|count|watch)\\b.*\\b(through|with|using|via) (the |my |your )?(camera|webcam|photo ?booth)\\b|\\b(camera|webcam|photo ?booth)\\b.*\\b(see|look|count|fingers)\\b") { return .me }
        if has("\\b(look at|see|read|describe|check) (my|the|this) screen\\b|\\bwhat('s| is) on (my|the) screen\\b|\\bwhat am i looking at\\b") { return .screen }
        return nil
    }
    /// Said to the user, first thing, when she can't look.
    static let off = "I can't see yet. Screen Recording is off for me.\nTurn on Alice in the window I opened."
    /// Said to Claude, so nobody pretends or keeps trying.
    static let blind = "You can't see the screen: Screen Recording is off for Alice, so don't try again. If they wanted you to look at something, say that first: I can't see your screen yet. Turn on Alice under Screen Recording. Otherwise carry on without looking."
}
