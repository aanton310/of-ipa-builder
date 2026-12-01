import SwiftUI

@main
struct OFWrapperApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .ignoresSafeArea(.container, edges: .bottom)
        }
    }
}

struct ContentView: View {
    var body: some View {
        WebView(url: URL(string: "https://onlyfans.com")!)
    }
}
