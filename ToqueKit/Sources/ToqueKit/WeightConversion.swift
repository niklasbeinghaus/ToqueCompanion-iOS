import Foundation

/// Pure arithmetic for showing the robot's grams in other units. Display only: nothing here
/// is sent to the robot, and no rounding is done here (that belongs to the presentation).
///
/// Mass ↔ mass is exact. Volume needs an ingredient: the only densities are the cases of
/// `WeightConversion.Ingredient`, so a caller cannot pass one in (and none is zero).
public enum WeightConversion {
    /// Grams per international avoirdupois ounce (exact definition: 28.349523125 g).
    public static let gramsPerOunce = 28.349523125
    /// Grams per avoirdupois pound (exact definition: 453.59237 g).
    public static let gramsPerPound = 453.59237
    /// Millilitres in one teaspoon (metric).
    public static let mlPerTeaspoon = 5.0
    /// Millilitres in one tablespoon (metric).
    public static let mlPerTablespoon = 15.0
    /// Millilitres in one cup: the US customary cup, rounded to 240 ml (not the 236.6 ml of
    /// Foundation, not the 250 ml metric cup).
    public static let mlPerCup = 240.0

    /// The ingredients a weight can be turned into a volume for, each with its density.
    public enum Ingredient: String, CaseIterable, Sendable, Identifiable {
        case water, milk, cream, oil, sugar, flour

        public var id: String { rawValue }

        /// Grams per millilitre. Typical values, assumed; not measured for this robot.
        public var gramsPerMilliliter: Double {
            switch self {
            case .water: 1.00
            case .milk: 1.03
            case .cream: 1.00
            case .oil: 0.92
            case .sugar: 0.85
            case .flour: 0.53
            }
        }
    }

    /// The same mass in each unit. Non-nil only for a positive weight.
    public struct Mass: Equatable, Sendable {
        public let kilograms: Double
        public let ounces: Double
        public let pounds: Double
    }

    /// A volume in each unit. Non-nil only for a positive weight.
    public struct Volume: Equatable, Sendable {
        public let milliliters: Double
        public var centiliters: Double { milliliters / 10 }
        public var teaspoons: Double { milliliters / mlPerTeaspoon }
        public var tablespoons: Double { milliliters / mlPerTablespoon }
        public var cups: Double { milliliters / mlPerCup }
    }

    /// Mass in each unit. Returns nil for zero or negative grams: those are not converted.
    public static func mass(grams: Int) -> Mass? {
        guard grams > 0 else { return nil }
        let g = Double(grams)
        return Mass(kilograms: g / 1000, ounces: g / gramsPerOunce, pounds: g / gramsPerPound)
    }

    /// Volume of `grams` of `ingredient`. Returns nil for zero or negative grams.
    public static func volume(grams: Int, of ingredient: Ingredient) -> Volume? {
        guard grams > 0 else { return nil }
        return Volume(milliliters: Double(grams) / ingredient.gramsPerMilliliter)
    }
}
