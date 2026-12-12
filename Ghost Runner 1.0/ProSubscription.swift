import SwiftUI
import StoreKit

/// Who gets Pro: a subscriber (annual or monthly, both starting with 14 days free), or anyone on a
/// TestFlight or Xcode build. Pro's own on/off switch is still `ProAccess.enabledKey`; this turns it
/// on when Pro is bought and off when a subscription lapses, so without Pro the app is the free app.
@Observable
final class ProSubscription {
    static let shared = ProSubscription()

    /// Set up in App Store Connect under one subscription group, "Ghost Runner Pro"
    static let annualID = "ghostrunner.pro.annual"
    static let monthlyID = "ghostrunner.pro.monthly"
    static let productIDs = [annualID, monthlyID]

    enum Access: Equatable {
        case checking
        case subscribed(productID: String, through: Date?, trial: Bool)
        /// TestFlight or Xcode build: Pro is free
        case tester
        case none
    }

    private(set) var access = Access.checking

    var unlocked: Bool {
        switch access {
        case .subscribed, .tester: true
        case .checking, .none: false
        }
    }

    /// "Annual · paid through Jan 5", "Free trial · through Dec 15", "Free on TestFlight"
    var summary: String? {
        switch access {
        case let .subscribed(productID, through, trial):
            let plan = trial ? "Free trial" : productID == Self.annualID ? "Annual" : "Monthly"
            guard let through else { return plan }
            return plan + (trial ? " · through " : " · paid through ") + through.formatted(.dateTime.month(.abbreviated).day())
        case .tester: return "Free on TestFlight"
        case .checking, .none: return nil
        }
    }

    private var updates: Task<Void, Never>?
    /// Whether Pro was unlocked at the last check; nil before the first one
    private static let unlockedKey = "proUnlocked"

    /// At launch: check now, and again whenever a purchase, renewal, refund or expiry comes in
    func start() {
        guard updates == nil else { return }
        updates = Task {
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await refresh()
            }
        }
        Task { await refresh() }
    }

    func refresh() async {
        var found: Access?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, Self.productIDs.contains(t.productID), t.revocationDate == nil
            else { continue }
            found = .subscribed(productID: t.productID, through: t.expirationDate, trial: t.offer?.type == .introductory)
        }
        if found == nil {
            switch await Self.isTestBuild() {
            case true?: found = .tester
            case false?: found = Access.none
            // Couldn't tell (e.g. offline at the field): keep what the last check said, and change
            // nothing if there hasn't been one
            case nil:
                guard let before = UserDefaults.standard.object(forKey: Self.unlockedKey) as? Bool else { return }
                found = before ? .tester : Access.none
            }
        }
        apply(found ?? Access.none)
    }

    private func apply(_ now: Access) {
        let defaults = UserDefaults.standard
        let before = defaults.object(forKey: Self.unlockedKey) as? Bool
        access = now
        defaults.set(unlocked, forKey: Self.unlockedKey)
        if !unlocked {
            // Never bought, or lapsed: the free app
            defaults.set(false, forKey: ProAccess.enabledKey)
        } else if before == false || (before == nil && now != .tester) {
            // Just bought (or a subscriber's first launch on this phone): turn Pro on. Testers keep
            // whatever they had it set to.
            defaults.set(true, forKey: ProAccess.enabledKey)
        }
    }

    /// TestFlight builds and App Review run in the sandbox; Xcode builds in .xcode. nil when it
    /// can't be checked.
    private static func isTestBuild() async -> Bool? {
        #if DEBUG
        return true
        #else
        guard let result = try? await AppTransaction.shared else { return nil }
        guard case .verified(let app) = result else { return false }
        return app.environment == .sandbox || app.environment == .xcode
        #endif
    }
}

/// Apple's subscription sheet for Pro: both plans with the free trial, Restore, and the terms and
/// privacy links App Review requires
struct ProPaywall: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SubscriptionStoreView(productIDs: ProSubscription.productIDs) {
            VStack(spacing: 14) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("Ghost Runner Pro")
                    .font(.title.weight(.bold))
                    .foregroundStyle(Theme.text)
                Text("Try it free for 14 days")
                    .font(.headline)
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 10) {
                    feature("mic", "Hands-free: call \u{201C}safe\u{201D} and every rep is logged")
                    feature("target", "Ghost Out Percentage for each team and player")
                    feature("square.grid.2x2", "By position, play type, double plays, caught stealing")
                    feature("chart.xyaxis.line", "Progress over time, practice vs practice")
                    feature("square.and.arrow.up", "Share reports with parents and players")
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
        .subscriptionStoreControlStyle(.prominentPicker)
        .storeButton(.visible, for: .restorePurchases)
        .storeButton(.visible, for: .policies)
        .onInAppPurchaseCompletion { _, result in
            if case .success(.success) = result {
                await ProSubscription.shared.refresh()
                dismiss()
            }
        }
        .tint(Theme.accent)
        .background(Theme.background)
        .preferredColorScheme(.dark)
    }

    private func feature(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Theme.accent)
                .frame(width: 22)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
