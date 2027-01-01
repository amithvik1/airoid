// Add-ons, off until switched on in Settings: Google Messages and WhatsApp as their own web apps. Each is paired with the phone by its own QR code;
// nothing of theirs passes through Airoid.
import SwiftUI
import WebKit

enum ChatSite: String, CaseIterable {
    case google, whatsapp

    var key: String { "addon." + rawValue }  // whether its owner switched it on
    var title: String { self == .google ? "Google Messages" : "WhatsApp" }
    var url: URL { URL(string: self == .google ? "https://messages.google.com/web" : "https://web.whatsapp.com")! }
}

struct WebChat: NSViewRepresentable {
    let site: ChatSite

    func makeNSView(context: Context) -> WKWebView { Pages.shared.view(site) }
    func updateNSView(_ view: WKWebView, context: Context) {}
}

extension WebChat {
    /// Switched off, its page stops running. The sign-in is kept for next time.
    @MainActor static func close(_ site: ChatSite) { Pages.shared.close(site) }
}

/// One page for each site, kept while Airoid runs so that switching away does not reload it.
@MainActor
private final class Pages: NSObject, WKNavigationDelegate, WKUIDelegate {
    static let shared = Pages()
    private var views: [ChatSite: WKWebView] = [:]

    func close(_ site: ChatSite) {
        views.removeValue(forKey: site)?.load(URLRequest(url: URL(string: "about:blank")!))
    }

    func view(_ site: ChatSite) -> WKWebView {
        if let view = views[site] { return view }
        let setup = WKWebViewConfiguration()
        setup.applicationNameForUserAgent = "Version/26.0 Safari/605.1.15"  // WhatsApp turns unnamed browsers away
        let view = WKWebView(frame: .zero, configuration: setup)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.pageZoom = 0.85  // the window is narrow for a two-column chat
        view.load(URLRequest(url: site.url))
        views[site] = view
        return view
    }

    // Links in a chat go to the Mac's browser.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard action.navigationType == .linkActivated, let url = action.request.url, url.host() != webView.url?.host() else { return .allow }
        open(url)
        return .cancel
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { open(url) }
        return nil
    }

    /// A message can hold any kind of link: only web ones are followed.
    private func open(_ url: URL) {
        if url.scheme == "https" || url.scheme == "http" { NSWorkspace.shared.open(url) }
    }

    // Attaching a file. shortcut: saving a received file is not handled yet; add a download delegate if asked.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        return panel.runModal() == .OK ? panel.urls : nil
    }
}
