import Foundation
import ToqueKit

extension DemoCook.Texts {
    /// The demo cook's words in the app's language, from the catalog.
    static var localized: DemoCook.Texts {
        DemoCook.Texts(
            title: String(localized: "Demo: a quick sauce"),
            stepOne: String(localized: "Melt the butter with the onion for one minute."),
            handPrompt: String(localized: "Add the herbs, then tap Ready."),
            stepThree: String(localized: "Stir in the cream and warm it for one minute."),
            summaryOne: String(localized: "1 min · 60 °C · speed 3"),
            summaryThree: String(localized: "1 min · 80 °C · speed 2"),
            language: Locale.current.language.languageCode?.identifier ?? "en")
    }
}
