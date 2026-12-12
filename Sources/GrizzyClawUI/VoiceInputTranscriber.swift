import AVFoundation
import Foundation
import Speech

/// Lightweight macOS speech-to-text for the chat composer (4b voice input).
@MainActor
public final class VoiceInputTranscriber: ObservableObject {
    public enum State: Equatable {
        case idle
        case listening
        case failed(String)
    }

    @Published public private(set) var state: State = .idle

    private var recognitionTask: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))

    public init() {}

    public func toggleTranscription(onPartial: @escaping (String) -> Void, onFinal: @escaping (String) -> Void) {
        switch state {
        case .listening:
            stop()
        case .idle, .failed:
            start(onPartial: onPartial, onFinal: onFinal)
        }
    }

    public func stop() {
        recognitionTask?.cancel()
        recognitionTask = nil
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        state = .idle
    }

    private func start(onPartial: @escaping (String) -> Void, onFinal: @escaping (String) -> Void) {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            Task { @MainActor in
                guard let self else { return }
                guard status == .authorized else {
                    self.state = .failed("Speech recognition permission denied.")
                    return
                }
                self.beginRecognition(onPartial: onPartial, onFinal: onFinal)
            }
        }
    }

    private func beginRecognition(onPartial: @escaping (String) -> Void, onFinal: @escaping (String) -> Void) {
        guard let speechRecognizer, speechRecognizer.isAvailable else {
            state = .failed("Speech recognition unavailable.")
            return
        }
        recognitionTask?.cancel()
        recognitionTask = nil

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            state = .failed(error.localizedDescription)
            return
        }

        state = .listening
        recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    if result.isFinal {
                        onFinal(text)
                        self.stop()
                    } else {
                        onPartial(text)
                    }
                } else if let error {
                    self.state = .failed(error.localizedDescription)
                    self.stop()
                }
            }
        }
    }
}
