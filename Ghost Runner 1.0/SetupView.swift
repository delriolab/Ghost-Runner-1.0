import SwiftUI

/// Screen 2: shows the selected time and lets the coach set up the drill.
struct SetupView: View {
    let sport: Sport
    @Binding var category: String
    @Binding var drill: String
    @Binding var intensity: Intensity
    @Binding var customTimeEnabled: Bool
    @Binding var customTime: Double

    let selectedTime: Double?
    let remainingTime: Double
    let timerRunning: Bool
    let connectionStatus: String
    let batteryLevel: Int?
    let paused: Bool
    /// Tag up: the fly ball was hit, waiting for the strike at the catch
    var ballInAir = false

    let onTogglePause: () -> Void
    let onTestBuzzer: () -> Void
    /// Pro only: who's fielding and the outcome buttons; nil in the free app
    var pro: ProTraining? = nil

    private var times: SportTimes { StandardTimes.table(for: sport) }

    private var bigNumber: String {
        if timerRunning {
            return String(format: "%.1f", remainingTime)
        }
        guard let selectedTime else { return "—" }
        // Custom times move in 0.05 s steps, so they need hundredths
        return String(format: customTimeEnabled ? "%.2f" : "%.1f", selectedTime)
    }

    /// Pro's Backyard is on for this drill (and no custom time overrides it)
    private var backyardActive: Bool {
        !customTimeEnabled && pro?.backyard?.isOn.wrappedValue == true
    }

    private var timeCaption: String {
        if customTimeEnabled { return "Custom time" }
        if let backyard = pro?.backyard, backyard.isOn.wrappedValue {
            return "Backyard time · \(backyard.toFielder.wrappedValue) ft / \(backyard.throwFeet.wrappedValue) ft throw"
        }
        return "Ghost runner time"
    }


    /// Last second of the countdown turns red, like the website's "hot" clock
    private var countdownHot: Bool { timerRunning && remainingTime <= 1.0 }

    private var countdownProgress: Double {
        guard timerRunning, let total = selectedTime, total > 0 else { return 1 }
        return min(max(remainingTime / total, 0), 1)
    }

    @State private var showSettings = false
    @State private var lowBatteryDismissed = false

    private var showLowBatteryBanner: Bool {
        guard let batteryLevel, !lowBatteryDismissed else { return false }
        return BatteryDisplay.needsWarning(batteryLevel)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                HStack {
                    Spacer()
                    SensorPill(status: connectionStatus, batteryLevel: batteryLevel)
                }

                if showLowBatteryBanner, let batteryLevel {
                    LowBatteryBanner(percent: batteryLevel) {
                        lowBatteryDismissed = true
                    }
                }

                VStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(bigNumber)
                            .font(.system(size: 120, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(countdownHot ? Theme.alert : Theme.text)
                            .opacity(paused ? 0.35 : 1)
                        Text("s")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Theme.label)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)

                    if paused {
                        Text("PAUSED · hits won't start the timer")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Theme.connecting)
                    } else {
                        Text(timeCaption)
                            .font(.footnote)
                            .foregroundStyle(Theme.label)
                        if ballInAir {
                            Text("BALL IN THE AIR · strike the bat at the catch")
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(Theme.connecting)
                                .multilineTextAlignment(.center)
                                .padding(.top, 4)
                        } else if TagUpTrigger.applies(to: drill) {
                            Text("Coach start · hit the fly ball, then strike the bat on the ground when it reaches the glove")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .multilineTextAlignment(.center)
                                .padding(.top, 4)
                        } else if let cue = StandardTimes.coachStartCues[drill] {
                            // Coach start: the fungo hit won't start this one
                            Text("Coach start · strike the bat on the ground \(cue)")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .multilineTextAlignment(.center)
                                .padding(.top, 4)
                        }
                    }

                    CountdownBar(progress: countdownProgress, hot: countdownHot)
                        .padding(.top, 12)
                        .opacity(timerRunning ? 1 : 0)   // keeps its space so the layout doesn't jump
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(timerRunning
                    ? "\(timeCaption), \(bigNumber) seconds left"
                    : "\(timeCaption), \(bigNumber) seconds\(paused ? ", paused" : "")")

                // Pro: who's fielding and the play, big enough to read from where the coach hits
                if let pro {
                    FieldingBanner(fielder: pro.fielder.wrappedValue, playType: pro.playType?.wrappedValue)
                }

                VStack(spacing: 0) {
                    PickerRow(label: times.categoryLabel, options: times.categories, selection: $category)
                    Rectangle()
                        .fill(Theme.divider)
                        .frame(height: 0.5)
                        .padding(.leading, 16)
                    // Backyard covers Home to 1st and 3rd to Home only
                    PickerRow(label: "Drill",
                              options: backyardActive ? times.drills.filter(Backyard.drills.contains) : times.drills,
                              selection: $drill,
                              badge: { StandardTimes.isCoachStart($0) ? "Coach start" : nil })
                }
                .card()
                // Still editable, but dimmed while the custom time is in charge
                .opacity(customTimeEnabled ? 0.4 : 1)

                // Backyard is hair on fire by design: Routine and Pressure only
                IntensityControl(selection: $intensity,
                                 options: backyardActive ? [.routine, .pressure] : Intensity.allCases)
                    .opacity(customTimeEnabled ? 0.4 : 1)

                if let pro {
                    FielderCard(trainingFor: pro.trainingFor, trainingOptions: pro.trainingOptions,
                                fielder: pro.fielder, options: pro.fielderOptions, playType: pro.playType)
                }

                if let backyard = pro?.backyard {
                    BackyardCard(setting: backyard)
                        .opacity(customTimeEnabled ? 0.4 : 1)
                }

                CustomTimeCard(isOn: $customTimeEnabled, time: $customTime)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .onChange(of: batteryLevel) { _, level in
            // A charged sensor re-arms the warning for next time
            if let level, !BatteryDisplay.needsWarning(level) {
                lowBatteryDismissed = false
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.background)
        .navigationTitle(sport.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // Test buzzer lives on the settings screen so it isn't hit by accident
                Button("Settings", systemImage: "gearshape") {
                    showSettings = true
                }
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .navigationDestination(isPresented: $showSettings) {
            SettingsView(onTestBuzzer: onTestBuzzer)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if let pro {
                    OutcomeBar(pro: pro)
                        .padding(.horizontal, 16)
                }
                // Hits start the timer on their own; Pause is for when the coach is talking
                Button(action: onTogglePause) {
                    Label(paused ? "Resume" : "Pause", systemImage: paused ? "play.fill" : "pause.fill")
                        .font(.title2.bold())
                        .foregroundStyle(paused ? Theme.onAccent : Theme.text)
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(
                            paused ? Theme.accent : Theme.card,
                            in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                                .strokeBorder(Theme.divider, lineWidth: paused ? 0 : 1)
                        )
                }
                .buttonStyle(PressableButtonStyle())
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 8)
            // Pro's bar is taller; keep the scrolling cards from showing through it
            .padding(.top, pro == nil ? 0 : 8)
            .background(pro == nil ? Color.clear : Theme.background)
        }
    }
}

/// A card row with a gray label and a white value that opens a list of options.
/// The list is the app's own (not the iOS menu) so tags like "Coach start" can be red in it.
struct PickerRow: View {
    let label: String
    let options: [String]
    @Binding var selection: String
    /// Optional tag shown after an option, e.g. "Coach start"
    var badge: (String) -> String? = { _ in nil }

    @State private var showingList = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// The bottom-half list's height: every option if it fits, else it scrolls. Kept to the lower part
    /// of the screen so a phone mount covering the top doesn't hide it.
    private var sheetHeight: CGFloat { min(CGFloat(options.count) * 48 + 40, 380) }

    private func title(_ option: String) -> String {
        badge(option).map { "\(option) · \($0)" } ?? option
    }

    /// The option with its tag in red for the list, e.g. "Tag up · Coach start"
    private func styledTitle(_ option: String) -> Text {
        guard let badge = badge(option) else { return Text(option) }
        return Text(option) + Text(" · ") + Text(badge).foregroundStyle(Theme.alert)
    }

    var body: some View {
        Button {
            showingList = true
        } label: {
            HStack(spacing: 8) {
                Text(label)
                    .foregroundStyle(Theme.label)
                Spacer()
                // Once chosen, the tag is plain text; red is only for picking from the list
                Text(title(selection))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.label)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(label)
        .accessibilityValue(title(selection))
        // iPhone: slides up from the bottom (a mount can cover the top of the screen, where a
        // drop-down would open). iPad: a drop-down beside the row.
        .popover(isPresented: $showingList) {
            optionList
                .presentationCompactAdaptation(.sheet)
                .presentationDetents([.height(sheetHeight)])
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.card)
        }
    }

    private var optionList: some View {
        ScrollView {
            optionRows
        }
        .scrollBounceBehavior(.basedOnSize)
        // Asks for enough height to show every option, but may shrink (and scroll from the top)
        // when there's less room, instead of clipping the first one
        .padding(.top, sizeClass == .compact ? 14 : 0)
        .frame(width: sizeClass == .compact ? nil : 320)
        .frame(idealHeight: min(CGFloat(options.count) * 52 + 12, 460), maxHeight: 460)
    }

    private var optionRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(options, id: \.self) { option in
                let selected = option == selection
                Button {
                    selection = option
                    showingList = false
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "checkmark")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Theme.text)
                            .opacity(selected ? 1 : 0)
                        styledTitle(option)
                            .foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityLabel(title(option))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.vertical, 6)
    }
}

/// Routine / Pressure / Hair on fire: the selected option is a filled pill, the rest gray text.
/// Hair on fire uses the alert red, as on the website's preset cards.
private struct IntensityControl: View {
    @Binding var selection: Intensity
    var options: [Intensity] = Intensity.allCases

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { level in
                let selected = level == selection
                let hot = level == .hairOnFire
                Button {
                    selection = level
                } label: {
                    Text(level.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(selected ? (hot ? Theme.onAlert : Theme.onAccent) : Theme.label)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(selected ? (hot ? Theme.alert : Theme.accent) : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Theme.card, in: Capsule())
    }
}

/// How the sensor battery is shown: an SF Symbol for the level, and red at or below 20%.
enum BatteryDisplay {
    static let lowThreshold = 20
    /// At or below this, the setup screen also shows a warning banner
    static let warningThreshold = 15

    static func needsWarning(_ percent: Int) -> Bool {
        percent <= warningThreshold
    }

    static func symbol(for percent: Int) -> String {
        switch percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    static func isLow(_ percent: Int) -> Bool {
        percent <= lowThreshold
    }
}

/// Small status pill: green when connected, amber while searching, red when off, plus battery level when known.
struct SensorPill: View {
    let status: String
    let batteryLevel: Int?

    // Battery only means something while connected
    private var battery: Int? {
        status.hasPrefix("Connected") ? batteryLevel : nil
    }

    // Maps BLEManager's connectionStatus strings to a dot color and short label
    private var state: (color: Color, text: String) {
        if status.hasPrefix("Connected") {
            return (Theme.ready, status == "Connected: Monitoring" ? "Monitoring" : "Connected")
        }
        if status.hasPrefix("Searching") || status.hasPrefix("Connecting") || status.contains("Reconnecting") {
            return (Theme.connecting, "Searching")
        }
        if status == "Bluetooth Disabled" { return (Theme.disconnected, "Bluetooth off") }
        return (Theme.disconnected, "Sensor off")
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(state.color)
                .frame(width: 8, height: 8)
            Text(state.text)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.text)

            if let battery {
                let color = BatteryDisplay.isLow(battery) ? Theme.alert : Theme.label
                Image(systemName: BatteryDisplay.symbol(for: battery))
                    .font(.caption)
                    .foregroundStyle(color)
                    .padding(.leading, 4)
                Text("\(battery)%")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(color)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Theme.card, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        guard let battery else { return "Sensor: \(state.text)" }
        let low = BatteryDisplay.isLow(battery) ? ", low" : ""
        return "Sensor: \(state.text), battery \(battery) percent\(low)"
    }
}

/// Drains from full to empty during the countdown; red in the last second.
private struct CountdownBar: View {
    let progress: Double
    let hot: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.card)
                Capsule()
                    .fill(hot ? Theme.alert : Theme.accent)
                    .frame(width: geo.size.width * progress)
            }
        }
        .frame(width: 240, height: 6)
    }
}

/// Shown once the sensor battery is at or below the warning level, until dismissed.
private struct LowBatteryBanner: View {
    let percent: Int
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "battery.25percent")
                .foregroundStyle(Theme.alert)
            VStack(alignment: .leading, spacing: 2) {
                Text("Sensor battery low (\(percent)%)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                Text("Charge it after practice.")
                    .font(.footnote)
                    .foregroundStyle(Theme.label)
            }
            Spacer(minLength: 0)
            Button("Dismiss", systemImage: "xmark", action: onDismiss)
                .labelStyle(.iconOnly)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.label)
                .frame(width: 44, height: 44)   // comfortable tap target
                .contentShape(Rectangle())
        }
        .padding(16)
        .background(Theme.alert.opacity(0.12), in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .strokeBorder(Theme.alert.opacity(0.4), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
    }
}

/// Lets each coach dial in their own time instead of the table's.
/// Pro, Home to 1st and 3rd to Home: the time scaled to a small space from two measured distances
/// (see Backyard)
private struct BackyardCard: View {
    let setting: BackyardSetting

    var body: some View {
        VStack(spacing: 0) {
            Toggle(isOn: setting.isOn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Backyard")
                        .foregroundStyle(Theme.label)
                    Text("Game pressure in a small space")
                        .font(.footnote)
                        .foregroundStyle(Theme.label.opacity(0.8))
                }
            }
            .tint(Theme.accent)
            .padding(.horizontal, 16)
            .frame(minHeight: 60)

            if setting.isOn.wrappedValue {
                divider
                FeetStepper(label: "You to fielder", feet: setting.toFielder)
                divider
                FeetStepper(label: "Throw", feet: setting.throwFeet)
            }
        }
        .card()
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: 0.5)
            .padding(.leading, 16)
    }
}

/// "You to fielder   –  40 ft  +", in 5 ft steps
private struct FeetStepper: View {
    let label: String
    @Binding var feet: Int
    static let range = 5...200

    var body: some View {
        HStack {
            Text(label)
                .foregroundStyle(Theme.label)
            Spacer()
            step("Shorter", systemImage: "minus", by: -5)
            Text("\(feet) ft")
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
                .frame(minWidth: 72)
            step("Longer", systemImage: "plus", by: 5)
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .frame(minHeight: 56)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(feet) feet")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: feet = min(feet + 5, Self.range.upperBound)
            case .decrement: feet = max(feet - 5, Self.range.lowerBound)
            @unknown default: break
            }
        }
    }

    private func step(_ label: String, systemImage: String, by change: Int) -> some View {
        let atLimit = change < 0 ? feet <= Self.range.lowerBound : feet >= Self.range.upperBound
        return Button(label, systemImage: systemImage) {
            feet = min(max(feet + change, Self.range.lowerBound), Self.range.upperBound)
        }
        .labelStyle(.iconOnly)
        .font(.title3.weight(.semibold))
        .foregroundStyle(atLimit ? Theme.label : Theme.accent)
        .frame(width: 52, height: 44)
        .background(Theme.background, in: Capsule())
        .contentShape(Capsule())
        .buttonRepeatBehavior(.enabled)
        .disabled(atLimit)
    }
}

private struct CustomTimeCard: View {
    @Binding var isOn: Bool
    @Binding var time: Double

    var body: some View {
        VStack(spacing: 0) {
            Toggle(isOn: $isOn) {
                Text("Custom time")
                    .foregroundStyle(Theme.label)
            }
            .tint(Theme.accent)
            .padding(.horizontal, 16)
            .frame(minHeight: 52)

            if isOn {
                Rectangle()
                    .fill(Theme.divider)
                    .frame(height: 0.5)
                    .padding(.leading, 16)

                HStack {
                    stepButton("Decrease", systemImage: "minus", steps: -1)
                    Spacer()
                    Text(String(format: "%.2f s", time))
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.text)
                    Spacer()
                    stepButton("Increase", systemImage: "plus", steps: 1)
                }
                .padding(.horizontal, 8)
                .frame(minHeight: 60)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Custom time")
                .accessibilityValue(String(format: "%.2f seconds", time))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: time = CustomTime.adjusted(time, bySteps: 1)
                    case .decrement: time = CustomTime.adjusted(time, bySteps: -1)
                    @unknown default: break
                    }
                }
            }
        }
        .card()
    }

    private func stepButton(_ label: String, systemImage: String, steps: Int) -> some View {
        let atLimit = steps < 0 ? time <= CustomTime.range.lowerBound : time >= CustomTime.range.upperBound
        return Button(label, systemImage: systemImage) {
            time = CustomTime.adjusted(time, bySteps: steps)
        }
        .labelStyle(.iconOnly)
        .font(.title3.weight(.semibold))
        .foregroundStyle(atLimit ? Theme.label : Theme.accent)
        .frame(width: 52, height: 44)
        .background(Theme.background, in: Capsule())
        .contentShape(Capsule())
        .buttonRepeatBehavior(.enabled)   // hold to keep stepping
        .disabled(atLimit)
    }
}
