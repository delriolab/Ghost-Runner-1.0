import SwiftUI
import StoreKit

/// Settings screen, reached from the gear on the setup and Game Break screens.
struct SettingsView: View {
    let onTestBuzzer: () -> Void
    @AppStorage("gameBreakSimulateTaps") private var simulateTaps = false
    @AppStorage(ProAccess.enabledKey) private var proEnabled = false
    @AppStorage("proVoice") private var voiceEnabled = true
    @AppStorage("proSayItBack") private var sayItBack = true
    @AppStorage(VoiceListener.bluetoothMicKey) private var bluetoothMic = false
    @State private var showVoiceLog = false
    @State private var showPaywall = false
    @State private var showManage = false
    @State private var showCommands = false
    private var subscription: ProSubscription { .shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader("Sound")

                Button(action: onTestBuzzer) {
                    HStack(spacing: 12) {
                        Image(systemName: "speaker.wave.2")
                            .foregroundStyle(Theme.label)
                        Text("Test buzzer")
                            .foregroundStyle(Theme.text)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                    .card()
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())

                Text("Plays the buzzer through the current audio output.")
                    .font(.footnote)
                    .foregroundStyle(Theme.label)
                    .padding(.horizontal, 16)

                // Release builds leave Pro out entirely until it launches (ProAccess.hidden)
                if !ProAccess.hidden {
                SectionHeader("Ghost Runner Pro")
                    .padding(.top, 16)

                if subscription.access == .none {
                    Button { showPaywall = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "star.circle")
                                .foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Get Ghost Runner Pro")
                                    .foregroundStyle(Theme.text)
                                Text("14 days free, then $79 a year or $9.99 a month")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.label)
                            }
                            Spacer()
                            Image(systemName: "chevron.up")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.label)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 60)
                        .card()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableButtonStyle())
                } else {
                    VStack(spacing: 0) {
                        Toggle(isOn: $proEnabled) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Pro features")
                                    .foregroundStyle(Theme.text)
                                if let summary = subscription.summary {
                                    Text(summary)
                                        .font(.footnote)
                                        .foregroundStyle(Theme.label)
                                }
                            }
                        }
                        .tint(Theme.accent)
                        .frame(minHeight: 52)
                        Rectangle()
                            .fill(Theme.divider)
                            .frame(height: 0.5)
                        // Subscribers manage or cancel; testers (and App Review) can still see the plans
                        Button {
                            if case .subscribed = subscription.access { showManage = true } else { showPaywall = true }
                        } label: {
                            HStack {
                                Text({ if case .subscribed = subscription.access { "Manage subscription" } else { "See Pro plans" } }())
                                    .foregroundStyle(Theme.text)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.label)
                            }
                            .frame(minHeight: 52)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .card()
                }

                Text("Logs every rep hands-free and shows Ghost Out Percentage for each team and player, with Routine, Pressure and Hair on fire kept separate. Add teams and players under Defensive Analytics. Turn off to use the app exactly as before.")
                    .font(.footnote)
                    .foregroundStyle(Theme.label)
                    .padding(.horizontal, 16)

                if proEnabled {
                    HStack(spacing: 12) {
                        Image(systemName: ProStore.shared.backsUpToICloud ? "icloud" : "iphone")
                            .foregroundStyle(Theme.label)
                        Text("Backup")
                            .foregroundStyle(Theme.text)
                        Spacer()
                        Text(ProStore.shared.backupStatus)
                            .font(.subheadline)
                            .foregroundStyle(Theme.label)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                    .card()

                    VStack(spacing: 0) {
                        Toggle(isOn: $voiceEnabled) {
                            Text("Voice logging")
                                .foregroundStyle(Theme.text)
                        }
                        .frame(minHeight: 52)
                        Rectangle()
                            .fill(Theme.divider)
                            .frame(height: 0.5)
                        Toggle(isOn: $sayItBack) {
                            Text("Say it back")
                                .foregroundStyle(Theme.text)
                        }
                        .frame(minHeight: 52)
                        .disabled(!voiceEnabled)
                        Rectangle()
                            .fill(Theme.divider)
                            .frame(height: 0.5)
                        Toggle(isOn: $bluetoothMic) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Listen through AirPods")
                                    .foregroundStyle(Theme.text)
                                Text("Coach\u{2019}s ear: the buzzer plays only in your AirPods or headset")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.label)
                            }
                        }
                        .frame(minHeight: 60)
                        .disabled(!voiceEnabled)
                    }
                    .tint(Theme.accent)
                    .padding(.horizontal, 16)
                    .card()

                    Button { showCommands = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "list.bullet.rectangle")
                                .foregroundStyle(Theme.label)
                            Text("Voice commands")
                                .foregroundStyle(Theme.text)
                            Spacer()
                            Image(systemName: "chevron.up")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.label)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 52)
                        .card()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableButtonStyle())
                    .padding(.top, 8)

                    Text("Say who\u{2019}s fielding once; it sticks. Say \u{201C}safe\u{201D} or \u{201C}error\u{201D} when needed. Every other rep is an out.")
                        .font(.footnote)
                        .foregroundStyle(Theme.label)
                        .padding(.horizontal, 16)

                    if voiceEnabled {
                        Button { showVoiceLog = true } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "text.bubble")
                                    .foregroundStyle(Theme.label)
                                Text("Voice log")
                                    .foregroundStyle(Theme.text)
                                Spacer()
                                Image(systemName: "chevron.up")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.label)
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 52)
                            .card()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableButtonStyle())
                        .padding(.top, 8)

                        Text("What voice heard lately and whether it understood. Use it to spot words it keeps missing.")
                            .font(.footnote)
                            .foregroundStyle(Theme.label)
                            .padding(.horizontal, 16)
                    }
                }
                }

                if Self.showsDeveloper {
                SectionHeader("Developer")
                    .padding(.top, 16)

                Toggle(isOn: $simulateTaps) {
                    Text("Simulate puck taps")
                        .foregroundStyle(Theme.text)
                }
                .tint(Theme.accent)
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .card()

                Text("Game Break shows a button that acts like tapping the puck, so it can be tried without one.")
                    .font(.footnote)
                    .foregroundStyle(Theme.label)
                    .padding(.horizontal, 16)
                }

                SectionHeader("About")
                    .padding(.top, 16)

                VStack(spacing: 0) {
                    if let mail = Self.supportMail {
                        Link(destination: mail) { aboutRow("Contact support", icon: "envelope") }
                        divider
                    }
                    Link(destination: Self.termsURL) { aboutRow("Terms of Use", icon: "doc.text") }
                    if let privacy = Self.privacyURL {
                        divider
                        Link(destination: privacy) { aboutRow("Privacy Policy", icon: "hand.raised") }
                    }
                    divider
                    HStack(spacing: 12) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(Theme.label)
                            .frame(width: 22)
                        Text("Version")
                            .foregroundStyle(Theme.text)
                        Spacer()
                        Text(Self.version)
                            .foregroundStyle(Theme.label)
                            .monospacedDigit()
                    }
                    .frame(minHeight: 52)
                }
                .padding(.horizontal, 16)
                .card()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .background(Theme.background)
        // A sheet rather than a third pushed screen (pushing two deep froze the app on iPhone)
        .sheet(isPresented: $showPaywall) { ProPaywall() }
        .manageSubscriptionsSheet(isPresented: $showManage)
        .onChange(of: showManage) { _, open in
            if !open { Task { await ProSubscription.shared.refresh() } }
        }
        .sheet(isPresented: $showVoiceLog) {
            NavigationStack {
                VoiceLogView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showVoiceLog = false }
                        }
                    }
            }
            .preferredColorScheme(.dark)
            .tint(Theme.text)
        }
        .sheet(isPresented: $showCommands) {
            NavigationStack {
                VoiceCommandsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showCommands = false }
                        }
                    }
            }
            .preferredColorScheme(.dark)
            .tint(Theme.text)
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: About

    static let supportEmail = "info@makemoreouts.com"
    static var supportMail: URL? {
        URL(string: "mailto:\(supportEmail)?subject=Ghost%20Runner%20support%20(\(version.replacingOccurrences(of: " ", with: "%20")))")
    }
    /// Apple's standard license agreement
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    /// Shown once the policy is posted on the website
    static let privacyURL: URL? = nil

    /// "1.0.1 (11015)"
    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    /// The puck-tap simulator is for testing: Xcode and TestFlight builds only
    static var showsDeveloper: Bool {
        #if DEBUG
        return true
        #else
        return !ProAccess.hidden && ProSubscription.shared.access == .tester
        #endif
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: 0.5)
    }

    private func aboutRow(_ title: String, icon: String, detail: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Theme.label)
                .frame(width: 22)
            Text(title)
                .foregroundStyle(Theme.text)
            Spacer()
            if let detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Image(systemName: "arrow.up.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.label)
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

/// Everything voice understands, as a list to scan rather than a paragraph
struct VoiceCommandsView: View {
    private struct Group: Identifiable {
        let title: String
        let note: String?
        let rows: [(say: String, does: String)]
        var id: String { title }
    }

    private let groups: [Group] = [
        Group(title: "Who\u{2019}s fielding", note: "Say it once; it stays until you say another.", rows: [
            ("\u{201C}third\u{201D}, \u{201C}short\u{201D}, \u{201C}second\u{201D}, \u{201C}first\u{201D}", "Infield positions"),
            ("\u{201C}pitcher\u{201D}, \u{201C}catcher\u{201D}, \u{201C}left\u{201D}, \u{201C}center\u{201D}, \u{201C}right\u{201D}", "The rest"),
            ("1 to 9", "Scorebook numbers work too"),
        ]),
        Group(title: "How the rep ended", note: "Say nothing and the rep is an out.", rows: [
            ("\u{201C}safe\u{201D}", "The runner beat the play"),
            ("\u{201C}error\u{201D}", "An error"),
            ("\u{201C}out\u{201D}", "Optional: logs the out right away"),
        ]),
        Group(title: "Play (Home to 1st, players)", note: "For individual players only; team practice tracks positions. Stays when the fielder changes.", rows: [
            ("\u{201C}straight up\u{201D}, \u{201C}on the run\u{201D}, \u{201C}backhand\u{201D}, \u{201C}one hand\u{201D}", "Play type"),
            ("\u{201C}turn two\u{201D}, \u{201C}roll it\u{201D} + where", "Double play: 5 is 5-4-3, 6 is 6-4-3, 4 is 4-6-3, 3 is 3-6-4"),
        ]),
        Group(title: "Drill and intensity", note: nil, rows: [
            ("\u{201C}home to first\u{201D}, \u{201C}tag up\u{201D}", "Switch drill"),
            ("\u{201C}get \u{2019}em at home\u{201D}, \u{201C}going four\u{201D}", "3rd to Home"),
            ("\u{201C}coming down\u{201D}, \u{201C}stealing second\u{201D}", "Delivery + Pop"),
            ("\u{201C}routine\u{201D}, \u{201C}pressure\u{201D}, \u{201C}hair on fire\u{201D}", "Intensity"),
        ]),
        Group(title: "Fix a rep", note: nil, rows: [
            ("\u{201C}undo\u{201D}", "Take back the last rep"),
            ("\u{201C}skip\u{201D}, \u{201C}bad hop\u{201D}, \u{201C}no rep\u{201D}", "Throw out a rep that shouldn\u{2019}t count"),
            ("\u{201C}Ghost Runner pause\u{201D} / \u{201C}resume\u{201D}", "Same as the Pause button"),
        ]),
    ]

    var body: some View {
        List {
            ForEach(groups) { group in
                Section {
                    ForEach(group.rows, id: \.say) { row in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.say)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.text)
                            Text(row.does)
                                .font(.subheadline)
                                .foregroundStyle(Theme.label)
                        }
                        .padding(.vertical, 2)
                        .listRowBackground(Theme.card)
                    }
                } header: {
                    Text(group.title)
                        .foregroundStyle(Theme.label)
                } footer: {
                    if let note = group.note {
                        Text(note)
                            .foregroundStyle(Theme.label)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Voice Commands")
        .navigationBarTitleDisplayMode(.inline)
    }
}
