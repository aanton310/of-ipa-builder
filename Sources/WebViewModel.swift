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
    static let homeURL = URL(string: "https://onlyfans.com")!

    weak var webView: WKWebView?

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

    func goBack() {
        webView?.goBack()
    }

    func goForward() {
        webView?.goForward()
    }

    func reload() {
        loadErrorMessage = nil
        if webView?.url == nil {
            webView?.load(URLRequest(url: Self.homeURL))
        } else {
            webView?.reload()
        }
    }

    func goHome() {
        loadErrorMessage = nil
        webView?.load(URLRequest(url: Self.homeURL))
    }

    func navigate(toPath path: String) {
        loadErrorMessage = nil
        guard let url = URL(string: "https://onlyfans.com\(path)") else { return }
        webView?.load(URLRequest(url: url))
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
            WKWebsiteDataTypeOfflineWebApplicationCache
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
