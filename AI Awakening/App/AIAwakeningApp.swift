import SwiftUI

/// Application entry point holding the `@State` `GameState` instance, injecting it via
/// `.environment(gameState)`, syncing `@AppStorage`, and cancelling tasks on backgrounding (Section 15.2).
@main
public struct AIAwakeningApp: App {
    @State private var gameState = GameState()
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("bgmVolume") private var bgmVolume: Double = 0.45
    @AppStorage("sfxEnabled") private var sfxEnabled: Bool = true
    @AppStorage("hapticsEnabled") private var hapticsEnabled: Bool = true
    @AppStorage("defaultTrainingSpeed") private var defaultSpeedRaw: Int = TrainingSpeed.x1.rawValue
    @AppStorage("preferredDifficulty") private var difficultyRaw: String = Difficulty.standard.rawValue

    public init() {}

    public var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(gameState)
                .onAppear {
                    let speed = TrainingSpeed(rawValue: defaultSpeedRaw) ?? .x1
                    let diff = Difficulty(rawValue: difficultyRaw) ?? .standard
                    gameState.applySettings(GameSettings(
                        bgmVolume: bgmVolume,
                        sfxEnabled: sfxEnabled,
                        hapticsEnabled: hapticsEnabled,
                        defaultTrainingSpeed: speed,
                        difficulty: diff
                    ))
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .background {
                        if gameState.isTrainingActive && !gameState.isTrainingPaused {
                            gameState.pauseTraining()
                        }
                        SoundManager.shared.stopBGM()
                    } else if newPhase == .active && gameState.isInGameFlow {
                        SoundManager.shared.startBGM()
                    }
                }
        }
    }
}
