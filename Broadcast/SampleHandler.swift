import ReplayKit
import Speech

// Reçoit le son interne des vidéos, le transcrit en anglais et le traduit en français.
final class SampleHandler: RPBroadcastSampleHandler {
    private let q = DispatchQueue(label: "soustitres.capture")
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let translator = Translator()

    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var taskStart = Date()
    private var lastResultAt = Date()
    private var onDevice = false
    private var running = false

    private var lastEN = ""
    private var lastFR = ""
    private var busy = false
    private var pending: String?

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        q.async {
            guard let recognizer = self.recognizer, recognizer.isAvailable else {
                self.publish(en: "", fr: "Reconnaissance vocale indisponible.")
                return
            }
            if SFSpeechRecognizer.authorizationStatus() != .authorized {
                self.publish(en: "", fr: "Ouvre l'appli et autorise la reconnaissance vocale.")
            } else {
                self.publish(en: "", fr: "🎧 En écoute…")
            }
            // Sur iPhone récent : reconnaissance dans le téléphone = plus rapide, pas de limite de durée
            self.onDevice = recognizer.supportsOnDeviceRecognition
            self.running = true
            self.startTask()
        }
    }

    override func broadcastFinished() {
        q.sync {
            running = false
            task?.cancel()
            request?.endAudio()
            publish(en: "", fr: "Capture arrêtée.")
        }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with type: RPSampleBufferType) {
        guard type == .audioApp else { return }
        q.async {
            guard self.running else { return }
            self.request?.appendAudioSampleBuffer(sampleBuffer)

            // On relance la reconnaissance pendant une pause pour garder des phrases courtes
            let age = Date().timeIntervalSince(self.taskStart)
            let silence = Date().timeIntervalSince(self.lastResultAt)
            if (age > 40 && silence > 0.7) || age > 55 {
                self.startTask()
            }
        }
    }

    // MARK: - Reconnaissance

    private func startTask() {
        generation += 1
        let gen = generation
        task?.cancel()
        request?.endAudio()

        let r = SFSpeechAudioBufferRecognitionRequest()
        r.shouldReportPartialResults = true
        r.addsPunctuation = true
        r.taskHint = .dictation
        r.requiresOnDeviceRecognition = onDevice
        request = r
        taskStart = Date()
        lastResultAt = Date()

        task = recognizer?.recognitionTask(with: r) { [weak self] result, error in
            guard let self else { return }
            self.q.async {
                guard gen == self.generation, self.running else { return }
                if let result {
                    self.lastResultAt = Date()
                    self.handle(result.bestTranscription.formattedString)
                }
                if error != nil || (result?.isFinal ?? false) {
                    // Évite une boucle trop rapide si erreur immédiate
                    let quick = Date().timeIntervalSince(self.taskStart) < 1
                    self.q.asyncAfter(deadline: .now() + (quick ? 1 : 0)) {
                        if gen == self.generation, self.running { self.startTask() }
                    }
                }
            }
        }
    }

    private func handle(_ text: String) {
        let tail = Self.tail(of: text)
        guard !tail.isEmpty, tail != lastEN else { return }
        lastEN = tail
        translateLatest(tail)
    }

    // Traduit toujours la version la plus récente, sans file d'attente (= le plus rapide)
    private func translateLatest(_ text: String) {
        if busy { pending = text; return }
        busy = true
        translator.translate(text) { [weak self] fr in
            guard let self else { return }
            self.q.async {
                self.busy = false
                if let fr {
                    self.lastFR = fr
                    self.publish(en: text, fr: fr)
                }
                if let p = self.pending {
                    self.pending = nil
                    self.translateLatest(p)
                }
            }
        }
    }

    private func publish(en: String, fr: String) {
        Shared.writeCaption(Caption(en: en, fr: fr, time: Date().timeIntervalSince1970))
    }

    // Garde seulement la dernière phrase (ou les 2 dernières si la dernière est courte)
    static func tail(of text: String) -> String {
        var sentences: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.bySentences, .localized]) { s, _, _, _ in
            if let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                sentences.append(t)
            }
        }
        guard var out = sentences.last else { return "" }
        if out.count < 30, sentences.count >= 2 {
            out = sentences[sentences.count - 2] + " " + out
        }
        if out.count > 160 {
            out = String(out.suffix(160))
            if let sp = out.firstIndex(of: " ") {
                out = String(out[out.index(after: sp)...])
            }
        }
        return out
    }
}
