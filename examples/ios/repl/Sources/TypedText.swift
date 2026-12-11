import Foundation

// What the editor gives, before it is wrapped for any language.
enum TypedText {
    // The iOS keyboard types curly quotes by default, which neither Perl nor
    // Ruby reads as quotes. (UITextView.appearance() cannot turn them off:
    // UIKit asserts on smartQuotesType there.)
    static func straightenQuotes(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{201C}", with: "\"")
            .replacingOccurrences(of: "\u{201D}", with: "\"")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{2019}", with: "'")
    }
}
