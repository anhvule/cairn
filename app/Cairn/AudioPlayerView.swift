import AVFAudio
import Observation
import SwiftUI

/// The playing of one voice note's audio.
@MainActor
@Observable
final class Playback {
    private(set) var isPlaying = false
    private(set) var position: TimeInterval = 0
    private(set) var duration: TimeInterval?
    private(set) var failure: String?

    @ObservationIgnored private var player: AVAudioPlayer?

    func load(_ url: URL) {
        guard player == nil else { return }
        player = try? AVAudioPlayer(contentsOf: url)
        duration = player?.duration
    }

    func play(_ url: URL) {
        load(url)
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            failure = "Couldn't play this recording: \(error.localizedDescription)"
            return
        }
        guard player?.play() == true else {
            failure = "Couldn't play this recording."
            release()
            return
        }
        failure = nil
        isPlaying = true
        // Not a view's task: the player carries on while its row is scrolled away.
        Task { await follow() }
    }

    func pause() {
        guard isPlaying else { return }
        player?.pause()
        isPlaying = false
        release()
    }

    /// Follows the player until it stops, by itself at the end or because
    /// something else needed the speaker.
    private func follow() async {
        while isPlaying {
            position = player?.currentTime ?? 0
            if player?.isPlaying != true {
                isPlaying = false
                release()
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    /// Lets other apps' audio carry on.
    private func release() {
        try? AVAudioSession.sharedInstance()
            .setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// Plays a voice note's original audio.
struct AudioPlayerView: View {
    let playback: Playback
    let url: URL

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // Side by side, the largest text would break "Play" across two lines.
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        layout {
            Button(
                playback.isPlaying ? "Pause" : "Play",
                systemImage: playback.isPlaying ? "pause.fill" : "play.fill"
            ) {
                playback.isPlaying ? playback.pause() : playback.play(url)
            }
            .accessibilityIdentifier("play-button")
            if !textSize.isAccessibilitySize { Spacer() }
            if let duration = playback.duration {
                Text("\(time(playback.position)) / \(time(duration))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Color.readableSecondary)
                    .accessibilityIdentifier("playback-time")
            }
        }
        .task { playback.load(url) }
        if let failure = playback.failure {
            Text(failure)
                .font(.footnote)
                .foregroundStyle(Color.readableError)
        }
    }

    private func time(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }
}
