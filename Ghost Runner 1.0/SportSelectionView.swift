import SwiftUI

/// Screen 1. Free app: Baseball, Softball, Game Break Challenge, as it has always been.
/// Pro: Training, Game Break Challenge, Backyard Session and Analytics; Training and Backyard Session ask
/// Baseball or Softball first, from the bottom of the screen (a phone mount can cover the top).
struct SportSelectionView: View {
    var onTraining: (Sport) -> Void = { _ in }
    var onGameBreak: () -> Void = {}
    /// Pro only: training scaled to a small space
    var onBackyard: ((Sport) -> Void)? = nil
    /// Pro only: Defensive Analytics
    var onRepHistory: (() -> Void)? = nil

    /// The Pro layout once Pro has something to add; otherwise the free app's
    private var isPro: Bool { onBackyard != nil || onRepHistory != nil }

    private enum Choice: Identifiable {
        case training, backyard
        var id: Self { self }
        var title: String { self == .training ? "Training" : "Backyard Session" }
    }
    @State private var choosingSport: Choice?

    var body: some View {
        VStack(spacing: 0) {
            // Upper half: logo centered
            Image("GhostLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 240)
                .accessibilityLabel("Ghost Runner")
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Lower half: cards start near the middle, close to the logo
            VStack(spacing: 14) {
                if isPro {
                    card("Training") { choosingSport = .training }
                } else {
                    ForEach(Sport.allCases) { sport in
                        card(sport.title) { onTraining(sport) }
                    }
                }
                card("Game Break Challenge", action: onGameBreak)
                if onBackyard != nil {
                    card("Backyard Session", pro: true) { choosingSport = .backyard }
                }
                if let onRepHistory {
                    card("Analytics", pro: true, action: onRepHistory)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .sheet(item: $choosingSport) { choice in
            VStack(spacing: 12) {
                Text(choice.title)
                    .font(.headline)
                    .foregroundStyle(Theme.label)
                    .padding(.top, 8)
                ForEach(Sport.allCases) { sport in
                    card(sport.title) {
                        choosingSport = nil
                        switch choice {
                        case .training: onTraining(sport)
                        case .backyard: onBackyard?(sport)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .presentationDetents([.height(250)])
            .presentationDragIndicator(.visible)
            .presentationBackground(Theme.background)
        }
    }

    private func card(_ title: String, pro: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .center) {
                Text(title)
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if pro {
                    Text("PRO")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.accent, in: Capsule())
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Theme.accent)
            }
            .padding(.leading, 24)
            .padding(.trailing, 20)
            .frame(maxWidth: .infinity, minHeight: 80)
        }
        .buttonStyle(SportCardButtonStyle())
    }
}

/// Bordered card with an accent-colored left edge that brightens and shrinks slightly while pressed.
struct SportCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
        configuration.label
            .background(configuration.isPressed ? Theme.cardPressed : Theme.card)
            .overlay(shape.strokeBorder(Theme.divider, lineWidth: 1.5))
            .overlay(alignment: .leading) {
                Theme.accent.frame(width: 4)
            }
            // Clipping rounds the accent bar's corners to match the card
            .clipShape(shape)
            .contentShape(shape)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
