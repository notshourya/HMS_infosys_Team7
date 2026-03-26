//
//  SpeechRecognitionService.swift
//  HMS_Team7
//
//  Lightweight wrapper around Apple Speech framework for
//  real-time speech-to-text in the Symptom Assistant.
//

import Foundation
import Speech
import AVFoundation
import Observation

@MainActor
@Observable
final class SpeechRecognitionService {
    var transcript = ""
    var isListening = false
    var errorMessage: String?

    private let locale = Locale(identifier: "en-US")
    private var recognitionTask: SFSpeechRecognitionTask?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var speechRecognizer: SFSpeechRecognizer?
    private let audioEngine = AVAudioEngine()

    var isAvailable: Bool {
        speechRecognizer?.isAvailable ?? false
    }

    func requestAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    func startListening() {
        guard let speechRecognizer = makeSpeechRecognizer(), speechRecognizer.isAvailable else {
            errorMessage = "Speech recognition is not available on this device."
            return
        }

        stopListening()

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        self.recognitionRequest = request

        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            errorMessage = "Could not set up audio session."
            return
        }

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
            request.append(buffer)
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
            isListening = true
            errorMessage = nil
        } catch {
            inputNode.removeTap(onBus: 0)
            recognitionRequest = nil
            errorMessage = "Could not start audio engine."
            return
        }

        recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if let result {
                    self.transcript = result.bestTranscription.formattedString
                }
                if error != nil || (result?.isFinal ?? false) {
                    self.stopListening()
                }
            }
        }
    }

    func stopListening() {
        audioEngine.stop()
        audioEngine.reset()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        recognitionRequest = nil
        recognitionTask = nil
        isListening = false
    }

    func teardown() {
        stopListening()
        speechRecognizer = nil
    }

    private func makeSpeechRecognizer() -> SFSpeechRecognizer? {
        if let speechRecognizer {
            return speechRecognizer
        }
        let recognizer = SFSpeechRecognizer(locale: locale)
        speechRecognizer = recognizer
        return recognizer
    }
}
