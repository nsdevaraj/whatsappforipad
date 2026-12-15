import SwiftUI
import WebKit

struct ContentView: View {
    @State private var websiteURL = URL(string: "https://app.thedevvy.com/")!
    @State private var presentingURLEditor = false
    @State private var presentingDevTools = false
    @State private var urlInput = ""
    @State private var urlError: String?
    @State private var pageBackgroundColor = Color(.systemBackground)
    @StateObject private var consoleStore = WebConsoleStore()

    private var isDevvySite: Bool {
        websiteURL.host?.lowercased() == "app.thedevvy.com"
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            pageBackgroundColor
                .ignoresSafeArea()

            WebView(
                url: websiteURL,
                backgroundColor: $pageBackgroundColor,
                consoleStore: consoleStore
            )
            .ignoresSafeArea(.container, edges: .bottom)

            HStack(spacing: 10) {
                if !isDevvySite {
                    Button {
                        presentingDevTools = true
                    } label: {
                        Image(systemName: "chevron.left.forwardslash.chevron.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.primary)
                            .frame(width: 44, height: 44)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5)
                            )
                            .shadow(color: .black.opacity(0.2), radius: 6, x: 0, y: 3)
                    }
                    .accessibilityLabel("Developer Tools")
                }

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
            }
            .padding(.trailing, 20)
            .padding(.top, 16)
        }
        .sheet(isPresented: $presentingDevTools) {
            DevToolsSheet(consoleStore: consoleStore)
        }
        .sheet(isPresented: $presentingURLEditor) {
            NavigationView {
                Form {
                    Section {
                        TextField("https://app.thedevvy.com/", text: $urlInput)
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

private struct ConsoleLogEntry: Identifiable {
    enum Level: String, CaseIterable {
        case log
        case info
        case warn
        case error
        case debug
        case command

        var label: String {
            switch self {
            case .log: return "LOG"
            case .info: return "INFO"
            case .warn: return "WARN"
            case .error: return "ERR"
            case .debug: return "DBG"
            case .command: return "JS"
            }
        }

        var color: Color {
            switch self {
            case .log: return .primary
            case .info: return .blue
            case .warn: return .orange
            case .error: return .red
            case .debug: return .secondary
            case .command: return .purple
            }
        }
    }

    let id = UUID()
    let timestamp = Date()
    let level: Level
    let message: String
}

private final class WebConsoleStore: ObservableObject {
    @Published private(set) var entries: [ConsoleLogEntry] = []
    weak var webView: WKWebView?

    private static let maxEntries = 500

    func append(level: ConsoleLogEntry.Level, message: String) {
        DispatchQueue.main.async {
            self.entries.append(ConsoleLogEntry(level: level, message: message))
            if self.entries.count > Self.maxEntries {
                self.entries.removeFirst(self.entries.count - Self.maxEntries)
            }
        }
    }

    func clear() {
        entries.removeAll()
    }

    func evaluateJavaScript(_ script: String) {
        let trimmed = script.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        append(level: .command, message: "> \(trimmed)")

        guard let webView = webView else {
            append(level: .error, message: "WebView is not ready.")
            return
        }

        webView.evaluateJavaScript(trimmed) { [weak self] result, error in
            if let error = error {
                self?.append(level: .error, message: error.localizedDescription)
                return
            }

            let formatted: String
            if let result = result {
                if result is NSNull {
                    formatted = "null"
                } else if let string = result as? String {
                    formatted = string
                } else if JSONSerialization.isValidJSONObject(result),
                          let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted]),
                          let json = String(data: data, encoding: .utf8) {
                    formatted = json
                } else {
                    formatted = String(describing: result)
                }
            } else {
                formatted = "undefined"
            }

            self?.append(level: .log, message: formatted)
        }
    }
}

private struct DevToolsSheet: View {
    enum LogFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case log = "Log"
        case warn = "Warn"
        case error = "Error"

        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @ObservedObject var consoleStore: WebConsoleStore
    @State private var filter: LogFilter = .all
    @State private var jsInput = ""

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    private var filteredEntries: [ConsoleLogEntry] {
        switch filter {
        case .all:
            return consoleStore.entries
        case .log:
            return consoleStore.entries.filter {
                $0.level == .log || $0.level == .info || $0.level == .debug || $0.level == .command
            }
        case .warn:
            return consoleStore.entries.filter { $0.level == .warn }
        case .error:
            return consoleStore.entries.filter { $0.level == .error }
        }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("Filter", selection: $filter) {
                    ForEach(LogFilter.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                Divider()

                if filteredEntries.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Text("No console logs yet")
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(.secondary)
                        Text("Console output, errors, and JS evaluation results appear here.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                        Spacer()
                    }
                } else {
                    ScrollViewReader { proxy in
                        List(filteredEntries) { entry in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(entry.level.label)
                                        .font(.caption2.monospaced().weight(.bold))
                                        .foregroundColor(entry.level.color)
                                    Text(Self.timeFormatter.string(from: entry.timestamp))
                                        .font(.caption2.monospaced())
                                        .foregroundColor(.secondary)
                                }
                                Text(entry.message)
                                    .font(.caption.monospaced())
                                    .foregroundColor(entry.level == .error ? .red : .primary)
                                    .textSelection(.enabled)
                            }
                            .id(entry.id)
                        }
                        .listStyle(.plain)
                        .onReceive(consoleStore.$entries) { _ in
                            if let lastID = filteredEntries.last?.id {
                                proxy.scrollTo(lastID, anchor: .bottom)
                            }
                        }
                    }
                }

                Divider()

                HStack(spacing: 8) {
                    TextField("Run JavaScript...", text: $jsInput)
                        .font(.footnote.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(runJavaScript)

                    Button(action: runJavaScript) {
                        Image(systemName: "paperplane.fill")
                    }
                    .disabled(jsInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal)
                .padding(.vertical, 10)
            }
            .navigationTitle("Console")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        consoleStore.clear()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(consoleStore.entries.isEmpty)
                    .accessibilityLabel("Clear Logs")
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func runJavaScript() {
        let code = jsInput
        jsInput = ""
        consoleStore.evaluateJavaScript(code)
    }
}

private struct WebView: UIViewRepresentable {
    let url: URL
    @Binding var backgroundColor: Color
    let consoleStore: WebConsoleStore

    private static let consoleHandlerName = "consoleLog"

    private static let desktopSafariUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    private static let consoleCaptureScript = """
    (function() {
        if (window.__devToolsConsoleHooked) return;
        window.__devToolsConsoleHooked = true;

        function serialize(arg) {
            if (arg === null) return "null";
            if (arg === undefined) return "undefined";
            if (typeof arg === "string") return arg;
            if (arg instanceof Error) {
                return arg.stack || (arg.name + ": " + arg.message);
            }
            try {
                return JSON.stringify(arg);
            } catch (e) {
                return String(arg);
            }
        }

        function send(level, args) {
            try {
                var message = Array.prototype.slice.call(args).map(serialize).join(" ");
                window.webkit.messageHandlers.\(consoleHandlerName).postMessage({
                    level: level,
                    message: message
                });
            } catch (e) {}
        }

        ["log", "info", "warn", "error", "debug"].forEach(function(level) {
            var original = console[level];
            console[level] = function() {
                send(level, arguments);
                if (original) {
                    original.apply(console, arguments);
                }
            };
        });

        window.addEventListener("error", function(event) {
            var loc = event.filename ? " (" + event.filename + ":" + event.lineno + ":" + event.colno + ")" : "";
            send("error", [(event.message || "Script error") + loc]);
        });

        window.addEventListener("unhandledrejection", function(event) {
            send("error", ["Unhandled Promise Rejection:", event.reason]);
        });
    })();
    """

    func makeCoordinator() -> Coordinator {
        Coordinator(backgroundColor: $backgroundColor, consoleStore: consoleStore)
    }

    func makeUIView(context: Context) -> WKWebView {
        let contentController = WKUserContentController()
        contentController.add(
            WeakScriptMessageHandler(delegate: context.coordinator),
            name: Self.consoleHandlerName
        )
        contentController.addUserScript(
            WKUserScript(
                source: Self.consoleCaptureScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = contentController
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        consoleStore.webView = webView
        context.coordinator.observeBackgroundColor(of: webView)
        load(url, in: webView, coordinator: context.coordinator)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        consoleStore.webView = webView
        guard context.coordinator.lastLoadedURL != url else { return }
        load(url, in: webView, coordinator: context.coordinator)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: consoleHandlerName)
    }

    private func load(_ url: URL, in webView: WKWebView, coordinator: Coordinator) {
        let isDevvyHost = url.host?.lowercased() == "app.thedevvy.com"
        webView.customUserAgent = isDevvyHost ? Self.desktopSafariUserAgent : nil
        webView.configuration.defaultWebpagePreferences.preferredContentMode = isDevvyHost ? .desktop : .recommended
        coordinator.lastLoadedURL = url
        webView.load(URLRequest(url: url))
    }

    private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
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

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var lastLoadedURL: URL?
        private var backgroundColor: Binding<Color>
        private let consoleStore: WebConsoleStore
        private var observations: [NSKeyValueObservation] = []

        init(backgroundColor: Binding<Color>, consoleStore: WebConsoleStore) {
            self.backgroundColor = backgroundColor
            self.consoleStore = consoleStore
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard let body = message.body as? [String: Any],
                  let levelRaw = body["level"] as? String,
                  let text = body["message"] as? String else {
                return
            }

            let level = ConsoleLogEntry.Level(rawValue: levelRaw) ?? .log
            consoleStore.append(level: level, message: text)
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
