import SwiftUI

struct EmptyStateView: View {
    let title: String
    let subtitle: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "sparkles")
        } description: {
            Text(subtitle)
        }
    }
}

struct SectionHeader: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.headline)
            .padding(.top, 6)
    }
}

extension Double {
    func asMinutesString() -> String {
        let mins = Int(self / 60)
        return "\(mins) мин"
    }
}
