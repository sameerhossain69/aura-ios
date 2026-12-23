import AuraCore
import Foundation
import Network

struct Failure: LocalizedError { let text: String; var signedOut = false; var errorDescription: String? { text } }

/// Talks to the backend that Android uses too: accounts, sync, and the AI.
@MainActor @Observable
final class CloudSync {
    struct Device: Identifiable, Decodable { let id: String; let name: String; let addedAt: Double; let lastSeen: Double; let current: Bool }

    private(set) var signedIn = Keychain.get("session") != nil
    private(set) var running = false
    private(set) var last: Date?
    private(set) var problem: String?
    @ObservationIgnored private let store: Store
    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private var later: Task<Void, Never>?
    @ObservationIgnored private let network = NWPathMonitor()
    @ObservationIgnored private var again = false

    init(store: Store, settings: Settings) {
        self.store = store; self.settings = settings
        network.pathUpdateHandler = { [weak self] p in if p.status == .satisfied { Task { @MainActor in self?.soon() } } }
        network.start(queue: .global(qos: .utility))
    }

    // MARK: Account

    /// Returns the recovery key, which is shown once.
    func createAccount(server: String, ownerToken: String) async throws -> String {
        let r = try await call("POST", "/v1/auth/register", ["device": deviceName], server: server, token: ownerToken)
        try signIn(server, r)
        return r["recoveryKey"] as? String ?? ""
    }
    func link(server: String, code: String) async throws { try signIn(server, try await call("POST", "/v1/auth/link", ["code": code, "device": deviceName], server: server, token: "")) }
    func recover(server: String, key: String) async throws { try signIn(server, try await call("POST", "/v1/auth/recover", ["recoveryKey": key, "device": deviceName], server: server, token: "")) }
    func linkCode() async throws -> String { try await call("POST", "/v1/auth/link-code", [:])["code"] as? String ?? "" }
    func devices() async throws -> [Device] {
        let r = try await call("GET", "/v1/auth/devices", nil)
        return try JSONDecoder().decode([Device].self, from: JSONSerialization.data(withJSONObject: r["devices"] ?? []))
    }
    func remove(_ d: Device) async throws { _ = try await call("POST", "/v1/auth/sign-out", ["id": d.id]) }

    private var deviceName: String { "iPhone" }
    private func signIn(_ server: String, _ r: [String: Any]) throws {
        guard let t = r["token"] as? String, Keychain.set("session", t) else { throw Failure(text: "The sign-in couldn't be stored in the Keychain.") }
        settings.server = Self.clean(server); settings.cursor = 0
        // A different account knows nothing about what was sent before.
        store.records().forEach { $0.shadow = nil }; store.commit()
        signedIn = true; problem = nil
        soon(0)
    }
    func signOut() async { _ = try? await call("POST", "/v1/auth/sign-out", [:]); forget() }
    /// Leaves the account on this phone only. Tasks stay here.
    func forget() { later?.cancel(); Keychain.set("session", nil); signedIn = false; settings.cursor = 0; problem = nil; last = nil }
    func deleteAccount() async throws { _ = try await call("DELETE", "/v1/account", nil); forget() }

    // MARK: Sync

    func soon(_ seconds: Double = 2) {
        guard signedIn else { return }
        later?.cancel()
        later = Task { try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled { await sync() } }
    }

    func sync() async {
        guard signedIn else { return }
        if running { again = true; return }
        running = true
        repeat {
            again = false
            do { try await exchange(); last = .now; problem = nil }
            catch let f as Failure { problem = f.text; if f.signedOut { forget(); problem = "This iPhone was signed out. Link it again to sync." } }
            catch { problem = "No connection. Your changes are saved here and will sync later." }
        } while again && problem == nil
        running = false
    }

    private func exchange() async throws {
        // The first time, fetch before sending, so the same task made on both phones is joined and not doubled.
        if settings.cursor == 0 { while try await round([]) {} ; joinTwins() }
        while true {
            let list = waiting()
            let more = try await round(Array(list.prefix(20)))
            if !more, list.count <= 20 { break }
        }
    }

    private func waiting() -> [[String: Any]] {
        store.records().sorted { $0.changedAt < $1.changedAt }.compactMap { r in
            if r.gone { return ["uid": r.uid, "kind": r.kind, "at": r.changedAt, "deleted": true] }
            let f = Wire.changed(jsonFields(r.data) ?? [:], since: jsonFields(r.shadow))
            return f.isEmpty ? nil : ["uid": r.uid, "kind": r.kind, "at": r.changedAt, "fields": f]
        }
    }

    /// Sends one batch and takes in one page. Returns true when the server has more.
    private func round(_ changes: [[String: Any]]) async throws -> Bool {
        let sent = Dictionary(uniqueKeysWithValues: changes.compactMap { c in (c["uid"] as? String).flatMap { u in store.record(u).map { (u, ($0.data, $0.changedAt)) } } })
        let r = try await call("POST", "/v1/sync", ["cursor": settings.cursor, "changes": changes])
        guard let list = r["records"] as? [[String: Any]], let cursor = r["cursor"] as? Int else { throw Failure(text: "The server's answer made no sense.") }
        for x in list {
            guard let uid = x["uid"] as? String, let kind = x["kind"] as? String else { continue }
            let mine = store.record(uid)
            // What this phone knew the server had: the version just sent, or the last one received.
            let base = sent[uid].map { jsonFields($0.0) } ?? jsonFields(mine?.shadow)
            let unsent = mine.map { Wire.changed(jsonFields($0.data) ?? [:], since: base) } ?? [:]
            if x["deleted"] as? Bool == true {
                // An edit made here that the server hasn't seen may bring it back, so that one stays for now.
                if let mine, mine.gone || unsent.isEmpty { store.context.delete(mine) }
                continue
            }
            let fields = x["fields"] as? [String: Any] ?? [:]
            guard let mine else {
                let n = Record(uid: uid, kind: kind, data: jsonData(fields), changedAt: 0); n.shadow = n.data
                // Deleted here while it was being sent for the first time, so the server has to hear that too.
                if sent[uid] != nil { n.gone = true; n.changedAt = Int(Date.now.timeIntervalSince1970 * 1000) }
                store.context.insert(n); continue
            }
            // Someone edited it after it was deleted here, so it is back.
            if mine.gone, let at = sent[uid]?.1, at == mine.changedAt { mine.gone = false }
            mine.data = jsonData(fields.merging(base == nil ? [:] : unsent) { $1 }); mine.shadow = jsonData(fields)
        }
        settings.cursor = cursor
        store.commit()
        if !list.isEmpty { store.onChange(false) }
        return r["more"] as? Bool ?? false
    }

    private func joinTwins() {
        func key(_ r: Record) -> String? { jsonFields(r.data).map { f in ["title", "date", "startTime", "deadline", "recurrence"].map { "\(f[$0] ?? "")".lowercased() }.joined(separator: "|") } }
        let tasks = store.records().filter { $0.kind == "task" && !$0.gone }
        let known = Set(tasks.filter { $0.shadow != nil }.compactMap(key))
        for r in tasks where r.shadow == nil { if let k = key(r), known.contains(k) { store.context.delete(r) } }
        store.commit(); store.onChange(false)
    }

    // MARK: AI

    var aiReady: Bool { signedIn }
    /// Sends the sentence and the current time, never the task list.
    func interpret(_ text: String, _ now: Moment, _ history: String?) async throws -> Parsed {
        var b: [String: Any] = ["text": String(text.prefix(1000)), "now": now.toMinute.description, "timezone": TimeZone.current.identifier]
        if let history { b["history"] = String(history.prefix(1000)) }
        return AiIntent.decode(try JSONSerialization.data(withJSONObject: try await call("POST", "/v1/interpret", b)))
    }
    func health() async throws -> String { try await call("GET", "/v1/health", nil)["provider"] as? String ?? "none" }

    // MARK: HTTP

    static func clean(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix("/") { t.removeLast() }
        return t.contains("://") || t.isEmpty ? t : "https://" + t
    }

    private func call(_ method: String, _ path: String, _ body: [String: Any]?, server: String? = nil, token: String? = nil) async throws -> [String: Any] {
        let base = Self.clean(server ?? settings.server)
        guard base.hasPrefix("https://"), let url = URL(string: base + path) else { throw Failure(text: "The server address must start with https://") }
        var r = URLRequest(url: url, timeoutInterval: 30); r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        let t = token ?? Keychain.get("session") ?? ""
        if !t.isEmpty { r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
        if let body { r.httpBody = try JSONSerialization.data(withJSONObject: body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (d, resp) = try await URLSession.shared.data(for: r)
        let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200, let j else { throw Failure(text: j?["error"] as? String ?? "The server answered with error \(code).", signedOut: code == 401 && token == nil) }
        return j
    }
}
