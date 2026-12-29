import AppKit
import AVFoundation
import MacDictKit
import SwiftUI

/// The Korean–English dictionary's own type and spacing (its DefaultStyle.css, as WebKit renders it in the left column),
/// so the refined rewrite in Compare reads as a parallel version of the entry beside it. Formatting only.
///
/// From the CSS: body 12pt ui-serif, `.entry` 90% (14.4 px) with 140% line height; headword 158%, weight 500;
/// part of speech in a 1px bordered box (system-ui 500, 84%, secondary label); sense numbers `1.` and the `▸` example
/// marker in Hiragino Sans W6, secondary label, hanging 1em to the left; examples weight 500 in the secondary label
/// colour with the headword in italics; their Korean on the next line at the same indent; labels (`《격식》`) and fields
/// (`〔남을〕`) in the secondary colour.
enum KEStyle {
    /// 1em of the entry: 12pt × 90%.
    static let em: CGFloat = 14.4
    static let headwordSize: CGFloat = em * 1.58
    /// The light appearance's label colours (the window and the entry are always Aqua).
    static let text = Color.black
    static let secondary = Color.black.opacity(0.5)
    static let tertiary = Color.black.opacity(0.26)
    /// 140% line height on 14.4 px.
    static let lineSpacing: CGFloat = 4

    /// `span.sn`: Hiragino Sans, weight 600.
    static func snFont(_ size: CGFloat = em) -> Font {
        if let f = NSFont(name: "HiraginoSans-W6", size: size) { return Font(f) }
        return .system(size: size, weight: .semibold)
    }

    /// `ui-serif` as WebKit falls back: New York for Latin, AppleMyungjo for Hangul (one run each, so mixed lines keep both).
    static func serif(_ s: String, _ size: CGFloat = em, _ weight: Font.Weight = .regular, italic: Bool = false) -> Text {
        var runs: [(String, Bool)] = []
        for ch in s {
            let isKo = TextHelpers.containsHangul(String(ch))
            // Spaces stay in the Latin face, as in WebKit (AppleMyungjo's space is wide).
            let k = isKo
            if let last = runs.last, last.1 == k { runs[runs.count - 1].0.append(ch) } else { runs.append((String(ch), k)) }
        }
        return runs.reduce(Text("")) { acc, run in
            let font: Font = run.1 ? .custom("AppleMyungjo", size: size) : .system(size: size, weight: weight, design: .serif)
            // AppleMyungjo has one face: WebKit thickens it for KE's weight-500 glosses; so do we.
            var t = Text(run.0).font(font)
            if run.1 && weight != .regular { t = t.bold() }
            return acc + (italic ? t.italic() : t)
        }
    }

    /// An example sentence as KE sets it: weight 500, secondary colour, the headword (and its inflected forms) in italics.
    static func example(_ en: String, headword: String) -> Text {
        emphasized(en, headword: headword).reduce(Text("")) { acc, part in
            acc + serif(part.text, em, .medium, italic: part.italic).foregroundColor(text)
        }
    }

    /// Splits a sentence into runs, marking the headword's forms (attend, attends, attended, attending; homage, homages).
    static func emphasized(_ s: String, headword: String) -> [(text: String, italic: Bool)] {
        let w = headword.lowercased()
        guard !w.isEmpty, !w.contains(" "), w.allSatisfy({ $0.isLetter }) else { return [(s, false)] }
        var out: [(text: String, italic: Bool)] = []
        var word = ""
        func flush() {
            guard !word.isEmpty else { return }
            let hit = isForm(word.lowercased(), of: w)
            if hit || out.last?.italic != false { out.append((word, hit)) } else { out[out.count - 1].text += word }
            word = ""
        }
        for ch in s {
            if ch.isLetter { word.append(ch); continue }
            flush()
            if let last = out.last, !last.italic { out[out.count - 1].text.append(ch) } else { out.append((String(ch), false)) }
        }
        flush()
        return out
    }

    static func isForm(_ t: String, of w: String) -> Bool {
        if t == w { return true }
        let endings = ["s", "es", "ed", "d", "ing", "er", "ers"]
        if t.hasPrefix(w), endings.contains(String(t.dropFirst(w.count))) { return true }
        // dance → danced, dancing; commit → committed, committing.
        if w.hasSuffix("e"), w.count > 3 {
            let stem = String(w.dropLast())
            if t.hasPrefix(stem), ["ed", "ing", "es", "er"].contains(String(t.dropFirst(stem.count))) { return true }
        }
        if let last = w.last, t.hasPrefix(w + String(last)), ["ed", "ing", "er"].contains(String(t.dropFirst(w.count + 1))) { return true }
        return false
    }

    /// `span.ps.x_rr`: the part of speech in a thin rounded box.
    static func posBox(_ label: String) -> some View {
        Text(label)
            .font(.system(size: (em * 0.84).rounded(), weight: .medium))
            .foregroundStyle(text)
            .padding(.horizontal, 2).padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: 2).stroke(text, lineWidth: 1))
    }

    /// A small boxed label in the same vocabulary as the part of speech ("1-to-1").
    static func smallBox(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(secondary)
            .padding(.horizontal, 3).padding(.vertical, 0.5)
            .overlay(RoundedRectangle(cornerRadius: 2).stroke(tertiary, lineWidth: 1))
            .fixedSize()
    }

    /// The paragraph a KE sense opens with: `[pattern]` and `《register》` before the gloss (weight 500), then the note as
    /// KE's grammar note, `(※ …)`, in the body weight; `more` adds a quiet "…" (the rest of the note opens on a click).
    /// `pattern`, `register` and `note` come already cleaned for display (LearningText); the note is quieter than the gloss.
    static func senseLine(_ s: RefinedEntry.Sense, pattern: String, register: String, note: String, more: Bool) -> Text {
        var t = Text("")
        if !pattern.isEmpty { t = t + serif("[" + pattern + "] ", em).foregroundColor(text) }
        if !register.isEmpty { t = t + serif("《" + register + "》 ", em).foregroundColor(secondary) }
        t = t + serif(s.gloss, em, .medium).foregroundColor(text)
        if !note.isEmpty {
            t = t + serif("  (※" + note, em * 0.92).foregroundColor(secondary)
            t = t + (more ? serif(" …", em * 0.92).foregroundColor(Theme.accent) : Text("")) + serif(")", em * 0.92).foregroundColor(secondary)
        }
        return t
    }
}

/// One example as a KE `.exg`: `▸` hanging, the sentence, its Korean below at the same indent. No source tag or
/// translation notes: the entry reads like the dictionary.
struct KEExampleView: View {
    @ObservedObject var page: PageModel
    let rv: RefinedView
    let example: RefinedEntry.Example
    let headword: String
    let key: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("▸").font(KEStyle.snFont(9)).foregroundStyle(KEStyle.secondary)
                .frame(width: KEStyle.em, alignment: .leading)
            VStack(alignment: .leading, spacing: 0.2 * KEStyle.em) {
                KEStyle.example(example.en, headword: headword)
                    .lineSpacing(KEStyle.lineSpacing).fixedSize(horizontal: false, vertical: true)
                if !example.ko.isEmpty {
                    KEStyle.serif(example.ko).foregroundColor(KEStyle.text)
                        .lineSpacing(KEStyle.lineSpacing).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 0.3 * KEStyle.em / 2)
    }
}

/// The speak button beside the pronunciation: the system voice, US English. Nothing leaves the Mac.
@MainActor
enum Speaker {
    private static let synth = AVSpeechSynthesizer()

    static func say(_ word: String) {
        guard !word.isEmpty else { return }
        synth.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: word)
        u.voice = AVSpeechSynthesisVoice(language: "en-US")
        synth.speak(u)
    }
}
