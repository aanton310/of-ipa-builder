import SwiftUI
import UIKit
import WebKit

struct WebView: UIViewRepresentable {
    @ObservedObject var model: WebViewModel
    @ObservedObject var downloadManager: MediaDownloadManager

    func makeUIView(context: Context) -> WKWebView {
        let userContentController = WKUserContentController()
        userContentController.add(
            WeakScriptMessageHandler(delegate: context.coordinator),
            name: "themeColor"
        )
        userContentController.add(
            WeakScriptMessageHandler(delegate: context.coordinator),
            name: "mediaDetected"
        )
        userContentController.addUserScript(
            WKUserScript(
                source: Self.networkHookScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )
        userContentController.addUserScript(
            WKUserScript(
                source: Self.themeAndMediaScript,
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
        webView.scrollView.alwaysBounceVertical = true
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

        context.coordinator.bind(webView: webView, model: model, downloadManager: downloadManager)
        DispatchQueue.main.async {
            model.webView = webView
        }

        let initialURL = model.pendingLaunchURL ?? WebViewModel.homeURL
        model.pendingLaunchURL = nil

        // Purge stale HTTP/disk/ServiceWorker caches without touching session cookies or localStorage.
        let cacheTypes: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeOfflineWebApplicationCache,
            WKWebsiteDataTypeServiceWorkerRegistrations
        ]
        WKWebsiteDataStore.default().removeData(ofTypes: cacheTypes, modifiedSince: .distantPast) {
            let request = URLRequest(
                url: initialURL,
                cachePolicy: .reloadIgnoringLocalCacheData,
                timeoutInterval: 30
            )
            webView.load(request)
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model, downloadManager: downloadManager)
    }

    // Intercepts HLS (.m3u8) and direct MP4 network URLs before the web player turns them into blob: URLs.
    private static let networkHookScript = """
    (function() {
        if (window.__ofNetHooked) return;
        window.__ofNetHooked = true;
        window.__ofLastNetworkVideo = window.__ofLastNetworkVideo || null;

        function maybeCaptureMediaURL(raw) {
            if (!raw || typeof raw !== 'string') return;
            if (raw.indexOf('blob:') === 0 || raw.indexOf('data:') === 0) return;
            var lower = raw.toLowerCase();
            if (lower.indexOf('.m3u8') !== -1 || lower.indexOf('.mp4') !== -1 || lower.indexOf('videoplayback') !== -1) {
                try {
                    var resolved = new URL(raw, window.location.href).href;
                    window.__ofLastNetworkVideo = resolved;
                    if (window.__ofScanMedia) window.__ofScanMedia();
                } catch (e) {}
            }
        }

        if (window.fetch) {
            var origFetch = window.fetch;
            window.fetch = function(input) {
                try {
                    var u = typeof input === 'string' ? input : (input && input.url);
                    maybeCaptureMediaURL(u);
                } catch (e) {}
                return origFetch.apply(this, arguments);
            };
        }

        if (window.XMLHttpRequest && XMLHttpRequest.prototype.open) {
            var origOpen = XMLHttpRequest.prototype.open;
            XMLHttpRequest.prototype.open = function(method, url) {
                try {
                    maybeCaptureMediaURL(url);
                } catch (e) {}
                return origOpen.apply(this, arguments);
            };
        }
    })();
    """

    private static let themeAndMediaScript = """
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

        function resolveURL(raw) {
            if (!raw || raw.indexOf('blob:') === 0 || raw.indexOf('data:') === 0) {
                return null;
            }
            try {
                return new URL(raw, window.location.href).href;
            } catch (e) {
                return null;
            }
        }

        function findBestVideoURL() {
            var videos = document.querySelectorAll('video');
            var playing = null;
            var visibleBest = null;
            var bestArea = 0;

            for (var i = 0; i < videos.length; i++) {
                var v = videos[i];
                var candidates = [v.currentSrc, v.getAttribute('src')];
                var sources = v.querySelectorAll('source');
                for (var s = 0; s < sources.length; s++) {
                    candidates.push(sources[s].getAttribute('src'));
                }
                var resolved = null;
                for (var c = 0; c < candidates.length; c++) {
                    resolved = resolveURL(candidates[c]);
                    if (resolved) break;
                }
                if (!resolved) continue;

                var r = v.getBoundingClientRect();
                var inView = r.width > 40 && r.height > 40 && r.bottom > 0 && r.top < window.innerHeight;
                if (!v.paused && !v.ended) {
                    playing = resolved;
                    break;
                }
                if (inView && (r.width * r.height) > bestArea) {
                    bestArea = r.width * r.height;
                    visibleBest = resolved;
                } else if (!visibleBest) {
                    visibleBest = resolved;
                }
            }

            return playing || visibleBest || (videos.length > 0 ? window.__ofLastNetworkVideo : null);
        }

        function isMediaImage(img) {
            var src = img.currentSrc || img.getAttribute('src') || '';
            var lower = src.toLowerCase();
            if (!lower || lower.indexOf('data:') === 0 || lower.indexOf('blob:') === 0 || lower.indexOf('.svg') !== -1) {
                return false;
            }
            if (lower.indexOf('/thumbs/') !== -1 && (img.className || '').toLowerCase().indexOf('avatar') !== -1) {
                return false;
            }
            var cls = (img.className || '').toString().toLowerCase();
            if (cls.indexOf('avatar') !== -1 || cls.indexOf('emoji') !== -1 || cls.indexOf('icon') !== -1) {
                return false;
            }
            var rect = img.getBoundingClientRect();
            var natW = img.naturalWidth || 0;
            var natH = img.naturalHeight || 0;
            if ((natW > 0 && natW < 180) && (natH > 0 && natH < 180)) {
                return false;
            }
            return rect.width >= 120 && rect.height >= 120 && rect.bottom > 0 && rect.top < window.innerHeight;
        }

        function findVisibleImages() {
            var prioritySelectors = [
                '.pswp__item[aria-hidden="false"] img.pswp__img',
                '.pswp--open img.pswp__img',
                '.swiper-slide-active img',
                '.b-post img',
                'img'
            ];
            var found = [];
            var seen = {};
            for (var p = 0; p < prioritySelectors.length; p++) {
                var nodes = document.querySelectorAll(prioritySelectors[p]);
                for (var i = 0; i < nodes.length; i++) {
                    var img = nodes[i];
                    if (!isMediaImage(img)) continue;
                    var u = resolveURL(img.currentSrc || img.getAttribute('src'));
                    if (u && !seen[u]) {
                        seen[u] = true;
                        found.push(u);
                    }
                    if (found.length >= 12) return found;
                }
                if (p < 2 && found.length > 0) return found;
            }
            return found;
        }

        var lastPayload = '';
        function scanMedia() {
            if (!window.webkit || !window.webkit.messageHandlers || !window.webkit.messageHandlers.mediaDetected) {
                return;
            }
            var videoUrl = findBestVideoURL();
            var imageUrls = findVisibleImages();
            var payload = JSON.stringify({ video: videoUrl || '', images: imageUrls });
            if (payload === lastPayload) return;
            lastPayload = payload;
            window.webkit.messageHandlers.mediaDetected.postMessage({
                video: videoUrl || '',
                images: imageUrls
            });
        }
        window.__ofScanMedia = scanMedia;

        ensureViewport();
        reportTheme();
        scanMedia();
        window.addEventListener('load', function() {
            reportTheme();
            scanMedia();
        });
        window.addEventListener('scroll', function() {
            clearTimeout(window.__ofScrollScanTimer);
            window.__ofScrollScanTimer = setTimeout(scanMedia, 350);
        }, { passive: true });
        document.addEventListener('play', scanMedia, true);
        document.addEventListener('loadedmetadata', scanMedia, true);

        if (typeof MutationObserver !== 'undefined') {
            var themeTimer = null;
            var mediaTimer = null;
            var scheduleUpdates = function() {
                clearTimeout(themeTimer);
                themeTimer = setTimeout(reportTheme, 120);
                clearTimeout(mediaTimer);
                mediaTimer = setTimeout(scanMedia, 350);
            };
            var observer = new MutationObserver(scheduleUpdates);
            if (document.documentElement) {
                observer.observe(document.documentElement, { attributes: true, attributeFilter: ['class', 'style', 'data-theme'] });
            }
            if (document.body) {
                observer.observe(document.body, { childList: true, subtree: true });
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
        private weak var downloadManager: MediaDownloadManager?
        private var observations: [NSKeyValueObservation] = []
        private var downloadDestinations: [ObjectIdentifier: URL] = [:]

        init(model: WebViewModel, downloadManager: MediaDownloadManager) {
            self.model = model
            self.downloadManager = downloadManager
        }

        deinit {
            observations.forEach { $0.invalidate() }
        }

        func bind(webView: WKWebView, model: WebViewModel, downloadManager: MediaDownloadManager) {
            self.webView = webView
            self.model = model
            self.downloadManager = downloadManager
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
                model?.reload()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8.0) { [weak sender] in
                if let sender, sender.isRefreshing {
                    sender.endRefreshing()
                }
            }
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            if message.name == "mediaDetected", let body = message.body as? [String: Any] {
                let videoStr = (body["video"] as? String) ?? ""
                let videoURL = videoStr.isEmpty ? nil : URL(string: videoStr)
                let rawImages = (body["images"] as? [String]) ?? []
                let imageURLs = rawImages.compactMap { URL(string: $0) }
                Task { @MainActor in
                    model?.detectedVideoURL = videoURL
                    model?.detectedImageURLs = imageURLs
                }
                return
            }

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
                model?.detectedVideoURL = nil
                model?.detectedImageURLs = []
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.scrollView.refreshControl?.endRefreshing()
            guard webView == self.webView else { return }
            Task { @MainActor in
                model?.loadErrorMessage = nil
            }
            webView.evaluateJavaScript("window.__ofScanMedia && window.__ofScanMedia();")
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            webView.scrollView.refreshControl?.endRefreshing()
            handleNavigationError(error, for: webView)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            webView.scrollView.refreshControl?.endRefreshing()
            handleNavigationError(error, for: webView)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            let target = webView.url ?? WebViewModel.homeURL
            webView.load(URLRequest(url: target, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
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
            if scheme == "onlyfans" || scheme == "ofclient" {
                Task { @MainActor in
                    model?.openIncomingURL(targetURL)
                }
                decisionHandler(.cancel)
                return
            }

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
