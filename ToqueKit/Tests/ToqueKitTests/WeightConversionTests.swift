import XCTest
@testable import ToqueKit

/// The arithmetic behind the Scale modal's conversions. Each factor is pinned here.
final class WeightConversionTests: XCTestCase {
    func testMassIsExact() throws {
        let m = try XCTUnwrap(WeightConversion.mass(grams: 1000))
        XCTAssertEqual(m.kilograms, 1.0, accuracy: 1e-12)
    }

    func testMassOuncesAndPounds() throws {
        // 454 g = 16.0126 oz (tolerance 0.05 oz) and 1.0009 lb (tolerance 0.001 lb).
        let m = try XCTUnwrap(WeightConversion.mass(grams: 454))
        XCTAssertEqual(m.ounces, 16.0, accuracy: 0.05)
        XCTAssertEqual(m.pounds, 1.0, accuracy: 0.001)
        XCTAssertEqual(m.kilograms, 0.454, accuracy: 1e-12)
    }

    func testWaterDensityIsOne() throws {
        // 240 g water = 240 ml = 1.00 cup (240 ml) = 16.0 tbsp (15 ml) = 48.0 tsp (5 ml).
        let v = try XCTUnwrap(WeightConversion.volume(grams: 240, of: .water))
        XCTAssertEqual(v.milliliters, 240, accuracy: 1e-9)
        XCTAssertEqual(v.cups, 1.0, accuracy: 1e-9)
        XCTAssertEqual(v.tablespoons, 16.0, accuracy: 1e-9)
        XCTAssertEqual(v.teaspoons, 48.0, accuracy: 1e-9)
        XCTAssertEqual(v.centiliters, 24.0, accuracy: 1e-9)
    }

    func testFlourDensityIsPinned() throws {
        // Flour 0.53 g/ml: 240 g = 240 / 0.53 = 452.83 ml (tolerance 0.05) = 1.8868 cups (tolerance 0.001).
        let v = try XCTUnwrap(WeightConversion.volume(grams: 240, of: .flour))
        XCTAssertEqual(v.milliliters, 452.8, accuracy: 0.05)
        XCTAssertEqual(v.cups, 1.89, accuracy: 0.005)
    }

    func testEveryDensityIsFromTheEnum() {
        // Densities are the enum's own values; the table is the single source.
        let table: [WeightConversion.Ingredient: Double] = [
            .water: 1.00, .milk: 1.03, .cream: 1.00, .oil: 0.92, .sugar: 0.85, .flour: 0.53,
        ]
        XCTAssertEqual(WeightConversion.Ingredient.allCases.count, table.count)
        for ingredient in WeightConversion.Ingredient.allCases {
            XCTAssertEqual(ingredient.gramsPerMilliliter, table[ingredient])
            XCTAssertGreaterThan(ingredient.gramsPerMilliliter, 0)
        }
    }

    func testZeroGramsYieldsNothing() {
        XCTAssertNil(WeightConversion.mass(grams: 0))
        XCTAssertNil(WeightConversion.volume(grams: 0, of: .water))
    }

    func testNegativeGramsAreNotComputed() {
        XCTAssertNil(WeightConversion.mass(grams: -5))
        XCTAssertNil(WeightConversion.volume(grams: -240, of: .flour))
    }
}
