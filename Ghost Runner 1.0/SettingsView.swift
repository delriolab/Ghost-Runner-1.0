import SwiftUI

/// Settings screen, reached from the gear on the setup and Game Break screens.
struct SettingsView: View {
    let onTestBuzzer: () -> Void
    @AppStorage("gameBreakSimulateTaps") private var simulateTaps = false
    @AppStorage(ProAccess.enabledKey) private var proEnabled = false
    @AppStorage("proVoice") private var voiceEnabled = true
    @AppStorage("proSayItBack") private var sayItBack = true
    @State private var showVoiceLog = false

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

                SectionHeader("Ghost Runner Pro")
                    .padding(.top, 16)

                Toggle(isOn: $proEnabled) {
                    Text("Pro features (test)")
                        .foregroundStyle(Theme.text)
                }
                .tint(Theme.accent)
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .card()

                Text("Logs every rep for whoever is fielding: an out unless you call safe. Defensive Analytics on the home screen shows Ghost Out Percentage (outs made against the ghost runner) for each team and each player, with Routine, Pressure and Hair on fire kept separate. Add your teams (name, sport, age group) under Defensive Analytics → Teams, and players for private training under Players; pick one under \u{201C}Training for\u{201D} on the training screen. Turn off to use the app exactly as before.")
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
                    }
                    .tint(Theme.accent)
                    .padding(.horizontal, 16)
                    .card()

                    Text("Say who\u{2019}s fielding: 1 pitcher, 2 catcher, 3 first, 4 second, 5 third, 6 short, 7 left, 8 center, 9 right. It stays until you say another. Say \u{201C}safe\u{201D} when the runner beats the play or \u{201C}error\u{201D} for an error; every other rep is an out (saying \u{201C}out\u{201D} works too). Say \u{201C}routine\u{201D}, \u{201C}pressure\u{201D} or \u{201C}hair on fire\u{201D} to change the intensity. Say a drill to switch to it: \u{201C}home to first\u{201D}, \u{201C}tag up\u{201D}, \u{201C}get \u{2019}em at home\u{201D}, \u{201C}coming down\u{201D} or \u{201C}stealing second\u{201D} (Delivery + Pop, with the catcher fielding; the report shows caught stealing). In Home to 1st, call the play (\u{201C}let\u{2019}s make it a backhand\u{201D} works too): \u{201C}straight up\u{201D}, \u{201C}on the run\u{201D}, \u{201C}backhand\u{201D}, \u{201C}one hand\u{201D}, or a double play (\u{201C}turn two\u{201D}, \u{201C}roll it\u{201D}) with where it\u{2019}s fielded: 5 is 5-4-3, 6 is 6-4-3, 4 is 4-6-3, 3 is 3-6-4. The play stays when the fielder changes. \u{201C}Skip\u{201D} (or \u{201C}bad hop\u{201D}, \u{201C}bad fungo\u{201D}, \u{201C}no rep\u{201D}) throws out a rep that shouldn\u{2019}t count. \u{201C}Undo\u{201D} takes back the last rep. \u{201C}Ghost Runner pause\u{201D} and \u{201C}Ghost Runner resume\u{201D} work like the Pause button.")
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
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .background(Theme.background)
        // A sheet rather than a third pushed screen (pushing two deep froze the app on iPhone)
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
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}
