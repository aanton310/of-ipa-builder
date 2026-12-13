import SwiftUI

@main
struct OFWrapperApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @StateObject private var model = WebViewModel()
    @StateObject private var downloadManager = MediaDownloadManager()
    @StateObject private var lockManager = BiometricAuthManager()

    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("biometricLockEnabled") private var biometricLockEnabled = false
    @AppStorage("privacyBlurEnabled") private var privacyBlurEnabled = true
    @AppStorage("hideStatusBar") private var hideStatusBar = false
    @AppStorage("floatingButtonOnLeft") private var floatingButtonOnLeft = false
    @AppStorage("floatingButtonYRatio") private var floatingButtonYRatio = 0.78

    @State private var showQuickMenu = false
    @State private var wasInBackground = false
    @State private var dragOffset: CGSize = .zero

    private let brandBlue = Color(red: 0.0, green: 175.0 / 255.0, blue: 240.0 / 255.0)

    var body: some View {
        ZStack {
            model.backgroundColor
                .ignoresSafeArea()

            WebView(model: model, downloadManager: downloadManager)
                .ignoresSafeArea(.container, edges: .bottom)

            if model.isLoading {
                VStack(spacing: 0) {
                    ProgressView(value: max(model.progress, 0.08))
                        .progressViewStyle(.linear)
                        .tint(brandBlue)
                        .scaleEffect(x: 1, y: 0.7, anchor: .top)
                    Spacer()
                }
                .allowsHitTesting(false)
            }

            topOverlayBanners
                .allowsHitTesting(hasVisibleTopBanner)

            if let errorMessage = model.loadErrorMessage {
                errorOverlay(message: errorMessage)
            }

            GeometryReader { geo in
                floatingControls(in: geo)
            }

            if shouldShowPrivacyShield {
                PrivacyShieldView(
                    isLocked: biometricLockEnabled && !lockManager.isUnlocked,
                    biometryLabel: lockManager.biometryLabel,
                    biometryIconName: lockManager.biometryIconName,
                    authError: lockManager.authError
                ) {
                    lockManager.authenticate(reason: "Desbloquear OFClient")
                }
                .transition(.opacity)
            }
        }
        .preferredColorScheme(model.isDarkTheme ? .dark : .light)
        .statusBarHidden(hideStatusBar)
        .onOpenURL { url in
            model.openIncomingURL(url)
        }
        .sheet(isPresented: $showQuickMenu) {
            QuickMenuSheet(
                model: model,
                downloadManager: downloadManager,
                lockManager: lockManager,
                biometricLockEnabled: $biometricLockEnabled,
                privacyBlurEnabled: $privacyBlurEnabled,
                hideStatusBar: $hideStatusBar
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $model.popupItem) { item in
            PopupWebViewSheet(item: item) {
                model.popupItem = nil
            }
        }
        .sheet(item: $model.shareItem) { item in
            ShareSheet(items: [item.url])
        }
        .onAppear {
            if biometricLockEnabled {
                lockManager.lock()
                lockManager.authenticate(reason: "Desbloquear OFClient")
            }
            model.checkClipboardForURLPattern()
        }
        .onChange(of: scenePhase) { newPhase in
            switch newPhase {
            case .background:
                wasInBackground = true
                if biometricLockEnabled {
                    lockManager.lock()
                }
            case .active:
                if wasInBackground {
                    wasInBackground = false
                    if biometricLockEnabled && !lockManager.isUnlocked {
                        lockManager.authenticate(reason: "Desbloquear OFClient")
                    }
                }
                model.checkClipboardForURLPattern()
            default:
                break
            }
        }
    }

    private var hasVisibleTopBanner: Bool {
        downloadManager.isDownloading
            || downloadManager.statusBanner != nil
            || model.clipboardLinkOfferAvailable
            || model.clipboardNoticeMessage != nil
    }

    private var topOverlayBanners: some View {
        VStack(spacing: 8) {
            if downloadManager.isDownloading {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(.white)
                        Text(
                            downloadManager.isConverting
                            ? "Convirtiendo a MP4: \(downloadManager.activeFileName ?? "")"
                            : (downloadManager.activeFileName ?? "Descargando medio...")
                        )
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        Spacer(minLength: 8)
                        if !downloadManager.isConverting {
                            Text("\(Int(downloadManager.progress * 100))%")
                                .font(.caption2.monospacedDigit())
                                .opacity(0.85)
                        }
                    }
                    if !downloadManager.isConverting {
                        ProgressView(value: downloadManager.progress)
                            .progressViewStyle(.linear)
                            .tint(brandBlue)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .environment(\.colorScheme, .dark)
                .shadow(radius: 6)
            } else if let banner = downloadManager.statusBanner {
                HStack(spacing: 10) {
                    Image(systemName: banner.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(banner.isError ? .yellow : .green)
                    Text(banner.message)
                        .font(.caption.weight(.medium))
                        .lineLimit(2)
                    if let fileURL = banner.savedFileURL {
                        Button("Compartir") {
                            downloadManager.presentShareSheet(for: fileURL)
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(brandBlue)
                    }
                    Button {
                        downloadManager.dismissBanner()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .environment(\.colorScheme, .dark)
                .shadow(radius: 6)
            } else if model.clipboardLinkOfferAvailable {
                HStack(spacing: 10) {
                    Image(systemName: "link.badge.plus")
                        .foregroundStyle(brandBlue)
                    Text("Enlace copiado detectado")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button("Abrir aquí") {
                        model.openClipboardOnlyFansURL()
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(brandBlue)
                    Button {
                        model.dismissClipboardOffer()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.ultraThinMaterial, in: Capsule())
                .environment(\.colorScheme, .dark)
                .shadow(radius: 6)
            } else if let notice = model.clipboardNoticeMessage {
                Text(notice)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .environment(\.colorScheme, .dark)
            }

            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, 14)
        .padding(.top, 10)
    }

    private var shouldShowPrivacyShield: Bool {
        if biometricLockEnabled && !lockManager.isUnlocked {
            return true
        }
        if privacyBlurEnabled && scenePhase != .active {
            return true
        }
        return false
    }

    private func errorOverlay(message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 36, weight: .medium))
                .foregroundStyle(brandBlue)

            Text("No se pudo cargar la página")
                .font(.headline)

            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            HStack(spacing: 12) {
                Button("Reintentar") {
                    model.reload()
                }
                .buttonStyle(.borderedProminent)
                .tint(brandBlue)

                Button("Inicio") {
                    model.goHome()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(24)
    }

    private func floatingControls(in geo: GeometryProxy) -> some View {
        let minY = geo.safeAreaInsets.top + 36
        let maxY = max(minY + 40, geo.size.height - geo.safeAreaInsets.bottom - 44)
        let clampedRatio = min(max(floatingButtonYRatio, 0.08), 0.92)
        let baseY = minY + (maxY - minY) * clampedRatio
        let baseX: CGFloat = floatingButtonOnLeft ? 24 : geo.size.width - 24

        return ZStack(alignment: .bottom) {
            if model.detectedVideoURL != nil || !model.detectedImageURLs.isEmpty {
                HStack(spacing: 8) {
                    if let videoURL = model.detectedVideoURL {
                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            downloadManager.download(
                                url: videoURL,
                                kind: .video,
                                cookieStore: model.webView?.configuration.websiteDataStore.httpCookieStore,
                                refererURL: model.currentURL
                            )
                        } label: {
                            Label("Descargar Video", systemImage: "arrow.down.circle.fill")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(brandBlue, in: Capsule())
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                        }
                    }

                    if let firstImage = model.detectedImageURLs.first {
                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            downloadManager.download(
                                url: firstImage,
                                kind: .image,
                                cookieStore: model.webView?.configuration.websiteDataStore.httpCookieStore,
                                refererURL: model.currentURL
                            )
                        } label: {
                            Label(
                                model.detectedImageURLs.count > 1 ? "Foto (+\(model.detectedImageURLs.count - 1))" : "Descargar Foto",
                                systemImage: "photo.badge.arrow.down.fill"
                            )
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                            .foregroundStyle(.white)
                            .environment(\.colorScheme, .dark)
                            .overlay(Capsule().strokeBorder(brandBlue.opacity(0.6), lineWidth: 1))
                            .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                        }
                    }
                }
                .padding(.bottom, max(geo.safeAreaInsets.bottom + 12, 22))
            }

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                model.scanVisibleMedia()
                showQuickMenu = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                    )
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
            }
            .opacity(dragOffset == .zero ? 0.58 : 0.95)
            .position(
                x: min(max(24, baseX + dragOffset.width), geo.size.width - 24),
                y: min(max(minY, baseY + dragOffset.height), maxY)
            )
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        dragOffset = value.translation
                    }
                    .onEnded { value in
                        let finalX = baseX + value.translation.width
                        let finalY = min(max(minY, baseY + value.translation.height), maxY)
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            floatingButtonOnLeft = finalX < geo.size.width / 2
                            floatingButtonYRatio = Double((finalY - minY) / max(maxY - minY, 1))
                            dragOffset = .zero
                        }
                    }
            )
            .accessibilityLabel("Menú rápido de OFClient")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
