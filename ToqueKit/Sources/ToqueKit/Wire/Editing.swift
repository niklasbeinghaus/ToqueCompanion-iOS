import Foundation

// Reply of POST /api/recipes/{id}/copy (and of GET /api/recipes/{id}/edit): an own recipe as stored.
// Kotlin: EditableRecipe, EditGroupWire, EditStepWire, EditLimitsWire, MachineStepWire (RecipeWrite.kt, Wire.kt).
// Not modelled: `settings` (the step-setting catalogue, lot B); it is ignored by the decoder.

/// A step's machine setting as stored (read-only here). Kotlin: MachineStepWire.
public struct EditMachineWire: Decodable, Equatable, Sendable {
    public var program = ""
    public var seconds = 0
    public var speed = 0
    public var tempC = 0
    public var reverse = false
    public var accessory = ""
    public var pulses = 0
    /// The setting as the robot's language shows it, e.g. "20 min · 100 °C · vitesse 1".
    public var summary = ""

    public init() {}

    enum CodingKeys: String, CodingKey { case program, seconds, speed, tempC, reverse, accessory, pulses, summary }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        program = c.value(.program, program)
        seconds = c.value(.seconds, seconds)
        speed = c.value(.speed, speed)
        tempC = c.value(.tempC, tempC)
        reverse = c.value(.reverse, reverse)
        accessory = c.value(.accessory, accessory)
        pulses = c.value(.pulses, pulses)
        summary = c.value(.summary, summary)
    }
}

/// One ingredient group: `title` "" for the unnamed group, `items` the lines as the robot shows them. Kotlin: EditGroupWire.
public struct EditGroupWire: Decodable, Equatable, Sendable {
    public var title = ""
    public var items: [String] = []

    public init() {}

    enum CodingKeys: String, CodingKey { case title, items }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = c.value(.title, title)
        items = c.value(.items, items)
    }
}

/// One step as stored. `index` is what the editor sends back as `from`. Kotlin: EditStepWire.
public struct EditStepWire: Decodable, Equatable, Sendable {
    public var index = 0
    public var text = ""
    /// 0: no weighing.
    public var grams = 0
    public var machine: EditMachineWire?
    public var needsReview = false

    public init() {}

    enum CodingKeys: String, CodingKey { case index, text, grams, machine, needsReview }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        index = c.value(.index, index)
        text = c.value(.text, text)
        grams = c.value(.grams, grams)
        machine = c.optional(.machine)
        needsReview = c.value(.needsReview, needsReview)
    }
}

/// The limits the editor enforces. Kotlin: EditLimitsWire. Absent or invalid values take the defaults below
/// (the robot's own constants, RecipeRules / RecipeEdits as of this contract); a value of 0 or less is ignored.
public struct EditLimits: Decodable, Equatable, Sendable {
    public var minServings = 1
    public var maxServings = 20
    public var maxTotalMinutes = 600
    public var maxGrams = 5000
    public var maxTitle = 200
    public var maxLine = 300
    public var maxStepText = 1500
    public var maxIngredients = 100
    public var maxSteps = 60
    public var maxBodyBytes = 196_608

    public init() {}

    enum CodingKeys: String, CodingKey {
        case minServings, maxServings, maxTotalMinutes, maxGrams, maxTitle, maxLine, maxStepText
        case maxIngredients, maxSteps, maxBodyBytes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func positive(_ key: CodingKeys, _ fallback: Int) -> Int {
            let v: Int = c.value(key, fallback)
            return v > 0 ? v : fallback
        }
        minServings = positive(.minServings, minServings)
        maxServings = positive(.maxServings, maxServings)
        maxTotalMinutes = positive(.maxTotalMinutes, maxTotalMinutes)
        maxGrams = positive(.maxGrams, maxGrams)
        maxTitle = positive(.maxTitle, maxTitle)
        maxLine = positive(.maxLine, maxLine)
        maxStepText = positive(.maxStepText, maxStepText)
        maxIngredients = positive(.maxIngredients, maxIngredients)
        maxSteps = positive(.maxSteps, maxSteps)
        maxBodyBytes = positive(.maxBodyBytes, maxBodyBytes)
    }
}

/// An own recipe as stored on the robot, with its `version`. Kotlin: EditableRecipe.
public struct EditableRecipe: Decodable, Equatable, Sendable {
    public var id = ""
    public var version = ""
    public var title = ""
    public var servings = 0
    public var totalMinutes = 0
    /// At least 1 (the robot's rule).
    public var difficulty = 1
    public var ingredients: [EditGroupWire] = []
    public var steps: [EditStepWire] = []
    public var limits = EditLimits()

    public init() {}

    enum CodingKeys: String, CodingKey { case id, version, title, servings, totalMinutes, difficulty, ingredients, steps, limits }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, id)
        version = c.value(.version, version)
        title = c.value(.title, title)
        servings = c.value(.servings, servings)
        totalMinutes = c.value(.totalMinutes, totalMinutes)
        difficulty = max(1, c.value(.difficulty, difficulty))
        ingredients = c.array(.ingredients)
        steps = c.array(.steps)
        limits = c.value(.limits, EditLimits())
    }
}
