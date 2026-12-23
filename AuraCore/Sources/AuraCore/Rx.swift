import Foundation

/// Case-insensitive patterns. Android and iOS both use the ICU engine, so the same pattern means the same thing.
struct Rx {
    struct Match { let range: NSRange; let value: String; let groups: [String] }
    private let re: NSRegularExpression
    private let whole: NSRegularExpression
    private static var cache: [String: Rx] = [:]
    private static let lock = NSLock()

    private init(_ p: String) {
        re = try! NSRegularExpression(pattern: p, options: .caseInsensitive)
        whole = try! NSRegularExpression(pattern: "\\A(?:\(p))\\z", options: .caseInsensitive)
    }
    static func of(_ p: String) -> Rx {
        lock.lock(); defer { lock.unlock() }
        if let r = cache[p] { return r }
        let r = Rx(p); cache[p] = r; return r
    }

    private func match(_ m: NSTextCheckingResult, _ s: String) -> Match {
        let ns = s as NSString
        return Match(range: m.range, value: ns.substring(with: m.range), groups: (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) })
    }
    func find(_ s: String) -> Match? { re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)).map { match($0, s) } }
    func all(_ s: String) -> [Match] { re.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)).map { match($0, s) } }
    func hit(_ s: String) -> Bool { find(s) != nil }
    func matches(_ s: String) -> Bool { whole.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil }
    func replace(_ s: String, _ with: String) -> String { re.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: with) }
}
func rx(_ p: String) -> Rx { Rx.of(p) }

extension String {
    func trim(_ chars: String) -> String { trimmingCharacters(in: CharacterSet(charactersIn: chars)) }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    func same(_ o: String) -> Bool { lowercased() == o.lowercased() }
    var isBlank: Bool { trimmed.isEmpty }
}
