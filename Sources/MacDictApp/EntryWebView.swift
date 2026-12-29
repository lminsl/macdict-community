import AppKit
import MacDictKit
import SwiftUI
import WebKit

/// Shows the dictionary's own style-1 HTML, unmodified. Behaviour (selection reporting,
/// cross-reference clicks, part-of-speech scrolling) comes from an injected script that does
/// not change the document's content or styles.
struct EntryWebView: NSViewRepresentable {
    let html: String
    let documentID: String
    let posElementIndex: Int?
    let clearSelectionToken: Int
    let onSelection: (EntrySelection?) -> Void
    let onDictionaryLink: (_ href: String, _ title: String, _ text: String) -> Void
    let onLoaded: () -> Void
    var onSenses: (EntrySenseReport) -> Void = { _ in }
    /// The phrase section the entry opens on (give up in give), by its index among the entry's phrase elements.
    var phraseIndex: Int? = nil
    /// After Show whole entry: the phrase the owner came from keeps a light frame (no veil), so it is easy to find.
    var phraseHighlight: Int? = nil
    /// The sense now at the top of the view (pos, number); (0, 0) when none.
    var onTopSense: (Int, Int) -> Void = { _, _ in }
    /// One-off script calls (scroll to a part of speech, a phrase block, a sense), run once per id.
    var command: WebCommand? = nil
    /// Studied senses: their dots and rings, and (in Self-test) the covers over their definitions.
    var study = StudyOverlay()
    /// A cover in the entry was clicked: reveal that sense (pos, number).
    var onReveal: (Int, Int) -> Void = { _, _ in }
    /// Compare mode (left column): the senses outlined for the refined sense in focus; nil = not in Compare.
    var compare: CompareOutline? = nil
    /// A click on a sense in Compare mode (pos, number).
    var onCompareClick: (Int, Int) -> Void = { _, _ in }
    /// Compare (learning view): the outlined senses' own HTML, so they can be shown alone beside the rewrite.
    var onCompareHTML: ([ReviewModel.KEFragment]) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let controller = config.userContentController
        controller.addUserScript(WKUserScript(source: Self.bridgeScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        for name in ["macdictSelection", "macdictLink", "macdictSenses", "macdictReveal", "macdictTopSense", "macdictCompareClick", "macdictCompareHTML"] {
            controller.add(WeakMessageHandler(context.coordinator), name: name)
        }
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")   // let the paper show through
        webView.underPageBackgroundColor = Theme.paperNS
        webView.appearance = NSAppearance(named: .aqua)
        webView.allowsMagnification = true
        return webView
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.navigationDelegate = nil
        let c = webView.configuration.userContentController
        c.removeScriptMessageHandler(forName: "macdictSelection")
        c.removeScriptMessageHandler(forName: "macdictLink")
        c.removeScriptMessageHandler(forName: "macdictSenses")
        c.removeScriptMessageHandler(forName: "macdictReveal")
        c.removeScriptMessageHandler(forName: "macdictTopSense")
        c.removeScriptMessageHandler(forName: "macdictCompareClick")
        c.removeScriptMessageHandler(forName: "macdictCompareHTML")
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let c = context.coordinator
        c.onSelection = onSelection
        c.onDictionaryLink = onDictionaryLink
        c.onLoaded = onLoaded
        c.onSenses = onSenses
        c.onReveal = onReveal
        c.onTopSense = onTopSense
        c.onCompareClick = onCompareClick
        c.onCompareHTML = onCompareHTML
        if c.compare != compare {
            c.compare = compare
            if c.isLoaded { Coordinator.apply(compare, to: webView) }
        }
        if c.study != study {
            let scroll = study.currentKey != nil && study.currentKey != c.study.currentKey
            c.study = study
            if c.isLoaded { Coordinator.apply(study, to: webView, scroll: scroll) }
        }
        if c.clearToken != clearSelectionToken {
            c.clearToken = clearSelectionToken
            webView.evaluateJavaScript("window.getSelection && window.getSelection().removeAllRanges()")
        }
        if c.documentID != documentID {
            c.documentID = documentID
            c.pendingPOS = posElementIndex
            c.lastPOS = posElementIndex
            c.isLoaded = false
            c.phraseIndex = phraseIndex
            c.lastCommand = command?.id
            webView.loadHTMLString(html, baseURL: Self.baseURL(in: html))
        } else if c.lastPOS != posElementIndex {
            c.lastPOS = posElementIndex
            if c.isLoaded { Coordinator.scroll(webView, to: posElementIndex) } else { c.pendingPOS = posElementIndex }
        }
        if c.phraseIndex != phraseIndex {
            c.phraseIndex = phraseIndex
            if c.isLoaded { webView.evaluateJavaScript("window.macdictSetPhrase && window.macdictSetPhrase(\(phraseIndex ?? -1))") }
        }
        if c.phraseHighlight != phraseHighlight {
            c.phraseHighlight = phraseHighlight
            if c.isLoaded { webView.evaluateJavaScript("window.macdictHighlightPhrase && window.macdictHighlightPhrase(\(phraseHighlight ?? -1))") }
        }
        if let command, command.id != c.lastCommand {
            c.lastCommand = command.id
            if c.isLoaded { webView.evaluateJavaScript(command.js) }
        }
    }

    /// The dictionary's `<base href>` (its Resources folder), so relative assets resolve.
    static func baseURL(in html: String) -> URL? {
        guard let r = html.range(of: #"<base\s+[^>]*href="([^"]+)""#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let tag = String(html[r])
        guard let q1 = tag.range(of: "href=\"") else { return nil }
        let href = tag[q1.upperBound...].dropLast()
        return URL(string: String(href))
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var documentID = ""
        var clearToken = 0
        var isLoaded = false
        var pendingPOS: Int?
        var lastPOS: Int?
        var onSelection: (EntrySelection?) -> Void = { _ in }
        var onDictionaryLink: (String, String, String) -> Void = { _, _, _ in }
        var onLoaded: () -> Void = {}
        var onSenses: (EntrySenseReport) -> Void = { _ in }
        var onReveal: (Int, Int) -> Void = { _, _ in }
        var onTopSense: (Int, Int) -> Void = { _, _ in }
        var onCompareClick: (Int, Int) -> Void = { _, _ in }
        var onCompareHTML: ([ReviewModel.KEFragment]) -> Void = { _ in }
        var compare: CompareOutline?
        var study = StudyOverlay()
        var phraseIndex: Int?
        var phraseHighlight: Int?
        var lastCommand: Int?

        static func apply(_ study: StudyOverlay, to webView: WKWebView, scroll: Bool) {
            var js = "window.macdictSetStudy && window.macdictSetStudy(\(study.json))"
            if scroll, let c = study.current { js += "; window.macdictScrollToSense && window.macdictScrollToSense(\(c.pos), \(c.n))" }
            webView.evaluateJavaScript(js)
        }

        static func apply(_ compare: CompareOutline?, to webView: WKWebView) {
            webView.evaluateJavaScript("window.macdictCompareSet && window.macdictCompareSet(\(compare?.js ?? "false, [], false"))")
        }

        static func scroll(_ webView: WKWebView, to index: Int?) {
            let js = index.map { "window.macdictScrollToPOS && window.macdictScrollToPOS(\($0))" } ?? "window.scrollTo(0,0)"
            webView.evaluateJavaScript(js)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            if let p = pendingPOS, phraseIndex == nil { Coordinator.scroll(webView, to: p) }
            pendingPOS = nil
            if let i = phraseIndex { webView.evaluateJavaScript("window.macdictSetPhrase && window.macdictSetPhrase(\(i))") }
            if let i = phraseHighlight { webView.evaluateJavaScript("window.macdictHighlightPhrase && window.macdictHighlightPhrase(\(i))") }
            if !study.marks.isEmpty || !study.levels.isEmpty { Coordinator.apply(study, to: webView, scroll: study.current != nil) }
            if compare != nil { Coordinator.apply(compare, to: webView) }
            onSelection(nil)
            onLoaded()
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { decisionHandler(.allow); return }
            switch url.scheme?.lowercased() {
            case "about", "file", nil:
                decisionHandler(action.navigationType == .other ? .allow : .cancel)
            case "x-dictionary":
                // Normally caught by the click handler; fall back to the URL's trailing headword.
                decisionHandler(.cancel)
                onDictionaryLink(url.absoluteString, "", "")
            case "http", "https":
                decisionHandler(.cancel)
                NSWorkspace.shared.open(url)
            default:
                decisionHandler(.cancel)
            }
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any] else { return }
            switch message.name {
            case "macdictSelection":
                let text = (body["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { onSelection(nil); return }
                let rect = CGRect(x: body["x"] as? Double ?? 0, y: body["y"] as? Double ?? 0,
                                  width: body["w"] as? Double ?? 0, height: body["h"] as? Double ?? 0)
                let hb = body["hb"] as? Double ?? -1
                let lb = body["lb"] as? Double ?? -1
                var sel = EntrySelection(text: text, rect: rect, headerBottom: hb >= 0 ? hb : nil, blockBottom: lb >= 0 ? lb : nil)
                sel.sense = (body["sense"] as? [String: Any]).flatMap(EntrySense.init(json:))
                sel.inExample = body["inExample"] as? Bool ?? false
                sel.example = body["example"] as? String ?? ""
                sel.senses = (body["senses"] as? [[String: Any]] ?? []).compactMap(EntrySense.init(json:))
                onSelection(sel)
            case "macdictSenses":
                let list = (body["senses"] as? [[String: Any]] ?? []).compactMap(EntrySense.init(json:))
                let scope = body["scope"] as? Int ?? -1
                // A report from before the phrase scope was set (or after it changed) is for another view of the entry.
                guard scope == (phraseIndex ?? -1) else { return }
                let blocks = (body["blocks"] as? [[String: Any]] ?? []).map { (title: $0["title"] as? String ?? "Phrases", count: $0["count"] as? Int ?? 0) }
                let extras = (body["difficulty"] as? [[String: String]] ?? []).compactMap { item -> DifficultyItem? in
                    guard let anchor = item["anchor"], let label = item["label"], let hint = item["hint"] else { return nil }
                    return DifficultyItem(anchor: anchor, label: label, hint: hint)
                }
                onSenses(EntrySenseReport(senses: list, pronunciation: body["pron"] as? String ?? "", blocks: blocks,
                                          hostSenseCount: body["host"] as? Int ?? list.count, phraseScoped: scope >= 0, difficultyItems: extras))
            case "macdictCompareHTML":
                let items = (body["items"] as? [[String: Any]] ?? []).map {
                    ReviewModel.KEFragment(key: $0["key"] as? String ?? "", label: $0["label"] as? String ?? "", html: $0["html"] as? String ?? "")
                }
                onCompareHTML(items.filter { !$0.html.isEmpty })
            case "macdictCompareClick":
                if let p = body["pos"] as? Int, let n = body["n"] as? Int { onCompareClick(p, n) }
            case "macdictTopSense":
                onTopSense(body["pos"] as? Int ?? 0, body["n"] as? Int ?? 0)
            case "macdictReveal":
                if let p = body["pos"] as? Int, let n = body["n"] as? Int { onReveal(p, n) }
            case "macdictLink":
                onDictionaryLink(body["href"] as? String ?? "", body["title"] as? String ?? "", body["text"] as? String ?? "")
            default:
                break
            }
        }
    }

    /// Avoids the WKUserContentController → handler retain cycle.
    final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
        weak var target: (any WKScriptMessageHandler)?
        init(_ target: any WKScriptMessageHandler) { self.target = target }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            target?.userContentController(c, didReceive: m)
        }
    }

    /// Injected behaviour. It reads the document and the selection; it never edits content or CSS. The only thing it
    /// adds is one overlay layer (studied-sense dots and Self-test covers) drawn on top of the entry.
    static let bridgeScript = #"""
    (function () {
      if (window.__macdict) return; window.__macdict = true;
      const post = (name, msg) => { try { window.webkit.messageHandlers[name].postMessage(msg); } catch (e) {} };
      // Word characters for snapping: Latin letters (with ' and -) and Hangul syllables.
      const latin = /[A-Za-zÀ-ɏ'’\-\uAC00-\uD7A3]/;
      function snapToWords() {
        // Partial selections of Latin words snap to whole words ("eakne" → "weakness").
        const s = window.getSelection();
        if (!s || s.isCollapsed || !s.rangeCount) return;
        const r = s.getRangeAt(0);
        let sc = r.startContainer, so = r.startOffset, ec = r.endContainer, eo = r.endOffset, changed = false;
        if (sc.nodeType === 3 && so > 0 && so < sc.data.length && latin.test(sc.data[so]) && latin.test(sc.data[so - 1])) {
          while (so > 0 && latin.test(sc.data[so - 1])) { so--; changed = true; }
        }
        if (ec.nodeType === 3 && eo > 0 && eo < ec.data.length && latin.test(ec.data[eo - 1]) && latin.test(ec.data[eo])) {
          while (eo < ec.data.length && latin.test(ec.data[eo])) { eo++; changed = true; }
        }
        if (changed) { const n = document.createRange(); n.setStart(sc, so); n.setEnd(ec, eo); s.removeAllRanges(); s.addRange(n); }
      }
      // Bottom of the lines that continue the selected text: from the selection end to the next
      // block-level element inside the same block (a wrapped sense line, not its examples).
      function lineBlockBottom(range) {
        const isInline = (n) => getComputedStyle(n).display.indexOf('inline') === 0;
        let el = range.endContainer; if (el && el.nodeType === 3) el = el.parentElement;
        while (el && el !== document.body && isInline(el)) el = el.parentElement;
        if (!el || el === document.body) return -1;
        const r = document.createRange(); r.setStart(range.endContainer, range.endOffset);
        const walker = document.createTreeWalker(el, NodeFilter.SHOW_ELEMENT);
        let n, stop = null;
        while ((n = walker.nextNode())) {
          if (n.contains(range.endContainer)) continue;
          if ((n.compareDocumentPosition(range.endContainer) & Node.DOCUMENT_POSITION_PRECEDING) && !isInline(n)) { stop = n; break; }
        }
        if (stop) r.setEndBefore(stop); else r.setEnd(el, el.childNodes.length);
        let b = -1; const rects = r.getClientRects();
        for (let i = 0; i < rects.length; i++) if (rects[i].height > 0) b = Math.max(b, rects[i].bottom);
        return b;
      }
      // Sense blocks: NOAD and the Korean dictionary use .se2, Korean–English .semb; a single-sense NOAD entry has
      // only its .msDict. Not senses: the Korean–English summary map ([주요어의 I … A …]) and its group headings
      // (I, II, A, B), and anything in a phrases / phrasal-verbs / derivatives / idioms block or the etymology.
      const senseSel = '.se2, .semb';
      const outsideSel = '.subEntryBlock, .idmb, .etym';
      // Korean dictionary: the circled blocks (.se3 "①", "②") are the senses themselves. Under a "1." level they are
      // numbered major × 100 + circled (1.③ = 103); without one, by the circled number (③ = 3).
      function circledValue(t) {
        const c = (t || '').trim().charCodeAt(0);
        if (c >= 0x2460 && c <= 0x2473) return c - 0x2460 + 1;
        if (c >= 0x3251 && c <= 0x325F) return c - 0x3251 + 21;
        if (c >= 0x32B1 && c <= 0x32BF) return c - 0x32B1 + 36;
        return 0;
      }
      function circledSn(s) {
        for (const c of s.children) if (c.classList && c.classList.contains('sn')) return circledValue(c.textContent) ? c : null;
        return null;
      }
      function isCircledSense(s) {
        return !!(s && s.matches && s.matches('.se3') && !s.closest(outsideSel) && !s.closest('.semb') && circledSn(s));
      }
      function hasCircledSenses(s) {
        for (const c of s.querySelectorAll('.se3')) if (isCircledSense(c)) return true;
        return false;
      }
      // The element that prints a sense's number (for the dot), or null.
      function numberEl(s) { return isCircledSense(s) ? circledSn(s) : ownSn(s); }
      function ownSn(s) {
        for (const sn of s.querySelectorAll('.sn')) {
          if (sn.closest(senseSel) !== s) continue;
          if (sn.closest('.exg, .eg, .ex')) continue;
          // Subsense markers (Korean ①②, NOAD •) belong to the sense, they don't number it.
          const sub = sn.closest('.se3, .msDict'); if (sub && s.contains(sub)) continue;
          const t = (sn.textContent || '').trim();
          if (t && t !== '•' && t !== '▸') return sn;
        }
        return null;
      }
      function isSenseBlock(s) {
        if (s.closest(outsideSel)) return false;
        if (isCircledSense(s)) return true;
        if (hasCircledSenses(s)) return false;
        const sn = ownSn(s);
        if (sn) return /^\d+\.?$/.test((sn.textContent || '').trim());
        // Unnumbered: a real sense only when it holds no sense blocks itself and stands beside no numbered or
        // grouped ones (that is the summary map at the top of a structured entry).
        if (s.querySelector(senseSel)) return false;
        const p = s.parentElement;
        if (p) for (const o of p.children) { if (o !== s && o.matches && o.matches(senseSel) && ownSn(o)) return false; }
        return true;
      }
      function senseBlock(el) {
        if (!el || !el.closest) return null;
        if (el.closest(outsideSel)) return null;
        const c = el.closest('.se3');
        if (c && isCircledSense(c)) return c;
        const s = el.closest(senseSel);
        if (s) return isSenseBlock(s) ? s : null;
        const m = el.closest('.msDict');
        if (m && !m.closest(outsideSel) && m.querySelector('.df')) {
          // The outermost .msDict of a section without .se2 senses.
          let top = m; while (top.parentElement && top.parentElement.closest('.msDict')) top = top.parentElement.closest('.msDict');
          return top;
        }
        return null;
      }
      let senseCache = null;
      // A phrase opened inside its host entry (give up in give): its section is the scope of senses, dots,
      // covers and selections. Null = the whole entry.
      let phraseEl = null;
      const phraseSel = '.subEntry, .idmsec';
      // NOAD's derivatives ("runnable" in run) are .subEntry items too, but words, not phrases: never counted.
      const notPhrase = (e) => !!e.closest('.t_derivatives');
      function phraseList() { return Array.from(document.querySelectorAll(phraseSel)).filter((e) => !notPhrase(e)); }
      function phraseBlockList() {
        return Array.from(document.querySelectorAll('.subEntryBlock, .idmb'))
          .filter((b) => !b.classList.contains('t_derivatives') && b.querySelector(phraseSel));
      }
      function phraseSenses() {
        const clean = (t) => (t || '').replace(/\s+/g, ' ').trim();
        let blocks = Array.from(phraseEl.querySelectorAll('.se2, .semb')).filter((b) => {
          const up = b.parentElement ? b.parentElement.closest('.se2, .semb') : null;
          return !(up && phraseEl.contains(up));
        });
        if (!blocks.length) {
          const m = phraseEl.querySelector('.msDict');
          blocks = m ? [m] : [phraseEl];
        }
        // Numbers as the dictionary prints them: Korean–English "give up" is an unnumbered 「자동사」 sense, then
        // 「타동사」 ①–⑥. Each grammar label is its own section (like the host entry's 자동사 / 타동사), and a printed
        // ② is sense 2 of its section, so notes, the self-test and card tags ("give up (V2)") match what is on screen.
        const posWords = /^(자동사|타동사|명사|형용사|부사|동사|전치사|접속사|감탄사|대명사)$/;
        const grs = Array.from(phraseEl.querySelectorAll('.gr'));
        function grammarLabel(b) {
          let best = '';
          for (const g of grs) {
            if (b.contains(g)) continue;
            if (!(g.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING)) break;
            const t = clean(g.textContent).replace(/[『』「」]/g, '').trim();
            if (posWords.test(t)) best = t;
          }
          return best;
        }
        const out = []; const labels = []; const used = {}; const top = {};
        blocks.forEach((b) => {
          const label = grammarLabel(b);
          let pi = labels.indexOf(label); if (pi < 0) { labels.push(label); pi = labels.length - 1; }
          const pos = pi + 1;
          let printed = '';
          for (const c of b.children) {
            if (c.classList && c.classList.contains('sn')) { const t = (c.textContent || '').trim(); if (t && t !== '•' && t !== '▸') printed = t.replace(/\.$/, ''); break; }
          }
          if (b.matches('.se2')) { const sn = ownSn(b); if (sn) printed = (sn.textContent || '').trim().replace(/\.$/, '') || printed; }
          let n = printed ? (circledValue(printed) || (/^\d+$/.test(printed) ? parseInt(printed, 10) : 0)) : 0;
          if (!n || used[pos + '.' + n]) n = (top[pos] || 0) + 1;
          used[pos + '.' + n] = 1; top[pos] = Math.max(top[pos] || 0, n);
          if (!printed) printed = String(n);
          const defEl = b.querySelector('.df, .trgg, .trg');
          const exEl = b.querySelector('.ex');
          out.push({ el: b, info: { pos: pos, label: label, n: n, printed: printed,
                     def: clean(defEl ? defEl.textContent : b.textContent).slice(0, 300),
                     ex: clean(exEl ? exEl.textContent : '').slice(0, 300) } });
        });
        return out;
      }
      function allSenses() {
        if (senseCache) return senseCache;
        if (phraseEl) { senseCache = phraseSenses(); return senseCache; }
        senseCache = wholeEntrySenses();
        return senseCache;
      }
      let wholeCache = null;
      function wholeEntrySenses() {
        if (wholeCache) return wholeCache;
        const poss = posElements();
        const posOf = (el) => { let p = 0; for (let i = 0; i < poss.length; i++) if (poss[i].compareDocumentPosition(el) & Node.DOCUMENT_POSITION_FOLLOWING) p = i + 1; return p; };
        const blocks = [];
        for (const s of document.querySelectorAll(senseSel)) if (isSenseBlock(s)) blocks.push(s);
        for (const s of document.querySelectorAll('.se3')) if (isCircledSense(s)) blocks.push(s);
        for (const m of document.querySelectorAll('.msDict')) {
          if (m.closest(senseSel) || m.closest(outsideSel) || !m.querySelector('.df')) continue;
          if (m.parentElement && m.parentElement.closest('.msDict')) continue;
          blocks.push(m);
        }
        blocks.sort((x, y) => (x.compareDocumentPosition(y) & Node.DOCUMENT_POSITION_FOLLOWING) ? -1 : 1);
        const clean = (t) => (t || '').replace(/\s+/g, ' ').trim();
        const out = []; const seen = {}; const counts = {};
        for (const s of blocks) {
          const pos = posOf(s);
          const label = pos ? clean(poss[pos - 1].textContent) : '';
          let n = 0, printed = '';
          if (isCircledSense(s)) {
            const c = circledValue(circledSn(s).textContent);
            const parent = s.parentElement ? s.parentElement.closest('.se2') : null;
            const psn = parent ? ownSn(parent) : null;
            const major = psn && /^\d+\.?$/.test((psn.textContent || '').trim()) ? parseInt(psn.textContent, 10) : 0;
            n = major ? major * 100 + c : c;
            printed = (major ? major : '') + (circledSn(s).textContent || '').trim();
            // Two unnumbered groups in one part of speech: the second one's ① goes on after the first one's last.
            if (!major && seen[Math.max(pos, 1) + '.' + n]) { counts[pos] = Math.max(counts[pos] || 0, ...out.filter((o) => o.info.pos === Math.max(pos, 1)).map((o) => o.info.n)) + 1; n = counts[pos]; }
          } else {
            const sn = ownSn(s);
            n = sn ? parseInt((sn.textContent || '').match(/\d+/)[0], 10) : 0;
            if (!n) { counts[pos] = (counts[pos] || 0) + 1; n = counts[pos]; }
            printed = String(n);
          }
          const k = Math.max(pos, 1) + '.' + n; if (seen[k]) continue; seen[k] = 1;
          const defEl = s.querySelector('.df, .trgg, .trg');
          let exEl = null;
          for (const e of s.querySelectorAll('.ex')) { if (senseBlock(e) === s) { exEl = e; break; } }
          out.push({ el: s, info: { pos: Math.max(pos, 1), label: label, n: n, printed: printed,
                     def: clean(defEl ? defEl.textContent : s.textContent).slice(0, 300),
                     ex: clean(exEl ? exEl.textContent : '').slice(0, 300) } });
        }
        wholeCache = out;
        return out;
      }
      function senseOf(el) {
        if (!el) return null;
        if (phraseEl) {
          if (!phraseEl.contains(el)) return null;
          for (const x of allSenses()) if (x.el.contains(el)) return x.info;
          return null;
        }
        const s = senseBlock(el); if (!s) return null;
        for (const x of allSenses()) if (x.el === s) return x.info;
        return null;
      }
      function pronunciation() {
        const p = document.querySelector('.ph');
        return p ? (p.textContent || '').replace(/\s+/g, ' ').trim() : '';
      }
      // Phrase blocks of the entry (outline rows: "phrasal verbs 24").
      function phraseBlocks() {
        const out = [];
        for (const b of phraseBlockList()) {
          const n = Array.from(b.querySelectorAll(phraseSel)).filter((e) => !notPhrase(e)).length; if (!n) continue;
          let title = 'Phrases';
          if (b.classList.contains('t_phrasalVerbs')) title = 'Phrasal verbs';
          else if (b.classList.contains('idmb')) title = 'Phrases and idioms';
          out.push({ title: title, count: n });
        }
        return out;
      }
      // NOAD has more printable meanings than study targets. Keep this separate from senseMap,
      // which is also used for notes, ranges, cards, scrolling, and self-test covers.
      let difficultyCache = null;
      function difficultyExtras() {
        if (difficultyCache) return difficultyCache;
        const out = difficultyCache = [];
        if (!document.querySelector('.entry[id^="m_en_"]')) return out;
        const clean = (node) => (node && node.textContent || '').replace(/\s+/g, ' ').trim();
        const studyNodes = new Set(allSenses().map((x) => x.el));
        // Only standalone dictionary metadata belongs in labels. Register tags can
        // also occur inside definitions or examples, where they describe that text.
        const prose = '.df, .eg, .ex, .exg';
        const metadata = (el) => el && !el.closest(prose) && !el.querySelector(prose) ? clean(el) : '';
        function add(anchor, label, block, target) {
          const core = block.querySelector(':scope > .msDict.t_first') || block;
          const domain = metadata(core.querySelector('.lg, .reg')).slice(0, 64);
          // Definition text stays local. The hint invalidates a stale estimate when an edition changes.
          const hint = clean(core.querySelector('.df')).slice(0, 200);
          out.push({ target: target || block, info: { anchor, label: domain ? label + ' (' + domain + ')' : label, hint } });
        }
        function bullets(block, parent, label) {
          // In unnumbered entries the core and its bullets are siblings. Some such bullets
          // already have their own study anchors, and must not receive a second dot.
          const container = block.matches('.msDict.t_core') ? block.parentElement : block;
          let n = 0;
          for (const b of container.querySelectorAll(':scope > .msDict.t_subsense')) {
            if (studyNodes.has(b)) continue;
            n++;
            add(parent + '.b' + n, label + '.' + n, b, b.querySelector('.sn'));
          }
        }
        for (const { el, info } of allSenses()) {
          bullets(el, 'p' + info.pos + '.s' + info.n, (info.label || 'sense') + ' ' + info.n);
        }
        // A focused phrase already has its own numbered senses and the bullets above.
        if (phraseEl) return out;
        let ph = 0, pv = 0;
        for (const phrase of phraseList()) {
          const verb = !!phrase.closest('.t_phrasalVerbs');
          if (!verb && !phrase.closest('.t_phrases')) continue;
          const heading = phrase.querySelector(':scope > .x_xoh.l, :scope > .x_xoh .l, :scope > .l');
          const key = verb ? 'pv' + (++pv) : 'ph' + (++ph);
          const label = (verb ? 'phrasal verb: ' : 'phrase: ') + metadata(heading).slice(0, 120);
          const numbered = phrase.querySelectorAll(':scope > .se2');
          const meanings = numbered.length ? numbered : [phrase.querySelector(':scope > .msDict.t_core') || phrase];
          meanings.forEach((block, i) => {
            const anchor = key + '.s' + (i + 1);
            const name = label + ' · ' + (i + 1);
            const target = numbered.length ? block.querySelector('.tg_se2.ty_label, .sn') : heading;
            add(anchor, name, block, target);
            bullets(block, anchor, name);
          });
        }
        return out;
      }
      function phraseIndex() { return phraseEl ? phraseList().indexOf(phraseEl) : -1; }
      function reportSenses() {
        post('macdictSenses', { senses: allSenses().map((x) => x.info), pron: pronunciation(), blocks: phraseBlocks(),
                                host: wholeEntrySenses().length, scope: phraseIndex(), difficulty: difficultyExtras().map((x) => x.info) });
        lastTop = ''; reportTop();
      }
      // The sense at the top of the view ("verb · sense 14 of 28" in a long entry).
      let lastTop = '';
      function reportTop() {
        // Whole entry scrolled into a phrase block (give up in give): the marker names the block, not the last sense above.
        if (!phraseEl) {
          const bl = phraseBlockList();
          for (let i = 0; i < bl.length; i++) {
            const r = bl[i].getBoundingClientRect();
            if (r.top <= 60 && r.bottom > 60) {
              const kb = 'b' + i; if (kb === lastTop) return; lastTop = kb;
              post('macdictTopSense', { pos: -(i + 1), n: 0 }); return;
            }
          }
        }
        const list = allSenses(); let top = null;
        for (const x of list) { const r = x.el.getBoundingClientRect(); if (r.height > 0 && r.bottom > 60) { top = x.info; break; } }
        const k = top ? top.pos + '.' + top.n : '';
        if (k === lastTop) return; lastTop = k;
        post('macdictTopSense', top ? { pos: top.pos, n: top.n } : { pos: 0, n: 0 });
      }
      let topPending = false;
      window.addEventListener('scroll', () => {
        if (topPending) return; topPending = true;
        requestAnimationFrame(() => { topPending = false; reportTop(); if (phraseEl || highlightEl) renderPhrase(); });
      }, { passive: true });
      // A scroll that would leave the top line cut in half moves up to show that line whole.
      function snapTop() {
        const body = document.body.getBoundingClientRect();
        const x = Math.max(4, body.left + Math.min(120, body.width / 3));
        const c = document.caretRangeFromPoint ? document.caretRangeFromPoint(x, 1) : null;
        if (!c) return;
        const r = c.getBoundingClientRect();
        if (r.height > 0 && r.top < 0 && r.bottom > 1) window.scrollBy(0, r.top - 6);
      }
      window.macdictSnapTop = snapTop;
      function scrollToEl(el, margin) {
        const top = el.getBoundingClientRect().top + window.scrollY - margin;
        window.scrollTo(0, Math.max(0, top)); snapTop(); reportTop();
      }
      // Phrase focus: a frame around the phrase's section and a veil over the rest of the entry (the rest is
      // folded back, not removed: Show whole entry lifts the veil). Drawn in its own overlay layer.
      function phraseLayer() {
        let l = document.getElementById('__macdict_phrase');
        if (!l) {
          l = document.createElement('div'); l.id = '__macdict_phrase'; l.setAttribute('aria-hidden', 'true');
          l.style.cssText = 'position:absolute;left:0;top:0;width:0;height:0;margin:0;padding:0;border:0;z-index:2147482000;pointer-events:none;';
          document.body.appendChild(l);
        }
        return l;
      }
      // After Show whole entry: the phrase's section keeps a light frame, no veil.
      let highlightEl = null;
      window.macdictHighlightPhrase = function (i) {
        const list = phraseList();
        highlightEl = (i >= 0 && i < list.length) ? list[i] : null;
        renderPhrase();
        return !!highlightEl;
      };
      function renderPhrase() {
        const l = phraseLayer();
        while (l.firstChild) l.removeChild(l.firstChild);
        if (!phraseEl && highlightEl) {
          const o = l.getBoundingClientRect(); const r = highlightEl.getBoundingClientRect();
          const w = document.documentElement.clientWidth;
          const d = document.createElement('div'); d.className = 'macdict-phrase-highlight';
          d.style.cssText = 'position:absolute;box-sizing:border-box;border-radius:12px;border:1px solid #DCE3F2;background:rgba(201,211,234,0.12);'
            + 'left:' + (Math.max(2, r.left - 18) - o.left) + 'px;top:' + (r.top - 12 - o.top) + 'px;width:' + Math.min(w - 4, r.width + 30) + 'px;height:' + (r.height + 24) + 'px;';
          l.appendChild(d);
          return;
        }
        if (!phraseEl) return;
        const o = l.getBoundingClientRect(); const r = phraseEl.getBoundingClientRect();
        const docH = Math.max(document.documentElement.scrollHeight, document.body.scrollHeight);
        const w = document.documentElement.clientWidth;
        const add = (cls, x, y, ww, hh, css) => {
          const d = document.createElement('div'); d.className = cls;
          d.style.cssText = 'position:absolute;box-sizing:border-box;left:' + (x - o.left) + 'px;top:' + (y - o.top) + 'px;width:' + ww + 'px;height:' + Math.max(0, hh) + 'px;' + css;
          l.appendChild(d); return d;
        };
        const pad = 12, top = r.top - pad, bottom = r.bottom + pad;
        // Nearly opaque: the rest of the entry reads as folded away, not faded in (its text is unchanged underneath).
        const veil = 'background:rgba(251,250,247,0.94);';
        // Above the section (up to the top of the document) and below it (down to the document's end, never past it).
        add('macdict-phrase-veil', 0, top - 100000, w, 100000, veil);
        // Right above the frame the veil is solid: a half-hidden line of the host entry there reads as clutter.
        add('macdict-phrase-solid', 0, top - 48, w, 48, 'background:rgb(251,250,247);');
        add('macdict-phrase-veil', 0, bottom, w, docH - (bottom + window.scrollY), veil);

        add('macdict-phrase-frame', Math.max(2, r.left - 18), top, Math.min(w - 4, r.width + 30), bottom - top,
            'border-radius:12px;border:1.5px solid #C9D3EA;');
      }
      // A phrase near the end of its entry (give up in NOAD give) could not scroll to the top of the view: an empty,
      // invisible spacer after the entry (an overlay element, never part of the entry's HTML) gives it the room.
      function sizePhraseSpacer() {
        let sp = document.getElementById('__macdict_phrase_spacer');
        if (!sp) {
          sp = document.createElement('div'); sp.id = '__macdict_phrase_spacer'; sp.setAttribute('aria-hidden', 'true');
          sp.style.cssText = 'position:absolute;left:0;width:1px;height:0;margin:0;padding:0;border:0;visibility:hidden;pointer-events:none;';
          document.body.appendChild(sp);
        }
        sp.style.height = '0px'; sp.style.top = '0px';
        if (!phraseEl) return;
        const docH = Math.max(document.documentElement.scrollHeight, document.body.scrollHeight);
        const need = phraseEl.getBoundingClientRect().top + window.scrollY - 28 + window.innerHeight;
        if (need > docH) { sp.style.top = docH + 'px'; sp.style.height = (need - docH) + 'px'; }
      }
      window.macdictSetPhrase = function (i) {
        const list = phraseList();
        phraseEl = (i >= 0 && i < list.length) ? list[i] : null;
        senseCache = null; difficultyCache = null;
        sizePhraseSpacer();
        renderPhrase();
        if (phraseEl) { window.scrollTo(0, Math.max(0, phraseEl.getBoundingClientRect().top + window.scrollY - 28)); reportTop(); }
        reportSenses();
        renderStudy();
        return !!phraseEl;
      };
      window.macdictPhraseCounts = function () {
        const l = document.getElementById('__macdict_phrase');
        const n = (c) => l ? l.getElementsByClassName(c).length : 0;
        const r = phraseEl ? phraseEl.getBoundingClientRect() : null;
        return { frames: n('macdict-phrase-frame'), veils: n('macdict-phrase-veil'), highlights: n('macdict-phrase-highlight'), top: r ? r.top : -1, senses: allSenses().length };
      };
      window.macdictScrollToBlock = function (i) {
        const b = phraseBlockList()[i];
        if (b) scrollToEl(b, 18);
      };
      window.macdictJumpToSense = function (pos, n) {
        const el = senseMap()[pos + '.' + n]; if (el) scrollToEl(el, 18);
      };
      window.macdictReportSenses = reportSenses;
      function report() {
        const s = window.getSelection();
        if (!s || s.isCollapsed || !s.rangeCount) { post('macdictSelection', { text: '' }); return; }
        // While a phrase is focused, the folded-back host text under the veil is not selectable: a selection there
        // would become a note on the phrase about another word's sense.
        if (phraseEl && !s.getRangeAt(0).intersectsNode(phraseEl)) { s.removeAllRanges(); post('macdictSelection', { text: '' }); return; }
        const b = s.getRangeAt(0).getBoundingClientRect();
        // Bottom of the headword block (headword + pronunciation), so the bar can avoid covering it.
        const head = document.querySelector('.hg, .hwg, .x_xh0');
        const hb = head ? head.getBoundingClientRect().bottom : -1;
        // Bottom of the selection's line block (a wrapped sense), so a bar placed below hides none of it.
        const lb = lineBlockBottom(s.getRangeAt(0));
        let startEl = s.getRangeAt(0).startContainer; if (startEl && startEl.nodeType === 3) startEl = startEl.parentElement;
        const sense = senseOf(startEl);
        const exBox = startEl && startEl.closest ? startEl.closest('.ex, .exg, .eg') : null;
        const inEx = !!exBox;
        // The whole example sentence (Card with this example keeps it as the card's context).
        let exText = '';
        if (exBox) {
          const exEl = exBox.matches('.ex') ? exBox : (exBox.querySelector('.ex') || exBox);
          exText = (exEl.textContent || '').replace(/\s+/g, ' ').trim().slice(0, 300);
        }
        // Every sense the selection touches (a selection across senses marks them all studied).
        const touched = []; const seenT = {}; const rng = s.getRangeAt(0);
        for (const x of allSenses()) {
          if (touched.length >= 60) break;
          if (!rng.intersectsNode(x.el)) continue;
          const i = x.info; const k = i.pos + '.' + i.n; if (seenT[k]) continue; seenT[k] = 1; touched.push(i);
        }
        post('macdictSelection', { text: s.toString(), x: b.left, y: b.top, w: b.width, h: b.height, hb: hb, lb: lb,
                                   sense: sense, inExample: inEx, example: exText, senses: touched });
      }
      window.macdictReportSelection = report;
      document.addEventListener('mouseup', () => setTimeout(() => { snapToWords(); report(); }, 0));
      document.addEventListener('keyup', (e) => { if (e.shiftKey || e.key === 'Shift') report(); });
      document.addEventListener('selectionchange', () => { const s = window.getSelection(); if (!s || s.isCollapsed) post('macdictSelection', { text: '' }); });
      window.addEventListener('scroll', () => { const s = window.getSelection(); if (s && !s.isCollapsed) report(); }, { passive: true });
      document.addEventListener('click', (e) => {
        const a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
        if (!a) return;
        const href = a.getAttribute('href') || '';
        if (href.indexOf('x-dictionary:') === 0) {
          e.preventDefault(); e.stopPropagation();
          post('macdictLink', { href: href, title: a.getAttribute('title') || '', text: (a.textContent || '').trim() });
        }
      }, true);
      function posElements() {
        const out = []; const all = document.getElementsByTagName('*');
        for (let i = 0; i < all.length; i++) { if (all[i].hasAttribute('d:pos')) out.push(all[i]); }
        return out;
      }
      if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', reportSenses); else reportSenses();
      window.macdictScrollToPOS = function (i) {
        const el = posElements()[i];
        if (!el) { window.scrollTo(0, 0); reportTop(); return; }
        scrollToEl(el, 18);
      };
      // Studied senses (Self-test). Everything is drawn in one overlay layer appended to the body: a dot with its
      // ring beside each studied sense, and in Self-test a cover over each covered definition. The dictionary's own
      // elements, text and styles are never touched; the layer is redrawn from their positions.
      let study = { testing: false, marks: [] };
      function senseMap() {
        const m = {};
        for (const x of allSenses()) m[x.info.pos + '.' + x.info.n] = x.el;
        return m;
      }
      // What a cover hides: the definition (NOAD, Korean: .df) or the translation (Korean–English: .trg/.trgg,
      // including the translated examples and the sense's 유의어 box, which would give the answer away).
      function coverTargets(s) {
        const all = Array.from(s.querySelectorAll(s.classList.contains('semb') ? '.trg, .trgg, .box' : '.df'));
        return all.filter((e) => !all.some((o) => o !== e && o.contains(e)));
      }
      function studyLayer() {
        let l = document.getElementById('__macdict_study');
        if (!l) {
          l = document.createElement('div'); l.id = '__macdict_study'; l.setAttribute('aria-hidden', 'true');
          l.style.cssText = 'position:absolute;left:0;top:0;width:0;height:0;margin:0;padding:0;border:0;z-index:2147483000;pointer-events:none;';
          document.body.appendChild(l);
        }
        return l;
      }
      const rings = {
        none: '0 0 0 1px rgba(27,27,26,.25)',
        practising: '0 0 0 2px #FBFAF7, 0 0 0 3.5px #CFCAC0',
        got: '0 0 0 2px #FBFAF7, 0 0 0 3.5px #2F7A4F'
      };
      // Line boxes of a block (the 유의어 box): one cover per line, like the inline translations, not one slab.
      function lineRects(el) {
        const disp = getComputedStyle(el).display;
        if (disp.indexOf('inline') === 0) return Array.from(el.getClientRects());
        const r = document.createRange(); r.selectNodeContents(el);
        const rects = Array.from(r.getClientRects()).filter((x) => x.width >= 1 && x.height >= 1).sort((p, q) => p.top - q.top);
        const lines = [];
        for (const x of rects) {
          const last = lines[lines.length - 1];
          if (last && Math.min(last.bottom, x.bottom) - Math.max(last.top, x.top) > Math.min(last.bottom - last.top, x.height) * 0.5) {
            last.left = Math.min(last.left, x.left); last.right = Math.max(last.right, x.right);
            last.top = Math.min(last.top, x.top); last.bottom = Math.max(last.bottom, x.bottom);
          } else {
            lines.push({ left: x.left, right: x.right, top: x.top, bottom: x.bottom });
          }
        }
        return lines.map((x) => ({ left: x.left, top: x.top, width: x.right - x.left, height: x.bottom - x.top }));
      }
      function renderStudy() {
        const l = studyLayer();
        while (l.firstChild) l.removeChild(l.firstChild);
        const levels = study.levels || {};
        const hasLevels = Object.keys(levels).length > 0;
        if (!study.marks.length && !hasLevels) return;
        const o = l.getBoundingClientRect();
        const add = (cls, x, y, w, h, css) => {
          const d = document.createElement('div'); d.className = cls;
          d.style.cssText = 'position:absolute;box-sizing:border-box;left:' + (x - o.left) + 'px;top:' + (y - o.top) + 'px;width:' + w + 'px;height:' + h + 'px;' + css;
          l.appendChild(d); return d;
        };
        const map = senseMap(); const marked = {};
        for (const m of study.marks) marked[m.pos + '.' + m.n] = m;
        if (study.testing) {
          // Senses outside the test fade back (a translucent veil on top; their text is unchanged underneath).
          for (const k in map) {
            if (marked[k]) continue;
            const r = map[k].getBoundingClientRect();
            if (r.height > 0) add('macdict-veil', r.left - 4, r.top, r.width + 8, r.height, 'background:rgba(251,250,247,0.6);');
          }
        }
        // Dots: every sense when the difficulty estimate is shown (its colour), else the studied senses only.
        const keys = hasLevels ? Object.keys(map) : study.marks.map((m) => m.pos + '.' + m.n);
        for (const k of keys) {
          const el = map[k]; if (!el) continue;
          const m = marked[k];
          const br = el.getBoundingClientRect(); if (br.height <= 0) continue;
          // Beside the sense number, or (an unnumbered sense) beside its definition's first line.
          const sn = numberEl(el) || (phraseEl ? Array.from(el.children).find((c) => c.classList && c.classList.contains('sn')) : null);
          const defEl = sn ? null : el.querySelector('.df, .trg, .trgg');
          const lr = (sn && sn.getClientRects()[0]) || (defEl && defEl.getClientRects()[0]) || el.getClientRects()[0] || br;
          const size = 9;
          const dotLeft = Math.max(2, lr.left - 17);
          if (m && study.testing) {
            // The frame encloses the printed number and the dot, so its edge never runs through either.
            const fl = Math.max(0, Math.min(br.left - 10, dotLeft - 7));
            add('macdict-tint', fl, br.top - 4, br.right + 10 - fl, br.height + 8,
                'border-radius:8px;background:rgba(47,74,138,0.035);' + (m.current ? 'box-shadow:0 0 0 1.5px rgba(47,74,138,0.55);' : ''));
            if (m.cover) {
              for (const t of coverTargets(el)) {
                for (const r of lineRects(t)) {
                  if (r.width < 1 || r.height < 1) continue;
                  const c = add('macdict-cover', r.left - 1, r.top - 2, r.width + 2, Math.max(6, r.height + 4),
                                'background:#DAD6CC;border-radius:4px;pointer-events:auto;cursor:pointer;');
                  c.title = 'Covered for Self-test. Click to reveal.';
                  c.addEventListener('mousedown', (e) => { e.preventDefault(); e.stopPropagation(); });
                  c.addEventListener('click', (e) => { e.preventDefault(); e.stopPropagation(); post('macdictReveal', { pos: m.pos, n: m.n }); });
                }
              }
            }
          }
          const lh = Math.min(lr.height, 24);
          const fill = levels[k] || '#E4E0D6';
          const d = add('macdict-dot' + (levels[k] ? ' macdict-level' : ''), dotLeft, lr.top + (lh - size) / 2, size, size,
              'border-radius:50%;background:' + fill + ';box-shadow:' + ((m && rings[m.ring]) || rings.none) + ';');
          if (levels[k]) {
            d.style.pointerEvents = 'auto';
            d.title = 'Difficulty (AI estimate): ' + (study.levelNames && study.levelNames[k] || '');
          }
        }
        // Independent rating dots have no study ring, click handler, or cover.
        if (hasLevels) for (const { target, info } of difficultyExtras()) {
          const color = levels[info.anchor]; if (!color) continue;
          const r = target.getClientRects()[0]; if (!r || r.height <= 0) continue;
          const size = 9;
          const d = add('macdict-dot macdict-level', Math.max(2, r.left - 17), r.top + (Math.min(r.height, 24) - size) / 2,
              size, size, 'border-radius:50%;pointer-events:auto;background:' + color + ';');
          d.dataset.difficultyAnchor = info.anchor;
          d.title = 'Difficulty (AI estimate): ' + (study.levelNames && study.levelNames[info.anchor] || '');
        }
      }
      window.macdictSetStudy = function (s) { study = s || { testing: false, marks: [] }; renderStudy(); };
      window.macdictStudyCounts = function () {
        const l = document.getElementById('__macdict_study');
        const n = (c) => l ? l.getElementsByClassName(c).length : 0;
        return { covers: n('macdict-cover'), dots: n('macdict-dot'), veils: n('macdict-veil'), levels: n('macdict-level') };
      };
      window.macdictScrollToSense = function (pos, n) {
        const el = senseMap()[pos + '.' + n]; if (!el) return;
        const r = el.getBoundingClientRect();
        if (r.top < 40 || r.top > window.innerHeight - 140) { window.scrollTo(0, Math.max(0, r.top + window.scrollY - 90)); snapTop(); }
        renderStudy();
      };
      const hasStudy = () => study.marks.length || (study.levels && Object.keys(study.levels).length);
      window.addEventListener('resize', () => { if (hasStudy()) renderStudy(); if (phraseEl) renderPhrase(); });
      if (window.ResizeObserver) new ResizeObserver(() => { if (hasStudy()) renderStudy(); if (phraseEl) renderPhrase(); }).observe(document.body);
      // Used by the headless snapshot step to show the selection bar.
      window.macdictSelectText = function (needle) {
        const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
        let n;
        while ((n = walker.nextNode())) {
          const i = n.data.indexOf(needle);
          if (i >= 0) {
            const r = document.createRange(); r.setStart(n, i); r.setEnd(n, i + needle.length);
            const s = window.getSelection(); s.removeAllRanges(); s.addRange(r);
            snapToWords();
            const b = s.getRangeAt(0).getBoundingClientRect();
            if (b.top > window.innerHeight - 80) window.scrollTo(0, window.scrollY + b.top - 160);
            report(); return true;
          }
        }
        return false;
      };
      // Compare mode: an outline round each Korean–English sense a refined sense maps from (its own overlay layer; the
      // entry's elements, text and styles are not touched), and a click on a sense reports it so the refined column follows.
      let cmp = { on: false, keys: [] };
      function compareLayer() {
        let l = document.getElementById('__macdict_compare');
        if (!l) {
          l = document.createElement('div'); l.id = '__macdict_compare'; l.setAttribute('aria-hidden', 'true');
          l.style.cssText = 'position:absolute;left:0;top:0;width:0;height:0;margin:0;padding:0;border:0;z-index:2147482500;pointer-events:none;';
          document.body.appendChild(l);
        }
        return l;
      }
      function renderCompare() {
        const l = compareLayer();
        while (l.firstChild) l.removeChild(l.firstChild);
        if (!cmp.on) return;
        const map = senseMap(); const o = l.getBoundingClientRect();
        for (const k of cmp.keys) {
          const el = map[k]; if (!el) continue;
          const r = el.getBoundingClientRect(); if (r.height <= 0) continue;
          const d = document.createElement('div'); d.className = 'macdict-compare-outline';
          d.style.cssText = 'position:absolute;box-sizing:border-box;left:' + (r.left - o.left - 8) + 'px;top:' + (r.top - o.top - 5) + 'px;width:' +
            (r.width + 16) + 'px;height:' + (r.height + 10) + 'px;border:2px solid #2F4A8A;border-radius:9px;background:rgba(47,74,138,0.05);';
          l.appendChild(d);
        }
      }
      window.macdictCompareSet = function (on, keys, scroll) {
        cmp = { on: !!on, keys: keys || [] };
        if (cmp.on && scroll && cmp.keys.length) {
          const el = senseMap()[cmp.keys[0]];
          if (el) {
            const r = el.getBoundingClientRect();
            if (r.top < 60 || r.bottom > window.innerHeight - 40) window.scrollTo(0, Math.max(0, r.top + window.scrollY - 110));
          }
        }
        renderCompare();
        // The outlined senses' own HTML (read, never changed), for the learning view's one-sense pane.
        if (cmp.on) {
          const map = senseMap(); const info = {};
          for (const x of allSenses()) info[x.info.pos + '.' + x.info.n] = x.info;
          post('macdictCompareHTML', { items: cmp.keys.filter((k) => map[k]).map((k) => ({ key: k, label: (info[k] && info[k].label) || '', html: map[k].outerHTML })) });
        }
      };
      window.macdictCompareCounts = function () {
        const l = document.getElementById('__macdict_compare');
        return { outlines: l ? l.getElementsByClassName('macdict-compare-outline').length : 0, senses: allSenses().length };
      };
      // Snapshot step: click a sense the way the owner would (Compare reports it through macdictCompareClick).
      window.macdictClickSense = function (pos, n) {
        const el = senseMap()[pos + '.' + n]; if (!el) return false;
        const t = el.querySelector('.df, .trgg, .trg') || el;
        t.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true }));
        return true;
      };
      window.macdictSenseList = function () { return allSenses().map((x) => x.info); };
      window.addEventListener('resize', () => { if (cmp.on) renderCompare(); });
      if (window.ResizeObserver) new ResizeObserver(() => { if (cmp.on) renderCompare(); }).observe(document.body);
      document.addEventListener('click', (e) => {
        if (!cmp.on) return;
        if (e.target && e.target.closest && e.target.closest('a[href]')) return;
        const sel = window.getSelection(); if (sel && !sel.isCollapsed) return;
        const info = senseOf(e.target);
        if (info) post('macdictCompareClick', { pos: info.pos, n: info.n });
      });
    })();
    """#
}

/// What the entry reports about its senses (read live; never stored).
struct EntrySenseReport {
    var senses: [EntrySense]
    var pronunciation: String
    /// Phrase blocks ("Phrasal verbs", 24) for the long-entry outline.
    var blocks: [(title: String, count: Int)] = []
    /// Senses of the whole entry (a phrase view reports its own senses, and this for "18 senses above").
    var hostSenseCount: Int = 0
    var phraseScoped = false
    /// Display-only NOAD meanings. Never create study anchors, feedback, or cards for these.
    var difficultyItems: [DifficultyItem] = []
}

/// Compare mode: which senses of the entry on screen to outline (keys "pos.n"), and whether to scroll to the first.
/// `token` makes a repeated click on the same sense scroll again.
struct CompareOutline: Equatable {
    var keys: [String] = []
    var scroll = false
    var token = 0

    var js: String { "true, [\(keys.map { "\"\($0)\"" }.joined(separator: ","))], \(scroll)" }
}

struct WebCommand: Equatable {
    var id: Int
    var js: String
}

/// What the entry draws for studied senses: a dot with its ring for each, and in Self-test the covers.
struct StudyOverlay: Equatable {
    struct Mark: Equatable {
        var pos: Int
        var n: Int
        /// StudyRing raw value: "none", "practising", "got".
        var ring: String
        var cover: Bool
        var current: Bool
    }
    var testing = false
    var marks: [Mark] = []
    /// Difficulty dots (AI estimate): "pos.n" or a display-only anchor → CSS colour, and its label for the tooltip. Empty = no dots shown.
    var levels: [String: String] = [:]
    var levelNames: [String: String] = [:]

    var current: Mark? { marks.first(where: \.current) }
    var currentKey: String? { current.map { "\($0.pos).\($0.n)" } }

    static func == (a: StudyOverlay, b: StudyOverlay) -> Bool { a.testing == b.testing && a.marks == b.marks && a.levels == b.levels }

    var json: String {
        let list = marks.map { "{\"pos\":\($0.pos),\"n\":\($0.n),\"ring\":\"\($0.ring)\",\"cover\":\($0.cover),\"current\":\($0.current)}" }
        let lv = levels.keys.sorted().map { "\"\($0)\":\"\(levels[$0]!)\"" }.joined(separator: ",")
        let names = levelNames.keys.sorted().map { "\"\($0)\":\"\(levelNames[$0]!)\"" }.joined(separator: ",")
        return "{\"testing\":\(testing),\"marks\":[\(list.joined(separator: ","))],\"levels\":{\(lv)},\"levelNames\":{\(names)}}"
    }
}
