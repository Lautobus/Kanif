import CommonCrypto
import Foundation
import Security
import SQLite3

/// A browser whose sessions Kanif can copy into its own sign-ins (SignIns.store), one site at a
/// time, only when asked: the cookies of that site, nothing else. Each browser is a variant of the
/// one reading below: where its profiles are, and whether it encrypts its cookies. Chrome and its
/// family encrypt them with a key kept in the macOS keychain, so macOS asks once to let Kanif use it;
/// Firefox keeps them in clear. Safari keeps them where only an app with Full Disk Access can read:
/// with Safari, Kanif's own sign-in window instead. Foundation only, so it can be checked outside
/// the app on a made-up cookie file.
struct SessionBrowser: Equatable {
    enum Kind: Equatable {
        /// The keychain item that holds the key of its cookies.
        case chromium(service: String, account: String)
        case firefox
    }

    let bundleID: String
    let name: String
    /// Its profiles' folder, in Application Support.
    let folder: String
    let kind: Kind

    static let all: [SessionBrowser] = [
        SessionBrowser(bundleID: "com.google.chrome", name: "Chrome", folder: "Google/Chrome",
                       kind: .chromium(service: "Chrome Safe Storage", account: "Chrome")),
        SessionBrowser(bundleID: "company.thebrowser.browser", name: "Arc", folder: "Arc/User Data",
                       kind: .chromium(service: "Arc Safe Storage", account: "Arc")),
        SessionBrowser(bundleID: "com.brave.browser", name: "Brave", folder: "BraveSoftware/Brave-Browser",
                       kind: .chromium(service: "Brave Safe Storage", account: "Brave")),
        SessionBrowser(bundleID: "com.microsoft.edgemac", name: "Edge", folder: "Microsoft Edge",
                       kind: .chromium(service: "Microsoft Edge Safe Storage", account: "Microsoft Edge")),
        SessionBrowser(bundleID: "org.mozilla.firefox", name: "Firefox", folder: "Firefox/Profiles", kind: .firefox),
    ]

    static func named(bundleID: String) -> SessionBrowser? { all.first { $0.bundleID == bundleID.lowercased() } }

    /// The keychain item macOS asks about, for a Chrome of the family.
    var keychainItem: String? {
        if case .chromium(let service, _) = kind { return service }
        return nil
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    // MARK: Reading

    /// The cookies of `site` (and its subdomains), from the profile that used it last. `root`: where
    /// the profiles are (the browser's own folder, or a test's); `given`: a test's key.
    func cookies(for site: String, root: URL? = nil, key given: Data? = nil) throws -> [HTTPCookie] {
        let base = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(folder, isDirectory: true)
        var key: Data?
        var best: (cookies: [HTTPCookie], used: Int64) = ([], .min)
        for file in cookieFiles(in: base) {
            let rows = try read(file, site: site)
            guard !rows.isEmpty else { continue }
            var cookies: [HTTPCookie] = []
            for row in rows {
                var value = row.value
                if value.isEmpty, !row.encrypted.isEmpty {
                    if key == nil { key = try given ?? chromeKey() }
                    value = decrypt(row.encrypted, key: key!, version: row.version) ?? ""
                }
                guard !value.isEmpty, let cookie = Self.cookie(row, value: value) else { continue }
                cookies.append(cookie)
            }
            let used = rows.map(\.used).max() ?? .min
            if !cookies.isEmpty, used > best.used { best = (cookies, used) }
        }
        return best.cookies
    }

    /// Every profile's cookie file: Chrome's "Default", "Profile 1"… (in "Network" since Chrome 96),
    /// Firefox's profiles.
    private func cookieFiles(in base: URL) -> [URL] {
        let profiles = (try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? []
        return profiles.compactMap { profile in
            let names = kind == .firefox ? ["cookies.sqlite"] : ["Network/Cookies", "Cookies"]
            return names.map { profile.appendingPathComponent($0) }.first { FileManager.default.fileExists(atPath: $0.path) }
        }
    }

    private struct Row {
        var host, name, value, path: String
        var encrypted: Data
        /// Seconds since 1970, nil for a cookie that ends with the browser's session.
        var expires: Double?
        var secure, httpOnly: Bool
        /// When it was last used, to choose between profiles.
        var used: Int64
        /// The database's version: from 24, Chrome puts a hash of the host before the value.
        var version: Int
    }

    /// The rows of `site` in a cookie file, read from a copy: the browser keeps the file open and
    /// writes beside it (its journal), so both are copied and the copy opened alone.
    private func read(_ file: URL, site: String) throws -> [Row] {
        let manager = FileManager.default
        let copy = manager.temporaryDirectory.appendingPathComponent("kanif-cookies-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: copy, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: copy) }
        let database = copy.appendingPathComponent(file.lastPathComponent)
        try manager.copyItem(at: file, to: database)
        for suffix in ["-wal", "-journal"] {
            let beside = URL(fileURLWithPath: file.path + suffix)
            if manager.fileExists(atPath: beside.path) { try? manager.copyItem(at: beside, to: URL(fileURLWithPath: database.path + suffix)) }
        }

        var handle: OpaquePointer?
        guard sqlite3_open_v2(database.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db = handle else {
            throw Failure(message: "The browser's cookies couldn't be read.")
        }
        defer { sqlite3_close(db) }

        var version = 0
        if kind != .firefox, let rows = query(db, "SELECT value FROM meta WHERE key = 'version'", site: nil) {
            version = Int(rows.first?.first.flatMap { $0 as? String } ?? "") ?? 0
        }
        let sql = kind == .firefox
            ? "SELECT host, name, value, path, expiry, isSecure, isHttpOnly, lastAccessed FROM moz_cookies WHERE host = ?1 OR host = ?2 OR host LIKE ?3"
            : "SELECT host_key, name, value, path, expires_utc, is_secure, is_httponly, last_access_utc, encrypted_value FROM cookies WHERE host_key = ?1 OR host_key = ?2 OR host_key LIKE ?3"
        guard let rows = query(db, sql, site: site) else { throw Failure(message: "The browser's cookies couldn't be read.") }
        return rows.map { values in
            func text(_ i: Int) -> String { values[i] as? String ?? "" }
            func number(_ i: Int) -> Int64 { values[i] as? Int64 ?? 0 }
            let expires: Double? = {
                let raw = number(4)
                guard raw > 0 else { return nil }
                if kind == .firefox { return raw > 100_000_000_000 ? Double(raw) / 1000 : Double(raw) } // seconds, or ms lately
                return Double(raw) / 1_000_000 - 11_644_473_600 // Chrome: µs since 1601
            }()
            return Row(host: text(0), name: text(1), value: text(2), path: text(3), encrypted: kind == .firefox ? Data() : (values[8] as? Data ?? Data()),
                       expires: expires, secure: number(5) != 0, httpOnly: number(6) != 0, used: number(7), version: version)
        }
    }

    /// Each row's values: text, numbers and blobs as they are.
    private func query(_ db: OpaquePointer, _ sql: String, site: String?) -> [[Any?]]? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return nil }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        if let site {
            sqlite3_bind_text(statement, 1, site, -1, transient)
            sqlite3_bind_text(statement, 2, "." + site, -1, transient)
            sqlite3_bind_text(statement, 3, "%." + site, -1, transient)
        }
        var rows: [[Any?]] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            rows.append((0..<sqlite3_column_count(statement)).map { column -> Any? in
                switch sqlite3_column_type(statement, column) {
                case SQLITE_INTEGER: return sqlite3_column_int64(statement, column)
                case SQLITE_TEXT: return sqlite3_column_text(statement, column).map { String(cString: $0) }
                case SQLITE_BLOB:
                    let count = Int(sqlite3_column_bytes(statement, column))
                    return sqlite3_column_blob(statement, column).map { Data(bytes: $0, count: count) } ?? Data()
                default: return nil
                }
            })
        }
        return rows
    }

    // MARK: Chrome's key

    /// The key of the cookies, from the password Chrome keeps in the keychain. Reading it is what
    /// macOS asks about (« Always Allow » once).
    private func chromeKey() throws -> Data {
        guard case .chromium(let service, let account) = kind else { throw Failure(message: "No key.") }
        let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
                                      kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        guard status == errSecSuccess, let password = found as? Data else {
            if status == errSecUserCanceled || status == errSecAuthFailed {
                throw Failure(message: "macOS didn't let Kanif use “\(service)”: the session wasn't copied.")
            }
            throw Failure(message: "“\(service)” isn't in the keychain (\(status)).")
        }
        return Self.derive(password)
    }

    /// Chrome's derivation on macOS: PBKDF2, SHA-1, "saltysalt", 1003 rounds, 16 bytes.
    static func derive(_ password: Data) -> Data {
        var key = Data(count: kCCKeySizeAES128)
        let salt = Array("saltysalt".utf8)
        _ = key.withUnsafeMutableBytes { keyBytes in
            password.withUnsafeBytes { passwordBytes in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), passwordBytes.baseAddress?.assumingMemoryBound(to: CChar.self), password.count,
                                     salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), 1003,
                                     keyBytes.baseAddress?.assumingMemoryBound(to: UInt8.self), kCCKeySizeAES128)
            }
        }
        return key
    }

    /// "v10" then AES-128-CBC, sixteen spaces as IV; from version 24, a 32-byte hash of the host first.
    func decrypt(_ data: Data, key: Data, version: Int) -> String? {
        guard data.count > 3, data.prefix(3) == Data("v10".utf8) else { return nil }
        let body = data.dropFirst(3)
        let iv = Data(repeating: 0x20, count: kCCBlockSizeAES128)
        let capacity = body.count + kCCBlockSizeAES128
        var out = Data(count: capacity)
        var moved = 0
        let status = out.withUnsafeMutableBytes { outBytes in
            body.withUnsafeBytes { bodyBytes in
                key.withUnsafeBytes { keyBytes in
                    iv.withUnsafeBytes { ivBytes in
                        CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES128), CCOptions(kCCOptionPKCS7Padding),
                                keyBytes.baseAddress, key.count, ivBytes.baseAddress, bodyBytes.baseAddress, body.count,
                                outBytes.baseAddress, capacity, &moved)
                    }
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        var plain = out.prefix(moved)
        if version >= 24, plain.count >= 32 { plain = plain.dropFirst(32) }
        return String(data: plain, encoding: .utf8)
    }

    /// Chrome's encryption, for the checks: what `decrypt` reads back.
    static func encrypt(_ text: String, key: Data, hostHash: Data? = nil) -> Data {
        let plain = (hostHash ?? Data()) + Data(text.utf8)
        let iv = Data(repeating: 0x20, count: kCCBlockSizeAES128)
        let capacity = plain.count + kCCBlockSizeAES128
        var out = Data(count: capacity)
        var moved = 0
        _ = out.withUnsafeMutableBytes { outBytes in
            plain.withUnsafeBytes { plainBytes in
                key.withUnsafeBytes { keyBytes in
                    iv.withUnsafeBytes { ivBytes in
                        CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES128), CCOptions(kCCOptionPKCS7Padding),
                                keyBytes.baseAddress, key.count, ivBytes.baseAddress, plainBytes.baseAddress, plain.count,
                                outBytes.baseAddress, capacity, &moved)
                    }
                }
            }
        }
        return Data("v10".utf8) + out.prefix(moved)
    }

    private static func cookie(_ row: Row, value: String) -> HTTPCookie? {
        var properties: [HTTPCookiePropertyKey: Any] = [.domain: row.host, .path: row.path.isEmpty ? "/" : row.path,
                                                        .name: row.name, .value: value]
        if row.secure { properties[.secure] = "TRUE" }
        if let expires = row.expires { properties[.expires] = Date(timeIntervalSince1970: expires) }
        if row.httpOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        return HTTPCookie(properties: properties)
    }
}
