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
                if mission.id == "ch0" {
                    chapter0CoachBanner
                }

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

                if mission.id == "ch0" || mission.id == "ch3" {
                    liveParameterInteractionCard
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

    @ViewBuilder
    private var chapter0CoachBanner: some View {
        let expCount = gameState.sessionExperiments.count
        let lastValAcc = gameState.sessionExperiments.last?.restoredCheckpoint.validationMetrics.accuracy ?? 0.0
        if expCount == 0 {
            GuidedCoachBanner(
                stepTag: "新手導覽 3/5・第 1 次實驗",
                title: "故意先用「超慢預設參數」體驗一次",
                bullets: [
                    "這關免費開放了最關鍵的三個旋鈕：Learning Rate（每步幅度）、Epochs（訓練輪數）與 Batch Size（每批樣本數）。",
                    "我們故意把起點設為很慢的 LR = 0.001、Epochs = 5：先不用改它，直接跑一次看看 nailong 為什麼學不動！"
                ],
                actionHint: "保持目前預設參數，直接點擊下方「開始訓練 nailong」建立第 1 組對照基準。",
                tint: .teal
            )
        } else if lastValAcc < 0.85 {
            GuidedCoachBanner(
                stepTag: "新手導覽 3/5・第 2 次對照",
                title: "現在調高參數，體驗正確設定的威力！",
                bullets: [
                    "剛才 LR 太小 + Epochs 太少，所以 nailong 還沒走完就停下來了。",
                    "試著把 Learning Rate 調成 0.03（基準推薦值）、Epochs 調成 20，再觀察下方的「參數即時連動解析」卡片變化！"
                ],
                actionHint: "調高 LR 至 0.03、Epochs 至 20 後，點擊「開始訓練 nailong」進行第 2 組對照實驗。",
                tint: .orange
            )
        } else {
            GuidedCoachBanner(
                stepTag: "新手導覽 3/5・進階探索",
                title: "自由對照任意參數組合",
                bullets: [
                    "你也可以把 LR 拉到 0.3 或 1.0 免費體會「步幅太大來回震盪」，或把 Batch Size 從 64 改到 8 觀察預估 Compute Units 如何跳升！"
                ],
                actionHint: "選定你想測試的參數組合後，點擊「開始訓練 nailong」。",
                tint: .indigo
            )
        }
    }

    private var liveParameterInteractionCard: some View {
        let cfg = gameState.modelConfiguration
        let refLR = cfg.modelType.baseLearningRate
        let ratio = cfg.learningRate / max(1e-9, refLR)
        let trainN = max(1, gameState.currentDataset.effectiveTrainingSamples.count)
        let updatesPerEpoch = Int(ceil(Double(trainN) / Double(max(1, cfg.batchSize))))

        let lrEpochsHint: String = {
            if ratio < 0.2 {
                if cfg.epochs <= 10 {
                    return "LR (\(formatLR(cfg.learningRate))) 遠小於基準值 \(formatLR(refLR))，又只跑 \(cfg.epochs) 輪：總推進距離太短，Loss 幾乎降不動、會明顯 Underfitting。"
                }
                return "LR (\(formatLR(cfg.learningRate))) 偏小、每步走很慢，必須靠較多 Epochs (\(cfg.epochs)) 慢慢彌補，整體速度較拖沓。"
            } else if ratio >= 3.0 {
                return "LR (\(formatLR(cfg.learningRate))) 遠高於基準值 \(formatLR(refLR))（\(String(format: "%.1fx", ratio))）：步幅過大容易跨過最佳線性邊界，訓練曲線會劇烈震盪甚至提前發散！"
            } else {
                if cfg.epochs < 10 {
                    return "LR (\(formatLR(cfg.learningRate))) 接近基準值很合適，但 \(cfg.epochs) Epochs 輪數較短，建議設 10–20 Epochs 讓邊界充分對齊。"
                }
                return "LR (\(formatLR(cfg.learningRate))) 與 \(cfg.epochs) Epochs 搭配良好：步幅穩健且輪數充足，能平滑收斂到高準確率。"
            }
        }()

        let batchHint: String = {
            if cfg.batchSize <= 8 {
                return "Batch = \(cfg.batchSize)：每輪要更新 \(updatesPerEpoch) 次，推進細緻但單批雜訊波動較大，每輪 CU 成本也最高（\(gameState.estimatedEpochCost) CU/Epoch）。"
            } else if cfg.batchSize >= 32 {
                return "Batch = \(cfg.batchSize)：每輪只更新 \(updatesPerEpoch) 次，曲線平穩又最省算力（\(gameState.estimatedEpochCost) CU/Epoch），但單輪推進較少、常需更多 Epochs。"
            }
            return "Batch = \(cfg.batchSize)：每輪執行 \(updatesPerEpoch) 次更新（\(gameState.estimatedEpochCost) CU/Epoch），兼具穩定性與更新效率。"
        }()

        return VStack(alignment: .leading, spacing: 6) {
            Label("參數如何互相影響（即時連動解析）", systemImage: "slider.horizontal.below.rectangle")
                .font(.subheadline.bold())
                .foregroundStyle(.indigo)
            Text("• LR × Epochs：\(lrEpochsHint)")
                .font(.caption)
                .foregroundStyle(.primary)
            Text("• Batch Size × 算力／波動：\(batchHint)")
                .font(.caption)
                .foregroundStyle(.primary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.indigo.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
    }
}
