import SwiftUI
import SwiftData

struct ReviewView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var selectedDate: Date = Date()

    @State private var summary: ReviewSummary = ReviewSummary(totalItems: 0, doneItems: 0, doneRatio: 0)
    @State private var evals: [PlanItemEvaluation] = []

    var exportText: String {
        ReviewService.exportDayMarkdown(for: selectedDate, context: modelContext)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    DatePicker("День", selection: $selectedDate, displayedComponents: .date)
                }

                Section {
                    HStack {
                        Text("Выполнено")
                        Spacer()
                        Text("\(summary.doneItems)/\(summary.totalItems)")
                            .monospacedDigit()
                    }
                    if summary.totalItems > 0 {
                        ProgressView(value: summary.doneRatio)
                    }
                } header: {
                    Text("Итог")
                }

                Section {
                    if evals.isEmpty {
                        EmptyStateView(
                            title: "Нечего анализировать",
                            subtitle: "Добавь пункты плана на выбранный день."
                        )
                    } else {
                        ForEach(evals, id: \.id) { e in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(e.done ? "✅" : "⬜️")
                                    Text(e.title)
                                    Spacer()
                                    if let m = e.manualDone {
                                        Text(m ? "manual" : "manual")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                switch e.goalType {
                                case .check:
                                    Text("Факт: \(e.actualSeconds >= 60 || e.actualCount > 0 ? "да" : "нет")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)

                                case .durationAtLeast:
                                    let target = e.targetSeconds ?? 0
                                    Text("Длительность: \(e.actualSeconds.asMinutesString()) / \(target.asMinutesString())")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)

                                case .countAtLeast:
                                    Text("События: \(e.actualCount) / \(e.targetCount ?? 0)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)

                                case .quantityAtLeast:
                                    Text("Сумма: \(e.actualQuantity) / \(e.targetQuantity ?? 0) \(e.targetUnit ?? "")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("План vs факт")
                }
            }
            .navigationTitle("Анализ")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: exportText) {
                        Label("Экспорт", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .onAppear { recompute() }
            .onChange(of: selectedDate) { _, _ in recompute() }
        }
    }

    private func recompute() {
        let result = ReviewService.evaluatePlan(for: selectedDate, context: modelContext)
        summary = result.0
        evals = result.1
    }
}
