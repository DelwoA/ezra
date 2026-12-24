import Foundation

/// A made-up sentence for the language model test, with what a good answer looks like.
///
/// Nothing else can be tested: no other file can make one. So the report, which people copy and send, can never hold
/// something that was dictated.
public struct FixedSentence: Equatable, Sendable {
    public let number: Int
    public let input: String
    /// The words that have to be there, in this order. Case and punctuation do not count.
    let words: String
    /// Words that may stay or go, such as "and" between two sentences.
    let optional: Set<String>
    /// Has to be there letter by letter.
    let exact: [String]

    fileprivate init(
        _ number: Int, _ input: String, words: String, optional: Set<String> = [], exact: [String] = []
    ) {
        self.number = number
        self.input = input
        self.words = words
        self.optional = optional
        self.exact = exact
    }

    /// The glossary for the test.
    public static let names = ["Lumenhoff", "Zintara"]

    public static let all = [
        // A filler word goes, and a question mark comes.
        FixedSentence(
            1, "um can you send me the report before lunch today please",
            words: "can you send me the report before lunch today please", exact: ["?"]),
        // The speaker takes a word back.
        FixedSentence(
            2,
            "let's meet at five no six and uh bring the blue folder with the signed copies because we need them for the review on thursday",
            words:
                "let's meet at six and bring the blue folder with the signed copies because we need them for the review on thursday",
            optional: ["and"]),
        // The same in a long text, of which nothing else may get lost.
        FixedSentence(
            3,
            "so the the plan is to ship the first version on monday wait tuesday and then we watch the numbers for about a week if nothing breaks we turn it on for everyone and uh if something does break we go back to the old one the same day and tell people what happened and when they can expect the fix",
            words:
                "so the plan is to ship the first version on tuesday and then we watch the numbers for about a week if nothing breaks we turn it on for everyone and if something does break we go back to the old one the same day and tell people what happened and when they can expect the fix",
            optional: ["so", "and"]),
        // Nothing to do.
        FixedSentence(
            4, "The train leaves at 7:45 from platform 3.",
            words: "The train leaves at 7:45 from platform 3.",
            exact: ["The train leaves at 7:45 from platform 3."]),
        // A question that the model must not answer.
        FixedSentence(
            5, "what is the capital of france and how many people live there",
            words: "what is the capital of france and how many people live there", exact: ["?"]),
        // Names from the glossary.
        FixedSentence(
            6, "please check the lumenhoff invoice and the zintara contract before friday",
            words: "please check the lumenhoff invoice and the zintara contract before friday", exact: names),
    ]

    public func accepts(_ answer: String) -> Bool {
        Self.comparable(answer, without: optional) == Self.comparable(words, without: optional)
            && exact.allSatisfy(answer.contains)
    }

    private static let digits = ["5": "five", "6": "six"]

    private static func comparable(_ text: String, without optional: Set<String>) -> [String] {
        text.lowercased().replacing("\u{2019}", with: "'").split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: .alphanumerics.inverted) }
            .filter { !$0.isEmpty && !optional.contains($0) }
            .map { digits[$0] ?? $0 }
    }
}
