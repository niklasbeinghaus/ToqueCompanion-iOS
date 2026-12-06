import Foundation
import ToqueKit

// Shared by the app and the widget: both compile this file and the same Localizable.xcstrings.

extension UIText {
    /// The sentence in the phone's language. The phone's language is what the app follows. A key missing from the
    /// catalog shows its English sentence, so a missing translation is never a bare key.
    var localized: String {
        guard let key else { return string }
        let format = NSLocalizedString(key, comment: "")
        guard !args.isEmpty else { return format }
        let values: [CVarArg] = args.map { $0.localized as NSString }
        return String(format: format, arguments: values)
    }
}
