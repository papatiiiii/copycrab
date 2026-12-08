import AVFoundation

/// The crab's little sounds, all CC0 from freesound.org (no credit required): a tap as the claw grabs
/// and a scuttle when there was nothing to read, from "Crab - Legs" by Vrymaa (freesound.org/s/770031),
/// and a real scissor snip when the text is copied, from "Scissors 2" by R&B Sound Bites (freesound.org/s/795697)
/// and a scuttle when there was nothing to read.
/// Players are loaded at launch and follow the Mac's normal volume (system "alert" sounds were too quiet).
/// They start on their own queue: starting audio can take 30 ms (0.5 s when the audio device wakes up),
/// and the crab and the notice shouldn't wait for that.
@MainActor
enum CrabSounds {
    private static let queue = DispatchQueue(label: "app.snipsnip.sounds", qos: .userInteractive)

    /// A few players per sound, so quick repeats can overlap instead of cutting each other off.
    /// Only touched on `queue`.
    private final class Sound: @unchecked Sendable {
        private var players: [AVAudioPlayer] = []
        private var next = 0
        init(_ name: String, voices: Int = 1) {
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else { return }
            players = (0..<voices).compactMap { _ in try? AVAudioPlayer(contentsOf: url) }
            players.forEach { $0.prepareToPlay() }
        }
        /// Plays silently, so the audio device is awake before the first real tap.
        func warmUp() {
            guard let player = players.first else { return }
            player.volume = 0
            player.play()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [player] in
                CrabSounds.queue.async { player.stop(); player.volume = 1 }
            }
        }

        func play() {
            guard !players.isEmpty else { return }
            let player = players[next]
            next = (next + 1) % players.count
            player.currentTime = 0
            player.play()
        }
    }

    private static let snipSound = Sound("snip")   // created on the main actor, then only played on `queue`
    private static let grabSound = Sound("grab")
    private static let nothingSound = Sound("nothing")
    /// Its own player, only ever played silently, so a real tap is never muted by the warm-up.
    private static let warmer = Sound("grab")

    /// Loads them at launch, so the first snip doesn't wait.
    static func prepare() {
        let all = [snipSound, grabSound, nothingSound, warmer]
        queue.async { _ = all }
    }

    private static func play(_ sound: Sound) {
        guard Prefs.playSound else { return }
        queue.async { sound.play() }
    }

    /// Called as the crab appears: wakes the audio device so the grab tap isn't late.
    static func wake() {
        guard Prefs.playSound else { return }
        let sound = warmer
        queue.async { sound.warmUp() }
    }

    static func snip() { play(snipSound) }
    static func grab() { play(grabSound) }
    static func nothing() { play(nothingSound) }
}
