import AVFoundation
import Foundation
import Observation
import Speech
import ToqueKit
import UIKit

// Counter mode: the microphone in, spoken answers out. Foreground only, one instance per screen, MainActor throughout.
//
// Loop: one recognition task per utterance. A task ends on a final result, on 1.3 s of silence after the last words
// (our endpoint), or at 50 s (Apple caps a task near a minute). While the synthesiser speaks, the recogniser is torn
// down and the engine is paused, so the phone never hears its own voice; listening resumes 0.7 s after speech ends.
// Voice processing stays on for the rest of the input path.
//
// Every final sentence goes through `VoiceCommand.parse`. Only pause, resume and stop reach the robot, through the
// same runner as the App Intents. Questions are answered from the robot's state. Unknown sentences may get an answer
// from the optional on-device model (`CounterLanguageModel`), which is spoken and never parsed or sent anywhere.

@MainActor
@Observable
final class CounterMode {
    enum Phase: Equatable { case off, listening, thinking, speaking }

    private(set) var phase: Phase = .off
    /// The last sentence the recogniser delivered as final (or the partial text while the cook speaks).
    private(set) var heard = ""
    /// The last sentence said aloud.
    private(set) var answer = ""
    /// A permission refusal or an error, as a plain sentence.
    private(set) var notice: String?
    /// True when the refusal is a system setting the cook must change in Settings.
    private(set) var needsSettings = false
    /// True when this language is recognised on Apple's servers (no on-device model for it).
    private(set) var recognitionOnServer = false
    /// System permission dialogs temporarily make the scene inactive.
    private(set) var isAuthorizing = false

    private let engine = AVAudioEngine()
    private let feeder = AudioFeeder()
    private let synthesizer = AVSpeechSynthesizer()
    private var speechDelegate: SpeechDelegate?
    private var recognizer: SFSpeechRecognizer?
    private var onDevice = false
    /// Set by `start`, cleared by `stop`: checked after every await so a stop during a permission prompt wins.
    private var wanted = false
    private var tapInstalled = false

    private var generation = 0
    private var task: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var partial = ""
    private var endpoint: Task<Void, Never>?
    private var cap: Task<Void, Never>?
    private var fallback: Task<Void, Never>?
    private var work: Task<Void, Never>?
    private var resumeTask: Task<Void, Never>?

    /// Asks for the two permissions (only now, when counter mode opens) and starts listening.
    func start() async {
        guard !wanted, !isAuthorizing, phase == .off else { return }
        wanted = true
        notice = nil
        needsSettings = false
        isAuthorizing = true
        let authorized = await authorize()
        isAuthorizing = false
        guard authorized, wanted, !Task.isCancelled else { wanted = false; return }
        guard setupRecognizer() else { stop(); return }
        do {
            try configureSession()
            installTap()
            engine.prepare()
            try engine.start()
        } catch {
            stop(message: Self.stoppedMessage(error))
            return
        }
        guard wanted else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        phase = .listening
        beginUtterance()
    }

    /// Ends everything: recogniser, speech, engine, audio session, idle-timer override. Safe to call at any time.
    func stop(message: String? = nil) {
        wanted = false
        teardownRecognition()
        work?.cancel()
        resumeTask?.cancel()
        phase = .off
        synthesizer.stopSpeaking(at: .immediate)
        speechDelegate = nil
        engine.stop()
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        UIApplication.shared.isIdleTimerDisabled = false
        recognitionOnServer = false
        if let message { notice = message }
    }

    // MARK: Permissions and setup

    private func authorize() async -> Bool {
        var speech = SFSpeechRecognizer.authorizationStatus()
        if speech == .notDetermined {
            speech = await Self.requestSpeechAuthorization()
        }
        guard wanted, !Task.isCancelled else { return false }
        guard speech == .authorized else {
            refuse(String(localized: "Speech recognition is off for Toque Companion. Turn it on in Settings."))
            return false
        }
        // Returns false without a prompt when the microphone was refused before.
        let microphoneAllowed = await AVAudioApplication.requestRecordPermission()
        guard wanted, !Task.isCancelled else { return false }
        guard microphoneAllowed else {
            refuse(String(localized: "Microphone is off for Toque Companion. Turn it on in Settings."))
            return false
        }
        return true
    }

    /// Speech delivers this legacy callback on a background queue. It must not inherit MainActor isolation.
    private nonisolated static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in
                continuation.resume(returning: status)
            }
        }
    }

    private func refuse(_ message: String) {
        notice = message
        needsSettings = true
        wanted = false
    }

    /// The phone's language. On-device when the system has it; otherwise the default recogniser, shown on screen.
    private func setupRecognizer() -> Bool {
        guard let found = SFSpeechRecognizer(locale: Locale.current), found.isAvailable else {
            notice = String(localized: "Speech recognition is not available on this phone for this language.")
            return false
        }
        recognizer = found
        onDevice = found.supportsOnDeviceRecognition
        recognitionOnServer = !onDevice
        return true
    }

    private func configureSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord, mode: .voiceChat,
            options: [.defaultToSpeaker, .duckOthers, .allowBluetoothHFP])
        try session.setActive(true)
        try engine.inputNode.setVoiceProcessingEnabled(true)
    }

    private func installTap() {
        guard !tapInstalled else { return }
        let input = engine.inputNode
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0),
                         block: Self.tapBlock(feeder))
        tapInstalled = true
    }

    /// Built outside the main actor: the audio thread calls it, so it must not inherit the actor.
    nonisolated static func tapBlock(_ feeder: AudioFeeder) -> AVAudioNodeTapBlock {
        { buffer, _ in feeder.append(buffer) }
    }

    /// Built outside the main actor: Speech calls it on its own queue; it only hops back with extracted values.
    nonisolated static func resultHandler(generation: Int, owner: CounterMode) -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let code = error.map { ($0 as NSError).code }
            Task { @MainActor in
                owner.recognized(generation, text: text, isFinal: isFinal, errorCode: code)
            }
        }
    }

    // MARK: Listening

    /// Starts one recognition task. Called on start, after each final result, after silence, and at the 50 s cap.
    private func beginUtterance() {
        guard phase == .listening, let recognizer else { return }
        generation += 1
        partial = ""
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = onDevice
        self.request = request
        feeder.set(request)
        task = recognizer.recognitionTask(
            with: request,
            resultHandler: Self.resultHandler(generation: generation, owner: self))
        let current = generation
        cap = Task {
            try? await Task.sleep(for: .seconds(50))
            guard !Task.isCancelled else { return }
            self.endUtterance(current)
        }
    }

    private func recognized(_ generation: Int, text: String?, isFinal: Bool, errorCode: Int?) {
        guard generation == self.generation, phase == .listening else { return }
        if isFinal {
            finish(text ?? partial)
            return
        }
        if let text, !text.isEmpty {
            partial = text
            heard = text
            scheduleEndpoint(generation)
        }
        if let errorCode {
            // 1110 is "no speech detected": a normal silence, so listen again. Anything else stops counter mode.
            if errorCode == 1110 {
                restart()
            } else {
                stop(message: String(localized: "Counter mode stopped: \(String(errorCode))"))
            }
        }
    }

    private func scheduleEndpoint(_ generation: Int) {
        endpoint?.cancel()
        endpoint = Task {
            try? await Task.sleep(for: .milliseconds(1300))
            guard !Task.isCancelled else { return }
            self.endUtterance(generation)
        }
    }

    /// Ends the audio of the current task so Speech delivers its final result. Falls back to the last partial text
    /// after 2 s if no final result arrives.
    private func endUtterance(_ generation: Int) {
        guard generation == self.generation, phase == .listening else { return }
        guard !partial.isEmpty else { restart(); return }
        let text = partial
        feeder.set(nil)
        request?.endAudio()
        fallback = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self.fallbackFinish(generation, text)
        }
    }

    private func fallbackFinish(_ generation: Int, _ text: String) {
        guard generation == self.generation, phase == .listening else { return }
        finish(text)
    }

    private func restart() {
        teardownRecognition()
        beginUtterance()
    }

    /// Cancels the task and the timers. Bumping `generation` makes every late callback from the old task a no-op.
    private func teardownRecognition() {
        generation += 1
        task?.cancel()
        task = nil
        feeder.set(nil)
        request = nil
        endpoint?.cancel()
        cap?.cancel()
        fallback?.cancel()
    }

    // MARK: Answers

    /// One final sentence: parse it, act or answer it, then speak. Never starts a motor, never guesses a command.
    private func finish(_ text: String) {
        teardownRecognition()
        let sentence = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty else { beginUtterance(); return }
        heard = sentence
        phase = .thinking
        let command = VoiceCommand.parse(sentence)
        work = Task { await self.respond(to: command, transcript: sentence) }
    }

    private func respond(to command: VoiceCommand, transcript: String) async {
        let sentence: String
        switch command {
        case .pause, .resume, .stop:
            sentence = await act(command)
        case .nothing:
            sentence = await unknown(transcript)
        case .status, .timeLeft, .currentStep, .nextStep, .repeatThat:
            sentence = await question(command)
        }
        guard phase == .thinking else { return }
        speak(sentence)
    }

    /// The same calls and sentences as the App Intents, with the same deadline and error mapping.
    private func act(_ command: VoiceCommand) async -> String {
        switch command {
        case .pause:
            return await RobotIntentRunner.command { client in
                _ = try await client.pause()
                return UIText.text("Robot paused.").localized
            }
        case .resume:
            return await RobotIntentRunner.command { client in
                _ = try await client.resume()
                return UIText.text("Robot resumed.").localized
            }
        default:
            return await RobotIntentRunner.command { client in
                _ = try await client.stop()
                return UIText.text("Robot stopped.").localized
            }
        }
    }

    private func question(_ command: VoiceCommand) async -> String {
        switch await CounterRobot.fetchState() {
        case .success(let state):
            let now = Date()
            return VoiceAnswer.answer(to: command, state: state, now: now, syncedAt: now)?.localized
                ?? Self.unknownSentence
        case .failure(let failure):
            return failure.message
        }
    }

    /// Unknown sentence: the on-device model may answer a question from the robot's state. Its text is only spoken.
    private func unknown(_ transcript: String) async -> String {
        guard #available(iOS 26.0, *), CounterLanguageModel.isAvailable else { return Self.unknownSentence }
        switch await CounterRobot.fetchState() {
        case .failure:
            return Self.unknownSentence
        case .success(let state):
            let facts = CounterLanguageModel.facts(for: state)
            return await CounterLanguageModel.answer(question: transcript, facts: facts) ?? Self.unknownSentence
        }
    }

    static var unknownSentence: String {
        String(localized: "I didn't understand that. Try: how long left?")
    }

    // MARK: Speaking

    private func speak(_ text: String) {
        answer = text
        phase = .speaking
        teardownRecognition()
        engine.pause()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: Locale.current.identifier(.bcp47))
        let delegate = SpeechDelegate(onFinish: { Task { @MainActor in self.spokeDone() } })
        speechDelegate = delegate
        synthesizer.delegate = delegate
        synthesizer.speak(utterance)
    }

    private func spokeDone() {
        guard phase == .speaking else { return }
        resumeTask = Task {
            // Short pause after the last word: the room still carries the voice for a moment.
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self.resumeListening()
        }
    }

    private func resumeListening() {
        guard phase == .speaking, wanted else { return }
        do {
            try engine.start()
        } catch {
            stop(message: Self.stoppedMessage(error))
            return
        }
        phase = .listening
        beginUtterance()
    }

    static func stoppedMessage(_ error: Error) -> String {
        String(localized: "Counter mode stopped: \(error.localizedDescription)")
    }
}

/// Hands microphone buffers from the audio thread to the current request. The lock guards only the reference;
/// the Speech request's `append` is called from the tap thread, as in Apple's sample code.
final class AudioFeeder: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    func set(_ request: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        self.request = request
        lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let current = request
        lock.unlock()
        current?.append(buffer)
    }
}

/// Forwards the synthesiser's end of speech. Holds only a Sendable closure; the callbacks arrive on the main queue.
private final class SpeechDelegate: NSObject, AVSpeechSynthesizerDelegate, Sendable {
    private let onFinish: @Sendable () -> Void

    init(onFinish: @escaping @Sendable () -> Void) {
        self.onFinish = onFinish
        super.init()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onFinish()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        onFinish()
    }
}

/// A refusal as a sentence to say. A wrapper so `Result` has an Error type.
struct CounterFailure: Error, Sendable {
    let message: String
}

/// Reads the robot's state for counter mode, with RobotIntentRunner's 4 s deadline and error sentences.
enum CounterRobot {
    static func fetchState() async -> Result<StateWire, CounterFailure> {
        guard let pairing = PairingStore.load() else {
            return .failure(CounterFailure(message: UIText.text("This phone is not paired with a robot.").localized))
        }
        let config = pairing.config
        do {
            return .success(try await withDeadline { try await ToqueClient(config: config).state() })
        } catch let error as ToqueError {
            return .failure(CounterFailure(message: RobotText.error(error).localized))
        } catch {
            return .failure(CounterFailure(message: RobotText.error(.transport(error.localizedDescription)).localized))
        }
    }

    private static func withDeadline(_ operation: @escaping @Sendable () async throws -> StateWire) async throws -> StateWire {
        try await withThrowingTaskGroup(of: StateWire.self) { group in
            group.addTask { try await operation() }
            group.addTask { () async throws -> StateWire in
                try await Task.sleep(for: RobotIntentRunner.deadline)
                throw ToqueError.transport("timeout")
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw ToqueError.transport("no answer") }
            return first
        }
    }
}
