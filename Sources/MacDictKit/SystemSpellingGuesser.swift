#if canImport(AppKit)
import AppKit

/// Spelling guesses from the system spell checker (English only), used for "Did you mean".
public struct SystemSpellingGuesser: SpellingGuesser {
    public init() {}
    public func guesses(for word: String) -> [String] {
        let run = {
            let checker = NSSpellChecker.shared
            let range = NSRange(location: 0, length: (word as NSString).length)
            return checker.guesses(forWordRange: range, in: word, language: "en", inSpellDocumentWithTag: 0) ?? []
        }
        if Thread.isMainThread { return MainActor.assumeIsolated { run() } }
        return DispatchQueue.main.sync { MainActor.assumeIsolated { run() } }
    }
}
#endif
