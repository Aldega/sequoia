import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \Activity.name, order: .forward)
    private var activities: [Activity]

    @Query(sort: \FactSession.start, order: .reverse)
    private var allSessions: [FactSession]

    @Query(sort: \FactEvent.timestamp, order: .reverse)
    private var allEvents: [FactEvent]

    @Query(filter: #Predicate<FactSession> { $0.end == nil }, sort: \FactSession.start)
    private var openSessions: [FactSession]

    @State private var showStartSheet = false
    @State private var showEventSheet = false
    @State private var lastError: String?

    private var day: LocalDay { LocalDay(date: Date()) }
    private var stack: [FactSession] { TrackerEngine.activeStack(from: openSessions) }

    private var sessionActivities: [Activity] {
        activities.filter { !$0.isArchived && $0.hasCap(.sessions) }
    }

    private var eventActivities: [Activity] {
        activities.filter { !$0.isArchived && $0.hasCap(.events) }
    }

    private var quickEventActivities: [Activity] {
        let preferred = ["Вода", "Мысль", "Еда"]
        let sorted = eventActivities.sorted { a, b in
            let ai = preferred.firstIndex(of: a.name) ?? 999
            let bi = preferred.firstIndex(of: b.name) ?? 999
            if ai != bi { return ai < bi }
            return a.name < b.name
        }
        return Array(sorted.prefix(6))
    }

    private var daySessions: [FactSession] {
        ReviewService.sessionsOverlapping(day: day, sessions: allSessions).sorted { $0.start < $1.start }
    }

    private var dayEvents: [FactEvent] {
        ReviewService.eventsInDay(day: day, events: allEvents).sorted { $0.timestamp < $1.timestamp }
    }

    var body: some View {
        NavigationStack {
            TodayListView(
                stack: stack,
                day: day,
                daySessions: daySessions,
                dayEvents: dayEvents,
                quickEventActivities: quickEventActivities,
                onStartPressed: { showStartSheet = true },
                onAddEventPressed: { showEventSheet = true },
                onQuickEvent: { a in quickAddEvent(a) },
                onStopLevel: { level in stop(level: level) },
                onStopLeaf: { stopLeaf() }
            )
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .alert(
                "Ошибка",
                isPresented: Binding(
                    get: { lastError != nil },
                    set: { if !$0 { lastError = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(lastError ?? "")
            }
            .sheet(isPresented: $showStartSheet) {
                StartSessionSheet(
                    activities: sessionActivities,
                    stack: stack
                ) { activity, label, level in
                    do {
                        _ = try TrackerEngine.start(
                            activity: activity,
                            label: label,
                            atLevel: level,
                            context: modelContext
                        )
                        showStartSheet = false
                    } catch {
                        lastError = error.localizedDescription
                    }
                }
            }
            .sheet(isPresented: $showEventSheet) {
                AddEventSheet(activities: eventActivities) { req in
                    do {
                        _ = try TrackerEngine.addEvent(
                            activity: req.activity,
                            label: req.label,
                            text: req.text,
                            value: req.value,
                            unit: req.unit,
                            payloadType: req.payloadType,
                            payload: req.payload,
                            attachToLeaf: req.attachToLeaf,
                            context: modelContext
                        )
                        showEventSheet = false
                    } catch {
                        lastError = error.localizedDescription
                    }
                }
            }
        }
    }

    private func stop(level: Int) {
        do { try TrackerEngine.stop(level: level, context: modelContext) }
        catch { lastError = error.localizedDescription }
    }

    private func stopLeaf() {
        do { try TrackerEngine.stop(context: modelContext) }
        catch { lastError = error.localizedDescription }
    }

    private func quickAddEvent(_ activity: Activity) {
        do {
            switch activity.uiKind {
            case .counter:
                try TrackerEngine.addEvent(
                    activity: activity,
                    value: 1,
                    unit: activity.defaultUnit,
                    context: modelContext
                )
            case .event:
                try TrackerEngine.addEvent(activity: activity, context: modelContext)
            case .note:
                showEventSheet = true
            default:
                try TrackerEngine.addEvent(activity: activity, context: modelContext)
            }
        } catch {
            lastError = error.localizedDescription
        }
    }
}

// MARK: - List layout

private struct TodayListView: View {
    let stack: [FactSession]
    let day: LocalDay
    let daySessions: [FactSession]
    let dayEvents: [FactEvent]

    let quickEventActivities: [Activity]

    let onStartPressed: () -> Void
    let onAddEventPressed: () -> Void
    let onQuickEvent: (Activity) -> Void
    let onStopLevel: (Int) -> Void
    let onStopLeaf: () -> Void

    var body: some View {
        List {
            ActiveStackSection(
                stack: stack,
                onStopLevel: onStopLevel,
                onStopLeaf: onStopLeaf
            )

            QuickActionsSection(
                quickEventActivities: quickEventActivities,
                onStartPressed: onStartPressed,
                onAddEventPressed: onAddEventPressed,
                onQuickEvent: onQuickEvent
            )

            SessionsSection(day: day, sessions: daySessions)

            EventsSection(events: dayEvents)
        }
    }
}

private struct ActiveStackSection: View {
    let stack: [FactSession]
    let onStopLevel: (Int) -> Void
    let onStopLeaf: () -> Void

    var body: some View {
        Section("Сейчас") {
            if stack.isEmpty {
                Text("Сейчас ничего не идёт.")
                    .foregroundStyle(.secondary)
            } else {
                let levels: [(Int, FactSession)] = Array(stack.enumerated())
                ForEach(levels, id: \.1.id) { (idx, s) in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(idx). \(s.activity?.name ?? "—")")
                            if let lbl = s.label, !lbl.isEmpty {
                                Text(lbl)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text("с \(s.start.hhmm())")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Стоп") { onStopLevel(idx) }
                            .buttonStyle(.bordered)
                    }
                }

                Button("Стоп (лист)") { onStopLeaf() }
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

private struct QuickActionsSection: View {
    let quickEventActivities: [Activity]
    let onStartPressed: () -> Void
    let onAddEventPressed: () -> Void
    let onQuickEvent: (Activity) -> Void

    var body: some View {
        Section("Быстрые действия") {
            HStack {
                Button(action: onStartPressed) {
                    Label("Старт активности", systemImage: "play.circle")
                }
                .buttonStyle(.borderedProminent)

                Button(action: onAddEventPressed) {
                    Label("Добавить событие", systemImage: "plus.circle")
                }
                .buttonStyle(.bordered)
            }

            if !quickEventActivities.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(quickEventActivities, id: \Activity.id) { (a: Activity) in
                            Button(a.name) { onQuickEvent(a) }
                                .buttonStyle(.bordered)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }
}

// MARK: - Sessions tree (flattened)

private struct SessionRowModel: Identifiable {
    let id: UUID
    let session: FactSession
    let depth: Int
}

private struct SessionsSection: View {
    let day: LocalDay
    let sessions: [FactSession]

    var body: some View {
        Section("Сессии за день (дерево)") {
            let roots = sessions.filter { $0.parent == nil }.sorted { $0.start < $1.start }
            let now = Date()
            let rows = flattenSessionRows(roots: roots, day: day, now: now)

            if rows.isEmpty {
                EmptyStateView(
                    title: "Нет сессий",
                    subtitle: "Запусти активность — сессии сохраняются как дерево."
                )
            } else {
                ForEach(rows) { row in
                    SessionRowView(row: row, day: day, now: now)
                }
            }
        }
    }
}

private func sessionOverlaps(_ s: FactSession, day: LocalDay, now: Date) -> Bool {
    let e = s.end ?? now
    return s.start < day.end && e > day.start
}

private func flattenSessionRows(roots: [FactSession], day: LocalDay, now: Date) -> [SessionRowModel] {
    var out: [SessionRowModel] = []
    var stack: [(FactSession, Int)] = []

    for r in roots.reversed() { stack.append((r, 0)) }

    while let (node, depth) = stack.popLast() {
        guard sessionOverlaps(node, day: day, now: now) else { continue }
        out.append(SessionRowModel(id: node.id, session: node, depth: depth))

        let kids = node.children.sorted { $0.start < $1.start }
        for c in kids.reversed() { stack.append((c, depth + 1)) }
    }

    return out
}

private struct SessionRowView: View {
    let row: SessionRowModel
    let day: LocalDay
    let now: Date

    var body: some View {
        let s = row.session
        let end = s.end ?? now
        let st = max(s.start, day.start).hhmm()
        let en = min(end, day.end).hhmm()
        let name = s.activity?.name ?? "—"
        let label = (s.label?.isEmpty == false) ? " — \(s.label!)" : ""

        HStack(alignment: .top, spacing: 10) {
            Text(String(repeating: "  ", count: row.depth))
                .font(.caption2)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(st)–\(en)  \(name)\(label)")
                if let note = s.note, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Events

private struct EventsSection: View {
    let events: [FactEvent]

    var body: some View {
        Section("События за день") {
            if events.isEmpty {
                Text("Нет событий.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(events, id: \FactEvent.id) { (e: FactEvent) in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(e.timestamp.hhmm()) — \(e.activity?.name ?? "—")")

                        if let sub = eventSubtitle(e), !sub.isEmpty {
                            Text(sub)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        if let ctx = e.contextSession, let ctxName = ctx.activity?.name {
                            Text("Контекст: \(ctxName)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func eventSubtitle(_ e: FactEvent) -> String? {
        var parts: [String] = []

        if let v = e.value {
            let u = e.unit ?? ""
            parts.append("\(v) \(u)".trimmingCharacters(in: .whitespaces))
        } else if let u = e.unit, !u.isEmpty {
            parts.append("+1 \(u)")
        }

        if let lbl = e.label, !lbl.isEmpty { parts.append(lbl) }
        if let txt = e.text, !txt.isEmpty { parts.append(txt) }

        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// MARK: - Sheets

private struct StartSessionSheet: View {
    let activities: [Activity]
    let stack: [FactSession]
    let onStart: (Activity, String?, Int) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var selectedActivityId: UUID = UUID()
    @State private var label: String = ""
    @State private var level: Int = 0

    private var levelOptions: [(Int, String)] {
        if stack.isEmpty { return [(0, "Уровень 0 (корень)")] }

        var opts: [(Int, String)] = []
        for i in 0..<stack.count {
            let name = stack[i].activity?.name ?? "—"
            opts.append((i, "Заменить уровень \(i) (вместо: \(name))"))
        }
        if stack.count < TrackerEngine.maxDepth {
            opts.append((stack.count, "Добавить дочернюю (\(stack.count))"))
        }
        return opts
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Активность") {
                    if activities.isEmpty {
                        Text("Нет активностей для сессий. Создай их в Библиотеке.")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Выбор", selection: $selectedActivityId) {
                            ForEach(activities, id: \Activity.id) { (a: Activity) in
                                Text(a.name).tag(a.id)
                            }
                        }
                    }
                }

                Section("Уровень") {
                    Picker("Куда стартовать", selection: $level) {
                        ForEach(levelOptions, id: \.0) { opt in
                            Text(opt.1).tag(opt.0)
                        }
                    }
                }

                Section("Метка (опционально)") {
                    TextField("Например: Глава 3 / Ноги / Созвон", text: $label)
                }

                Section {
                    Button {
                        guard let act = activities.first(where: { $0.id == selectedActivityId }) ?? activities.first else { return }
                        let lbl = label.trimmingCharacters(in: .whitespacesAndNewlines)
                        onStart(act, lbl.isEmpty ? nil : lbl, level)
                    } label: {
                        Label("Старт", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .navigationTitle("Старт сессии")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .onAppear {
                if let first = activities.first { selectedActivityId = first.id }
                level = levelOptions.first?.0 ?? 0
            }
        }
    }
}

private struct AddEventRequest {
    let activity: Activity
    let label: String?
    let text: String?
    let value: Double?
    let unit: String?
    let payloadType: String?
    let payload: Data?
    let attachToLeaf: Bool
}

private struct AddEventSheet: View {
    let activities: [Activity]
    let onAdd: (AddEventRequest) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var selectedActivityId: UUID = UUID()
    @State private var label: String = ""
    @State private var text: String = ""
    @State private var valueText: String = ""
    @State private var unit: String = ""
    @State private var attachToLeaf: Bool = true

    var body: some View {
        NavigationStack {
            Form {
                Section("Активность") {
                    if activities.isEmpty {
                        Text("Нет активностей для событий. Создай их в Библиотеке.")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Выбор", selection: $selectedActivityId) {
                            ForEach(activities, id: \Activity.id) { (a: Activity) in
                                Text(a.name).tag(a.id)
                            }
                        }
                    }
                }

                Section("Данные события") {
                    TextField("Метка (опц.)", text: $label)
                    TextField("Текст/мысль (опц.)", text: $text)
                    TextField("Значение (опц.)", text: $valueText)
                        .keyboardType(.decimalPad)
                    TextField("Единица (опц.)", text: $unit)
                }

                Section("Контекст") {
                    Toggle("Привязать к текущей сессии", isOn: $attachToLeaf)
                }

                Section {
                    Button {
                        guard let act = activities.first(where: { $0.id == selectedActivityId }) ?? activities.first else { return }

                        let lbl = label.trimmingCharacters(in: .whitespacesAndNewlines)
                        let txt = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        let u = unit.trimmingCharacters(in: .whitespacesAndNewlines)
                        let val = Double(valueText.replacingOccurrences(of: ",", with: "."))

                        onAdd(AddEventRequest(
                            activity: act,
                            label: lbl.isEmpty ? nil : lbl,
                            text: txt.isEmpty ? nil : txt,
                            value: val,
                            unit: u.isEmpty ? nil : u,
                            payloadType: nil,
                            payload: nil,
                            attachToLeaf: attachToLeaf
                        ))
                    } label: {
                        Label("Добавить", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .navigationTitle("Событие")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .onAppear {
                if let first = activities.first {
                    selectedActivityId = first.id
                    unit = first.defaultUnit ?? ""
                }
            }
        }
    }
}
