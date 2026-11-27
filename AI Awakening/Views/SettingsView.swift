import SwiftUI

/// User settings backed by `@AppStorage` (Sections 15.4 & 17).
public struct SettingsView: View {
    @Environment(GameState.self) private var gameState
    @Environment(\.dismiss) private var dismiss

    @AppStorage("bgmVolume") private var bgmVolume: Double = 0.45
    @AppStorage("sfxEnabled") private var sfxEnabled: Bool = true
    @AppStorage("hapticsEnabled") private var hapticsEnabled: Bool = true
    @AppStorage("defaultTrainingSpeed") private var defaultSpeedRaw: Int = TrainingSpeed.x1.rawValue
    @AppStorage("preferredDifficulty") private var difficultyRaw: String = Difficulty.standard.rawValue

    @State private var showResetAlert = false

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                Section("音效與觸覺回饋") {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("背景音樂音量")
                            Spacer()
                            Text("\(Int((bgmVolume * 100).rounded()))%")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $bgmVolume, in: 0.0...1.0, step: 0.05)
                    }

                    Toggle("遊戲音效 (SFX)", isOn: $sfxEnabled)
                    Toggle("震動回饋 (Haptics)", isOn: $hapticsEnabled)
                }

                Section("模擬偏好設定") {
                    Picker("預設訓練播放速度", selection: $defaultSpeedRaw) {
                        ForEach(TrainingSpeed.allCases, id: \.rawValue) { sp in
                            Text(sp.label).tag(sp.rawValue)
                        }
                    }

                    Picker("挑戰與排行榜難度", selection: $difficultyRaw) {
                        ForEach(Difficulty.allCases, id: \.rawValue) { diff in
                            Text(diff.displayName).tag(diff.rawValue)
                        }
                    }
                }

                Section("資料管理") {
                    Button("重置所有本地紀錄與成就", role: .destructive) {
                        showResetAlert = true
                    }
                }

                Section("關於 AI Awakening") {
                    LabeledContent("AI System", value: "nailong")
                    LabeledContent("Simulation Engine", value: "v\(EngineConstants.engineVersion)")
                    Text(EngineConstants.simulatorNotice)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        syncSettings()
                        dismiss()
                    }
                }
            }
            .onChange(of: bgmVolume) { _, _ in syncSettings() }
            .onChange(of: sfxEnabled) { _, _ in syncSettings() }
            .onChange(of: hapticsEnabled) { _, _ in syncSettings() }
            .onChange(of: defaultSpeedRaw) { _, _ in syncSettings() }
            .onChange(of: difficultyRaw) { _, _ in syncSettings() }
            .alert("確定重置所有進度？", isPresented: $showResetAlert) {
                Button("取消", role: .cancel) {}
                Button("重置", role: .destructive) {
                    gameState.resetAllSavedData()
                }
            } message: {
                Text("此動作將清除關卡進度、實驗紀錄、排行榜與成就，無法復原。")
            }
        }
    }

    private func syncSettings() {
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
}
