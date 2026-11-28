import SwiftUI

/// Live Training Simulation view supporting Epoch 0 untrained preview,
/// Pause/Resume, Stop Early, Cancel, and 1x/2x/4x speed controls (Sections 10.4, 15.3, 16).
public struct TrainingView: View {
    @Environment(GameState.self) private var gameState

    public init() {}

    public var body: some View {
        let latest = gameState.trainingSnapshots.last
        let currentEpoch = latest?.epoch ?? 0
        let totalEpochs = gameState.modelConfiguration.epochs
        let isUntrainedPreview = !gameState.isTrainingActive && gameState.trainingSnapshots.count <= 1

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                NailongStatusView(
                    mood: gameState.currentNailongMood,
                    subtitleOverride: isUntrainedPreview
                        ? "目前為 Epoch 0 未訓練狀態，請觀察初始隨機預測邊界後啟動訓練。"
                        : "Epoch \(currentEpoch) / \(totalEpochs) • \(gameState.modelConfiguration.modelType.shortName)",
                    compact: true
                )

                if gameState.currentMission.id == "ch0" {
                    GuidedCoachBanner(
                        stepTag: "新手導覽 4/5",
                        title: isUntrainedPreview ? "先看看 Epoch 0：完全還沒學過的樣子" : "讀懂 Loss、Accuracy 與即時決策邊界",
                        bullets: [
                            "Epoch 0 是完全還沒訓練的狀態：直線幾乎隨機亂放，Loss 高、Accuracy 接近亂猜（~50%）。",
                            "Loss 衡量「預測機率錯得有多離譜」（越低越好）；Accuracy 是「分對類別的比例」（越高越好）。",
                            "右上角可切換 4x 加速，觀察每次更新如何把直線往正確分界推進。"
                        ],
                        actionHint: isUntrainedPreview ? "看清 Epoch 0 的線與分數後，按下「啟動模型訓練 (Start Training)」。" : nil,
                        tint: .blue
                    )
                }

                // Progress & Speed Controls
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("訓練進度：Epoch \(currentEpoch) / \(totalEpochs)")
                            .font(.subheadline.bold().monospacedDigit())
                        Spacer()
                        Picker("速度", selection: Binding(
                            get: { gameState.trainingSpeed },
                            set: { gameState.setTrainingSpeed($0) }
                        )) {
                            ForEach(TrainingSpeed.allCases, id: \.self) { sp in
                                Text(sp.label).tag(sp)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 150)
                    }

                    ProgressView(value: Double(currentEpoch), total: Double(max(1, totalEpochs)))
                        .tint(gameState.trainingState?.isUnstable == true ? .orange : .teal)

                    if let state = gameState.trainingState {
                        HStack(spacing: 12) {
                            Text(String(format: "學習進度 q: %.2f", state.q))
                            Text(String(format: "記憶強度 m: %.2f", state.m))
                            Text(String(format: "不穩定度 u: %.2f", state.instability))
                        }
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))

                // Control Buttons
                if isUntrainedPreview {
                    Button {
                        gameState.startTraining()
                    } label: {
                        Label("啟動模型訓練 (Start Training)", systemImage: "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    HStack(spacing: 10) {
                        Button {
                            if gameState.isTrainingPaused {
                                gameState.resumeTraining()
                            } else {
                                gameState.pauseTraining()
                            }
                        } label: {
                            Label(gameState.isTrainingPaused ? "繼續" : "暫停", systemImage: gameState.isTrainingPaused ? "play.fill" : "pause.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(gameState.isTrainingPaused ? .teal : .orange)
                        .disabled(gameState.isTrainingPaused && gameState.isTimeExpired)

                        Button {
                            gameState.stopTrainingEarly()
                        } label: {
                            Label("提前停止評估", systemImage: "stop.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        Button(role: .destructive) {
                            gameState.cancelTraining()
                        } label: {
                            Text("取消")
                        }
                        .buttonStyle(.bordered)
                    }
                }

                // Live Metrics Row
                if let snap = latest {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        MetricCardView(title: "Training Loss", valueText: String(format: "%.3f", snap.trainingLoss), tint: .blue)
                        MetricCardView(title: "Validation Loss", valueText: String(format: "%.3f", snap.validationLoss), tint: .orange)
                        MetricCardView.percentage(title: "Train Accuracy", value: snap.trainingAccuracy, tint: .blue)
                        MetricCardView.percentage(title: "Val Accuracy", value: snap.validationAccuracy, tint: .teal)
                    }
                }

                // Live Decision Boundary
                DecisionBoundaryView(
                    grid: gameState.currentCheckpoint?.decisionBoundary,
                    threshold: gameState.modelConfiguration.classificationThreshold,
                    samples: gameState.currentDataset.samples,
                    showTestSamples: false,
                    title: "即時決策邊界 (Epoch \(currentEpoch))"
                )
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))

                // Live Loss Curve
                LossChartView(
                    snapshots: gameState.trainingSnapshots,
                    bestEpoch: gameState.bestCheckpoint?.epoch
                )
            }
            .padding()
        }
    }
}
