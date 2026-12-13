import Combine
import Foundation
import SwiftUI
import UIKit
import WebKit

struct PopupWebViewItem: Identifiable {
    let id = UUID()
    let webView: WKWebView
}

struct ShareableFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

@MainActor
final class WebViewModel: ObservableObject {
    static let homeURL = URL(string: "https://onlyfans.com/")!

    weak var webView: WKWebView?
    var pendingLaunchURL: URL?

    @Published var isLoading = false
    @Published var progress: Double = 0
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var currentURL: URL? = WebViewModel.homeURL
    @Published var pageTitle: String = "OnlyFans"
    @Published var loadErrorMessage: String?
    @Published var backgroundColor: Color = Color(.systemBackground)
    @Published var isDarkTheme = false
    @Published var popupItem: PopupWebViewItem?
    @Published var shareItem: ShareableFileItem?

    @Published var detectedVideoURL: URL?
    @Published var detectedImageURLs: [URL] = []

    @Published var clipboardLinkOfferAvailable = false
    @Published var clipboardNoticeMessage: String?
    private var lastOfferedPasteboardChangeCount: Int?

    func goBack() {
        webView?.goBack()
    }

    func goForward() {
        webView?.goForward()
    }

    func reload() {
        loadErrorMessage = nil
        let target = webView?.url ?? Self.homeURL
        webView?.load(URLRequest(url: target, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
    }

    func goHome() {
        loadErrorMessage = nil
        webView?.load(URLRequest(url: Self.homeURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
    }

    func navigate(toPath path: String) {
        loadErrorMessage = nil
        guard let url = URL(string: "https://onlyfans.com\(path)") else { return }
        webView?.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
    }

    func loadURL(_ url: URL) {
        loadErrorMessage = nil
        if let webView {
            webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
        } else {
            pendingLaunchURL = url
        }
    }

    func openIncomingURL(_ incoming: URL) {
        guard let resolved = Self.resolveIncomingURL(incoming) else { return }
        loadURL(resolved)
    }

    func scanVisibleMedia() {
        webView?.evaluateJavaScript("window.__ofScanMedia && window.__ofScanMedia();")
    }

    func checkClipboardForURLPattern() {
        let pb = UIPasteboard.general
        let currentCount = pb.changeCount
        guard currentCount != lastOfferedPasteboardChangeCount else { return }

        if #available(iOS 16.0, *) {
            pb.detectPatterns(for: [.probableWebURL]) { [weak self] result in
                guard let self else { return }
                Task { @MainActor in
                    if case .success(let patterns) = result, patterns.contains(.probableWebURL) {
                        self.lastOfferedPasteboardChangeCount = currentCount
                        withAnimation(.snappy) {
                            self.clipboardLinkOfferAvailable = true
                        }
                    }
                }
            }
        }
    }

    func dismissClipboardOffer() {
        withAnimation(.snappy) {
            clipboardLinkOfferAvailable = false
        }
    }

    func openClipboardOnlyFansURL() {
        withAnimation(.snappy) {
            clipboardLinkOfferAvailable = false
        }
        let pb = UIPasteboard.general
        if let url = pb.url, let resolved = Self.resolveClipboardOnlyFansURL(url) {
            loadURL(resolved)
            return
        }
        if let raw = pb.string?.trimmingCharacters(in: .whitespacesAndNewlines),
           let candidate = URL(string: raw),
           let resolved = Self.resolveClipboardOnlyFansURL(candidate) {
            loadURL(resolved)
            return
        }
        clipboardNoticeMessage = "El enlace copiado no pertenece a onlyfans.com"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            self.clipboardNoticeMessage = nil
        }
    }

    static func resolveClipboardOnlyFansURL(_ url: URL) -> URL? {
        if let scheme = url.scheme?.lowercased(), (scheme == "onlyfans" || scheme == "ofclient") {
            return resolveIncomingURL(url)
        }
        if let host = url.host?.lowercased(),
           (host == "onlyfans.com" || host.hasSuffix(".onlyfans.com")) {
            return url
        }
        return nil
    }

    static func resolveIncomingURL(_ incoming: URL) -> URL? {
        let scheme = incoming.scheme?.lowercased() ?? ""
        if scheme == "http" || scheme == "https" {
            return incoming
        }
        guard scheme == "onlyfans" || scheme == "ofclient" else {
            return nil
        }

        if let comps = URLComponents(url: incoming, resolvingAgainstBaseURL: false),
           let queryURL = comps.queryItems?.first(where: { $0.name == "url" || $0.name == "u" })?.value,
           let parsed = URL(string: queryURL),
           parsed.scheme?.hasPrefix("http") == true {
            return parsed
        }

        let raw = incoming.absoluteString
        let prefix = "\(scheme)://"
        if raw.lowercased().hasPrefix(prefix) {
            let remainder = String(raw.dropFirst(prefix.count))
            if remainder.lowercased().hasPrefix("http://") || remainder.lowercased().hasPrefix("https://"),
               let direct = URL(string: remainder) {
                return direct
            }
            if remainder.lowercased().hasPrefix("open/") {
                let tail = String(remainder.dropFirst("open/".count))
                if let direct = URL(string: tail), direct.scheme?.hasPrefix("http") == true {
                    return direct
                }
            }
            if remainder.lowercased().hasPrefix("onlyfans.com") || remainder.lowercased().hasPrefix("www.onlyfans.com") {
                return URL(string: "https://\(remainder)")
            }
            let cleanedPath = remainder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !cleanedPath.isEmpty {
                return URL(string: "https://onlyfans.com/\(cleanedPath)")
            }
        }
        return homeURL
    }

    func scrollToTop() {
        guard let scrollView = webView?.scrollView else { return }
        let topOffset = CGPoint(x: 0, y: -scrollView.adjustedContentInset.top)
        scrollView.setContentOffset(topOffset, animated: true)
    }

    func clearCacheOnly(completion: @escaping () -> Void) {
        let cacheTypes: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeOfflineWebApplicationCache,
            WKWebsiteDataTypeServiceWorkerRegistrations
        ]
        WKWebsiteDataStore.default().removeData(ofTypes: cacheTypes, modifiedSince: .distantPast) {
            DispatchQueue.main.async {
                self.reload()
                completion()
            }
        }
    }

    func clearAllWebsiteData(completion: @escaping () -> Void) {
        let allTypes = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(ofTypes: allTypes, modifiedSince: .distantPast) {
            DispatchQueue.main.async {
                self.goHome()
                completion()
            }
        }
    }
}
