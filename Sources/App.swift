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
    private let homeURL = URL(string: "https://onlyfans.com")!

    var body: some View {
        ZStack {
            Color(.systemBackground)
                .ignoresSafeArea()
            WebView(url: homeURL)
                .ignoresSafeArea(.container, edges: .bottom)
        }
    }
}
