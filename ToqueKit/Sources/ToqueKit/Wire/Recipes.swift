import Foundation

// Recipe wire types. Mirrors core/.../companion/Wire.kt: RecipeSummary (RecipeCard), CatalogPageWire (RecipePage),
// CatalogChipWire (CatalogChip), IngredientWire, IngredientGroupWire and RecipeDetail. Decode-only and lenient:
// every field takes the default Wire.kt's fromMap gives, unknown keys are ignored (COMPANION.md §1).

/// One recipe of the catalogue list (`items` of GET /api/recipes). Kotlin: RecipeSummary.
public struct RecipeCard: Decodable, Equatable, Sendable {
    public var id = ""
    public var title = ""
    public var category = ""
    public var totalMinutes = 0
    public var favorite = false
    /// The robot owner's own recipe ("Ma recette").
    public var user = false
    public var hasImage = false
    public var machineSteps = 0
    /// Average out of 5, 0 when none.
    public var rating = 0.0

    public init() {}

    enum CodingKeys: String, CodingKey {
        case id, title, category, totalMinutes, favorite, user, hasImage, machineSteps, rating
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, id)
        title = c.value(.title, title)
        category = c.value(.category, category)
        totalMinutes = c.value(.totalMinutes, totalMinutes)
        favorite = c.value(.favorite, favorite)
        user = c.value(.user, user)
        hasImage = c.value(.hasImage, hasImage)
        machineSteps = c.value(.machineSteps, machineSteps)
        rating = c.value(.rating, rating)
    }
}

/// A chip of the robot's recipe list: the `filter` to send back, with its `category` for a category.
/// Kotlin: CatalogChipWire. A phone skips a `filter` it does not know.
public struct CatalogChip: Decodable, Equatable, Sendable {
    public var filter = ""
    public var category = ""

    public init() {}

    enum CodingKeys: String, CodingKey { case filter, category }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        filter = c.value(.filter, filter)
        category = c.value(.category, category)
    }
}

/// One page of GET /api/recipes. Kotlin: CatalogPageWire.
public struct RecipePage: Decodable, Equatable, Sendable {
    public var total = 0
    public var offset = 0
    public var items: [RecipeCard] = []
    /// The robot's chips, in the order of its screen. Only on the first page (offset 0); nil on the next pages and
    /// on a robot from before this field.
    public var filters: [CatalogChip]?

    public init() {}

    enum CodingKeys: String, CodingKey { case total, offset, items, filters }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        total = c.value(.total, total)
        offset = c.value(.offset, offset)
        items = c.array(.items)
        // Absent, null or not a list: nil (Kotlin reads `filters` as null then).
        filters = (try? c.decodeIfPresent(LossyArray<CatalogChip>.self, forKey: .filters))?.items
    }
}

/// One ingredient line. Kotlin: IngredientWire.
public struct IngredientWire: Decodable, Equatable, Sendable {
    public var qty = ""
    public var unit = ""
    public var name = ""
    public var note = ""
    /// The line as the robot shows it, e.g. "20 g Beurre".
    public var display = ""

    public init() {}

    enum CodingKeys: String, CodingKey { case qty, unit, name, note, display }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        qty = c.value(.qty, qty)
        unit = c.value(.unit, unit)
        name = c.value(.name, name)
        note = c.value(.note, note)
        display = c.value(.display, display)
    }
}

/// A group of ingredients; `title` is "" for the unnamed group. Kotlin: IngredientGroupWire.
public struct IngredientGroupWire: Decodable, Equatable, Sendable {
    public var title = ""
    public var items: [IngredientWire] = []

    public init() {}

    enum CodingKeys: String, CodingKey { case title, items }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = c.value(.title, title)
        items = c.array(.items)
    }
}

/// The sheet of one recipe (GET /api/recipes/{id}, and the reply of POST …/servings). Kotlin: RecipeDetail.
/// `servings` is the number of people chosen on the robot; `baseServings` the recipe's own (0: none).
/// `baseServings`, `minServings`, `maxServings`, `totalGrams`, `bowlTooFull`, `language` and `source` are absent on
/// a robot from before those fields; the defaults then mean "no stepper" / "unknown".
public struct RecipeDetail: Decodable, Equatable, Sendable {
    public var id = ""
    public var title = ""
    public var category = ""
    public var servings = 0
    public var servingUnit = ""
    public var prepMinutes = 0
    public var totalMinutes = 0
    /// 1 easy, 2 medium, 3 hard. Never below 1.
    public var difficulty = 1
    public var favorite = false
    public var user = false
    public var author = ""
    public var rating = 0.0
    public var ratingCount = 0
    public var hasImage = false
    public var ingredients: [IngredientGroupWire] = []
    public var steps: [StepWire] = []
    public var baseServings = 0
    public var minServings = 0
    public var maxServings = 0
    /// Estimated weight of the weighed or measured ingredients at `servings`, in grams.
    public var totalGrams = 0
    /// The recipe is enlarged and `totalGrams` is above the bowl's 2500 g.
    public var bowlTooFull = false
    /// Language the robot writes this recipe's numbers in; "" on an older robot.
    public var language = ""
    /// "imported" (Lidl), "user", "community" or "mealie", as the robot's RecipeSource in lower case; "" on an older
    /// robot. A value this client does not know (a newer robot) must be read as "imported".
    public var source = ""
    /// The owner may give a step their own robot setting from the phone (`StepWire.key` and `own` are then set).
    public var ownSettings = false

    public init() {}

    enum CodingKeys: String, CodingKey {
        case id, title, category, servings, servingUnit, prepMinutes, totalMinutes, difficulty, favorite, user
        case author, rating, ratingCount, hasImage, ingredients, steps, baseServings, minServings, maxServings
        case totalGrams, bowlTooFull, language, source, ownSettings
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, id)
        title = c.value(.title, title)
        category = c.value(.category, category)
        servings = c.value(.servings, servings)
        servingUnit = c.value(.servingUnit, servingUnit)
        prepMinutes = c.value(.prepMinutes, prepMinutes)
        totalMinutes = c.value(.totalMinutes, totalMinutes)
        difficulty = max(1, c.value(.difficulty, 1))
        favorite = c.value(.favorite, favorite)
        user = c.value(.user, user)
        author = c.value(.author, author)
        rating = c.value(.rating, rating)
        ratingCount = c.value(.ratingCount, ratingCount)
        hasImage = c.value(.hasImage, hasImage)
        ingredients = c.array(.ingredients)
        steps = c.array(.steps)
        baseServings = c.value(.baseServings, baseServings)
        minServings = c.value(.minServings, minServings)
        maxServings = c.value(.maxServings, maxServings)
        totalGrams = c.value(.totalGrams, totalGrams)
        bowlTooFull = c.value(.bowlTooFull, bowlTooFull)
        language = c.value(.language, language)
        source = c.value(.source, source)
        ownSettings = c.value(.ownSettings, ownSettings)
    }
}

/// Reply of POST /api/recipes/{id}/favorite: the recipe and its saved favourite state. Kotlin: FavoriteReply.
public struct FavoriteReply: Decodable, Equatable, Sendable {
    public var id = ""
    public var favorite = false

    public init() {}

    enum CodingKeys: String, CodingKey { case id, favorite }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, id)
        favorite = c.value(.favorite, favorite)
    }
}
