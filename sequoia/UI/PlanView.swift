import SwiftUI
import SwiftData

struct PlanView: View {
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \Activity.name) private var activities: [Activity]
    @Query(sort: \Category.name) private var categories: [Category]

    @State private var selectedDate: Date = Date()
    @State private var showAddItem = false
    @State private var editingItem: PlanItem?

    var body: some View {
        let planDay = PlanService.getOrCreatePlanDay(for: selectedDate, context: modelContext)
        let items = planDay.items.sorted(by: { $0.sortOrder < $1.sortOrder })

        NavigationStack {
            List {
                Section {
                    DatePicker("День", selection: $selectedDate, displayedComponents: .date)
                }

                Section("Пункты плана") {
                    if items.isEmpty {
                        EmptyStateView(
                            title: "План пуст",
                            subtitle: "Добавь пункт: факт / длительность / количество / объём."
                        )
                    } else {
                        ForEach(items, id: \.id) { item in
                            Button {
                                editingItem = item
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title)
                                        .font(.body)
                                    Text(item.goalType.title)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onDelete { indexSet in
                            for idx in indexSet {
                                let item = items[idx]
                                modelContext.delete(item)
                            }
                            planDay.updatedAt = Date()
                            try? modelContext.save()
                        }
                    }
                }
            }
            .navigationTitle("План")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showAddItem = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showAddItem) {
                EditPlanItemView(
                    mode: .create(planDay: planDay),
                    activities: activities.filter { !$0.isArchived },
                    categories: categories.filter { !$0.isArchived }
                )
            }
            .sheet(item: $editingItem) { item in
                EditPlanItemView(
                    mode: .edit(item: item),
                    activities: activities.filter { !$0.isArchived },
                    categories: categories.filter { !$0.isArchived }
                )
            }
        }
    }
}

// MARK: - Editor

private enum EditPlanMode: Identifiable {
    case create(planDay: PlanDay)
    case edit(item: PlanItem)

    var id: String {
        switch self {
        case .create(let d): return "create-\(d.dayKey)"
        case .edit(let item): return "edit-\(item.id.uuidString)"
        }
    }
}

private struct EditPlanItemView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let mode: EditPlanMode
    let activities: [Activity]
    let categories: [Category]

    @State private var title: String = ""

    @State private var matchKind: PlanMatchKind = .activity
    @State private var selectedActivityId: UUID = UUID()
    @State private var selectedCategoryId: UUID = UUID()

    @State private var goalType: PlanGoalType = .check

    @State private var targetMinutesText: String = "60"
    @State private var targetCountText: String = "1"
    @State private var targetQuantityText: String = "1"
    @State private var targetUnit: String = ""

    @State private var countMode: DurationCountMode = .inclusive

    @State private var useManual: Bool = false
    @State private var manualDone: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Основное") {
                    TextField("Название", text: $title)

                    Picker("Матчинг", selection: $matchKind) {
                        ForEach(PlanMatchKind.allCases) { k in
                            Text(k.title).tag(k)
                        }
                    }

                    if matchKind == .activity {
                        if activities.isEmpty {
                            Text("Нет активностей. Создай их в Библиотеке.")
                                .foregroundStyle(.secondary)
                        } else {
                            Picker("Активность", selection: $selectedActivityId) {
                                ForEach(activities, id: \.id) { a in
                                    Text(a.name).tag(a.id)
                                }
                            }
                        }
                    } else {
                        if categories.isEmpty {
                            Text("Нет категорий. Создай их в Библиотеке.")
                                .foregroundStyle(.secondary)
                        } else {
                            Picker("Категория", selection: $selectedCategoryId) {
                                ForEach(categories, id: \.id) { c in
                                    Text(c.name).tag(c.id)
                                }
                            }
                        }
                    }
                }

                Section("Цель") {
                    Picker("Тип цели", selection: $goalType) {
                        ForEach(PlanGoalType.allCases) { g in
                            Text(g.title).tag(g)
                        }
                    }

                    switch goalType {
                    case .check:
                        Text("Сделано, если есть время ≥ 60 сек или есть событие.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                    case .durationAtLeast:
                        TextField("Минут (≥)", text: $targetMinutesText)
                            .keyboardType(.numberPad)

                        Picker("Как считать", selection: $countMode) {
                            ForEach(DurationCountMode.allCases) { m in
                                Text(m.title).tag(m)
                            }
                        }

                    case .countAtLeast:
                        TextField("Количество (≥)", text: $targetCountText)
                            .keyboardType(.numberPad)

                    case .quantityAtLeast:
                        TextField("Сумма/объём (≥)", text: $targetQuantityText)
                            .keyboardType(.decimalPad)
                        TextField("Единица (например ml, glass, kg)", text: $targetUnit)
                    }
                }

                Section("Ручной оверрайд") {
                    Toggle("Отмечать вручную", isOn: $useManual)
                    if useManual {
                        Toggle("Сделано", isOn: $manualDone)
                    }
                }

                Section {
                    Button("Сохранить") { save() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .navigationTitle(modeTitle)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .onAppear { load() }
        }
    }

    private var modeTitle: String {
        switch mode {
        case .create: return "Новый пункт"
        case .edit: return "Редактировать"
        }
    }

    private func load() {
        // defaults
        if let firstA = activities.first { selectedActivityId = firstA.id }
        if let firstC = categories.first { selectedCategoryId = firstC.id }

        switch mode {
        case .create:
            if title.isEmpty {
                title = activities.first?.name ?? categories.first?.name ?? "Пункт"
            }

        case .edit(let item):
            title = item.title
            matchKind = item.matchKind
            goalType = item.goalType
            countMode = item.countMode

            if let aId = item.activity?.id { selectedActivityId = aId }
            if let cId = item.category?.id { selectedCategoryId = cId }

            if let s = item.targetSeconds { targetMinutesText = String(Int(s / 60)) }
            if let c = item.targetCount { targetCountText = String(c) }
            if let q = item.targetQuantity { targetQuantityText = String(q) }
            targetUnit = item.targetUnit ?? ""

            if let md = item.manualDone {
                useManual = true
                manualDone = md
            } else {
                useManual = false
            }
        }
    }

    private func save() {
        let now = Date()

        let finalTitle: String = {
            let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? "Пункт" : t
        }()

        let matchedActivity = activities.first(where: { $0.id == selectedActivityId })
        let matchedCategory = categories.first(where: { $0.id == selectedCategoryId })

        let activity = (matchKind == .activity) ? matchedActivity : nil
        let category = (matchKind == .category) ? matchedCategory : nil

        let targetSeconds: Double? = {
            guard goalType == .durationAtLeast else { return nil }
            let mins = Double(targetMinutesText) ?? 0
            return max(0, mins * 60)
        }()

        let targetCount: Int? = {
            guard goalType == .countAtLeast else { return nil }
            return max(0, Int(targetCountText) ?? 0)
        }()

        let targetQty: Double? = {
            guard goalType == .quantityAtLeast else { return nil }
            return max(0, Double(targetQuantityText.replacingOccurrences(of: ",", with: ".")) ?? 0)
        }()

        let unitFinal: String? = {
            guard goalType == .quantityAtLeast else { return nil }
            let u = targetUnit.trimmingCharacters(in: .whitespacesAndNewlines)
            return u.isEmpty ? nil : u
        }()

        switch mode {
        case .create(let planDay):
            let nextOrder = (planDay.items.map(\.sortOrder).max() ?? 0) + 1
            let item = PlanItem(
                title: finalTitle,
                sortOrder: nextOrder,
                matchKind: matchKind,
                activity: activity,
                category: category,
                goalType: goalType,
                targetSeconds: targetSeconds,
                targetCount: targetCount,
                targetQuantity: targetQty,
                targetUnit: unitFinal,
                countMode: countMode,
                manualDone: useManual ? manualDone : nil,
                note: nil,
                planDay: planDay,
                createdAt: now,
                updatedAt: now
            )
            modelContext.insert(item)
            planDay.updatedAt = now

        case .edit(let item):
            item.title = finalTitle
            item.matchKind = matchKind
            item.activity = activity
            item.category = category
            item.goalType = goalType
            item.targetSeconds = targetSeconds
            item.targetCount = targetCount
            item.targetQuantity = targetQty
            item.targetUnit = unitFinal
            item.countMode = countMode
            item.manualDone = useManual ? manualDone : nil
            item.updatedAt = now
            item.planDay?.updatedAt = now
        }

        try? modelContext.save()
        dismiss()
    }
}
