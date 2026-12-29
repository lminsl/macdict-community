import Foundation

/// The three dictionaries MacDict reads.
public enum DictionaryID: String, CaseIterable, Sendable, Hashable, Codable {
    case koreanEnglish = "com.apple.dictionary.ko-en.NewAce"
    case korean = "com.apple.dictionary.ko.NewAce"
    case english = "com.apple.dictionary.NOAD"

    /// Rail / caption label.
    public var displayName: String {
        switch self {
        case .koreanEnglish: "Korean–English"
        case .korean: "Korean"
        case .english: "English"
        }
    }
}

/// How DictionaryServices matches the search string.
public enum SearchMethod: UInt, Sendable {
    case exact = 0
    case prefix = 1
    case commonPrefix = 2
}

/// One DictionaryServices record, as returned by the backend.
/// `headword` is the index key that matched (e.g. "went"); `title` is the entry's own
/// headword when it differs (e.g. "go"). `html` is style-1 HTML, `plainText` style 3.
public struct DictionaryRecord: Sendable, Hashable {
    public var dictionary: DictionaryID
    public var headword: String
    public var rawHeadword: String
    public var title: String
    public var anchor: String
    public var recordString: String
    public var html: String
    public var plainText: String

    public init(
        dictionary: DictionaryID,
        headword: String,
        rawHeadword: String = "",
        title: String = "",
        anchor: String = "",
        recordString: String = "",
        html: String = "",
        plainText: String = ""
    ) {
        self.dictionary = dictionary
        self.headword = headword
        self.rawHeadword = rawHeadword.isEmpty ? headword : rawHeadword
        self.title = title
        self.anchor = anchor
        self.recordString = recordString.isEmpty ? headword : recordString
        self.html = html
        self.plainText = plainText
    }

    /// The headword of the entry this record opens: DCS puts the real headword in
    /// `title` when the index key (e.g. an inflected form) differs.
    public var entryHeadword: String {
        let t = title.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? headword : t
    }
}

/// A backend that answers DictionaryServices-style searches. The live one is `SystemDictionaryBackend`;
/// tests use a fixture backend.
public protocol DictionaryBackend: Sendable {
    /// Records for `term`. `includeBodies` asks for HTML + plain text (exact lookups);
    /// prefix scans only need headwords.
    func records(for term: String, in dictionary: DictionaryID, method: SearchMethod, limit: Int, includeBodies: Bool) -> [DictionaryRecord]
    /// Which of the three dictionaries are installed and usable.
    func availableDictionaries() -> Set<DictionaryID>
}

/// Something that proposes spelling corrections (NSSpellChecker in the app; nil-op in tests).
public protocol SpellingGuesser: Sendable {
    func guesses(for word: String) -> [String]
}

public struct NoSpellingGuesses: SpellingGuesser {
    public init() {}
    public func guesses(for word: String) -> [String] { [] }
}
