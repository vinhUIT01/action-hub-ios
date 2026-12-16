import AVFoundation
import Foundation

/// Silent-audio keep-alive: iOS suspends apps in background unless an
/// audio session is actively playing. A looping silent buffer with the
/// `audio` background mode keeps the websocket process resident on
/// TrollStore installs (same trick as Immortalizer-style tools).
/// Volume is zero and the buffer is digital silence.
final class KeepAlive {
    static let shared = KeepAlive()
    private var engine: AVAudioEngine?

    func start() {
        guard engine == nil else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            engine.attach(player)
            let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
            engine.connect(player, to: engine.mainMixerNode, format: format)
            engine.mainMixerNode.outputVolume = 0
            let frames: AVAudioFrameCount = 44100
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
            buffer.frameLength = frames // zero-filled = silence
            try engine.start()
            player.scheduleBuffer(buffer, at: nil, options: [.loops], completionHandler: nil)
            player.play()
            self.engine = engine
        } catch {
            // Keep-alive is best-effort; websocket still works foreground.
        }
    }
}
