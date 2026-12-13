import AppKit
import SwiftUI
import WebKit

/// Download Video's own sign-ins: a video that needs an account opens its page in a small window
/// (Safari's engine), the person signs in there, and the downloads of that site use the session.
/// The sessions live in Download Video's own web storage, never Chrome's or Safari's; yt-dlp only
/// gets the cookies of the video's site, in a file written for one call and removed after it.
@MainActor
enum SignIns {
    /// Download Video's web storage, apart from any browser's and from Kanif's other windows.
    static let store = WKWebsiteDataStore(forIdentifier: UUID(uuidString: "5D3B7A52-0C55-4A1E-9F0B-6C1D2E8A4B71")!)

    /// The same browser for the window and for yt-dlp: some sites tie a session to it.
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    /// The site a link belongs to, as sessions are kept: "player.vimeo.com" → "vimeo.com".
    nonisolated static func site(of link: String) -> String? {
        guard let host = URL(string: link)?.host?.lowercased() else { return nil }
        let labels = host.split(separator: ".").map(String.init)
        guard labels.count > 2 else { return host }
        let lastTwo = labels.suffix(2).joined(separator: ".")
        let doubled = ["co.uk", "org.uk", "ac.uk", "com.au", "co.jp", "com.br", "co.nz", "gouv.fr"]
        return doubled.contains(lastTwo) ? labels.suffix(3).joined(separator: ".") : lastTwo
    }

    private nonisolated static func belongs(_ cookie: HTTPCookie, to site: String) -> Bool {
        let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return domain == site || domain.hasSuffix("." + site)
    }

    /// The sites signed in to, for the settings.
    static func sites() async -> [String] {
        let cookies = await store.httpCookieStore.allCookies()
        return Set(cookies.compactMap { site(of: "https://" + $0.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))) })
            .sorted()
    }

    /// The cookies of the link's site, as a cookies file for yt-dlp (only its owner can read it);
    /// nil when there is no session for that site. The caller removes it.
    static func cookiesFile(for link: String) async -> URL? {
        guard let site = site(of: link) else { return nil }
        let cookies = await store.httpCookieStore.allCookies().filter { belongs($0, to: site) }
        guard !cookies.isEmpty else { return nil }
        var text = "# Netscape HTTP Cookie File\n"
        for cookie in cookies {
            let expires = cookie.expiresDate.map { Int($0.timeIntervalSince1970) } ?? 0
            let fields = [cookie.domain, cookie.domain.hasPrefix(".") ? "TRUE" : "FALSE", cookie.path,
                          cookie.isSecure ? "TRUE" : "FALSE", String(expires), cookie.name, cookie.value]
            text += fields.joined(separator: "\t") + "\n"
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("kanif-signin-\(UUID().uuidString).txt")
        guard FileManager.default.createFile(atPath: file.path, contents: Data(text.utf8),
                                             attributes: [.posixPermissions: 0o600]) else { return nil }
        return file
    }

    /// Forgets a site: its cookies and whatever else it kept in the window's storage.
    static func signOut(_ site: String) async {
        for cookie in await store.httpCookieStore.allCookies() where belongs(cookie, to: site) {
            await store.httpCookieStore.deleteCookie(cookie)
        }
        let records = await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
            .filter { $0.displayName == site || $0.displayName.hasSuffix("." + site) }
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: records)
    }

    /// yt-dlp's words when a video needs an account.
    nonisolated static func helps(_ message: String) -> Bool {
        message == DownloadPipeline.signInMessage || message == DownloadPipeline.privateMessage
    }

    // MARK: Window

    private static var windows: [NSWindow] = []

    /// Opens the video's page to sign in; `done` runs when the window closes.
    static func open(_ link: String, done: @escaping @MainActor () -> Void) {
        guard let url = URL(string: link), let site = site(of: link) else { return }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 760),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Sign In · \(site)"
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: SignInView(url: url, site: site) { [weak window] in
            window?.close()
        })
        window.center()
        let key = ObjectIdentifier(window)
        observers[key] = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated {
                if let observer = observers.removeValue(forKey: key) { NotificationCenter.default.removeObserver(observer) }
                windows.removeAll { ObjectIdentifier($0) == key }
                done()
            }
        }
        windows.append(window)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private static var observers: [ObjectIdentifier: NSObjectProtocol] = [:]
}

/// The site's page, then « Done ».
private struct SignInView: View {
    let url: URL
    let site: String
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            SignInWebView(url: url)
            HStack(spacing: KanifUI.Space.m) {
                Text("Sign in to \(site) on this page, then click Done: the download starts again with your account.")
                    .font(.system(size: KanifUI.Size.secondary))
                    .lineSpacing(KanifUI.Space.line)
                    .foregroundStyle(KanifUI.secondaryColor)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: KanifUI.Space.s)
                Button("Done", action: close)
                    .buttonStyle(KanifButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, KanifUI.Space.margin)
            .padding(.vertical, KanifUI.Space.m)
            .background(KanifUI.bodyColor)
            .overlay(alignment: .top) { KanifUI.lineColor.frame(height: 1) }
        }
        .frame(minWidth: 640, minHeight: 480)
    }
}

private struct SignInWebView: NSViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = SignIns.store
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.customUserAgent = SignIns.userAgent
        view.uiDelegate = context.coordinator
        view.load(URLRequest(url: url))
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    /// "Sign in with…" pages that open a new window come in the same one.
    final class Coordinator: NSObject, WKUIDelegate {
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            webView.load(navigationAction.request)
            return nil
        }
    }
}

/// The sites Download Video is signed in to, in its settings.
struct SignInsSettings: View {
    @State private var sites: [String] = []
    @Environment(\.pageOnScreen) private var onScreen

    var body: some View {
        VStack(spacing: 0) {
            SettingRow("Sign-ins", detail: "Videos that require an account will prompt you to sign in.") {
                if sites.isEmpty { Text("No sites yet").font(.system(size: KanifUI.Size.secondary, weight: .medium)).foregroundStyle(KanifUI.secondaryColor) }
            }
            ForEach(sites, id: \.self) { site in
                SettingRow(site) {
                    Button("Sign Out") {
                        Task {
                            await SignIns.signOut(site)
                            sites = await SignIns.sites()
                        }
                    }
                    .buttonStyle(KanifButtonStyle(prominent: false))
                }
            }
        }
        .task(id: onScreen) {
            guard onScreen else { return }
            sites = await SignIns.sites()
        }
    }
}
