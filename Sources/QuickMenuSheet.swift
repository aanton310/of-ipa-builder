import SwiftUI
import UIKit

struct QuickMenuSheet: View {
    @ObservedObject var model: WebViewModel
    @ObservedObject var downloadManager: MediaDownloadManager
    @ObservedObject var lockManager: BiometricAuthManager

    @Binding var biometricLockEnabled: Bool
    @Binding var privacyBlurEnabled: Bool
    @Binding var hideStatusBar: Bool

    @Environment(\.dismiss) private var dismiss

    @State private var showResetAlert = false
    @State private var statusBanner: String?

    private let brandBlue = Color(red: 0.0, green: 175.0 / 255.0, blue: 240.0 / 255.0)

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        quickNavButton(icon: "chevron.backward", label: "Atrás", disabled: !model.canGoBack) {
                            model.goBack()
                            dismiss()
                        }
                        quickNavButton(icon: "chevron.forward", label: "Adelante", disabled: !model.canGoForward) {
                            model.goForward()
                            dismiss()
                        }
                        quickNavButton(icon: "arrow.clockwise", label: "Recargar") {
                            model.reload()
                            dismiss()
                        }
                        quickNavButton(icon: "arrow.up.to.line", label: "Arriba") {
                            model.scrollToTop()
                            dismiss()
                        }
                        quickNavButton(icon: "house.fill", label: "Inicio") {
                            model.goHome()
                            dismiss()
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Navegación rápida")
                }

                Section {
                    if let videoURL = model.detectedVideoURL {
                        Button {
                            downloadManager.download(
                                url: videoURL,
                                kind: .video,
                                cookieStore: model.webView?.configuration.websiteDataStore.httpCookieStore,
                                refererURL: model.currentURL
                            )
                            dismiss()
                        } label: {
                            Label("Descargar video detectado", systemImage: "film.fill")
                                .foregroundStyle(brandBlue)
                        }
                    }

                    if let firstImg = model.detectedImageURLs.first {
                        Button {
                            downloadManager.download(
                                url: firstImg,
                                kind: .image,
                                cookieStore: model.webView?.configuration.websiteDataStore.httpCookieStore,
                                refererURL: model.currentURL
                            )
                            dismiss()
                        } label: {
                            Label("Descargar foto principal", systemImage: "photo.fill")
                        }
                    }

                    if model.detectedImageURLs.count > 1 {
                        Button {
                            downloadManager.downloadMultipleImages(
                                urls: model.detectedImageURLs,
                                cookieStore: model.webView?.configuration.websiteDataStore.httpCookieStore,
                                refererURL: model.currentURL
                            )
                            dismiss()
                        } label: {
                            Label("Descargar \(model.detectedImageURLs.count) fotos visibles", systemImage: "square.stack.3d.down.right.fill")
                        }
                    }

                    if model.detectedVideoURL == nil && model.detectedImageURLs.isEmpty {
                        Button {
                            model.scanVisibleMedia()
                            statusBanner = "Escaneando fotos y videos en pantalla..."
                        } label: {
                            Label("Escanear fotos y videos en pantalla", systemImage: "viewfinder")
                        }
                    }
                } header: {
                    Text("Descargar Fotos y Videos")
                } footer: {
                    Text("Las fotos y videos se guardan en tu Carrete (app Fotos) y en Archivos > OFClient.")
                }

                Section {
                    Button {
                        model.openClipboardOnlyFansURL()
                        dismiss()
                    } label: {
                        Label("Abrir enlace copiado de OnlyFans", systemImage: "link.badge.plus")
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Cómo abrir enlaces desde Chrome, Safari u otras apps:")
                            .font(.caption.weight(.semibold))
                        Text("1. En Safari: activa la extensión 'Abrir en OFClient' en Ajustes → Apps → Safari → Extensiones. Al abrir onlyfans.com verás el aviso 'Abrir en OFClient' (o activa la apertura automática en el icono de extensión).\n2. En Chrome, Safari o cualquier app: toca Compartir → 'Abrir en OFClient'.\n3. Si copias un enlace, al abrir la app verás arriba el botón 'Abrir aquí'.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Abrir enlaces desde iPhone")
                }

                Section("Accesos directos") {
                    shortcutRow(icon: "house", title: "Feed principal", path: "/")
                    shortcutRow(icon: "bubble.left.and.bubble.right", title: "Mensajes", path: "/my/chats")
                    shortcutRow(icon: "bell", title: "Notificaciones", path: "/my/notifications")
                    shortcutRow(icon: "bookmark", title: "Colecciones", path: "/my/collections")
                    shortcutRow(icon: "person.crop.circle", title: "Ajustes de cuenta", path: "/my/settings")
                }

                Section("Enlace actual") {
                    if let url = model.currentURL {
                        Text(url.absoluteString)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)

                        ShareLink(item: url) {
                            Label("Compartir enlace", systemImage: "square.and.arrow.up")
                        }

                        Button {
                            UIPasteboard.general.url = url
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            statusBanner = "Enlace copiado al portapapeles."
                        } label: {
                            Label("Copiar enlace", systemImage: "doc.on.doc")
                        }

                        Button {
                            UIApplication.shared.open(url)
                            dismiss()
                        } label: {
                            Label("Abrir en Safari", systemImage: "safari")
                        }
                    }
                }

                Section("Privacidad y pantalla") {
                    Toggle(isOn: Binding(
                        get: { biometricLockEnabled },
                        set: { newValue in
                            if newValue {
                                lockManager.authenticate(reason: "Activar bloqueo con \(lockManager.biometryLabel)") { ok in
                                    if ok {
                                        biometricLockEnabled = true
                                    }
                                }
                            } else {
                                lockManager.authenticate(reason: "Desactivar bloqueo con \(lockManager.biometryLabel)") { ok in
                                    if ok {
                                        biometricLockEnabled = false
                                    }
                                }
                            }
                        }
                    )) {
                        Label("Bloquear con \(lockManager.biometryLabel)", systemImage: lockManager.biometryIconName)
                    }

                    Toggle(isOn: $privacyBlurEnabled) {
                        Label("Ocultar vista previa en multitarea", systemImage: "eye.slash")
                    }

                    Toggle(isOn: $hideStatusBar) {
                        Label("Ocultar barra de estado (inmersivo)", systemImage: "rectangle.inset.filled")
                    }
                }

                Section("Almacenamiento") {
                    Button {
                        model.clearCacheOnly {
                            statusBanner = "Caché limpiada (sesión conservada)."
                        }
                    } label: {
                        Label("Limpiar caché web", systemImage: "sparkles")
                    }

                    Button(role: .destructive) {
                        showResetAlert = true
                    } label: {
                        Label("Cerrar sesión y borrar datos", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("OFClient")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Listo") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .overlay(alignment: .bottom) {
                if let statusBanner {
                    Text(statusBanner)
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .onAppear {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                                withAnimation {
                                    self.statusBanner = nil
                                }
                            }
                        }
                }
            }
            .alert("¿Borrar sesión y cookies?", isPresented: $showResetAlert) {
                Button("Cancelar", role: .cancel) {}
                Button("Borrar todo", role: .destructive) {
                    model.clearAllWebsiteData {
                        dismiss()
                    }
                }
            } message: {
                Text("Se cerrará tu sesión actual y se eliminarán las cookies y datos almacenados.")
            }
        }
        .tint(brandBlue)
    }

    private func quickNavButton(
        icon: String,
        label: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                Text(label)
                    .font(.caption2)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1.0)
    }

    private func shortcutRow(icon: String, title: String, path: String) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            model.navigate(toPath: path)
            dismiss()
        } label: {
            Label(title, systemImage: icon)
        }
    }
}
