import AppKit
import MacDictKit
import SwiftUI
import WebKit

/// One isolated page per query. Naver may start loading before its tab opens.
@MainActor
final class OnlineLookup: NSObject, ObservableObject, WKNavigationDelegate {
    // Keep consent choices in memory until quit, isolated by publisher.
    private static let oxfordData = WKWebsiteDataStore.nonPersistent()
    private static let collinsData = WKWebsiteDataStore.nonPersistent()
    let source: OnlineDictionary
    let query: String
    let web: WKWebView
    @Published private(set) var busy = true
    @Published private(set) var error: String?
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var currentURL: URL?
    private var resolving: Task<Void, Never>?
    private var findFirst = true
    private var observations: [NSKeyValueObservation] = []

    // Naver's dictionary uses fragment navigation. A hash change may never call didFinish.
    private func updateLocation() {
        currentURL = web.url ?? currentURL
        canGoBack = web.canGoBack
        canGoForward = web.canGoForward
        if let url = web.url, source.isEntry(url: url), !web.isLoading {
            busy = false
            findFirst = false
        }
    }

    init(_ source: OnlineDictionary, query: String) {
        self.source = source
        self.query = query
        // No entry bridge, local file access, user scripts or persistent browsing data.
        let config = WKWebViewConfiguration()
        switch source {
        case .oxford: config.websiteDataStore = Self.oxfordData
        case .collins: config.websiteDataStore = Self.collinsData
        default: config.websiteDataStore = .nonPersistent()
        }
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        web = WKWebView(frame: .zero, configuration: config)
        super.init()
        web.navigationDelegate = self
        web.allowsBackForwardNavigationGestures = true
        func track<Value>(_ key: KeyPath<WKWebView, Value>) -> NSKeyValueObservation {
            web.observe(key, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.updateLocation() }
            }
        }
        observations = [track(\.url), track(\.isLoading), track(\.canGoBack), track(\.canGoForward)]
        restart()
    }

    func restart() {
        resolving?.cancel()
        error = nil
        busy = true
        findFirst = source.firstEntryJavaScript != nil
        guard let url = source.searchURL(for: query), source.permits(url: url) else {
            fail("This search could not be opened.")
            return
        }
        currentURL = url
        web.load(URLRequest(url: url, timeoutInterval: 25))
    }

    func close() {
        resolving?.cancel()
        observations.removeAll()
        web.navigationDelegate = nil
        web.stopLoading()
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        // A subframe cannot invoke a native URL handler or navigate the top-level reading view.
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        if action.targetFrame?.isMainFrame == false {
            decisionHandler(["https", "about", "data", "blob"].contains(url.scheme?.lowercased() ?? "") ? .allow : .cancel)
            return
        }
        guard source.permits(url: url), !action.shouldPerformDownload else {
            decisionHandler(.cancel)
            return
        }
        if action.navigationType == .linkActivated || action.navigationType == .backForward {
            resolving?.cancel()
            findFirst = false
        }
        if action.targetFrame == nil {
            decisionHandler(.cancel)
            if action.navigationType == .linkActivated { webView.load(action.request) }
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        error = nil
        busy = true
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // An ad request can keep the load event pending long after the definition is readable.
        guard source != .naver, let page = web.url, source.isEntry(url: page) else { return }
        resolving?.cancel()
        resolving = Task { [weak self] in
            for _ in 0..<60 {
                guard !Task.isCancelled, let self, self.busy, self.web.url == page else { return }
                let js = self.source.entryReadyJavaScript
                let ready = try? await self.web.evaluateJavaScript(js) as? Bool
                guard !Task.isCancelled, self.web.url == page else { return }
                if ready == true {
                    self.updateLocation()
                    self.busy = false
                    return
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        updateLocation()
        guard findFirst, let page = web.url, source.isSearchPage(page), let script = source.firstEntryJavaScript else {
            busy = false
            return
        }
        // Some search results arrive after document load. Never execute selector code on an entry page.
        resolving?.cancel()
        resolving = Task { [weak self] in
            for _ in 0..<16 {
                guard !Task.isCancelled, let self, self.web.url == page else { return }
                let value = try? await self.web.evaluateJavaScript(script)
                guard !Task.isCancelled, self.web.url == page else { return }
                if let href = value as? String, let entry = URL(string: href),
                   self.source.isEntry(url: entry), self.source.permits(url: entry) {
                    self.findFirst = false
                    self.web.load(URLRequest(url: entry, timeoutInterval: 25))
                    return
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
            guard !Task.isCancelled, let self, self.web.url == page else { return }
            if self.source.isUnifiedSearchPage(page), let url = self.source.fallbackURL(for: self.query),
               self.source.permits(url: url), url != page {
                self.web.load(URLRequest(url: url, timeoutInterval: 25))
            } else {
                self.findFirst = false
                self.busy = false
            }
        }
    }

    private func fail(_ message: String) {
        busy = false
        resolving?.cancel()
        error = message
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { fail(error.localizedDescription) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { fail(error.localizedDescription) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        fail("The page stopped responding.")
    }
}

struct DictionarySourceBar: View {
    let query: String
    let session: OnlineLookup?
    let select: (OnlineDictionary?) -> Void

    var body: some View {
        HStack(spacing: 8) {
            sourceButton(nil).fixedSize()
            ForEach(OnlineDictionary.allCases) { sourceButton($0).fixedSize() }
            if let session { OnlineControls(session: session) }
            else { Spacer(minLength: 0) }
        }
        .padding(.horizontal, 22)
        .frame(height: 31)
        .background(Theme.paper)
    }

    private func sourceButton(_ source: OnlineDictionary?) -> some View {
        let selected = session?.source == source
        let title = source?.title ?? "Local"
        return Button {
            guard !selected else { return }
            select(source)
        } label: {
            Text(title).font(Theme.sans(13, selected ? .semibold : .regular))
                .foregroundStyle(selected ? Theme.accent : Theme.body2)
                .padding(.horizontal, 7).frame(height: 30)
                .contentShape(Rectangle())
                .overlay(alignment: .bottom) {
                    if selected { Rectangle().fill(Theme.accent).frame(height: 2) }
                }
        }
        .buttonStyle(.plain)
        .disabled(source != nil && query.isEmpty)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(source == nil ? "Return to local dictionaries" :
                query.isEmpty ? "Look up a word first" : "Look up “\(query)” on \(title)")
    }
}

private struct OnlineControls: View {
    @ObservedObject var session: OnlineLookup

    var body: some View {
        HStack(spacing: 14) {
            Spacer(minLength: 12)
            if session.busy { ProgressView().controlSize(.small) }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    Text(session.query).font(Theme.sans(13, .medium))
                    if let host = session.currentURL?.host {
                        Text(host).font(Theme.sans(12)).foregroundStyle(Theme.muted)
                    }
                }.fixedSize()
                Text(session.query).lineLimit(1).font(Theme.sans(13, .medium)).help(session.query)
            }
            Button { session.web.goBack() } label: { Image(systemName: "chevron.left") }
                .disabled(!session.canGoBack).help("Previous web page")
            Button { session.web.goForward() } label: { Image(systemName: "chevron.right") }
                .disabled(!session.canGoForward).help("Next web page")
            Button { session.restart() } label: { Image(systemName: "arrow.clockwise") }.help("Look up again")
            Button {
                if let url = session.web.url ?? session.currentURL, session.source.permits(url: url) {
                    NSWorkspace.shared.open(url)
                }
            } label: { Image(systemName: "arrow.up.right.square") }.help("Open in browser")
        }
        .buttonStyle(.plain)
    }
}

struct OnlineDictionaryPane: View {
    @ObservedObject var session: OnlineLookup
    var body: some View {
        OnlineWebView(web: session.web)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if let error = session.error {
                    VStack(spacing: 12) {
                        Text("Couldn’t open \(session.source.title)").font(Theme.serif(19, .semibold))
                        Text(error).font(Theme.sans(14)).foregroundStyle(Theme.muted)
                        Button("Try again") { session.restart() }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.paper)
                }
            }
    }
}

private struct OnlineWebView: NSViewRepresentable {
    let web: WKWebView
    func makeNSView(context: Context) -> WKWebView { web }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
    // ReaderModel closes discarded pages. A preloaded Naver page can be reattached.
}
