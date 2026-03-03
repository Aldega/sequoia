import Foundation
import SwiftData

struct PlanService {
    static func getOrCreatePlanDay(for date: Date, context: ModelContext) -> PlanDay {
        let day = LocalDay(date: date)
        let key = day.dayKey

        let descriptor = FetchDescriptor<PlanDay>(
            predicate: #Predicate { $0.dayKey == key }
        )

        if let existing = try? context.fetch(descriptor).first {
            return existing
        }

        let newDay = PlanDay(
            dayKey: key,
            date: day.start,
            timeZoneId: TimeZone.current.identifier,
            createdAt: Date(),
            updatedAt: Date()
        )
        context.insert(newDay)
        try? context.save()
        return newDay
    }
}
