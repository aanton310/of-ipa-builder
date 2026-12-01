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

            WebView(model: model)
                .ignoresSafeArea()

            if model.isLoading {
                VStack(spacing: 0) {
                    ProgressView(value: max(model.progress, 0.08))
                        .progressViewStyle(.linear)
                        .tint(brandBlue)
                        .scaleEffect(x: 1, y: 0.7, anchor: .top)
                    Spacer()
                }
            }

            if let errorMessage = model.loadErrorMessage {
                errorOverlay(message: errorMessage)
            }

            GeometryReader { geo in
                floatingMenuPill(in: geo)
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
        .sheet(isPresented: $showQuickMenu) {
            QuickMenuSheet(
                model: model,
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
            default:
                break
            }
        }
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

    private func floatingMenuPill(in geo: GeometryProxy) -> some View {
        let minY = geo.safeAreaInsets.top + 36
        let maxY = max(minY + 40, geo.size.height - geo.safeAreaInsets.bottom - 44)
        let clampedRatio = min(max(floatingButtonYRatio, 0.08), 0.92)
        let baseY = minY + (maxY - minY) * clampedRatio
        let baseX: CGFloat = floatingButtonOnLeft ? 24 : geo.size.width - 24

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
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
        .opacity(dragOffset == .zero ? 0.52 : 0.95)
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
}
