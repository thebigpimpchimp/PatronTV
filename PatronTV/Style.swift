import SwiftUI

extension View {
    /// A panel of Liquid Glass, or the standard material before tvOS 26.
    @ViewBuilder
    func glassPanel(cornerRadius: CGFloat = 44) -> some View {
        if #available(tvOS 26, *) {
            glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

/// The quiet backdrop behind screens that have no artwork of their own.
struct Backdrop: View {
    var body: some View {
        LinearGradient(
            colors: [Color(red: 0.13, green: 0.13, blue: 0.16), Color(red: 0.04, green: 0.04, blue: 0.05)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
}

extension Double {
    /// A length in seconds as "21m" or "1h 4m".
    var lengthText: String {
        Duration.seconds(Swift.max(self, 60)).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}

/// A centred message with an optional button, for empty lists and problems.
struct StatusView: View {
    let title: String
    let symbol: String
    let message: String
    var actionTitle: String?
    var action: () -> Void = {}

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        } actions: {
            if let actionTitle {
                Button(actionTitle, action: action)
            }
        }
    }
}
