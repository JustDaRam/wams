import SwiftUI
import Security

/// Keeps Wams up to date from its GitHub releases. A new version is only ever put in place if it carries the same signature as this one.
@MainActor final class Updates: ObservableObject {
    enum State: Equatable { case idle, checking, fetching(String), ready(String), current, failed(String) }
    @Published private(set) var state = State.idle
    @Published var auto: Bool { didSet { store.set(auto, forKey: "autoUpdate"); if auto { check() } } }

    /// "owner/name" on GitHub, written into the app when a release is built. Without it this copy never looks.
    let repo: String
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    private let store: UserDefaults
    private var staged: URL?, timer: Timer?

    init(store: UserDefaults, repo: String? = nil) {
        self.store = store; store.register(defaults: ["autoUpdate": true]); auto = store.bool(forKey: "autoUpdate")
        self.repo = repo ?? Bundle.main.object(forInfoDictionaryKey: "WamsUpdates") as? String ?? ""
    }
    var available: Bool { repo.split(separator: "/").count == 2 }

    /// Looks shortly after opening, then twice a day.
    func start() {
        guard available else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in MainActor.assumeIsolated { if self?.auto == true { self?.check() } } }
        timer = .scheduledTimer(withTimeInterval: 12 * 3600, repeats: true) { [weak self] _ in MainActor.assumeIsolated { if self?.auto == true { self?.check() } } }
        timer?.tolerance = 1800
    }

    private var feed: URL {
        #if CHECKS
        if let f = ProcessInfo.processInfo.environment["WAMS_FEED"].flatMap(URL.init(string:)) { return f }
        #endif
        return URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
    }

    func check() {
        switch state { case .checking, .fetching, .ready: return; default: break }
        guard available else { return }
        state = .checking
        Task {
            do {
                var r = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
                r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept"); r.setValue("Wams", forHTTPHeaderField: "User-Agent")
                let (d, reply) = try await URLSession.shared.data(for: r)
                let code = (reply as? HTTPURLResponse)?.statusCode ?? 0
                if code == 404 { state = .current; return }                          // nothing released yet
                guard code == 200 else { throw Problem("Couldn't check for updates. Try again later.") }
                guard let next = Self.release(d, repo: repo), Self.newer(next.version, than: version) else { state = .current; return }
                state = .fetching(next.version)
                var ask = URLRequest(url: next.file); ask.setValue("Wams", forHTTPHeaderField: "User-Agent")
                let (zip, got) = try await URLSession.shared.download(for: ask)
                guard (got as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("The update couldn't be downloaded.") }
                let bundle = Bundle.main.bundleURL, now = version
                staged = try await Task.detached { try Self.unpack(zip, beside: bundle, newerThan: now) }.value
                state = .ready(next.version)
                #if CHECKS
                if ProcessInfo.processInfo.environment["WAMS_FEED"] != nil { restart() }
                #endif
            } catch let p as Problem { state = .failed(p.text) } catch { state = .failed("Couldn't check for updates. Try again later.") }
        }
    }

    struct Problem: Error { let text: String; init(_ t: String) { text = t } }

    /// The newest release's version and its zip. Only a file from this repo's own releases will do.
    nonisolated static func release(_ d: Data, repo: String) -> (version: String, file: URL)? {
        struct Release: Decodable { struct File: Decodable { let name: String, browser_download_url: String }; let tag_name: String, assets: [File] }
        guard let r = try? JSONDecoder().decode(Release.self, from: d), let f = r.assets.first(where: { $0.name == "Wams.zip" }), let u = URL(string: f.browser_download_url) else { return nil }
        var fine = u.scheme == "https" && u.host == "github.com" && u.path.lowercased().hasPrefix("/\(repo.lowercased())/releases/download/")
        #if CHECKS
        if ProcessInfo.processInfo.environment["WAMS_FEED"] != nil, u.host == "127.0.0.1" { fine = true }
        #endif
        let v = r.tag_name.hasPrefix("v") ? String(r.tag_name.dropFirst()) : r.tag_name
        return fine && numbers(v) != nil ? (v, u) : nil
    }
    nonisolated private static func numbers(_ v: String) -> [Int]? {
        let n = v.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return n.isEmpty || n.contains { $0 == nil } ? nil : n.map { $0! }
    }
    /// 0.10 comes after 0.9, and 1.0 is the same as 1.
    nonisolated static func newer(_ a: String, than b: String) -> Bool {
        guard let a = numbers(a), let b = numbers(b) else { return false }
        for i in 0..<max(a.count, b.count) { let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0; if x != y { return x > y } }
        return false
    }

    /// Unpacks the zip next to the app and makes sure it really is a newer Wams, signed by the same maker.
    nonisolated private static func unpack(_ zip: URL, beside bundle: URL, newerThan now: String) throws -> URL {
        let files = FileManager.default
        defer { try? files.removeItem(at: zip) }
        // An app opened straight from a download runs from a hidden read-only copy, which can't be replaced.
        guard !bundle.path.contains("/AppTranslocation/"), !bundle.path.hasPrefix("/Volumes/"), files.isWritableFile(atPath: bundle.deletingLastPathComponent().path),
              let room = try? files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: bundle, create: true) else {
            throw Problem("Move Wams to the Applications folder to get updates.")
        }
        do {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); p.arguments = ["-xk", zip.path, room.path]
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
            let app = room.appendingPathComponent("Wams.app")
            guard p.terminationStatus == 0, let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")), let v = info["CFBundleShortVersionString"] as? String else { throw Problem("The update was damaged, so it wasn't installed.") }
            guard newer(v, than: now), info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier, sameMaker(app) else { throw Problem("The update's signature didn't match, so it wasn't installed.") }
            if let need = info["LSMinimumSystemVersion"] as? String {
                let o = ProcessInfo.processInfo.operatingSystemVersion
                if newer(need, than: "\(o.majorVersion).\(o.minorVersion)") { throw Problem("The new version needs macOS \(need).") }
            }
            return app
        } catch { try? files.removeItem(at: room); throw error }
    }

    /// Holds the other app to the rule that defines this one: same name, same certificate, nothing altered.
    nonisolated static func sameMaker(_ app: URL) -> Bool {
        var me: SecCode?, mine: SecStaticCode?, rule: SecRequirement?, other: SecStaticCode?, about: CFDictionary?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &mine) == errSecSuccess, let mine,
              SecCodeCopySigningInformation(mine, SecCSFlags(rawValue: kSecCSSigningInformation), &about) == errSecSuccess,
              let made = (about as? [String: Any])?[kSecCodeInfoCertificates as String] as? [SecCertificate], !made.isEmpty,       // an unsigned copy can vouch for no one
              SecCodeCopyDesignatedRequirement(mine, [], &rule) == errSecSuccess, let rule,
              SecStaticCodeCreateWithPath(app as CFURL, [], &other) == errSecSuccess, let other else { return false }
        return SecStaticCodeCheckValidity(other, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode), rule) == errSecSuccess
    }

    /// Puts the waiting version where this one is.
    private func swap() -> Bool {
        guard let app = staged else { return false }
        staged = nil
        // Checked again, in case the copy was touched while it waited.
        guard Self.sameMaker(app) else { state = .failed("The update's signature didn't match, so it wasn't installed."); return false }
        do { _ = try FileManager.default.replaceItemAt(Bundle.main.bundleURL, withItemAt: app); try? FileManager.default.removeItem(at: app.deletingLastPathComponent()); return true }
        catch { state = .failed("The update couldn't be put in place. Download it from GitHub instead."); return false }
    }
    /// Installs at once and opens the new version.
    func restart() {
        guard swap() else { return }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"", "sh", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundleURL.path]
        try? p.run(); NSApp.terminate(nil)
    }
    /// A version that is ready goes in when Wams quits, so the next opening is the new one.
    func quitting() { if auto { _ = swap() } }
}

struct UpdateRow: View {
    @ObservedObject var updates: Updates
    var body: some View {
        if updates.available {
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Keep Wams up to date", isOn: $updates.auto)
                HStack {
                    Text(line).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if case .ready = updates.state { Button("Restart to update") { updates.restart() }.controlSize(.small) }
                    else { Button("Check now") { updates.check() }.controlSize(.small).disabled(busy) }
                }
            }.padding(.horizontal, 12)
        }
    }
    private var busy: Bool { switch updates.state { case .checking, .fetching: return true; default: return false } }
    private var line: String {
        switch updates.state {
        case .idle: return "Version \(updates.version)"
        case .checking: return "Checking for updates."
        case .fetching(let v): return "Downloading version \(v)."
        case .ready(let v): return "Version \(v) is ready."
        case .current: return "Version \(updates.version) is the newest."
        case .failed(let why): return why
        }
    }
}
