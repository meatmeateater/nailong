import Foundation
import AVFoundation
#if canImport(UIKit)
import UIKit
#endif

public enum SoundEffect: String, CaseIterable, Sendable {
    case dataDone = "sfx_data_done"
    case trainStart = "sfx_train_start"
    case trainStop = "sfx_train_stop"
    case checkpoint = "sfx_checkpoint"
    case warning = "sfx_warning"
    case missionClear = "sfx_mission_clear"
    case missionFail = "sfx_mission_fail"
}

/// Serial background audio backend isolating all `AVAudioSession` and `AVAudioPlayer`
/// work off the main thread while maintaining FIFO ordering across init, volume, and playback.
private final class AudioPlaybackBackend: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.nailong.audio", qos: .userInitiated)
    private var isPrepared = false
    private var wantsBGMPlaying = false
    private var currentBGMVolume: Float = 0.45
    private var bgmPlayer: AVAudioPlayer?
    private var sfxPlayers: [SoundEffect: AVAudioPlayer] = [:]

    func prepareAsync(initialVolume: Float) {
        let clamped = Self.clampVolume(initialVolume)
        queue.async { [self] in
            currentBGMVolume = clamped
            ensurePreparedOnQueue()
        }
    }

    func setBGMVolume(_ volume: Float) {
        let clamped = Self.clampVolume(volume)
        queue.async { [self] in
            currentBGMVolume = clamped
            guard let player = bgmPlayer else { return }
            player.volume = clamped
            if clamped <= 0.01 {
                player.pause()
            } else if wantsBGMPlaying && !player.isPlaying {
                player.play()
            }
        }
    }

    func startBGM(volume: Float) {
        let clamped = Self.clampVolume(volume)
        queue.async { [self] in
            wantsBGMPlaying = true
            currentBGMVolume = clamped
            ensurePreparedOnQueue()
            if clamped <= 0.01 {
                bgmPlayer?.pause()
                return
            }
            bgmPlayer?.volume = clamped
            if bgmPlayer?.isPlaying == false {
                bgmPlayer?.play()
            }
        }
    }

    func stopBGM() {
        queue.async { [self] in
            wantsBGMPlaying = false
            bgmPlayer?.stop()
        }
    }

    func playSFX(_ effect: SoundEffect) {
        queue.async { [self] in
            ensurePreparedOnQueue()
            if let player = sfxPlayers[effect] {
                player.currentTime = 0
                player.play()
            }
        }
    }

    private func ensurePreparedOnQueue() {
        guard !isPrepared else { return }
        isPrepared = true

        configureAudioSessionOnQueue()
        preloadAudioOnQueue()

        if wantsBGMPlaying && currentBGMVolume > 0.01, bgmPlayer?.isPlaying == false {
            bgmPlayer?.play()
        }
    }

    private func configureAudioSessionOnQueue() {
        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            // Audio session failure should never crash simulation or tests.
        }
        #endif
    }

    private func preloadAudioOnQueue() {
        if let bgmURL = resolveSoundURL(named: "bgm_lab") {
            bgmPlayer = try? AVAudioPlayer(contentsOf: bgmURL)
            bgmPlayer?.numberOfLoops = -1
            bgmPlayer?.volume = currentBGMVolume
            bgmPlayer?.prepareToPlay()
        }

        for effect in SoundEffect.allCases {
            if let url = resolveSoundURL(named: effect.rawValue),
               let player = try? AVAudioPlayer(contentsOf: url) {
                player.prepareToPlay()
                sfxPlayers[effect] = player
            }
        }
    }

    private func resolveSoundURL(named name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "Sounds")
            ?? Bundle.main.url(forResource: name, withExtension: "wav")
    }

    private static func clampVolume(_ volume: Float) -> Float {
        min(1.0, max(0.0, volume))
    }
}

/// AVFoundation audio & haptic feedback manager (Sections 16 & 17).
/// Throttles frequent events like checkpoint updates so audio never overwhelms the player,
/// keeping UIKit haptics on `@MainActor` while offloading AVFoundation onto `AudioPlaybackBackend`.
@MainActor
public final class SoundManager {
    public static let shared = SoundManager()

    private let backend = AudioPlaybackBackend()
    private var lastCheckpointPlayDate: Date = .distantPast
    private let isRunningUnitTests: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    public var bgmVolume: Double = 0.45 {
        didSet {
            guard !isRunningUnitTests else { return }
            backend.setBGMVolume(Float(bgmVolume))
        }
    }
    public var sfxEnabled: Bool = true
    public var hapticsEnabled: Bool = true

    private init() {
        guard !isRunningUnitTests else { return }
        backend.prepareAsync(initialVolume: Float(bgmVolume))
    }

    public func startBGM() {
        guard !isRunningUnitTests else { return }
        backend.startBGM(volume: Float(bgmVolume))
    }

    public func stopBGM() {
        guard !isRunningUnitTests else { return }
        backend.stopBGM()
    }

    public func play(_ effect: SoundEffect) {
        guard !isRunningUnitTests else { return }
        if effect == .checkpoint {
            let now = Date()
            // Avoid playing checkpoint sound on every single epoch
            guard now.timeIntervalSince(lastCheckpointPlayDate) >= 1.2 else { return }
            lastCheckpointPlayDate = now
        }

        if sfxEnabled {
            backend.playSFX(effect)
        }

        if hapticsEnabled {
            triggerHaptic(for: effect)
        }
    }

    public func triggerSelectionHaptic() {
        guard !isRunningUnitTests, hapticsEnabled else { return }
        #if os(iOS)
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
        #endif
    }

    private func triggerHaptic(for effect: SoundEffect) {
        #if os(iOS)
        switch effect {
        case .missionClear:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .missionFail, .warning:
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .dataDone, .trainStart, .trainStop, .checkpoint:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        #endif
    }
}
