import Foundation
import ToqueKit

/// Presentation of the Scale conversions: labels, notes and locale formatting. The arithmetic is `WeightConversion` in ToqueKit.
enum WeightConversions {
    /// Row ids are the unit, never the formatted text: they stay the same while the weight changes.
    struct Row: Identifiable, Equatable {
        let id: String
        let value: String
        /// Assumption for volume lines; nil for exact mass lines.
        let note: String?
    }

    typealias Ingredient = WeightConversion.Ingredient

    /// Exact mass lines. A line that would print zero is dropped.
    static func massRows(grams: Int) -> [Row] {
        guard let mass = WeightConversion.mass(grams: grams) else { return [] }
        let candidates: [(id: String, value: Double, unit: UnitMass, digits: Int)] = [
            ("kg", mass.kilograms, .kilograms, 3),
            ("oz", mass.ounces, .ounces, 1),
            ("lb", mass.pounds, .pounds, 1),
        ]
        return candidates.compactMap { c in
            guard !isZero(c.value, c.digits) else { return nil }
            return Row(id: c.id, value: measured(Measurement(value: c.value, unit: c.unit), digits: c.digits), note: nil)
        }
    }

    /// Volume lines from grams and an ingredient. Empty unless the weight is positive.
    static func volumeRows(grams: Int, ingredient: Ingredient) -> [Row] {
        guard let v = WeightConversion.volume(grams: grams, of: ingredient) else { return [] }
        let note = String(localized: "\(ingredient.name) · \(num(ingredient.gramsPerMilliliter, 2)) g/ml — approximate")

        var rows: [Row] = []
        func add(_ id: String, _ text: String, _ value: Double, _ digits: Int) {
            guard !isZero(value, digits) else { return }
            rows.append(Row(id: id, value: text, note: note))
        }
        add("ml", measured(Measurement(value: v.milliliters, unit: UnitVolume.milliliters), digits: 0), v.milliliters, 0)
        add("cl", measured(Measurement(value: v.centiliters, unit: UnitVolume.centiliters), digits: 1), v.centiliters, 1)
        add("tsp", String(localized: "\(num(v.teaspoons, 1)) tsp"), v.teaspoons, 1)
        add("tbsp", String(localized: "\(num(v.tablespoons, 1)) tbsp"), v.tablespoons, 1)
        add("cup", String(localized: "\(num(v.cups, 2)) cup (240 ml)"), v.cups, 2)
        return rows
    }

    private static func num(_ value: Double, _ digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(digits)))
    }

    private static func measured<U: Dimension>(_ value: Measurement<U>, digits: Int) -> String {
        value.formatted(
            .measurement(
                width: .abbreviated,
                usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(digits))))
    }

    private static func isZero(_ value: Double, _ digits: Int) -> Bool {
        let scale = pow(10.0, Double(digits))
        return (value * scale).rounded() == 0
    }
}

extension WeightConversion.Ingredient {
    /// The ingredient's name in the phone's language.
    var name: String {
        switch self {
        case .water: String(localized: "Water")
        case .milk: String(localized: "Milk")
        case .cream: String(localized: "Cream")
        case .oil: String(localized: "Oil")
        case .sugar: String(localized: "Sugar")
        case .flour: String(localized: "Flour")
        }
    }
}
