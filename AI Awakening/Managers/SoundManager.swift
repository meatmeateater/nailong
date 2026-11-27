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

/// AVFoundation audio & haptic feedback manager (Sections 16 & 17).
/// Throttles frequent events like checkpoint updates so audio never overwhelms the player.
@MainActor
public final class SoundManager {
    public static let shared = SoundManager()

    private var bgmPlayer: AVAudioPlayer?
    private var sfxPlayers: [SoundEffect: AVAudioPlayer] = [:]
    private var lastCheckpointPlayDate: Date = .distantPast
    private let isRunningUnitTests: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    public var bgmVolume: Double = 0.45 {
        didSet {
            bgmPlayer?.volume = Float(min(1.0, max(0.0, bgmVolume)))
        }
    }
    public var sfxEnabled: Bool = true
    public var hapticsEnabled: Bool = true

    private init() {
        guard !isRunningUnitTests else { return }
        configureAudioSessionIfNeeded()
        preloadAudio()
    }

    private func configureAudioSessionIfNeeded() {
        #if os(iOS)
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            // Audio session failure should never crash simulation or tests.
        }
        #endif
    }

    private func preloadAudio() {
        if let bgmURL = resolveSoundURL(named: "bgm_lab") {
            bgmPlayer = try? AVAudioPlayer(contentsOf: bgmURL)
            bgmPlayer?.numberOfLoops = -1
            bgmPlayer?.volume = Float(bgmVolume)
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

    public func startBGM() {
        guard !isRunningUnitTests else { return }
        guard bgmVolume > 0.01 else {
            bgmPlayer?.pause()
            return
        }
        bgmPlayer?.volume = Float(bgmVolume)
        if bgmPlayer?.isPlaying == false {
            bgmPlayer?.play()
        }
    }

    public func stopBGM() {
        bgmPlayer?.stop()
    }

    public func play(_ effect: SoundEffect) {
        guard !isRunningUnitTests else { return }
        if effect == .checkpoint {
            let now = Date()
            // Avoid playing checkpoint sound on every single epoch
            guard now.timeIntervalSince(lastCheckpointPlayDate) >= 1.2 else { return }
            lastCheckpointPlayDate = now
        }

        if sfxEnabled, let player = sfxPlayers[effect] {
            player.currentTime = 0
            player.play()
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
