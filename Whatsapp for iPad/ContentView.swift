import SwiftUI
import WebKit

struct ContentView: View {
    @State private var websiteURL = URL(string: "https://web.whatsapp.com/")!
    @State private var presentingURLEditor = false
    @State private var urlInput = ""
    @State private var urlError: String?
    @State private var pageBackgroundColor = Color(.systemBackground)

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            pageBackgroundColor
                .ignoresSafeArea()

            WebView(url: websiteURL, backgroundColor: $pageBackgroundColor)
                .ignoresSafeArea(.container, edges: .bottom)

            Button {
                urlInput = websiteURL.absoluteString
                urlError = nil
                presentingURLEditor = true
            } label: {
                Image(systemName: "safari")
                    .font(.title3.weight(.semibold))
                    .foregroundColor(.primary)
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.2), radius: 6, x: 0, y: 3)
            }
            .accessibilityLabel("Change URL")
            .padding(.trailing, 16)
            .padding(.bottom, 16)
        }
        .sheet(isPresented: $presentingURLEditor) {
            NavigationView {
                Form {
                    Section {
                        TextField("https://web.whatsapp.com/", text: $urlInput)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit(openWebsite)
                        if let urlError = urlError {
                            Text(urlError)
                                .foregroundColor(.red)
                        }
                    } header: {
                        Text("Website URL")
                    } footer: {
                        Text("Enter a full URL starting with https:// or http://.")
                    }
                }
                .navigationTitle("Change URL")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            presentingURLEditor = false
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Open", action: openWebsite)
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
    }

    private func openWebsite() {
        let input = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: input),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty else {
            urlError = "Enter a valid http:// or https:// URL with a website address."
            return
        }

        websiteURL = url
        presentingURLEditor = false
    }
}

private struct WebView: UIViewRepresentable {
    let url: URL
    @Binding var backgroundColor: Color

    private static let desktopSafariUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    func makeCoordinator() -> Coordinator {
        Coordinator(backgroundColor: $backgroundColor)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        context.coordinator.observeBackgroundColor(of: webView)
        load(url, in: webView, coordinator: context.coordinator)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        guard context.coordinator.lastLoadedURL != url else { return }
        load(url, in: webView, coordinator: context.coordinator)
    }

    private func load(_ url: URL, in webView: WKWebView, coordinator: Coordinator) {
        let isWhatsAppWeb = url.host?.lowercased() == "web.whatsapp.com"
        webView.customUserAgent = isWhatsAppWeb ? Self.desktopSafariUserAgent : nil
        webView.configuration.defaultWebpagePreferences.preferredContentMode = isWhatsAppWeb ? .desktop : .recommended
        coordinator.lastLoadedURL = url
        webView.load(URLRequest(url: url))
    }

    final class Coordinator {
        var lastLoadedURL: URL?
        private var backgroundColor: Binding<Color>
        private var observations: [NSKeyValueObservation] = []

        init(backgroundColor: Binding<Color>) {
            self.backgroundColor = backgroundColor
        }

        func observeBackgroundColor(of webView: WKWebView) {
            let updateColor: (WKWebView) -> Void = { [weak self] view in
                let uiColor = view.themeColor ?? view.underPageBackgroundColor ?? .systemBackground
                DispatchQueue.main.async {
                    self?.backgroundColor.wrappedValue = Color(uiColor)
                }
            }

            observations = [
                webView.observe(\.themeColor, options: [.initial, .new]) { view, _ in
                    updateColor(view)
                },
                webView.observe(\.underPageBackgroundColor, options: [.initial, .new]) { view, _ in
                    updateColor(view)
                }
            ]
        }
    }
}
