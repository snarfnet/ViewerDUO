import SwiftUI
import WebKit

/// Standard Ebooks hands its books over on a page that asks for a donation. That page is shown as it is, like in a browser,
/// and the book that comes with it goes to the shelf.
struct HandoverView: View {
    @EnvironmentObject private var settings: DuoSettings
    @ObservedObject private var room = ClassicsRoom.shared
    let work: Classic
    @State private var file: ClassicFetcher.File?
    @State private var trouble: ClassicFetcher.Trouble?

    var body: some View {
        let desk = settings.desk
        NavigationStack {
            Group {
                if let address = work.addresses.first {
                    HandoverPage(address: address) { arrived, problem in
                        withAnimation(.easeInOut(duration: 0.25)) { (file, trouble) = (arrived, problem) }
                    }
                }
            }
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .bottom, spacing: 0) { bar(desk) }
            .navigationTitle("Standard Ebooks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L10n.cancel) { room.finish(nil) } } }
        }
        .tint(desk.accent)
        .preferredColorScheme(desk.isDark ? .dark : .light)
        .pageSized()
    }

    private var news: String {
        switch trouble {
        case nil: return L10n.t("本を受け取っています", "The book is on its way")
        case .offline: return ClassicFetcher.Trouble.offline.words
        case .missing: return L10n.t("本が届きませんでした。上のページをご確認ください。", "The book did not arrive. The page above may say why.")
        }
    }

    private func bar(_ desk: DeskStyle) -> some View {
        Group {
            if let file {
                Button { settings.tap(); room.finish(file) } label: {
                    Label(L10n.t("「\(work.title)」を受け取る", "Continue with “\(work.title)”"), systemImage: "book")
                        .font(.system(size: 16, weight: .semibold, design: .rounded)).foregroundStyle(desk.onAccent)
                        .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 18)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(Capsule().fill(desk.accent))
                }
                .buttonStyle(PressableStyle(scale: 0.97))
            } else {
                HStack(spacing: 10) {
                    if trouble == nil { ProgressView().tint(desk.accent) }
                    Text(news).font(DuoFont.body(14)).foregroundStyle(desk.ink)
                }
                .frame(maxWidth: .infinity).frame(minHeight: 50)
            }
        }
        .frame(maxWidth: 480)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(desk.base.ignoresSafeArea())
    }
}

private struct HandoverPage: UIViewRepresentable {
    let address: URL
    /// The book, or what kept it from coming.
    let onEnd: (ClassicFetcher.File?, ClassicFetcher.Trouble?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onEnd) }

    func makeUIView(context: Context) -> WKWebView {
        let setup = WKWebViewConfiguration()
        setup.websiteDataStore = .nonPersistent()
        let page = WKWebView(frame: .zero, configuration: setup)
        page.navigationDelegate = context.coordinator
        page.load(URLRequest(url: address, timeoutInterval: 30))
        return page
    }

    func updateUIView(_ page: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKDownloadDelegate {
        private let onEnd: (ClassicFetcher.File?, ClassicFetcher.Trouble?) -> Void
        private var place: URL?

        init(_ onEnd: @escaping (ClassicFetcher.File?, ClassicFetcher.Trouble?) -> Void) { self.onEnd = onEnd }

        /// Whatever the reader taps on the page, donations above all, belongs in the browser.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.navigationType == .linkActivated, let url = action.request.url, !url.path.contains("/downloads/") else { return .allow }
            await UIApplication.shared.open(url)
            return .cancel
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            if response.isForMainFrame, let answer = response.response as? HTTPURLResponse, answer.statusCode >= 400 {
                onEnd(nil, .missing)
                return .allow
            }
            return response.response.mimeType == "application/epub+zip" || !response.canShowMIMEType ? .download : .allow
        }

        /// The book follows its page by itself. If it does not, say so rather than wait for ever.
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(25))
                guard let self, self.place == nil else { return }
                self.onEnd(nil, .missing)
            }
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            // A page that turns into a download ends with an error too; that one is as it should be.
            guard let e = error as? URLError else { return }
            onEnd(nil, [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff].contains(e.code) ? .offline : .missing)
        }

        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
            place = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".epub")
            return place
        }

        func downloadDidFinish(_ download: WKDownload) {
            guard let place else { return }
            let file = (try? Data(contentsOf: place)).flatMap { ClassicFetcher.file(from: $0, of: .standard) }
            try? FileManager.default.removeItem(at: place)
            onEnd(file, file == nil ? .missing : nil)
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) { onEnd(nil, .missing) }
    }
}
