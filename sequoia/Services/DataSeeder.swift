import Foundation
import SwiftData

struct DataSeeder {
    private static let seedKey = "sequoia.didSeed.v1"

    static func seedIfNeeded(context: ModelContext) {
        let did = UserDefaults.standard.bool(forKey: seedKey)
        guard !did else { return }

        // Categories
        let general = Category(name: "Общее", colorHex: "#64748B", symbolName: "square.grid.2x2")
        let health  = Category(name: "Здоровье", colorHex: "#16A34A", symbolName: "heart")
        let work    = Category(name: "Работа", colorHex: "#2563EB", symbolName: "briefcase")
        let mind    = Category(name: "Сознание", colorHex: "#7C3AED", symbolName: "brain")

        context.insert(general)
        context.insert(health)
        context.insert(work)
        context.insert(mind)

        // Activities
        func add(_ a: Activity) { context.insert(a) }

        add(Activity(
            name: "В дороге",
            category: general,
            uiKind: .timer,
            capabilities: [.sessions]
        ))

        add(Activity(
            name: "На работе",
            category: work,
            uiKind: .timer,
            capabilities: [.sessions]
        ))

        add(Activity(
            name: "Чтение",
            category: mind,
            uiKind: .reading,
            capabilities: [.sessions, .events, .notes]
        ))

        add(Activity(
            name: "Тренировка",
            category: health,
            uiKind: .workout,
            capabilities: [.sessions, .events, .structured]
        ))

        add(Activity(
            name: "Вода",
            category: health,
            uiKind: .counter,
            capabilities: [.events, .quantities],
            defaultUnit: "glass"
        ))

        add(Activity(
            name: "Еда",
            category: health,
            uiKind: .food,
            capabilities: [.events, .notes]
        ))

        add(Activity(
            name: "Мысль",
            category: mind,
            uiKind: .note,
            capabilities: [.events, .notes]
        ))

        do {
            try context.save()
            UserDefaults.standard.set(true, forKey: seedKey)
        } catch {
            // ignore for MVP
        }
    }
}
