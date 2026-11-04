import Foundation

/// An `NSRegularExpression` that can live in a `static let` under Swift 6. Matching on a compiled
/// `NSRegularExpression` is documented thread-safe; the box only tells the compiler so.
struct SendableRegex: @unchecked Sendable {
    let regex: NSRegularExpression

    /// Fixed patterns only: `try!` fails at the first test run, never later.
    init(_ pattern: String, options: NSRegularExpression.Options = []) {
        regex = try! NSRegularExpression(pattern: pattern, options: options)
    }

    func matches(in text: String) -> [NSTextCheckingResult] {
        regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }

    func firstMatch(in text: String) -> NSTextCheckingResult? {
        regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }
}
