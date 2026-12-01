import LocalAuthentication
import SwiftUI
import UIKit

@MainActor
final class BiometricAuthManager: ObservableObject {
    @Published var isUnlocked = true
    @Published var isAuthenticating = false
    @Published var authError: String?

    var biometryLabel: String {
        let context = LAContext()
        var error: NSError?
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        switch context.biometryType {
        case .faceID:
            return "Face ID"
        case .touchID:
            return "Touch ID"
        default:
            return "Código del iPhone"
        }
    }

    var biometryIconName: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID:
            return "faceid"
        case .touchID:
            return "touchid"
        default:
            return "lock.shield"
        }
    }

    func lock() {
        isUnlocked = false
        authError = nil
    }

    func authenticate(reason: String, completion: ((Bool) -> Void)? = nil) {
        guard !isAuthenticating else { return }

        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            authError = error?.localizedDescription ?? "No hay autenticación biométrica ni código configurado."
            isUnlocked = true
            completion?(false)
            return
        }

        isAuthenticating = true
        authError = nil

        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] success, evalError in
            Task { @MainActor in
                guard let self else { return }
                self.isAuthenticating = false
                if success {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                    self.isUnlocked = true
                    self.authError = nil
                    completion?(true)
                } else {
                    self.authError = evalError?.localizedDescription
                    completion?(false)
                }
            }
        }
    }
}

struct PrivacyShieldView: View {
    let isLocked: Bool
    let biometryLabel: String
    let biometryIconName: String
    let authError: String?
    let onUnlockTap: () -> Void

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()

            Color.black.opacity(0.35)
                .ignoresSafeArea()

            VStack(spacing: 18) {
                Image(systemName: isLocked ? biometryIconName : "eye.slash.fill")
                    .font(.system(size: 46, weight: .medium))
                    .foregroundStyle(Color(red: 0.0, green: 175.0 / 255.0, blue: 240.0 / 255.0))

                if isLocked {
                    Text("OFClient bloqueado")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)

                    if let authError, !authError.isEmpty {
                        Text(authError)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }

                    Button {
                        onUnlockTap()
                    } label: {
                        Label("Desbloquear con \(biometryLabel)", systemImage: biometryIconName)
                            .font(.headline)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 0.0, green: 175.0 / 255.0, blue: 240.0 / 255.0))
                } else {
                    Text("Contenido protegido")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(28)
        }
    }
}
