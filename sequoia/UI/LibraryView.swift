import SwiftUI
import SwiftData

struct LibraryView: View {
    var body: some View {
        NavigationStack {
            List {
                NavigationLink {
                    CategoriesView()
                } label: {
                    Label("Категории", systemImage: "tag")
                }

                NavigationLink {
                    ActivitiesView()
                } label: {
                    Label("Активности", systemImage: "list.bullet")
                }
            }
            .navigationTitle("Библиотека")
        }
    }
}

// MARK: - Categories

private struct CategoriesView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Category.name, order: .forward) private var categories: [Category]

    @State private var showAdd = false
    @State private var showEdit = false
    @State private var editingCategory: Category?

    var body: some View {
        List {
            ForEach(categories, id: \Category.id) { (c: Category) in
                Button {
                    editingCategory = c
                    showEdit = true
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name)
                            Text(c.colorHex)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: c.symbolName)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .onDelete { idx in
                for i in idx {
                    modelContext.delete(categories[i])
                }
                try? modelContext.save()
            }
        }
        .navigationTitle("Категории")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showAdd = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showAdd) {
            EditCategorySheet(mode: .create)
        }
        .sheet(isPresented: $showEdit) {
            if let c = editingCategory {
                EditCategorySheet(mode: .edit(category: c))
            } else {
                Text("Нет категории")
                    .padding()
            }
        }
    }
}

private enum EditCategoryMode {
    case create
    case edit(category: Category)
}

private struct EditCategorySheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let mode: EditCategoryMode

    @State private var name: String = ""
    @State private var colorHex: String = "#4F46E5"
    @State private var symbolName: String = "tag"

    var body: some View {
        NavigationStack {
            Form {
                TextField("Название", text: $name)
                TextField("Цвет HEX (#RRGGBB)", text: $colorHex)
                TextField("SF Symbol", text: $symbolName)

                Button("Сохранить") { save() }
                    .buttonStyle(.borderedProminent)
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .onAppear { load() }
        }
    }

    private var title: String {
        switch mode {
        case .create: return "Новая категория"
        case .edit: return "Категория"
        }
    }

    private func load() {
        if case .edit(let c) = mode {
            name = c.name
            colorHex = c.colorHex
            symbolName = c.symbolName
        }
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let h = colorHex.trimmingCharacters(in: .whitespacesAndNewlines)
        let s = symbolName.trimmingCharacters(in: .whitespacesAndNewlines)

        switch mode {
        case .create:
            let c = Category(
                name: n.isEmpty ? "Категория" : n,
                colorHex: h.isEmpty ? "#4F46E5" : h,
                symbolName: s.isEmpty ? "tag" : s
            )
            modelContext.insert(c)

        case .edit(let c):
            c.name = n.isEmpty ? c.name : n
            c.colorHex = h.isEmpty ? c.colorHex : h
            c.symbolName = s.isEmpty ? c.symbolName : s
        }

        try? modelContext.save()
        dismiss()
    }
}

// MARK: - Activities

private struct ActivitiesView: View {
    private static let noneCategoryId = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Activity.name, order: .forward) private var activities: [Activity]
    @Query(sort: \Category.name, order: .forward) private var categories: [Category]

    @State private var showAdd = false
    @State private var showEdit = false
    @State private var editingActivity: Activity?

    var body: some View {
        List {
            ForEach(activities, id: \Activity.id) { (a: Activity) in
                Button {
                    editingActivity = a
                    showEdit = true
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(a.name)
                        Text("\(a.uiKind.title) • \(a.category?.name ?? "Без категории")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .onDelete { idx in
                for i in idx {
                    modelContext.delete(activities[i])
                }
                try? modelContext.save()
            }
        }
        .navigationTitle("Активности")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showAdd = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showAdd) {
            EditActivitySheet(
                mode: .create,
                categories: categories,
                noneCategoryId: Self.noneCategoryId
            )
        }
        .sheet(isPresented: $showEdit) {
            if let a = editingActivity {
                EditActivitySheet(
                    mode: .edit(activity: a),
                    categories: categories,
                    noneCategoryId: Self.noneCategoryId
                )
            } else {
                Text("Нет активности")
                    .padding()
            }
        }
    }
}

private enum EditActivityMode {
    case create
    case edit(activity: Activity)
}

private struct EditActivitySheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let mode: EditActivityMode
    let categories: [Category]
    let noneCategoryId: UUID

    @State private var name: String = ""
    @State private var uiKind: ActivityUIKind = .timer
    @State private var defaultUnit: String = ""

    @State private var selectedCategoryId: UUID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    @State private var capSessions = true
    @State private var capEvents = false
    @State private var capQuantities = false
    @State private var capNotes = false
    @State private var capStructured = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Основное") {
                    TextField("Название", text: $name)

                    Picker("Категория", selection: $selectedCategoryId) {
                        Text("Без категории").tag(noneCategoryId)
                        ForEach(categories, id: \.id) { c in
                            Text(c.name).tag(c.id)
                        }
                    }

                    Picker("Режим", selection: $uiKind) {
                        ForEach(ActivityUIKind.allCases) { k in
                            Text(k.title).tag(k)
                        }
                    }

                    TextField("Единица по умолчанию (опц.)", text: $defaultUnit)
                }

                Section("Возможности") {
                    Toggle("Сессии (интервалы)", isOn: $capSessions)
                    Toggle("События", isOn: $capEvents)
                    Toggle("Количество/объём", isOn: $capQuantities)
                    Toggle("Заметки", isOn: $capNotes)
                    Toggle("Структурные данные (JSON)", isOn: $capStructured)
                }

                Section {
                    Button("Сохранить") { save() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .onAppear { load() }
        }
    }

    private var title: String {
        switch mode {
        case .create: return "Новая активность"
        case .edit: return "Активность"
        }
    }

    private func load() {
        selectedCategoryId = noneCategoryId

        switch mode {
        case .create:
            // default caps
            capSessions = (uiKind == .timer || uiKind == .reading || uiKind == .workout)
            capEvents = (uiKind == .event || uiKind == .counter || uiKind == .note || uiKind == .food || uiKind == .reading || uiKind == .workout)

        case .edit(let a):
            name = a.name
            uiKind = a.uiKind
            defaultUnit = a.defaultUnit ?? ""

            if let cid = a.category?.id {
                selectedCategoryId = cid
            } else {
                selectedCategoryId = noneCategoryId
            }

            capSessions = a.hasCap(.sessions)
            capEvents = a.hasCap(.events)
            capQuantities = a.hasCap(.quantities)
            capNotes = a.hasCap(.notes)
            capStructured = a.hasCap(.structured)
        }
    }

    private func save() {
        let now = Date()

        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let u = defaultUnit.trimmingCharacters(in: .whitespacesAndNewlines)

        var caps: ActivityCapability = []
        if capSessions { caps.insert(.sessions) }
        if capEvents { caps.insert(.events) }
        if capQuantities { caps.insert(.quantities) }
        if capNotes { caps.insert(.notes) }
        if capStructured { caps.insert(.structured) }

        let category: Category? = {
            guard selectedCategoryId != noneCategoryId else { return nil }
            return categories.first(where: { $0.id == selectedCategoryId })
        }()

        switch mode {
        case .create:
            let a = Activity(
                name: n.isEmpty ? "Активность" : n,
                category: category,
                uiKind: uiKind,
                capabilities: caps,
                defaultUnit: u.isEmpty ? nil : u,
                isArchived: false,
                createdAt: now,
                updatedAt: now
            )
            modelContext.insert(a)

        case .edit(let a):
            a.name = n.isEmpty ? a.name : n
            a.category = category
            a.uiKind = uiKind
            a.capabilities = caps
            a.defaultUnit = u.isEmpty ? nil : u
            a.updatedAt = now
        }

        try? modelContext.save()
        dismiss()
    }
}
