import AVFoundation
import SwiftUI
import TamilCore

/// Speaks Tamil with the voice built into macOS, plays recordings, and records from the microphone.
@MainActor
final class Sound: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = Sound()
    @Published private(set) var playing: URL?
    @Published private(set) var recording = false
    private let voice = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?, recorder: AVAudioRecorder?

    static var hasTamilVoice: Bool { AVSpeechSynthesisVoice(language: "ta-IN") != nil }

    func speak(_ text: String) {
        stop()
        let line = AVSpeechUtterance(string: text)
        line.voice = AVSpeechSynthesisVoice(language: "ta-IN")
        line.rate = 0.42
        voice.speak(line)
    }

    func play(_ url: URL) throws {
        stop()
        player = try AVAudioPlayer(contentsOf: url)
        player?.delegate = self
        player?.play()
        playing = url
    }

    func stop() {
        voice.stopSpeaking(at: .immediate)
        player?.stop(); player = nil; playing = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { Task { @MainActor in self.playing = nil } }

    func startRecording() async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            throw AppError.notAllowed("ஒலிவாங்கிக்கு அனுமதி இல்லை. Allow the microphone for Tamil App in System Settings, under Privacy & Security.")
        }
        stop()
        let url = FileManager.default.temporaryDirectory.appending(path: "tamil-recording.m4a")
        let r = try AVAudioRecorder(url: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue])
        guard r.record(forDuration: 30) else { throw AppError.problem("The microphone could not start.") }
        recorder = r; recording = true
    }

    func finishRecording() -> URL? {
        defer { recorder = nil; recording = false }
        recorder?.stop()
        return recorder?.url
    }
}
