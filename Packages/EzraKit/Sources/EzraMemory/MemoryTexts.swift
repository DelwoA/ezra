import EzraFormatting
import Foundation

extension MemoryItem {
    /// What the user types, and what the keyboard then offers. Nil for one word.
    public var halves: (typed: String, offered: String)? {
        if let emoji { return (text, emoji) }
        let words = text.split(separator: " ")
        // A phrase that was only counted needs a second word before it is offered.
        let isOwn = isPinned || isAddedByUser || !was.isEmpty
        let start = kind == .phrase && !isOwn ? 2 : 1
        guard words.count > start else { return nil }
        return (words.prefix(start).joined(separator: " "), words.dropFirst(start).joined(separator: " "))
    }
}

/// The texts of the page that depend on a number. The string catalog of the app has their plural forms.
extension MemoryItem {
    /// For its row in the list, such as "64 times, typed and spoken".
    public func origin(bundle: Bundle = .main, locale: Locale = .current) -> String {
        let uses = typed + spoken
        return switch (typed, spoken) {
        case (0, 0) where isAddedByUser: String(localized: "Added by you", bundle: bundle, locale: locale)
        case (0, 0): String(localized: "Kept by you", bundle: bundle, locale: locale)
        case (_, 0): String(localized: "\(uses) times, typed", bundle: bundle, locale: locale)
        case (0, _): String(localized: "\(uses) times, spoken", bundle: bundle, locale: locale)
        default: String(localized: "\(uses) times, typed and spoken", bundle: bundle, locale: locale)
        }
    }

    /// For the sheet, such as "Used 64 times: 48 typed, 16 spoken."
    public func history(bundle: Bundle = .main, locale: Locale = .current) -> String {
        guard typed + spoken > 0 else {
            return isAddedByUser
                ? String(localized: "Added by you, and not used yet.", bundle: bundle, locale: locale)
                : String(localized: "Kept by you, and not used lately.", bundle: bundle, locale: locale)
        }
        return String(
            localized: "Used \(typed + spoken) times: \(typed) typed, \(spoken) spoken.", bundle: bundle,
            locale: locale)
    }
}

extension MemorySummary {
    /// For the button to the list.
    public func seeAll(bundle: Bundle = .main, locale: Locale = .current) -> String {
        // The list then has no entries, but its search finds some.
        count == 0
            ? String(localized: "See all", bundle: bundle, locale: locale)
            : String(localized: "See all \(count) entries", bundle: bundle, locale: locale)
    }
}
