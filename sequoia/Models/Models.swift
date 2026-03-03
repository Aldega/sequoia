import Foundation
import SwiftData

// MARK: - Activity UI + Capabilities

enum ActivityUIKind: Int, Codable, CaseIterable, Identifiable, Sendable {
    case timer = 0
    case event = 1
    case counter = 2
    case note = 3
    case workout = 10
    case reading = 11
    case food = 12

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .timer: return "Таймер"
        case .event: return "Событие"
        case .counter: return "Счётчик (+1)"
        case .note: return "Заметка"
        case .workout: return "Тренировка"
        case .reading: return "Чтение"
        case .food: return "Еда"
        }
    }
}

nonisolated struct ActivityCapability: OptionSet, Codable {
    let rawValue: Int64
    init(rawValue: Int64) { self.rawValue = rawValue }

    static let sessions    = ActivityCapability(rawValue: 1 << 0) // FactSession
    static let events      = ActivityCapability(rawValue: 1 << 1) // FactEvent
    static let quantities  = ActivityCapability(rawValue: 1 << 2) // value+unit
    static let notes       = ActivityCapability(rawValue: 1 << 3) // text notes
    static let structured  = ActivityCapability(rawValue: 1 << 4) // payload JSON (workout sets, etc.)
}

// MARK: - Plan enums

enum PlanMatchKind: Int, Codable, CaseIterable, Identifiable {
    case activity = 0
    case category = 1
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .activity: return "По активности"
        case .category: return "По категории"
        }
    }
}

enum PlanGoalType: Int, Codable, CaseIterable, Identifiable {
    case check = 0
    case durationAtLeast = 1
    case countAtLeast = 2
    case quantityAtLeast = 3
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .check: return "Факт (сделано)"
        case .durationAtLeast: return "Длительность ≥"
        case .countAtLeast: return "Количество событий ≥"
        case .quantityAtLeast: return "Сумма/объём ≥"
        }
    }
}

enum DurationCountMode: Int, Codable, CaseIterable, Identifiable {
    case inclusive = 0
    case exclusive = 1
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .inclusive: return "Включая подактивности"
        case .exclusive: return "Исключая подактивности"
        }
    }
}

// MARK: - Core models

@Model
final class Category {
    @Attribute(.unique) var id: UUID
    var name: String
    var colorHex: String
    var symbolName: String
    var sortOrder: Int
    var isArchived: Bool

    @Relationship(inverse: \Activity.category)
    var activities: [Activity]

    init(
        id: UUID = UUID(),
        name: String,
        colorHex: String = "#4F46E5",
        symbolName: String = "tag",
        sortOrder: Int = 0,
        isArchived: Bool = false
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.symbolName = symbolName
        self.sortOrder = sortOrder
        self.isArchived = isArchived
        self.activities = []
    }
}

@Model
final class Activity {
    @Attribute(.unique) var id: UUID
    var name: String

    // Routing / behavior
    var uiKindRaw: Int
    var capabilitiesRaw: Int64
    var defaultUnit: String?        // e.g. "ml", "glass", "kg", "reps"

    var isArchived: Bool
    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .nullify)
    var category: Category?

    var uiKind: ActivityUIKind {
        get { ActivityUIKind(rawValue: uiKindRaw) ?? .timer }
        set { uiKindRaw = newValue.rawValue }
    }

    var capabilities: ActivityCapability {
        get { ActivityCapability(rawValue: capabilitiesRaw) }
        set { capabilitiesRaw = newValue.rawValue }
    }
    
    func hasCap(_ cap: ActivityCapability) -> Bool {
        capabilities.contains(cap)
    }

    init(
        id: UUID = UUID(),
        name: String,
        category: Category? = nil,
        uiKind: ActivityUIKind = .timer,
        capabilities: ActivityCapability = [.sessions],
        defaultUnit: String? = nil,
        isArchived: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.uiKindRaw = uiKind.rawValue
        self.capabilitiesRaw = capabilities.rawValue
        self.defaultUnit = defaultUnit
        self.isArchived = isArchived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

// MARK: - Fact: Sessions (interval tree)

@Model
final class FactSession {
    @Attribute(.unique) var id: UUID
    var start: Date
    var end: Date?                // nil = ongoing

    var label: String?
    var note: String?

    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .nullify)
    var activity: Activity?

    // ✅ self-hierarchy: inverse только на children
    var parent: FactSession?

    @Relationship(deleteRule: .cascade, inverse: \FactSession.parent)
    var children: [FactSession] = []

    init(
        id: UUID = UUID(),
        activity: Activity?,
        start: Date,
        end: Date? = nil,
        parent: FactSession? = nil,
        label: String? = nil,
        note: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.activity = activity
        self.start = start
        self.end = end
        self.parent = parent
        self.label = label
        self.note = note
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        // children инициализируется значением по умолчанию: []
    }
}

// MARK: - Fact: Events (instant / measurement / note / structured)

@Model
final class FactEvent {
    @Attribute(.unique) var id: UUID

    var timestamp: Date

    var label: String?            // короткий заголовок
    var text: String?             // мысль/заметка/фраза

    var value: Double?            // количество/вес/объём/и т.п.
    var unit: String?             // "ml", "kg", "glass", ...

    var payloadType: String?      // "workout_set", "food_item", "reading_quote"...
    @Attribute(.externalStorage) var payload: Data?  // JSON

    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .nullify)
    var activity: Activity?

    // контекст: к какой сессии привязать событие (опционально)
    @Relationship(deleteRule: .nullify)
    var contextSession: FactSession?

    init(
        id: UUID = UUID(),
        activity: Activity?,
        timestamp: Date = Date(),
        label: String? = nil,
        text: String? = nil,
        value: Double? = nil,
        unit: String? = nil,
        payloadType: String? = nil,
        payload: Data? = nil,
        contextSession: FactSession? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.activity = activity
        self.timestamp = timestamp
        self.label = label
        self.text = text
        self.value = value
        self.unit = unit
        self.payloadType = payloadType
        self.payload = payload
        self.contextSession = contextSession
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

// MARK: - Plan (no time-of-day)

@Model
final class PlanDay {
    @Attribute(.unique) var dayKey: Int     // YYYYMMDD in local tz at creation
    var date: Date                          // normalized start of day
    var timeZoneId: String                  // to be explicit for exports/travel

    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \PlanItem.planDay)
    var items: [PlanItem]

    init(
        dayKey: Int,
        date: Date,
        timeZoneId: String = TimeZone.current.identifier,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.dayKey = dayKey
        self.date = date
        self.timeZoneId = timeZoneId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.items = []
    }
}

@Model
final class PlanItem {
    @Attribute(.unique) var id: UUID

    var title: String
    var sortOrder: Int

    // matching
    var matchKindRaw: Int
    @Relationship(deleteRule: .nullify) var activity: Activity?
    @Relationship(deleteRule: .nullify) var category: Category?

    // goal
    var goalTypeRaw: Int

    var targetSeconds: Double?
    var targetCount: Int?
    var targetQuantity: Double?
    var targetUnit: String?

    var countModeRaw: Int  // inclusive/exclusive (for duration goals)

    // overrides / notes
    var manualDone: Bool?
    var note: String?

    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .nullify)
    var planDay: PlanDay?

    var matchKind: PlanMatchKind {
        get { PlanMatchKind(rawValue: matchKindRaw) ?? .activity }
        set { matchKindRaw = newValue.rawValue }
    }

    var goalType: PlanGoalType {
        get { PlanGoalType(rawValue: goalTypeRaw) ?? .check }
        set { goalTypeRaw = newValue.rawValue }
    }

    var countMode: DurationCountMode {
        get { DurationCountMode(rawValue: countModeRaw) ?? .inclusive }
        set { countModeRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        title: String,
        sortOrder: Int = 0,
        matchKind: PlanMatchKind = .activity,
        activity: Activity? = nil,
        category: Category? = nil,
        goalType: PlanGoalType = .check,
        targetSeconds: Double? = nil,
        targetCount: Int? = nil,
        targetQuantity: Double? = nil,
        targetUnit: String? = nil,
        countMode: DurationCountMode = .inclusive,
        manualDone: Bool? = nil,
        note: String? = nil,
        planDay: PlanDay? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.sortOrder = sortOrder
        self.matchKindRaw = matchKind.rawValue
        self.activity = activity
        self.category = category
        self.goalTypeRaw = goalType.rawValue
        self.targetSeconds = targetSeconds
        self.targetCount = targetCount
        self.targetQuantity = targetQuantity
        self.targetUnit = targetUnit
        self.countModeRaw = countMode.rawValue
        self.manualDone = manualDone
        self.note = note
        self.planDay = planDay
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
