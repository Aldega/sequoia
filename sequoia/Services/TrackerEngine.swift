import Foundation
import SwiftData

enum TrackerError: LocalizedError {
    case invalidLevel
    case tooDeep
    case noActiveSession
    case modelContextSaveFailed

    var errorDescription: String? {
        switch self {
        case .invalidLevel:
            return "Неверный уровень."
        case .tooDeep:
            return "Достигнут максимум глубины (4 уровня)."
        case .noActiveSession:
            return "Нет активной сессии."
        case .modelContextSaveFailed:
            return "Не удалось сохранить изменения."
        }
    }
}

struct TrackerEngine {
    static let maxDepth = 4

    // Fetch open sessions (end == nil). Invariants: should form a single chain.
    static func fetchOpenSessions(_ context: ModelContext) -> [FactSession] {
        let descriptor = FetchDescriptor<FactSession>(
            predicate: #Predicate { $0.end == nil },
            sortBy: [SortDescriptor(\.start, order: .forward)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    // Build a canonical active stack from open sessions (root -> leaf).
    // If multiple roots/branches exist (corruption), picks the latest-starting chain.
    static func activeStack(from open: [FactSession]) -> [FactSession] {
        guard !open.isEmpty else { return [] }

        // roots = open sessions with no parent
        let roots = open.filter { $0.parent == nil }
        let root = (roots.max(by: { $0.start < $1.start })) ?? open.max(by: { $0.start < $1.start })!
        var stack: [FactSession] = [root]
        var current = root

        while true {
            let children = open.filter { $0.parent?.id == current.id }
            guard let next = children.max(by: { $0.start < $1.start }) else { break }
            stack.append(next)
            current = next
            if stack.count >= maxDepth { break }
        }

        return stack
    }

    // Normalize: close any open sessions not on the canonical stack (safety net).
    static func normalizeOpenSessions(_ context: ModelContext, now: Date = Date()) {
        let open = fetchOpenSessions(context)
        let stack = activeStack(from: open)
        let keepIds = Set(stack.map(\.id))

        for s in open where !keepIds.contains(s.id) {
            s.end = now
            s.updatedAt = now
        }

        do { try context.save() } catch { /* ignore for MVP */ }
    }

    // Start activity at specific stack level:
    // level = 0: replace root
    // level = 1: replace child of root
    // ...
    // level = stack.count: add as a child of current leaf
    @discardableResult
    static func start(
        activity: Activity,
        label: String? = nil,
        atLevel level: Int,
        context: ModelContext,
        now: Date = Date()
    ) throws -> FactSession {

        normalizeOpenSessions(context, now: now)

        let open = fetchOpenSessions(context)
        let stack = activeStack(from: open)

        if level < 0 || level > stack.count { throw TrackerError.invalidLevel }
        if level == stack.count && stack.count >= maxDepth { throw TrackerError.tooDeep }

        let parent: FactSession? = {
            if level == 0 { return nil }
            return stack[level - 1]
        }()

        // close existing sessions from [level..end] (deep -> shallow)
        if stack.count > level {
            let toClose = Array(stack[level...]).reversed()
            for s in toClose {
                if s.end == nil {
                    s.end = now
                    s.updatedAt = now
                }
            }
        }

        let newSession = FactSession(
            activity: activity,
            start: now,
            end: nil,
            parent: parent,
            label: label,
            note: nil,
            createdAt: now,
            updatedAt: now
        )

        context.insert(newSession)
        if let parent {
            parent.updatedAt = now
        }

        do {
            try context.save()
        } catch {
            throw TrackerError.modelContextSaveFailed
        }

        return newSession
    }

    // Stop from a given level (default: leaf). Stops that session and all deeper (which are open anyway).
    static func stop(
        level: Int? = nil,
        context: ModelContext,
        now: Date = Date()
    ) throws {
        normalizeOpenSessions(context, now: now)

        let open = fetchOpenSessions(context)
        let stack = activeStack(from: open)
        guard !stack.isEmpty else { throw TrackerError.noActiveSession }

        let idx = level ?? (stack.count - 1)
        if idx < 0 || idx >= stack.count { throw TrackerError.invalidLevel }

        for s in Array(stack[idx...]).reversed() {
            if s.end == nil {
                s.end = now
                s.updatedAt = now
            }
        }

        do {
            try context.save()
        } catch {
            throw TrackerError.modelContextSaveFailed
        }
    }

    // Create event. Optionally attach to current leaf session as context.
    @discardableResult
    static func addEvent(
        activity: Activity,
        label: String? = nil,
        text: String? = nil,
        value: Double? = nil,
        unit: String? = nil,
        payloadType: String? = nil,
        payload: Data? = nil,
        attachToLeaf: Bool = true,
        context: ModelContext,
        now: Date = Date()
    ) throws -> FactEvent {

        normalizeOpenSessions(context, now: now)

        let open = fetchOpenSessions(context)
        let stack = activeStack(from: open)
        let leaf = attachToLeaf ? stack.last : nil

        let event = FactEvent(
            activity: activity,
            timestamp: now,
            label: label,
            text: text,
            value: value,
            unit: unit ?? activity.defaultUnit,
            payloadType: payloadType,
            payload: payload,
            contextSession: leaf,
            createdAt: now,
            updatedAt: now
        )
        context.insert(event)

        do {
            try context.save()
        } catch {
            throw TrackerError.modelContextSaveFailed
        }

        return event
    }
}
