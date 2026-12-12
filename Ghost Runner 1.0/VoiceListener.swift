import Foundation
import AVFoundation
import Combine
import Speech

/// Pro voice logging: listens on the training screen and turns short calls into commands.
///
/// Recognition runs on the phone where supported (no internet needed). Each call is recognized on
/// its own: after a short pause the words are checked, then listening starts fresh.
///
/// Audio: the buzzer normally uses `.playback`. While listening, the session is `.playAndRecord`
/// with the speaker and Bluetooth speakers still used for sound (the phone's mic listens). `stop()`
/// puts `.playback` back, so with voice off nothing about the buzzer changes.
@MainActor
final class VoiceListener: ObservableObject {
    enum Status: Equatable {
        case off
        case listening
        /// Microphone or speech recognition not allowed in Settings
        case denied
        /// No recognizer for English on this phone
        case unavailable
    }

    @Published private(set) var status: Status = .off

    var onCommand: ((VoiceCommand) -> Void)?
    var roster: [VoiceCommandParser.RosterName] = []

    /// Quiet time that ends a call
    static let callPause: Duration = .milliseconds(700)

    /// Settings: listen through a Bluetooth headset's mic (AirPods)
    static let bluetoothMicKey = "proBluetoothMic"

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    /// Made fresh at each start, so it matches the mic as it is then (AirPods, phone, plug-in). An
    /// engine kept across a mic switch keeps the old audio format, and iOS crashes the app on the mismatch.
    private var engine = AVAudioEngine()
    /// A start is underway (it waits for permission and for the mic to settle); a second one waits its turn
    private var starting = false
    /// Restarts right after starting, counted so a mic that keeps flipping can't loop forever
    private var quickRestarts = 0
    private let sink = BufferSink()
    private var task: SFSpeechRecognitionTask?
    private var settle: Task<Void, Never>?
    /// Ignores results from a call that has already been replaced
    private var callID = 0
    /// Whether any words have come in for the current call
    private var heardInCall = false
    /// The call that was underway at the last bat strike
    private var strikeCallID: Int?
    private var observers: [NSObjectProtocol] = []
    private let speaker = AVSpeechSynthesizer()
    private let speakerDone = SpeechDone()
    /// True while saying a call back (and a moment after), so the mic doesn't hear the phone's own voice
    private var speaking = false
    /// Quiet time after speaking before listening again
    static let afterSpeaking: Duration = .milliseconds(400)
    /// False once stop() is called, so a start waiting on the permission prompt doesn't carry on
    private var wanted = false
    private var startedAt = Date.distantPast

    // MARK: Start and stop

    func start() async {
        guard status != .listening, !starting else { return }
        starting = true
        defer { starting = false }
        wanted = true
        let allowed = await Self.authorize()
        // stop() may have run while waiting for permission
        guard wanted, status != .listening else { return }
        guard allowed else {
            status = .denied
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            status = .unavailable
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            // "Bluetooth mic" on: listen through AirPods or a headset. iOS then plays all sound in that
            // headset too (call mode), so the buzzer is heard only by the coach. Off: the phone's own
            // or a plugged-in mic listens and Bluetooth is for sound out only.
            let bluetoothMic = UserDefaults.standard.bool(forKey: Self.bluetoothMicKey)
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: bluetoothMic ? [.defaultToSpeaker, .allowBluetoothHFP]
                                                          : [.defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true)
            if bluetoothMic, let headset = session.availableInputs?.first(where: { $0.portType == .bluetoothHFP }) {
                try? session.setPreferredInput(headset)
                // The switch to the headset's mic finishes a moment later
                try? await Task.sleep(for: .milliseconds(400))
                guard wanted else { return }
            }

            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            engine = AVAudioEngine()
            let input = engine.inputNode
            // Mid-switch the mic can report no format at all; installing a tap then crashes, so wait for it
            var format = input.outputFormat(forBus: 0)
            for _ in 0..<5 where format.sampleRate <= 0 || format.channelCount == 0 {
                try? await Task.sleep(for: .milliseconds(300))
                guard wanted else { return }
                format = input.outputFormat(forBus: 0)
            }
            guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
            input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tapBlock(sink))
            engine.prepare()
            try engine.start()
        } catch {
            stop()
            status = .unavailable
            return
        }
        status = .listening
        startedAt = Date()
        watchForInterruptions()
        newCall()
    }

    func stop() {
        wanted = false
        speaking = false
        settle?.cancel()
        task?.cancel()
        task = nil
        sink.request?.endAudio()
        sink.request = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        if status == .listening {
            // Back to exactly what the buzzer uses
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default, options: [])
            try? session.setActive(true)
        }
        status = .off
    }

    /// Forget anything said so far (e.g. at the bat strike, so chatter before it doesn't count)
    /// The bat strike. Talk from before it is forgotten, unless a call is underway: coaches call and
    /// hit in one motion ("backhand third", crack), so that call is finished, not thrown away.
    func batStrike() {
        guard status == .listening, heardInCall, !speaking else {
            newCall()
            return
        }
        strikeCallID = callID
    }

    func newCall() {
        guard status == .listening, let recognizer else { return }
        settle?.cancel()
        heardInCall = false
        strikeCallID = nil

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request.contextualStrings = VoiceCommandParser.vocabulary(roster: roster)
        // General speech: the old .confirmation hint leaned toward yes/no answers, not baseball calls
        request.taskHint = .unspecified

        // Hand the microphone to the new request before ending the old one, so no audio falls in between
        let old = sink.request
        sink.request = request
        task?.cancel()
        old?.endAudio()

        callID += 1
        task = recognizer.recognitionTask(with: request, resultHandler: Self.resultHandler(self, callID: callID))
    }

    /// Says the logged call back, e.g. "Jake, out"
    func say(_ text: String) {
        // Stop listening while talking; whatever is heard now is the phone itself
        speaking = true
        settle?.cancel()
        callID += 1
        if speaker.delegate == nil {
            speakerDone.onDone = { [weak self] in
                Task { @MainActor in self?.finishedSpeaking() }
            }
            speaker.delegate = speakerDone
        }
        speaker.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = 0.55
        speaker.speak(utterance)
        // In case the finished notice never comes, don't stay deaf
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            self.finishedSpeaking()
        }
    }

    private func finishedSpeaking() {
        guard speaking, !speaker.isSpeaking else { return }
        Task { @MainActor in
            try? await Task.sleep(for: Self.afterSpeaking)
            guard self.speaking, !self.speaker.isSpeaking else { return }
            self.speaking = false
            // Start fresh, so nothing the phone said is part of the next call
            self.newCall()
        }
    }

    // MARK: Results

    /// `texts`: the recognizer's best guess first, then its other guesses
    private func handle(texts: [String], isFinal: Bool, failed: Bool, callID: Int) {
        guard callID == self.callID, status == .listening, !speaking else { return }
        if failed {
            // On-device recognition ends after long silence; just listen again
            settle?.cancel()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                if callID == self.callID { self.newCall() }
            }
            return
        }
        settle?.cancel()
        if texts.contains(where: { !$0.isEmpty }) { heardInCall = true }
        if isFinal {
            finishCall(texts)
            return
        }
        settle = Task { @MainActor in
            try? await Task.sleep(for: Self.callPause)
            guard !Task.isCancelled, callID == self.callID else { return }
            self.finishCall(texts)
        }
    }

    /// Tries the best guess, then the recognizer's other guesses ("save" may also have been "safe")
    private func finishCall(_ texts: [String]) {
        let heard = texts.first { !$0.isEmpty } ?? ""
        var understood: String?
        let beforeStrike = strikeCallID == callID
        for text in texts where !text.isEmpty {
            if var command = VoiceCommandParser.parse(text, roster: roster) {
                understood = text
                command.beforeStrike = beforeStrike
                onCommand?(command)
                break
            }
        }
        if !heard.isEmpty { VoiceLog.shared.add(heard: heard, understoodAs: understood) }
        newCall()
    }

    // MARK: Interruptions (phone calls, Siri) and audio route changes

    private func watchForInterruptions() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil,
                                            queue: .main) { [weak self] note in
            let ended = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                .flatMap(AVAudioSession.InterruptionType.init) == .ended
            Task { @MainActor in self?.restart(onlyIf: ended) }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                            queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                // Starting changes the route itself; react to later changes (AirPods in or out), or to one
                // that stopped the mic (a few times at most, so a flipping route can't loop)
                let sinceStart = Date().timeIntervalSince(self.startedAt)
                if sinceStart > 10 { self.quickRestarts = 0 }
                guard sinceStart > 2 || (!self.engine.isRunning && self.quickRestarts < 3) else { return }
                if sinceStart <= 2 { self.quickRestarts += 1 }
                self.restart(onlyIf: true)
            }
        })
    }

    private func restart(onlyIf condition: Bool) {
        guard condition, status == .listening else { return }
        stop()
        Task { await start() }
    }

    // MARK: Off the main thread

    /// Tells the listener when the phone has finished saying a call back
    private final class SpeechDone: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        var onDone: (@Sendable () -> Void)?

        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
            onDone?()
        }

        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
            onDone?()
        }
    }

    /// Hands microphone audio to the current request (called on the audio thread)
    nonisolated private final class BufferSink: @unchecked Sendable {
        private let lock = NSLock()
        private var _request: SFSpeechAudioBufferRecognitionRequest?

        var request: SFSpeechAudioBufferRecognitionRequest? {
            get { lock.withLock { _request } }
            set { lock.withLock { _request = newValue } }
        }

        func append(_ buffer: AVAudioPCMBuffer) {
            request?.append(buffer)
        }
    }

    nonisolated private static func tapBlock(_ sink: BufferSink) -> AVAudioNodeTapBlock {
        { buffer, _ in sink.append(buffer) }
    }

    nonisolated private static func resultHandler(_ listener: VoiceListener, callID: Int)
        -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        { [weak listener] result, error in
            var texts = [result?.bestTranscription.formattedString ?? ""]
            for alternative in (result?.transcriptions ?? []).prefix(5) where !texts.contains(alternative.formattedString) {
                texts.append(alternative.formattedString)
            }
            let isFinal = result?.isFinal ?? false
            let failed = error != nil && result == nil
            Task { @MainActor in
                listener?.handle(texts: texts, isFinal: isFinal, failed: failed, callID: callID)
            }
        }
    }

    nonisolated private static func authorize() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }
}
