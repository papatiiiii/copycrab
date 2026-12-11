import AVFoundation

/// The crab's little sounds, all CC0 from freesound.org (no credit required): a tap as the claw grabs
/// and a scuttle when there was nothing to read, from "Crab - Legs" by Vrymaa (freesound.org/s/770031),
/// and a real scissor snip as you let go, from "Scissors 2" by R&B Sound Bites (freesound.org/s/795697).
///
/// They play through an audio engine that is started as the crab appears and kept running until a few
/// seconds after the capture, so each sound starts the moment it's asked for. (Starting audio from cold
/// can take half a second or more, which made the snip arrive after the notice.) The sounds follow the
/// Mac's normal volume. Everything audio happens on its own queue, so the crab and the notice never wait.
@MainActor
enum CrabSounds {
    private final class Player: @unchecked Sendable {   // only touched on `queue`
        let engine = AVAudioEngine()
        var nodes: [String: (AVAudioPlayerNode, AVAudioPCMBuffer)] = [:]
        var stopWork: DispatchWorkItem?

        init(names: [String]) {
            for name in names {
                guard let url = Bundle.main.url(forResource: name, withExtension: "wav"),
                      let file = try? AVAudioFile(forReading: url),
                      let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                      (try? file.read(into: buffer)) != nil else { continue }
                let node = AVAudioPlayerNode()
                engine.attach(node)
                engine.connect(node, to: engine.mainMixerNode, format: buffer.format)
                nodes[name] = (node, buffer)
            }
            engine.prepare()
        }

        func start() {
            stopWork?.cancel(); stopWork = nil
            startEngine()
        }

        /// Plays through the Mac's sound-effects output (System Settings → Sound → "Play sound effects
        /// through"), like macOS's own interface sounds. By default that's the selected output, but it can
        /// be kept on the built-in speakers while music goes to a Bluetooth or AirPlay speaker,
        /// whose delay (0.2 s to 2 s) would make the snip arrive after the notice.
        private func startEngine() {
            guard !engine.isRunning else { return }
            if var device = Self.soundEffectsDevice(), let unit = engine.outputNode.audioUnit {
                AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                     &device, UInt32(MemoryLayout<AudioDeviceID>.size))
            }
            try? engine.start()
        }

        private static func soundEffectsDevice() -> AudioDeviceID? {
            var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
                                                     mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
            var device = AudioDeviceID(0)
            var size = UInt32(MemoryLayout<AudioDeviceID>.size)
            let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
            return status == noErr && device != 0 ? device : nil
        }

        func play(_ name: String, asked: Date) {
            guard let (node, buffer) = nodes[name] else { return }
            let wasRunning = engine.isRunning
            startEngine()   // (keeps any planned rest)
            node.scheduleBuffer(buffer, at: nil, options: .interrupts)
            if !node.isPlaying { node.play() }
            Timing.note("sound \(name) started (engine was \(wasRunning ? "running" : "off"))", since: asked)
        }

        /// Lets the audio device rest again a little while after the capture.
        func rest(after seconds: Double, on queue: DispatchQueue) {
            stopWork?.cancel()
            let work = DispatchWorkItem { [self] in
                nodes.values.forEach { $0.0.stop() }
                engine.stop()
            }
            stopWork = work
            queue.asyncAfter(deadline: .now() + seconds, execute: work)
        }
    }

    private static let queue = DispatchQueue(label: "app.copycrab.sounds", qos: .userInteractive)
    private static let player = Player(names: ["grab", "snip", "nothing"])

    /// Loads the sounds at launch.
    static func prepare() { _ = player }

    /// As the crab appears: start the audio so the first tap is on time.
    static func wake() {
        guard Prefs.playSound else { return }
        let player = player, asked = Date.now
        queue.async { player.start(); Timing.note("audio engine ready", since: asked) }
    }

    /// Once the capture is over (the "nothing found" scuttle may still be to come).
    static func rest() {
        let player = player, queue = queue
        queue.async { player.rest(after: 4, on: queue) }
    }

    private static func play(_ name: String) {
        guard Prefs.playSound else { return }
        let player = player, asked = Date.now
        queue.async { player.play(name, asked: asked) }
    }

    static func grab() { play("grab") }
    static func snip() { play("snip") }
    static func nothing() { play("nothing") }
}
