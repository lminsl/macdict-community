import Foundation

/// Fallback for Korean conjugated forms and nouns with particles. DictionaryServices does not
/// reduce 먹었다 → 먹다 itself (verified on macOS 27), so MacDict proposes candidate dictionary
/// forms and the lookup engine keeps the first one the Korean dictionary actually lists.
public enum KoreanInflection {
    public struct Candidate: Sendable, Hashable {
        public var form: String
        public var reason: String   // "a past form", "a polite form", …
        /// Candidates produced from the same ending match share a group (들었다 → 들다, 듣다).
        public var group: Int = 0
        /// A verb/adjective ending was stripped, so only 동사/형용사 entries fit.
        public var isVerbForm: Bool = true
        /// This reading must open before the others of its group (지었다 → 짓다 before 지다,
        /// 몰라요 → 모르다 before 몰르다). Other members of a group are ranked by how full their
        /// entries are (썼다 → 쓰다 before the rare 써다; 먹을 → 먹다 before 먹 “ink”).
        public var leads: Bool = false
    }

    // MARK: Hangul syllable algebra

    struct Syllable: Hashable {
        var lead: Int   // 0..<19
        var vowel: Int  // 0..<21
        var tail: Int   // 0..<28 (0 = none)

        init?(_ c: Character) {
            guard let u = c.unicodeScalars.first, c.unicodeScalars.count == 1, (0xAC00...0xD7A3).contains(u.value) else { return nil }
            let i = Int(u.value) - 0xAC00
            lead = i / (21 * 28); vowel = (i % (21 * 28)) / 28; tail = i % 28
        }
        init(lead: Int, vowel: Int, tail: Int) { self.lead = lead; self.vowel = vowel; self.tail = tail }
        var character: Character {
            Character(Unicode.Scalar(UInt32(0xAC00 + (lead * 21 + vowel) * 28 + tail))!)
        }
    }

    // Vowel indices
    static let vA = 0, vAE = 1, vYA = 2, vYAE = 3, vEO = 4, vE = 5, vYEO = 6, vO = 8, vWA = 9, vWAE = 10, vOE = 11, vU = 13, vWO = 14, vEU = 18, vI = 20
    // Tail indices
    static let tNone = 0, tL = 8, tB = 17, tSS = 20, tN = 4, tD = 7, tS = 19, tH = 27
    // Lead indices
    static let lH = 18, lR = 5, lIEUNG = 11

    // MARK: Endings

    /// Endings stripped from the end of the word, longest first, with the reason shown in the banner.
    static let endings: [(String, String, Bool)] = {
        // (ending, reason, attachesToAEoStem): the third flag means the remaining stem ends in the
        // 아/어 connective (so contracted vowels must be undone).
        let past = "a past form", polite = "a polite form", formal = "a formal form", conj = "a conjugated form"
        let adnominal = "a modifier form (used before a noun)"
        let honorific = "a polite honorific form"
        var e: [(String, String, Bool)] = []
        for p in ["었", "았", "였"] {
            for tail in ["습니다", "어요", "던", "는데", "지만", "고", "어", "다", "으니", "으면", "죠", "네요", "군요", "을", "어서"] {
                e.append((p + tail, past, true)) // stem may be ㄷ-irregular (들었다 → 듣다)
            }
        }
        // Past with a contracted stem (갔다, 봤어요, 했다): strip only the tail; ㅆ is removed from the stem.
        for tail in ["습니다", "어요", "는데", "지만", "다", "고", "어", "죠", "네요", "군요", "어서", "으면"] {
            e.append(("ㅆ" + tail, past, true))
        }
        e += [
            ("습니다", formal, false), ("ㅂ니다", formal, false), ("니다", formal, false),
            ("어요", polite, true), ("아요", polite, true), ("여요", polite, true), ("요", polite, true),
            ("는다", conj, false), ("ㄴ다", conj, false), ("어서", conj, true), ("아서", conj, true), ("서", conj, true),
            ("으니까", conj, false), ("니까", conj, false), ("으면", conj, false), ("면", conj, false),
            ("는데", conj, false), ("지만", conj, false), ("고", conj, false), ("지", conj, false),
            ("게", conj, false), ("네요", conj, false), ("군요", conj, false), ("는", conj, false),
            ("어", conj, true), ("아", conj, true),
            // Adnominal (modifier) forms: 먹은 → 먹다, 예쁜 → 예쁘다, 하얀 → 하얗다, 아름다운 → 아름답다.
            ("은", adnominal, false), ("ㄴ", adnominal, false), ("운", adnominal, false),
            // Future modifier: 먹을 → 먹다, 읽을 → 읽다, 갈 → 가다, 공부할 → 공부하다.
            ("을", adnominal, false), ("ㄹ", adnominal, false),
            ("으면서", conj, false), ("면서", conj, false),
        ]
        // Honorific polite forms (-(으)세요, -(으)십시오, -(으)셨어요): 하세요 → 하다, 읽으세요 → 읽다,
        // 만드세요 → 만들다, 들으세요 → 듣다, 도우세요 → 돕다.
        for tail in honorificEndings {
            e.append((tail, honorific, false))
            e.append(("으" + tail, honorific, false))
        }
        return e.sorted { $0.0.count > $1.0.count }
    }()

    /// Honorific verbs whose 시 is part of the word: the -세요 form strips to the wrong stem without them.
    static let honorificVerbs: [String: String] = ["계": "계시다", "주무": "주무시다", "잡수": "잡수시다", "편찮으": "편찮으시다"]

    /// Honorific endings after the stem (and after 으 for consonant stems).
    static let honorificEndings = ["세요", "셔요", "십시오", "십니다", "셨어요", "셨습니다", "셨다", "셨는데", "시면", "시고", "시죠", "시네요"]

    static let particles = ["에서는", "에게서", "으로는", "에서", "에게", "한테", "으로", "까지", "부터", "보다", "처럼", "하고",
                            "이랑", "은", "는", "이", "가", "을", "를", "에", "의", "도", "만", "로", "와", "과", "랑"]
    static let copulas: [(String, String)] = [
        ("이었습니다", "a noun with 이다"), ("였습니다", "a noun with 이다"), ("이었어요", "a noun with 이다"), ("였어요", "a noun with 이다"),
        ("이었다", "a noun with 이다"), ("였다", "a noun with 이다"),
        ("이에요", "a noun with 이다"), ("예요", "a noun with 이다"), ("입니다", "a noun with 이다"), ("이다", "a noun with 이다"),
    ]
    /// The copula 이다 on its own (이었다, 이에요): 이다 is the 서술격 조사 entry, not a verb.
    static let bareCopula: Set<String> = ["이었다", "이었어요", "이었습니다", "이에요", "입니다", "이야", "이었고", "이었지만"]
    /// Single-syllable endings that are also noun particles (먹은/먹을 vs 물을, 나는 vs 나다).
    static let particleLikeEndings: Set<String> = ["은", "는", "을"]
    /// Endings before which a ㄹ-final stem drops its ㄹ (나는 ← 날다, 사는 ← 살다, 만든 ← 만들다).
    static let lDroppingEndings: Set<String> = Set(["는", "는데", "니까", "네요", "ㄴ", "ㅂ니다", "면서", "면", "니"] + honorificEndings)

    /// Candidate dictionary forms for `word`, most likely first. Does not include `word` itself.
    public static func candidates(for word: String) -> [Candidate] {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        // One-syllable words count too: 큰 → 크다, 흰 → 희다, 쓴 → 쓰다, 클 → 크다, 써 → 쓰다.
        // (The engine only falls back when there is no exact hit, so 간 肝 and 본 still open first.)
        guard w.count >= 1, w.allSatisfy({ Syllable($0) != nil }) else { return [] }
        if w.count == 1, let s = Syllable(w.first!) {
            // A lone syllable is a form only with a fused ending (큰, 클, 갔) or an absorbed 아/어 (써, 가).
            let informal = s.tail == tNone && [vA, vEO, vWA, vWO, vYEO, vWAE, vAE, vYAE].contains(s.vowel)
            guard [tN, tL, tSS].contains(s.tail) || informal else { return [] }
        }
        var out: [Candidate] = []
        var group = 0
        func add(_ form: String, _ reason: String, verb: Bool = true, leads: Bool = false) {
            guard !form.isEmpty, form != w, !out.contains(where: { $0.form == form }) else { return }
            out.append(Candidate(form: form, reason: reason, group: group, isVerbForm: verb, leads: leads))
        }
        let chars = Array(w)
        if bareCopula.contains(w) {
            // 이었다 on its own: the copula 이다 first, with 잇다 (이어, 이었다) beside it.
            group += 1
            let copulaReason = w.contains("었") ? "a past form of 이다" : (w.hasPrefix("입니") ? "a formal form of 이다" : "a polite form of 이다")
            add("이다", w == "이야" ? "an informal form of 이다" : copulaReason, verb: false, leads: true)
            add("잇다", "a past form")
        }

        for (ending, reason, aeo) in endings {
            if let jamo = ending.first, "ㅆㅂㄴㄹ".contains(jamo) {
                // Ending begins with a final consonant fused into the previous syllable.
                let jamoTail: Int = ["ㅆ": tSS, "ㅂ": tB, "ㄴ": tN, "ㄹ": tL][jamo]!
                let rest = String(ending.dropFirst())
                guard w.hasSuffix(rest), chars.count > rest.count else { continue }
                let stemChars = Array(chars.dropLast(rest.count))
                guard var last = Syllable(stemChars.last!), last.tail == jamoTail else { continue }
                last.tail = tNone
                let stem = String(stemChars.dropLast()) + String(last.character)
                group += 1
                var forms = stemForms(stem, contracted: jamoTail == tSS || aeo)
                // 하얀 → 하얗다, 그런 → 그렇다 (ㅎ-irregular adnominal); 빨간 → 빨갛다.
                if jamoTail == tN, rest.isEmpty, [vA, vEO, vYA, vYEO].contains(last.vowel) {
                    var h = last; h.tail = tH
                    forms.append(String(stemChars.dropLast()) + String(h.character))
                }
                if lDroppingEndings.contains(ending), !aeo {
                    var l = last; l.tail = tL
                    forms.append(String(stemChars.dropLast()) + String(l.character))
                }
                let lead = stemFormsLeader(stem, contracted: jamoTail == tSS || aeo)
                for s in forms { add(s + "다", reason, leads: s == lead) }
                continue
            }
            guard w.hasSuffix(ending), chars.count > ending.count else { continue }
            let stem = String(chars.dropLast(ending.count))
            group += 1
            // Verbs that are honorific in themselves: 계세요 → 계시다 (not 계다), 주무세요 → 주무시다.
            if honorificEndings.contains(ending), let h = honorificVerbs[stem] { add(h, reason, leads: true) }
            var forms = stemForms(stem, contracted: aeo)
            var leading: String?
            if ending == "운", let p = stem.last, var ps = Syllable(p), ps.tail == tNone {
                // ㅂ-irregular adnominal: 아름다운 → 아름답다, 쉬운 → 쉽다 (배운 → 배우다 comes from the ㄴ rule).
                ps.tail = tB
                forms = [String(stem.dropLast()) + String(ps.character)]
            }
            if let first = ending.first, "었았어아으".contains(first), let lc = stem.last, let ls = Syllable(lc), ls.tail == tNone {
                // ㅅ-irregular: 지었다 → 짓다, 나았다 → 낫다, 지으면 → 짓다. A plain vowel stem would
                // normally contract (지다 → 졌다, 나다 → 났다), so for ㅏ/ㅓ/ㅡ/ㅣ the ㅅ stem goes first.
                var sStem = ls; sStem.tail = tS
                let sForm = String(stem.dropLast()) + String(sStem.character)
                if [vA, vEO, vEU, vI].contains(ls.vowel) { forms.insert(sForm, at: 0); leading = sForm } else { forms.append(sForm) }
            }
            if lDroppingEndings.contains(ending), let lc = stem.last, var ls = Syllable(lc), ls.tail == tNone {
                ls.tail = tL
                forms.append(String(stem.dropLast()) + String(ls.character))
            }
            // ㄷ-irregular before 으: 들으세요 → 듣다, 걸으면 → 걷다 (a ㄹ stem never takes 으, so this reading leads).
            if ending.hasPrefix("으"), let lc = stem.last, var ls = Syllable(lc), ls.tail == tL {
                ls.tail = tD
                let d = String(stem.dropLast()) + String(ls.character)
                forms.insert(d, at: 0)
                leading = d
            }
            // ㅂ-irregular honorific: 도우세요 → 돕다 (배우세요 → 배우다 stays first).
            if honorificEndings.contains(ending), stem.count >= 2, let lc = stem.last, let ls = Syllable(lc),
               ls.lead == lIEUNG, ls.vowel == vU, ls.tail == tNone, let p = stem.dropLast().last, var ps = Syllable(p), ps.tail == tNone {
                ps.tail = tB
                forms.append(String(stem.dropLast(2)) + String(ps.character))
            }
            if let lead = leading ?? stemFormsLeader(stem, contracted: aeo) {
                for s in forms { add(s + "다", reason, leads: s == lead) }
            } else {
                for s in forms { add(s + "다", reason) }
            }
            // 나는, 물을: the same letters read as a noun with a particle, ranked with the verb reading.
            if particleLikeEndings.contains(ending), stem.count >= 1 {
                add(stem, "“\(stem)” with a particle", verb: false)
            }
        }
        // Informal 반말 with the 아/어 absorbed: 도와줘 → 도와주다, 써 → 쓰다, 하얘 → 하얗다.
        if let lc = chars.last, let ls = Syllable(lc), ls.tail == tNone, [vA, vEO, vWA, vWO, vYEO, vWAE, vAE, vYAE].contains(ls.vowel) {
            group += 1
            let lead = stemFormsLeader(w, contracted: true)
            for s in stemForms(w, contracted: true) where s != w { add(s + "다", "an informal form", leads: s == lead) }
        }
        // Copula and particles: the remainder is a noun.
        for (c, reason) in copulas where w.hasSuffix(c) && w.count > c.count {
            group += 1
            add(String(w.dropLast(c.count)), reason, verb: false)
        }
        var nounStems: [String] = []
        for p in particles where w.hasSuffix(p) && w.count > p.count {
            group += 1
            let noun = String(w.dropLast(p.count))
            nounStems.append(noun)
            add(noun, "“\(noun)” with a particle", verb: false)
        }
        // Plural 들, alone or before a particle: 학생들 → 학생, 친구들이 → 친구.
        for noun in [w] + nounStems where noun.hasSuffix("들") && noun.count >= 2 {
            group += 1
            add(String(noun.dropLast()), "a plural (들)", verb: false)
        }
        // Plain stem + 다 (e.g. the user typed a bare stem "먹").
        group += 1
        add(w + "다", "a stem")
        return out
    }

    /// The stem that must lead its group, when stemForms put it first on purpose (몰라 → 모르).
    static func stemFormsLeader(_ stem: String, contracted: Bool) -> String? {
        guard contracted, let lastC = stem.last, let last = Syllable(lastC), last.tail == tNone,
              last.vowel == vEO || last.vowel == vA, last.lead == lR,
              let p = stem.dropLast().last, let ps = Syllable(p), ps.tail == tL else { return nil }
        return stemForms(stem, contracted: true).first
    }

    /// Possible dictionary stems for a stem that may have absorbed the 아/어 connective.
    static func stemForms(_ stem: String, contracted: Bool) -> [String] {
        var forms: [String] = [stem]
        guard contracted, let lastC = stem.last, let last = Syllable(lastC) else { return forms }
        let prefix = String(stem.dropLast())
        func with(_ s: Syllable) -> String { prefix + String(s.character) }
        if last.tail == tNone {
            switch last.vowel {
            case vWA: forms.append(with(Syllable(lead: last.lead, vowel: vO, tail: 0)))           // 봐 → 보
            case vWO:
                forms.append(with(Syllable(lead: last.lead, vowel: vU, tail: 0)))                // 줘 → 주
                if last.lead == lIEUNG, let p = prefix.last, var ps = Syllable(p) {              // 더워 → 덥 (ㅂ-irregular)
                    ps.tail = tB; forms.append(String(prefix.dropLast()) + String(ps.character))
                }
            case vYEO: forms.append(with(Syllable(lead: last.lead, vowel: vI, tail: 0)))         // 마셔 → 마시
            case vWAE: forms.append(with(Syllable(lead: last.lead, vowel: vOE, tail: 0)))        // 돼 → 되
            case vAE where last.lead == lH: forms.append(with(Syllable(lead: lH, vowel: vA, tail: 0))) // 해 → 하
            case vAE:                                                                            // 그래 → 그렇, 파래 → 파랗 (ㅎ-irregular)
                forms.append(with(Syllable(lead: last.lead, vowel: vEO, tail: tH)))
                forms.append(with(Syllable(lead: last.lead, vowel: vA, tail: tH)))
            case vYAE: forms.append(with(Syllable(lead: last.lead, vowel: vYA, tail: tH)))        // 하얘 → 하얗
            case vEO, vA:
                if last.lead == lR, let p = prefix.last, var ps = Syllable(p), ps.tail == tL {   // 몰라 → 모르 (르-irregular)
                    // The ㄹ in the previous syllable is the 르 stem's, so this reading goes first
                    // (몰라요 is 모르다, not the dialect stub 몰르다 or a literal 몰라다).
                    ps.tail = tNone
                    forms.insert(String(prefix.dropLast()) + String(ps.character) + "르", at: 0)
                }
                forms.append(with(Syllable(lead: last.lead, vowel: vEU, tail: 0)))               // 예뻐 → 예쁘, 써 → 쓰
                if last.vowel == vEO { forms.append(with(Syllable(lead: last.lead, vowel: vU, tail: 0))) } // 퍼 → 푸
            default: break
            }
        } else if last.tail == tL {
            forms.append(with(Syllable(lead: last.lead, vowel: last.vowel, tail: tD)))           // 들 → 듣 (ㄷ-irregular)
        }
        return forms
    }
}
