import Foundation
import ToqueKit

enum JournalFilter: Hashable {
    case all, recipes, manual
}

struct JournalActivityDay {
    let date: Date?
    let activities: [ActivityWire]
}
