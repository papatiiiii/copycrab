import AudioToolbox
import Foundation

/// The crab's little sounds, cut from "Crab.wav" by augdog (freesound.org/s/201228, CC BY 4.0):
/// a tap as the claw grabs, "snip-snip" when the text is copied, a scuttle when there was nothing to read,
/// and (if turned on) faint footsteps while dragging. System sounds play without holding up the app.
@MainActor
enum CrabSounds {
    private static func load(_ name: String) -> SystemSoundID? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else { return nil }
        var id: SystemSoundID = 0
        return AudioServicesCreateSystemSoundID(url as CFURL, &id) == noErr ? id : nil
    }

    private static let snipSound = load("snip")
    private static let grabSound = load("grab")
    private static let stepSound = load("step")
    private static let nothingSound = load("nothing")
    private static var lastStep: TimeInterval = 0

    /// Loads them at launch, so the first snip doesn't wait.
    static func prepare() { _ = (snipSound, grabSound, stepSound, nothingSound) }

    private static func play(_ sound: SystemSoundID?) {
        guard Prefs.playSound, let sound else { return }
        AudioServicesPlaySystemSound(sound)
    }

    static func snip() { play(snipSound) }
    static func grab() { play(grabSound) }
    static func nothing() { play(nothingSound) }

    /// One faint tap per step of the walking crab, at most every 0.12 s so a fast drag never buzzes.
    static func step() {
        guard Prefs.footsteps else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastStep >= 0.12 else { return }
        lastStep = now
        play(stepSound)
    }
}
