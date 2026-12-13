import Foundation
import ObjectiveC
import UIKit
import UniformTypeIdentifiers

@objc(ShareViewController)
final class ShareViewController: UIViewController {
    private let cardView = UIView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let openButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)

    private var extractedURL: URL?
    private var didAttemptAutoOpen = false

    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
        extractSharedURL { [weak self] url in
            guard let self else { return }
            self.extractedURL = url
            if let url {
                self.subtitleLabel.text = url.absoluteString
                self.openButton.isEnabled = true
                if self.isViewLoaded && self.view.window != nil && !self.didAttemptAutoOpen {
                    self.didAttemptAutoOpen = true
                    self.openInMainApp(url: url)
                }
            } else {
                self.spinner.stopAnimating()
                self.titleLabel.text = "No se encontró enlace"
                self.subtitleLabel.text = "Comparte una página web o enlace de OnlyFans para abrirla en OFClient."
                self.openButton.isEnabled = false
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if let url = extractedURL, !didAttemptAutoOpen {
            didAttemptAutoOpen = true
            openInMainApp(url: url)
        }
    }

    private func setupUI() {
        view.backgroundColor = UIColor.black.withAlphaComponent(0.45)

        cardView.translatesAutoresizingMaskIntoConstraints = false
        cardView.backgroundColor = UIColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 0.98)
        cardView.layer.cornerRadius = 20
        cardView.layer.borderWidth = 1
        cardView.layer.borderColor = UIColor.white.withAlphaComponent(0.12).cgColor
        view.addSubview(cardView)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.color = UIColor(red: 0.0, green: 0.686, blue: 0.941, alpha: 1.0)
        spinner.startAnimating()

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = "Abriendo en OFClient…"
        titleLabel.font = .systemFont(ofSize: 17, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.textAlignment = .center

        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.text = "Preparando enlace"
        subtitleLabel.font = .systemFont(ofSize: 12)
        subtitleLabel.textColor = UIColor.white.withAlphaComponent(0.68)
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 2
        subtitleLabel.lineBreakMode = .byTruncatingMiddle

        openButton.translatesAutoresizingMaskIntoConstraints = false
        openButton.setTitle("Abrir en OFClient", for: .normal)
        openButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        openButton.setTitleColor(.white, for: .normal)
        openButton.backgroundColor = UIColor(red: 0.0, green: 0.686, blue: 0.941, alpha: 1.0)
        openButton.layer.cornerRadius = 12
        openButton.isEnabled = false
        openButton.addTarget(self, action: #selector(handleOpenTap), for: .touchUpInside)

        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.setTitle("Cerrar", for: .normal)
        cancelButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        cancelButton.setTitleColor(UIColor.white.withAlphaComponent(0.72), for: .normal)
        cancelButton.addTarget(self, action: #selector(handleCancelTap), for: .touchUpInside)

        [spinner, titleLabel, subtitleLabel, openButton, cancelButton].forEach {
            cardView.addSubview($0)
        }

        NSLayoutConstraint.activate([
            cardView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            cardView.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            cardView.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),
            cardView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            cardView.widthAnchor.constraint(lessThanOrEqualToConstant: 330),

            spinner.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 22),
            spinner.centerXAnchor.constraint(equalTo: cardView.centerXAnchor),

            titleLabel.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 12),
            titleLabel.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 18),
            titleLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -18),

            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6),
            subtitleLabel.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 18),
            subtitleLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -18),

            openButton.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 18),
            openButton.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 18),
            openButton.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -18),
            openButton.heightAnchor.constraint(equalToConstant: 44),

            cancelButton.topAnchor.constraint(equalTo: openButton.bottomAnchor, constant: 8),
            cancelButton.centerXAnchor.constraint(equalTo: cardView.centerXAnchor),
            cancelButton.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -14)
        ])
    }

    @objc private func handleOpenTap() {
        guard let url = extractedURL else { return }
        openInMainApp(url: url)
    }

    @objc private func handleCancelTap() {
        extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }

    private func openInMainApp(url: URL) {
        var components = URLComponents()
        components.scheme = "ofclient"
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]

        guard let deepLink = components.url else { return }

        var responder: UIResponder? = self
        let modernSelector = NSSelectorFromString("openURL:options:completionHandler:")
        let legacySelector = NSSelectorFromString("openURL:")

        while let current = responder {
            if String(describing: type(of: current)) == "UIApplication" || current.responds(to: modernSelector) {
                if current.responds(to: modernSelector),
                   let imp = class_getMethodImplementation(object_getClass(current), modernSelector) {
                    typealias OpenMethod = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, Any?) -> Void
                    let fn = unsafeBitCast(imp, to: OpenMethod.self)
                    fn(current, modernSelector, deepLink as NSURL, NSDictionary(), nil)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        self.extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
                    }
                    return
                } else if current.responds(to: legacySelector) {
                    _ = (current as AnyObject).perform(legacySelector, with: deepLink)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        self.extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
                    }
                    return
                }
            }
            responder = current.next
        }

        spinner.stopAnimating()
        titleLabel.text = "Listo para abrir"
    }

    private func extractSharedURL(completion: @escaping (URL?) -> Void) {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            completion(nil)
            return
        }

        let providers = items.compactMap { $0.attachments }.flatMap { $0 }

        if let urlProvider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.url.identifier) }) {
            urlProvider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                let resolved: URL?
                if let direct = item as? URL {
                    resolved = direct
                } else if let data = item as? Data, let text = String(data: data, encoding: .utf8) {
                    resolved = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines))
                } else {
                    resolved = nil
                }
                DispatchQueue.main.async {
                    completion(resolved)
                }
            }
            return
        }

        if let plistProvider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.propertyList.identifier) }) {
            plistProvider.loadItem(forTypeIdentifier: UTType.propertyList.identifier, options: nil) { item, _ in
                var resolved: URL?
                if let dict = item as? [String: Any],
                   let results = dict[NSExtensionJavaScriptPreprocessingResultsKey] as? [String: Any],
                   let urlString = results["URL"] as? String {
                    resolved = URL(string: urlString)
                }
                DispatchQueue.main.async {
                    completion(resolved)
                }
            }
            return
        }

        if let textProvider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) }) {
            textProvider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                var resolved: URL?
                if let text = item as? String {
                    resolved = Self.firstWebURL(in: text)
                }
                DispatchQueue.main.async {
                    completion(resolved)
                }
            }
            return
        }

        completion(nil)
    }

    private static func firstWebURL(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let range = NSRange(text.startIndex..., in: text)
        return detector.firstMatch(in: text, options: [], range: range)?.url
    }
}
