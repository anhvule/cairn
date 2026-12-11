import AVFAudio
import SwiftUI

/// Plays a voice note's original audio.
struct AudioPlayerView: View {
    let url: URL

    @State private var player: AVAudioPlayer?
    @State private var isPlaying = false
    @State private var position: TimeInterval = 0
    @State private var failure: String?

    var body: some View {
        HStack {
            Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill") {
                isPlaying ? pause() : play()
            }
            .accessibilityIdentifier("play-button")
            Spacer()
            if let player {
                Text("\(time(position)) / \(time(player.duration))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("playback-time")
            }
        }
        .task {
            player = try? AVAudioPlayer(contentsOf: url)
        }
        // The player stops by itself at the end, or when something else needs the speaker.
        .task(id: isPlaying) {
            while isPlaying, !Task.isCancelled {
                position = player?.currentTime ?? 0
                if player?.isPlaying != true { isPlaying = false }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        .onDisappear(perform: pause)
        if let failure {
            Text(failure)
                .font(.footnote)
                .foregroundStyle(.red)
        }
    }

    private func play() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
            let player = try player ?? AVAudioPlayer(contentsOf: url)
            self.player = player
            guard player.play() else {
                failure = "Couldn't play this recording."
                return
            }
            failure = nil
            isPlaying = true
        } catch {
            failure = "Couldn't play this recording: \(error.localizedDescription)"
        }
    }

    private func pause() {
        player?.pause()
        isPlaying = false
    }

    private func time(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }
}
