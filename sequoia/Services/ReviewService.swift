import Foundation
import SwiftData

struct PlanItemEvaluation: Identifiable {
    let id: UUID
    let title: String
    let goalType: PlanGoalType

    let done: Bool
    let manualDone: Bool?

    let actualSeconds: Double
    let targetSeconds: Double?

    let actualCount: Int
    let targetCount: Int?

    let actualQuantity: Double
    let targetQuantity: Double?
    let targetUnit: String?

    let note: String?
}

struct ReviewSummary {
    let totalItems: Int
    let doneItems: Int
    let doneRatio: Double
}

struct ReviewService {

    // MARK: Fetch helpers (MVP: fetch all then filter in-memory, ok for personal data volume)
    static func allSessions(_ context: ModelContext) -> [FactSession] {
        let d = FetchDescriptor<FactSession>(sortBy: [SortDescriptor(\.start, order: .forward)])
        return (try? context.fetch(d)) ?? []
    }

    static func allEvents(_ context: ModelContext) -> [FactEvent] {
        let d = FetchDescriptor<FactEvent>(sortBy: [SortDescriptor(\.timestamp, order: .forward)])
        return (try? context.fetch(d)) ?? []
    }

    static func sessionsOverlapping(day: LocalDay, sessions: [FactSession], now: Date = Date()) -> [FactSession] {
        sessions.filter { s in
            let sEnd = s.end ?? now
            return s.start < day.end && sEnd > day.start
        }
    }

    static func eventsInDay(day: LocalDay, events: [FactEvent]) -> [FactEvent] {
        events.filter { day.contains($0.timestamp) }
    }

    // MARK: Duration calc (inclusive/exclusive, clipped to day bounds)
    static func clippedDurationInclusive(session: FactSession, day: LocalDay, now: Date = Date()) -> Double {
        let sEnd = session.end ?? now
        let start = max(session.start, day.start)
        let end = min(sEnd, day.end)
        let dt = end.timeIntervalSince(start)
        return max(0, dt)
    }

    static func duration(session: FactSession, day: LocalDay, mode: DurationCountMode, now: Date = Date()) -> Double {
        let inclusive = clippedDurationInclusive(session: session, day: day, now: now)
        guard mode == .exclusive else { return inclusive }

        // subtract children's inclusive time (children don't overlap under same parent by design)
        let childrenSum = session.children.reduce(0.0) { acc, child in
            acc + clippedDurationInclusive(session: child, day: day, now: now)
        }
        return max(0, inclusive - childrenSum)
    }

    // MARK: Matching
    static func matches(session: FactSession, item: PlanItem) -> Bool {
        guard let a = session.activity else { return false }
        switch item.matchKind {
        case .activity:
            return item.activity?.id == a.id
        case .category:
            return item.category?.id == a.category?.id
        }
    }

    static func matches(event: FactEvent, item: PlanItem) -> Bool {
        guard let a = event.activity else { return false }
        switch item.matchKind {
        case .activity:
            return item.activity?.id == a.id
        case .category:
            return item.category?.id == a.category?.id
        }
    }

    // MARK: Evaluation
    static func evaluatePlan(for date: Date, context: ModelContext, now: Date = Date()) -> (ReviewSummary, [PlanItemEvaluation]) {
        let day = LocalDay(date: date)
        let planDay = PlanService.getOrCreatePlanDay(for: date, context: context)

        let sessionsAll = allSessions(context)
        let eventsAll = allEvents(context)

        let daySessions = sessionsOverlapping(day: day, sessions: sessionsAll, now: now)
        let dayEvents = eventsInDay(day: day, events: eventsAll)

        let sortedItems = planDay.items.sorted(by: { $0.sortOrder < $1.sortOrder })

        let evals: [PlanItemEvaluation] = sortedItems.map { item in
            let manual = item.manualDone

            // sessions match
            let matchedSessions = daySessions.filter { matches(session: $0, item: item) }
            let actualSeconds = matchedSessions.reduce(0.0) { acc, s in
                acc + duration(session: s, day: day, mode: item.countMode, now: now)
            }

            // events match
            let matchedEvents = dayEvents.filter { matches(event: $0, item: item) }
            let actualCount = matchedEvents.count

            // quantity sum (value if present; if nil and unit matches => treat as 1)
            var qSum: Double = 0
            if let targetUnit = item.targetUnit {
                for e in matchedEvents {
                    let u = e.unit ?? e.activity?.defaultUnit
                    if u == targetUnit {
                        if let v = e.value { qSum += v }
                        else { qSum += 1 }
                    }
                }
            }

            // done logic (manual override wins)
            let autoDone: Bool = {
                switch item.goalType {
                case .check:
                    // done if any time >= 60 sec OR any event exists
                    return actualSeconds >= 60 || actualCount > 0
                case .durationAtLeast:
                    let target = item.targetSeconds ?? 0
                    return actualSeconds >= target
                case .countAtLeast:
                    let target = item.targetCount ?? 0
                    return actualCount >= target
                case .quantityAtLeast:
                    let target = item.targetQuantity ?? 0
                    return qSum >= target
                }
            }()

            let doneFinal = manual ?? autoDone

            return PlanItemEvaluation(
                id: item.id,
                title: item.title,
                goalType: item.goalType,
                done: doneFinal,
                manualDone: manual,
                actualSeconds: actualSeconds,
                targetSeconds: item.targetSeconds,
                actualCount: actualCount,
                targetCount: item.targetCount,
                actualQuantity: qSum,
                targetQuantity: item.targetQuantity,
                targetUnit: item.targetUnit,
                note: item.note
            )
        }

        let doneItems = evals.filter { $0.done }.count
        let total = evals.count
        let ratio = total == 0 ? 0 : Double(doneItems) / Double(total)

        return (ReviewSummary(totalItems: total, doneItems: doneItems, doneRatio: ratio), evals)
    }

    // MARK: Export (Markdown-ish)
    static func exportDayMarkdown(for date: Date, context: ModelContext, now: Date = Date()) -> String {
        let day = LocalDay(date: date)

        let (summary, evals) = evaluatePlan(for: date, context: context, now: now)
        let sessionsAll = allSessions(context)
        let eventsAll = allEvents(context)

        let daySessions = sessionsOverlapping(day: day, sessions: sessionsAll, now: now)
        let dayEvents = eventsInDay(day: day, events: eventsAll)

        // root sessions in day (show tree)
        let roots = daySessions.filter { $0.parent == nil }.sorted(by: { $0.start < $1.start })

        func sessionLine(_ s: FactSession, depth: Int) -> String {
            let indent = String(repeating: "  ", count: depth)
            let name = s.activity?.name ?? "—"
            let lbl = (s.label?.isEmpty == false) ? " — \(s.label!)" : ""
            let e = (s.end ?? now)
            let st = max(s.start, day.start).hhmm()
            let en = min(e, day.end).hhmm()
            return "\(indent)- \(st)–\(en) **\(name)**\(lbl)"
        }

        func dumpTree(_ s: FactSession, depth: Int) -> [String] {
            var lines = [sessionLine(s, depth: depth)]
            let kids = s.children.sorted(by: { $0.start < $1.start })
            for c in kids {
                // show only if overlaps day
                let cEnd = c.end ?? now
                if c.start < day.end && cEnd > day.start {
                    lines.append(contentsOf: dumpTree(c, depth: depth + 1))
                }
            }
            return lines
        }

        var out: [String] = []
        out.append("# sequoia — \(day.start.yyyyMMdd())")
        out.append("")
        out.append("## План: \(summary.doneItems)/\(summary.totalItems) выполнено")
        if evals.isEmpty {
            out.append("- (план пуст)")
        } else {
            for e in evals {
                let status = e.done ? "✅" : "⬜️"
                switch e.goalType {
                case .check:
                    out.append("\(status) \(e.title)")
                case .durationAtLeast:
                    let aMin = Int(e.actualSeconds / 60)
                    let tMin = Int((e.targetSeconds ?? 0) / 60)
                    out.append("\(status) \(e.title) — \(aMin) мин / \(tMin) мин")
                case .countAtLeast:
                    out.append("\(status) \(e.title) — \(e.actualCount) / \(e.targetCount ?? 0)")
                case .quantityAtLeast:
                    let unit = e.targetUnit ?? ""
                    out.append("\(status) \(e.title) — \(e.actualQuantity) / \(e.targetQuantity ?? 0) \(unit)")
                }
            }
        }

        out.append("")
        out.append("## Факт — сессии (дерево)")
        if roots.isEmpty {
            out.append("- (нет сессий)")
        } else {
            for r in roots {
                out.append(contentsOf: dumpTree(r, depth: 0))
            }
        }

        out.append("")
        out.append("## Факт — события")
        if dayEvents.isEmpty {
            out.append("- (нет событий)")
        } else {
            let sorted = dayEvents.sorted(by: { $0.timestamp < $1.timestamp })
            for e in sorted {
                let t = e.timestamp.hhmm()
                let name = e.activity?.name ?? "—"
                var tail: [String] = []
                if let v = e.value {
                    tail.append("\(v) \(e.unit ?? "")".trimmingCharacters(in: .whitespaces))
                } else if let u = e.unit, !u.isEmpty {
                    // if no value but has unit, show "+1 unit"
                    tail.append("+1 \(u)")
                }
                if let txt = e.text, !txt.isEmpty { tail.append("“\(txt)”") }
                if let lbl = e.label, !lbl.isEmpty { tail.append(lbl) }
                let joined = tail.isEmpty ? "" : " — " + tail.joined(separator: " | ")
                out.append("- \(t) **\(name)**\(joined)")
            }
        }

        out.append("")
        out.append("_Экспортировано из sequoia_")
        return out.joined(separator: "\n")
    }
}
