import SwiftUI

/// Hyperparameter configuration screen (Section 5.2) with per-epoch & total Compute cost preview.
public struct TrainingConfigurationView: View {
    @Environment(GameState.self) private var gameState

    public init() {}

    public var body: some View {
        @Bindable var bindableState = gameState
        let mission = gameState.currentMission
        let unlocked = Set(mission.unlockedHyperparams)
        let allowAll = !mission.isHyperparamLocked && mission.mode == .sandbox

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                modelSummaryBanner

                if allowAll || unlocked.contains(.learningRate) || !mission.isHyperparamLocked {
                    pickerCard(title: "Learning Rate (η)", subtitle: "相對於基準值的大小決定收斂速度與震盪風險") {
                        Picker("Learning Rate", selection: $bindableState.modelConfiguration.learningRate) {
                            ForEach(ModelConfiguration.allowedLearningRates, id: \.self) { lr in
                                Text(formatLR(lr)).tag(lr)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    .disabled(!allowAll && mission.isHyperparamLocked || (!allowAll && !unlocked.contains(.learningRate)))
                }

                if allowAll || unlocked.contains(.epochs) {
                    pickerCard(title: "Epochs", subtitle: "完整走過訓練集的總輪數") {
                        Picker("Epochs", selection: $bindableState.modelConfiguration.epochs) {
                            ForEach(ModelConfiguration.allowedEpochs, id: \.self) { ep in
                                Text("\(ep) Epochs").tag(ep)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                }

                if allowAll || unlocked.contains(.batchSize) {
                    pickerCard(title: "Batch Size", subtitle: "較小 Batch 更新次數多但波動較大") {
                        Picker("Batch Size", selection: $bindableState.modelConfiguration.batchSize) {
                            ForEach(ModelConfiguration.allowedBatchSizes, id: \.self) { bs in
                                Text("\(bs)").tag(bs)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                }

                if allowAll || unlocked.contains(.regularization) {
                    pickerCard(title: "Regularization (λ)", subtitle: "抑制記憶訓練雜訊，但過高可能削弱擬合能力") {
                        Picker("Regularization", selection: $bindableState.modelConfiguration.regularization) {
                            ForEach(ModelConfiguration.allowedRegularizations, id: \.self) { reg in
                                Text(String(format: "%.1f", reg)).tag(reg)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                }

                if allowAll || unlocked.contains(.earlyStopping) {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("開啟 Early Stopping（自動還原最佳 Checkpoint）", isOn: $bindableState.modelConfiguration.earlyStoppingEnabled)
                            .font(.subheadline.bold())
                        if gameState.modelConfiguration.earlyStoppingEnabled {
                            Picker("Patience", selection: $bindableState.modelConfiguration.patience) {
                                ForEach(ModelConfiguration.allowedPatiences, id: \.self) { pat in
                                    Text("\(pat) Epochs").tag(pat)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    .padding(12)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                }

                costEstimationCard

                HStack(spacing: 10) {
                    if !mission.isModelLocked {
                        Button("更換模型") {
                            gameState.navigate(to: .modelSelection)
                        }
                        .buttonStyle(.bordered)
                    } else {
                        Button("返回資料室") {
                            gameState.navigate(to: .dataPreparation)
                        }
                        .buttonStyle(.bordered)
                    }

                    Button {
                        gameState.startTraining()
                    } label: {
                        Label("開始訓練 nailong", systemImage: "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!gameState.canStartTraining)
                }

                if gameState.isTimeExpired {
                    Text("挑戰時間已到，無法開始新的訓練；若持有有效 Checkpoint 可前往驗證並提交。")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if gameState.isModelLockedAfterOfficialSubmission {
                    Text("本次正式測試已鎖定模型與測試資料，若需新訓練請至驗證頁面生成新獨立測試集。")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .padding()
        }
    }

    private var modelSummaryBanner: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("已選模型：\(gameState.modelConfiguration.modelType.displayName)")
                    .font(.subheadline.bold())
                Text("Training 有效樣本：\(gameState.currentDataset.effectiveTrainingSamples.count) 筆")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !gameState.currentMission.isModelLocked {
                Button("切換") {
                    gameState.navigate(to: .modelSelection)
                }
                .font(.caption.bold())
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func pickerCard<Content: View>(title: String, subtitle: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.bold())
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private var costEstimationCard: some View {
        let perEpoch = gameState.estimatedEpochCost
        let total = gameState.estimatedTotalComputeCost
        let enough = gameState.currentMission.isUnlimitedResources || gameState.computeUnits >= total
        return VStack(alignment: .leading, spacing: 6) {
            Label("預估運算成本 (Compute Cost)", systemImage: "cpu")
                .font(.subheadline.bold())
            HStack {
                Text("每 Epoch 消耗：\(perEpoch) CU")
                Spacer()
                Text("完整預估：\(total) CU")
                    .bold()
                    .foregroundStyle(enough ? .teal : .orange)
            }
            .font(.caption.monospacedDigit())

            if !enough {
                Text("提醒：目前剩餘 \(gameState.computeUnits) CU，訓練途中若耗盡將提前中止並保留已完成之 Checkpoint。")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func formatLR(_ lr: Double) -> String {
        lr < 0.001 ? String(format: "%.4f", lr) : (lr < 0.01 ? String(format: "%.3f", lr) : String(format: "%.2f", lr))
    }
}
