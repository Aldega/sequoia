import SwiftUI
import SwiftData

struct RootTabView: View {
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        TabView {
            TodayView()
                .tabItem { Label("Сегодня", systemImage: "clock") }

            PlanView()
                .tabItem { Label("План", systemImage: "checklist") }

            ReviewView()
                .tabItem { Label("Анализ", systemImage: "chart.bar") }

            LibraryView()
                .tabItem { Label("Библиотека", systemImage: "square.grid.2x2") }
        }
        .onAppear {
            DataSeeder.seedIfNeeded(context: modelContext)
        }
    }
}
