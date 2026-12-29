import DictionaryShim
import Foundation

/// Live backend over the private DictionaryServices API (via the C shim).
public struct SystemDictionaryBackend: DictionaryBackend {
    public init() {}

    public func records(for term: String, in dictionary: DictionaryID, method: SearchMethod, limit: Int, includeBodies: Bool) -> [DictionaryRecord] {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let flags: UInt32 = includeBodies
            ? UInt32(MDRecordIncludeHTML | MDRecordIncludePlainText)
            : 0
        guard let array = MDCopyRecords(dictionary.rawValue as CFString, trimmed as CFString, method.rawValue, limit, flags) as NSArray? else {
            return []
        }
        return array.compactMap { item in
            guard let d = item as? NSDictionary else { return nil }
            return DictionaryRecord(
                dictionary: dictionary,
                headword: d["headword"] as? String ?? "",
                rawHeadword: d["rawHeadword"] as? String ?? "",
                title: d["title"] as? String ?? "",
                anchor: d["anchor"] as? String ?? "",
                recordString: d["recordString"] as? String ?? "",
                html: d["html"] as? String ?? "",
                plainText: d["plainText"] as? String ?? ""
            )
        }
    }

    public func availableDictionaries() -> Set<DictionaryID> {
        guard let array = MDCopyDictionaries(false) as NSArray? else { return [] }
        var found = Set<DictionaryID>()
        for item in array {
            if let d = item as? NSDictionary, let id = d["identifier"] as? String, let known = DictionaryID(rawValue: id) {
                found.insert(known)
            }
        }
        return found
    }
}
