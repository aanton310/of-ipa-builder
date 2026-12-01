import SwiftUI
import UIKit
import WebKit

struct WebView: UIViewRepresentable {
    @ObservedObject var model: WebViewModel

    func makeUIView(context: Context) -> WKWebView {
        let userContentController = WKUserContentController()
        userContentController.add(
            WeakScriptMessageHandler(delegate: context.coordinator),
            name: "themeColor"
        )
        userContentController.addUserScript(
            WKUserScript(
                source: Self.themeAndViewportScript,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
        )

        let config = WKWebViewConfiguration()
        config.userContentController = userContentController
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.websiteDataStore = .default()
        config.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator

        let refreshControl = UIRefreshControl()
        refreshControl.tintColor = UIColor(red: 0.0, green: 175.0 / 255.0, blue: 240.0 / 255.0, alpha: 1.0)
        refreshControl.addTarget(
            context.coordinator,
            action: #selector(Coordinator.handleRefresh(_:)),
            for: .valueChanged
        )
        webView.scrollView.refreshControl = refreshControl

        context.coordinator.bind(webView: webView, model: model)
        DispatchQueue.main.async {
            model.webView = webView
        }

        webView.load(URLRequest(url: WebViewModel.homeURL))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    private static let themeAndViewportScript = """
    (function() {
        function ensureViewport() {
            var meta = document.querySelector('meta[name="viewport"]');
            if (!meta) {
                meta = document.createElement('meta');
                meta.name = 'viewport';
                document.head && document.head.appendChild(meta);
            }
            if (meta && !meta.content.includes('width=device-width')) {
                meta.content = 'width=device-width, initial-scale=1.0, maximum-scale=5.0';
            }
        }

        function reportTheme() {
            if (!document.body || !window.webkit || !window.webkit.messageHandlers || !window.webkit.messageHandlers.themeColor) {
                return;
            }
            var bg = getComputedStyle(document.body).backgroundColor;
            if (!bg || bg === 'rgba(0, 0, 0, 0)' || bg === 'transparent') {
                bg = getComputedStyle(document.documentElement).backgroundColor;
            }
            if (bg && bg !== 'rgba(0, 0, 0, 0)' && bg !== 'transparent') {
                window.webkit.messageHandlers.themeColor.postMessage(bg);
            }
        }

        ensureViewport();
        reportTheme();
        window.addEventListener('load', reportTheme);

        if (typeof MutationObserver !== 'undefined') {
            var themeTimer = null;
            var scheduleThemeReport = function() {
                clearTimeout(themeTimer);
                themeTimer = setTimeout(reportTheme, 100);
            };
            var observer = new MutationObserver(scheduleThemeReport);
            if (document.documentElement) {
                observer.observe(document.documentElement, { attributes: true, attributeFilter: ['class', 'style', 'data-theme'] });
            }
            if (document.body) {
                observer.observe(document.body, { attributes: true, attributeFilter: ['class', 'style', 'data-theme'] });
            }
        }
    })();
    """

    final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
        weak var delegate: WKScriptMessageHandler?

        init(delegate: WKScriptMessageHandler) {
            self.delegate = delegate
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            delegate?.userContentController(userContentController, didReceive: message)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate {
        weak var webView: WKWebView?
        private weak var model: WebViewModel?
        private var observations: [NSKeyValueObservation] = []
        private var downloadDestinations: [ObjectIdentifier: URL] = [:]

        init(model: WebViewModel) {
            self.model = model
        }

        deinit {
            observations.forEach { $0.invalidate() }
        }

        func bind(webView: WKWebView, model: WebViewModel) {
            self.webView = webView
            self.model = model
            observations.forEach { $0.invalidate() }

            observations = [
                webView.observe(\.estimatedProgress, options: [.new]) { [weak model] view, _ in
                    Task { @MainActor in
                        model?.progress = view.estimatedProgress
                    }
                },
                webView.observe(\.isLoading, options: [.new]) { [weak model] view, _ in
                    Task { @MainActor in
                        model?.isLoading = view.isLoading
                    }
                },
                webView.observe(\.canGoBack, options: [.new]) { [weak model] view, _ in
                    Task { @MainActor in
                        model?.canGoBack = view.canGoBack
                    }
                },
                webView.observe(\.canGoForward, options: [.new]) { [weak model] view, _ in
                    Task { @MainActor in
                        model?.canGoForward = view.canGoForward
                    }
                },
                webView.observe(\.url, options: [.new]) { [weak model] view, _ in
                    Task { @MainActor in
                        model?.currentURL = view.url
                    }
                },
                webView.observe(\.title, options: [.new]) { [weak model] view, _ in
                    Task { @MainActor in
                        if let title = view.title, !title.isEmpty {
                            model?.pageTitle = title
                        }
                    }
                }
            ]
        }

        @objc func handleRefresh(_ sender: UIRefreshControl) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Task { @MainActor in
                model?.loadErrorMessage = nil
            }
            webView?.reload()
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "themeColor", let rawColor = message.body as? String else {
                return
            }
            guard let (color, isDark) = Self.parseCSSColor(rawColor) else {
                return
            }
            Task { @MainActor in
                model?.backgroundColor = color
                model?.isDarkTheme = isDark
            }
        }

        private static func parseCSSColor(_ css: String) -> (Color, Bool)? {
            let trimmed = css.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let openIdx = trimmed.firstIndex(of: "("),
                  let closeIdx = trimmed.lastIndex(of: ")"),
                  openIdx < closeIdx else {
                return nil
            }
            let inner = trimmed[trimmed.index(after: openIdx)..<closeIdx]
            let parts = inner
                .split(separator: ",")
                .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard parts.count >= 3 else {
                return nil
            }
            if parts.count >= 4, parts[3] <= 0.01 {
                return nil
            }

            let r = min(max(parts[0] / 255.0, 0), 1)
            let g = min(max(parts[1] / 255.0, 0), 1)
            let b = min(max(parts[2] / 255.0, 0), 1)
            let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
            return (Color(red: r, green: g, blue: b), luminance < 0.5)
        }

        // MARK: - WKNavigationDelegate

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            guard webView == self.webView else { return }
            Task { @MainActor in
                model?.loadErrorMessage = nil
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.scrollView.refreshControl?.endRefreshing()
            guard webView == self.webView else { return }
            Task { @MainActor in
                model?.loadErrorMessage = nil
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            webView.scrollView.refreshControl?.endRefreshing()
            handleNavigationError(error, for: webView)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            webView.scrollView.refreshControl?.endRefreshing()
            handleNavigationError(error, for: webView)
        }

        private func handleNavigationError(_ error: Error, for webView: WKWebView) {
            guard webView == self.webView else { return }
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                return
            }
            if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 {
                return
            }
            Task { @MainActor in
                model?.loadErrorMessage = error.localizedDescription
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let targetURL = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            let scheme = targetURL.scheme?.lowercased() ?? ""
            if scheme != "http" && scheme != "https" && scheme != "about" && scheme != "blob" && scheme != "data" {
                UIApplication.shared.open(targetURL)
                decisionHandler(.cancel)
                return
            }

            if navigationAction.shouldPerformDownload {
                decisionHandler(.download)
                return
            }

            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
        ) {
            if !navigationResponse.canShowMIMEType {
                decisionHandler(.download)
                return
            }
            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            navigationAction: WKNavigationAction,
            didBecome download: WKDownload
        ) {
            download.delegate = self
        }

        func webView(
            _ webView: WKWebView,
            navigationResponse: WKNavigationResponse,
            didBecome download: WKDownload
        ) {
            download.delegate = self
        }

        // MARK: - WKDownloadDelegate

        func download(
            _ download: WKDownload,
            decideDestinationUsing response: URLResponse,
            suggestedFilename: String,
            completionHandler: @escaping (URL?) -> Void
        ) {
            let safeName = suggestedFilename.isEmpty ? "archivo" : suggestedFilename
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathComponent(safeName)
            try? FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            downloadDestinations[ObjectIdentifier(download)] = destination
            completionHandler(destination)
        }

        func downloadDidFinish(_ download: WKDownload) {
            let key = ObjectIdentifier(download)
            guard let fileURL = downloadDestinations.removeValue(forKey: key) else { return }
            Task { @MainActor in
                model?.shareItem = ShareableFileItem(url: fileURL)
            }
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            downloadDestinations.removeValue(forKey: ObjectIdentifier(download))
        }

        // MARK: - WKUIDelegate (Popups & Dialogs)

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                if navigationAction.navigationType == .linkActivated,
                   let host = navigationAction.request.url?.host?.lowercased(),
                   host.hasSuffix("onlyfans.com") {
                    webView.load(navigationAction.request)
                    return nil
                }

                let popup = WKWebView(frame: .zero, configuration: configuration)
                popup.allowsBackForwardNavigationGestures = true
                popup.navigationDelegate = self
                popup.uiDelegate = self
                Task { @MainActor in
                    model?.popupItem = PopupWebViewItem(webView: popup)
                }
                return popup
            }
            return nil
        }

        func webViewDidClose(_ webView: WKWebView) {
            Task { @MainActor in
                if model?.popupItem?.webView == webView {
                    model?.popupItem = nil
                }
            }
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping () -> Void
        ) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
                completionHandler()
            })
            presentAlert(alert, onUnavailable: completionHandler)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (Bool) -> Void
        ) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in
                completionHandler(false)
            })
            alert.addAction(UIAlertAction(title: "Aceptar", style: .default) { _ in
                completionHandler(true)
            })
            presentAlert(alert) {
                completionHandler(false)
            }
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptTextInputPanelWithPrompt prompt: String,
            defaultText: String?,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (String?) -> Void
        ) {
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.addTextField { textField in
                textField.text = defaultText
            }
            alert.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in
                completionHandler(nil)
            })
            alert.addAction(UIAlertAction(title: "Aceptar", style: .default) { _ in
                completionHandler(alert.textFields?.first?.text)
            })
            presentAlert(alert) {
                completionHandler(nil)
            }
        }

        private func presentAlert(_ alert: UIAlertController, onUnavailable: () -> Void) {
            let keyWindow = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first(where: \.isKeyWindow)
            guard var topController = keyWindow?.rootViewController else {
                onUnavailable()
                return
            }
            while let presented = topController.presentedViewController {
                topController = presented
            }
            topController.present(alert, animated: true)
        }
    }
}

struct PopupWebViewSheet: View {
    let item: PopupWebViewItem
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            PopupWebViewRepresentable(webView: item.webView)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(item.webView.url?.host ?? "Ventana")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cerrar") {
                            onClose()
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        if let url = item.webView.url {
                            Button {
                                UIApplication.shared.open(url)
                            } label: {
                                Image(systemName: "safari")
                            }
                        }
                    }
                }
        }
    }
}

private struct PopupWebViewRepresentable: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
