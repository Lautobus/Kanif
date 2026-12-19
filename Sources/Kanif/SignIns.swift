import AppKit
import SwiftUI
import WebKit

/// Download Media's own sign-ins: a video that needs an account opens its page in a small window
/// (Safari's engine), the person signs in there, and the downloads of that site use the session.
/// The sessions live in Download Media's own web storage, never Chrome's or Safari's; yt-dlp only
/// gets the cookies of the video's site, in a file written for one call and removed after it.
@MainActor
enum SignIns {
    /// Download Media's web storage, apart from any browser's and from Kanif's other windows.
    static let store = WKWebsiteDataStore(forIdentifier: UUID(uuidString: "5D3B7A52-0C55-4A1E-9F0B-6C1D2E8A4B71")!)

    /// The same browser for the window and for yt-dlp: some sites tie a session to it.
    nonisolated static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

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

    /// The cookies files of a Kanif stopped abruptly (a crash, a forced quit: a normal quit waits for
    /// downloads to remove theirs), left in the temporary folder: removed at launch.
    static func removeLeftovers() {
        let folder = FileManager.default.temporaryDirectory
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        where name.hasPrefix("kanif-signin-") && name.hasSuffix(".txt") {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    /// The sites' cache (pages, pictures, scripts: 17 MB after a few sign-ins) goes when the sign-in
    /// window closes. The sessions stay: cookies, and what the sites keep to know them again.
    static func dropCaches() async {
        await store.removeData(ofTypes: [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache, WKWebsiteDataTypeFetchCache],
                               modifiedSince: .distantPast)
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

    // MARK: The browser's session

    /// The default browser, if Kanif can copy its sessions (not Safari: its own window then).
    static var browser: SessionBrowser? {
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://kanif.tools")!),
              let id = Bundle(url: app)?.bundleIdentifier else { return nil }
        return SessionBrowser.named(bundleID: id)
    }

    /// The site's cookies copied from the browser into Kanif's sign-ins; how many.
    static func copySession(of site: String, from browser: SessionBrowser) async throws -> Int {
        let cookies = try await Task.detached(priority: .userInitiated) { try browser.cookies(for: site) }.value
        for cookie in cookies { await store.httpCookieStore.setCookie(cookie) }
        return cookies.count
    }

    /// « Sign In with Chrome… » on a row. The first time, the site's session is copied from the
    /// browser and the work tried again. Not signed in there (nothing to copy, or a first copy that
    /// didn't do): the page opens in the browser, and coming back to Kanif copies the session and
    /// tries again. Kanif says first what macOS is about to ask (once per browser). `window`: the
    /// one asking, brought back to the front once the session is copied: macOS's own question about
    /// the browser's key leaves the focus to another app when it closes.
    static func signIn(with browser: SessionBrowser, link: String, firstTry: Bool, from window: NSWindow?,
                       retry: @escaping @MainActor () -> Void) {
        guard let site = site(of: link), let url = URL(string: link), explain(browser, site: site) else { return }
        Task {
            if firstTry {
                do {
                    let copied = try await copySession(of: site, from: browser)
                    bringBack(window)
                    if copied > 0 {
                        retry()
                        return
                    }
                } catch {
                    bringBack(window)
                    tell(error.localizedDescription)
                    return
                }
            }
            open(url, in: browser) {
                Task {
                    do {
                        _ = try await copySession(of: site, from: browser)
                        bringBack(window)
                        retry()
                    } catch {
                        bringBack(window)
                        tell(error.localizedDescription)
                    }
                }
            }
        }
    }

    /// The window that asked for a sign-in, in front again once it is done, whichever way it went:
    /// macOS's question about a browser's key, the browser itself, or Kanif's sign-in window.
    private static func bringBack(_ window: NSWindow?) {
        if let window, window.isVisible { KanifWindows.shared.show(window) }
    }

    /// The page in the browser; `back` once Kanif is in front again.
    private static func open(_ url: URL, in browser: SessionBrowser, back: @escaping @MainActor () -> Void) {
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://kanif.tools")!) else { return }
        var observer: NSObjectProtocol?
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                if let observer { NotificationCenter.default.removeObserver(observer) }
                back()
            }
        }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    /// What Kanif is about to do, the first time with a browser: what it copies, and what macOS asks.
    private static func explain(_ browser: SessionBrowser, site: String) -> Bool {
        let key = "signIns.explained.\(browser.bundleID)"
        guard !UserDefaults.standard.bool(forKey: key) else { return true }
        let alert = NSAlert()
        alert.messageText = "Sign in with \(browser.name)?"
        var text = "Kanif copies the cookies of \(site) from \(browser.name), and nothing else: your session there, not your password. If you aren't signed in yet, the page opens in \(browser.name); come back to Kanif once you are."
        if let item = browser.keychainItem {
            text += "\n\nmacOS will then ask to let Kanif use “\(item)”, the key \(browser.name) locks its cookies with. Choose Always Allow: it won't ask again."
        }
        alert.informativeText = text
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        UserDefaults.standard.set(true, forKey: key)
        return true
    }

    private static func tell(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "The session couldn't be copied"
        alert.informativeText = message
        alert.runModal()
    }

    /// yt-dlp's words when a video needs an account.
    nonisolated static func helps(_ message: String) -> Bool {
        message.contains("requires being signed in") || message == DownloadPipeline.privateMessage
    }

    // MARK: Window

    private static var windows: [NSWindow] = []

    /// Opens the link's page to sign in, as one of Kanif's windows; when it closes, `window` (the one
    /// that asked) comes back to the front, then `done` runs.
    static func open(_ link: String, from asking: NSWindow?, done: @escaping @MainActor () -> Void) {
        guard let url = URL(string: link), let site = site(of: link) else { return }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 760),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Sign In · \(site)"
        KanifUI.style(window) // a window of Kanif's: its background up to the title
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: SignInView(url: url, site: site) { [weak window] in
            window?.close()
        })
        window.center()
        let key = ObjectIdentifier(window)
        observers[key] = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated {
                if let observer = observers.removeValue(forKey: key) { NotificationCenter.default.removeObserver(observer) }
                if let closing = windows.first(where: { ObjectIdentifier($0) == key }) { KanifWindows.shared.closed(closing) }
                windows.removeAll { ObjectIdentifier($0) == key }
                bringBack(asking)
                done()
                Task { await dropCaches() }
            }
        }
        windows.append(window)
        KanifWindows.shared.show(window)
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
            Footer {
                Text("Sign in to \(site) on this page, then click Done: the download starts again with your account.")
                    .font(.system(size: KanifUI.Size.secondary))
                    .lineSpacing(KanifUI.Space.line)
                    .fixedSize(horizontal: false, vertical: true)
            } trailing: {
                Button("Done", action: close)
                    .buttonStyle(KanifButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
            .background(KanifUI.bodyColor)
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

/// The sites Download Media is signed in to, in its settings.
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
