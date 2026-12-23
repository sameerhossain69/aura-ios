import AVFoundation
import Speech

/// Speech in and out with Apple's own services. Another language later means another locale here.
@MainActor @Observable
final class Voice: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var listening = false
    private(set) var speaking = false
    private(set) var partial = ""
    private(set) var level: Double = 0
    var error: String?

    @ObservationIgnored private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let speaker = AVSpeechSynthesizer()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var silence: Task<Void, Never>?
    @ObservationIgnored private var onResult: ((String) -> Void)?
    @ObservationIgnored private var afterSpeech: (() -> Void)?

    override init() { super.init(); speaker.delegate = self }

    func listen(_ done: @escaping (String) -> Void) async {
        stopSpeaking(); error = nil
        let speech = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        let mic = await AVAudioApplication.requestRecordPermission()
        guard speech == .authorized, mic else { error = "AURA needs the microphone and speech recognition. Allow both in iPhone Settings > Apps > AURA, or type instead."; return }
        guard let recognizer, recognizer.isAvailable else { error = "Speech recognition isn't available right now. Check your connection, or type instead."; return }
        stopEngine()
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker, .allowBluetoothHFP])
            try s.setActive(true, options: .notifyOthersOnDeactivation)
            let r = SFSpeechAudioBufferRecognitionRequest(); r.shouldReportPartialResults = true; r.taskHint = .dictation
            // Kept on the iPhone whenever this iPhone can do it.
            if recognizer.supportsOnDeviceRecognition { r.requiresOnDeviceRecognition = true }
            request = r; onResult = done; partial = ""
            let node = engine.inputNode, format = node.outputFormat(forBus: 0)
            guard format.sampleRate > 0 else { error = "No microphone was found."; return }
            node.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                r.append(buffer)
                guard let c = buffer.floatChannelData?[0] else { return }
                var sum: Float = 0
                for i in 0..<Int(buffer.frameLength) { sum += c[i] * c[i] }
                let v = Double(min(1, max(0, (20 * log10(max(sqrt(sum / Float(max(1, buffer.frameLength))), 1e-6)) + 50) / 40)))
                Task { @MainActor in self?.level = v }
            }
            engine.prepare(); try engine.start(); listening = true
            task = recognizer.recognitionTask(with: r) { [weak self] result, err in
                let text = result?.bestTranscription.formattedString, final = result?.isFinal ?? false
                Task { @MainActor in self?.heard(text, final, err != nil) }
            }
            wait(6)
        } catch { stopEngine(); self.error = "The microphone couldn't start. Close other apps that use it and try again." }
    }

    private func heard(_ text: String?, _ final: Bool, _ failed: Bool) {
        guard listening else { return }
        if let text, !text.isEmpty { partial = text; wait(1.6) }
        if final || failed { finish() }
    }
    /// Ends the sentence after a pause.
    private func wait(_ seconds: Double) {
        silence?.cancel()
        silence = Task { try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled { finish() } }
    }

    func finish() {
        guard listening else { return }
        let text = partial.trimmingCharacters(in: .whitespaces), done = onResult
        stopEngine()
        if text.isEmpty { error = "I didn't catch that. Tap the mic to try again." } else { done?(text) }
    }

    private func stopEngine() {
        silence?.cancel(); silence = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio(); task?.cancel(); request = nil; task = nil; onResult = nil
        if listening { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        listening = false; level = 0
    }

    func speak(_ text: String, then: @escaping () -> Void = {}) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        let u = AVSpeechUtterance(string: text); u.voice = AVSpeechSynthesisVoice(language: "en-US")
        afterSpeech = then; speaking = true
        speaker.speak(u)
    }
    func stopSpeaking() { afterSpeech = nil; if speaker.isSpeaking { speaker.stopSpeaking(at: .immediate) }; speaking = false }
    func stopAll() { if listening || engine.isRunning { stopEngine() }; stopSpeaking(); partial = "" }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in
            speaking = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            let f = afterSpeech; afterSpeech = nil; f?()
        }
    }
}
