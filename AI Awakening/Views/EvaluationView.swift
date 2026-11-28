import SwiftUI

/// Handles post-training phases cleanly:
/// `validation` (Threshold tuning + metrics), `diagnosis` (blind player check + causal evidence),
/// `finalTesting` (locked Test Dataset submission), and `deployment` (post-deploy Distribution Shift).
public struct EvaluationView: View {
    @Environment(GameState.self) private var gameState
    @State private var showSubmitTestConfirm = false

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch gameState.currentPhase {
                case .validation:
                    validationBody
                case .diagnosis:
                    diagnosisBody
                case .finalTesting:
                    finalTestingBody
                case .deployment:
                    deploymentBody
                default:
                    validationBody
                }
            }
            .padding()
        }
        .alert("提交獨立 Test Dataset 評估？", isPresented: $showSubmitTestConfirm) {
            Button("取消", role: .cancel) {}
            Button("確定提交測試") {
                gameState.submitForFinalTesting()
            }
        } message: {
            Text("提交後將使用目前選定的 Checkpoint 對獨立 Test Dataset 進行一次性測試，並鎖定模型、Threshold 與資料集版本。")
        }
    }

    // MARK: - 1. Validation Phase

    @ViewBuilder
    private var validationBody: some View {
        @Bindable var bindableState = gameState

        if let cp = gameState.activeEvaluationCheckpoint {
            let val = cp.validationMetrics
            let train = cp.trainingMetrics
            let gap = EvaluationEngine.generalizationGap(training: train, validation: val)
            let matchedDataset = gameState.datasetMatched(to: cp)
            let isStale = gameState.isActiveCheckpointStaleForCurrentDataset

            NailongStatusView(
                mood: gameState.currentNailongMood,
                subtitleOverride: "Checkpoint E\(cp.epoch) • Dataset v\(cp.datasetVersion) • 實際消耗 \(gameState.lastRunActualComputeUnitsUsed) CU",
                compact: true
            )

            // Checkpoint Roles Summary (P1-7)
            checkpointRolesSummaryCard

            if gameState.currentMission.id == "ch0" {
                chapter0ValidationCoach(valAccuracy: val.accuracy ?? 0.0)
            }

            if isStale && !gameState.isTimeExpired {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    Text("注意：此 Checkpoint 訓練於 Dataset v\(cp.datasetVersion)，但目前資料集已變更為 v\(gameState.currentDataset.version)。請重新訓練後再正式提交。")
                        .font(.caption)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }

            if gameState.isPracticeEvaluation {
                VStack(alignment: .leading, spacing: 8) {
                    Label("非正式練習狀態：原 Test Dataset 已於先前測試曝光", systemImage: "info.circle.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.orange)
                    if !gameState.isTimeExpired {
                        Button("生成全新獨立 Test Dataset（恢復正式評分資格）") {
                            gameState.prepareFreshIndependentTestSetForNewOfficialAttempt()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }

            // Restored vs Best vs Last Executed Checkpoint Picker
            Picker("Checkpoint", selection: $bindableState.selectedEvaluationCheckpointKind) {
                ForEach(GameState.EvaluationCheckpointChoice.allCases, id: \.self) { choice in
                    Text(choice.rawValue).tag(choice)
                }
            }
            .pickerStyle(.segmented)

            // Classification Threshold Slider (Section 8.4 & P1-6: syncs Train & Val without touching Loss or Compute)
            if gameState.effectiveMission.unlockedHyperparams.contains(.threshold) || gameState.currentMission.mode == .sandbox {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Classification Threshold（Validation 專用）")
                            .font(.subheadline.bold())
                        Spacer()
                        Text(String(format: "%.2f", gameState.modelConfiguration.classificationThreshold))
                            .font(.subheadline.bold().monospacedDigit())
                            .foregroundStyle(.teal)
                    }
                    Slider(
                        value: Binding(
                            get: { gameState.modelConfiguration.classificationThreshold },
                            set: { gameState.updateClassificationThreshold($0) }
                        ),
                        in: ModelConfiguration.thresholdRange,
                        step: 0.05
                    )
                    .disabled(gameState.isThresholdLockedToValidationOnly)
                    Text("調整 Threshold 會同步更新 Training 與 Validation 的 Confusion Matrix、Accuracy、Precision、Recall 與 F1-score，不改變 BCE Loss、模型參數或消耗算力。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            }

            // Validation & Training Sync Metrics Grid
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                MetricCardView(title: "Validation Loss", valueText: String(format: "%.3f", val.loss), tint: .orange)
                MetricCardView.percentage(title: "Val Accuracy", value: val.accuracy, tint: .teal)
                MetricCardView.percentage(title: "Val Precision", value: val.precision, naReason: val.precisionNAReason, tint: .blue)
                MetricCardView.percentage(title: "Val Recall", value: val.recall, naReason: val.recallNAReason, tint: .purple)
                MetricCardView.percentage(title: "Val F1-score", value: val.f1Score, naReason: val.f1NAReason, tint: .green)
                MetricCardView(
                    title: "Gen Gap (Train-Val)",
                    valueText: String(format: "%+.1f%%", gap.accuracyGap * 100),
                    tint: gap.accuracyGap > 0.12 ? .orange : .primary
                )
            }

            // Training Metrics Sync Strip (P1-6)
            HStack(spacing: 8) {
                MetricCardView(title: "Train Loss", valueText: String(format: "%.3f", train.loss), tint: .secondary)
                MetricCardView.percentage(title: "Train Acc", value: train.accuracy, tint: .blue)
                MetricCardView.percentage(title: "Train Recall", value: train.recall, naReason: train.recallNAReason, tint: .teal)
            }

            ConfusionMatrixView(matrix: val.confusionMatrix, title: "Validation Confusion Matrix")

            DecisionBoundaryView(
                grid: cp.decisionBoundary,
                threshold: cp.threshold,
                samples: matchedDataset.samples,
                showTestSamples: false,
                title: "決策邊界與 Validation 樣本 (Dataset v\(cp.datasetVersion))"
            )
            .padding(12)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))

            LossChartView(snapshots: gameState.trainingSnapshots, bestEpoch: gameState.bestCheckpoint?.epoch)

            requirementsChecklistCard

            // Iterative Actions (Section 3.1)
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        gameState.navigate(to: .diagnosis)
                    } label: {
                        Label("模型診斷", systemImage: "stethoscope")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.purple)

                    Button {
                        showSubmitTestConfirm = true
                    } label: {
                        Label("提交最終測試", systemImage: "checkmark.shield.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
                    .disabled(isStale && !gameState.isTimeExpired)
                }

                HStack(spacing: 8) {
                    Button("資料處理室") {
                        gameState.navigate(to: .dataPreparation)
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)

                    if !gameState.currentMission.isModelLocked {
                        Button("更換模型") {
                            gameState.navigate(to: .modelSelection)
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                        .disabled(gameState.isTimeExpired || gameState.isModelLockedAfterOfficialSubmission)
                    }

                    Button("調整超參數") {
                        gameState.navigate(to: .configuration)
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                    .disabled(gameState.isTimeExpired || gameState.isModelLockedAfterOfficialSubmission)
                }

                Button {
                    gameState.replaySameExperiment(goTo: .configuration)
                } label: {
                    Label("Replay Same Experiment（保留資料與 Seed 對照實驗）", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(gameState.isTimeExpired)
            }
        } else {
            ContentUnavailableView("尚無可評估的 Checkpoint", systemImage: "exclamationmark.triangle")
        }
    }

    private var checkpointRolesSummaryCard: some View {
        let bestE = gameState.bestCheckpoint?.epoch ?? 0
        let lastE = gameState.lastExecutedCheckpoint?.epoch ?? 0
        let restE = gameState.restoredCheckpoint?.epoch ?? 0
        return VStack(alignment: .leading, spacing: 4) {
            Text("訓練 Checkpoint 與實際運算成本")
                .font(.caption.bold())
            Text("Best: E\(bestE) | Last Executed: E\(lastE) | Restored: E\(restE) | Actual Compute: \(gameState.lastRunActualComputeUnitsUsed) CU")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private func chapter0ValidationCoach(valAccuracy: Double) -> some View {
        let uniqueConfigCount: Int = {
            var unique: [ModelConfiguration] = []
            for exp in gameState.sessionExperiments where !unique.contains(exp.configuration) {
                unique.append(exp.configuration)
            }
            return unique.count
        }()

        if gameState.sessionExperiments.count < 2 || uniqueConfigCount < 2 {
            GuidedCoachBanner(
                stepTag: "新手導覽 5/5・對照第 1/2 次",
                title: valAccuracy < 0.85 ? "你看！參數設太慢時模型真的學不會" : "已完成第 1 組參數，現在換第 2 組對照看看",
                bullets: [
                    String(format: "目前 Validation Accuracy 為 %.1f%%，這是因為剛才的設定每次邁步幅與訓練輪數不足（或配置尚未比較）。", valAccuracy * 100),
                    "真正的工程師不會盲猜：我們保留完全相同的資料與 Seed，只調整超參數再跑一次，就能親眼看見差距！"
                ],
                actionHint: "點擊下方「Replay Same Experiment（保留資料與 Seed 對照實驗）」，把 LR 調成 0.03、Epochs 調成 20 再試一次。",
                tint: .orange
            )
        } else if valAccuracy >= 0.85 {
            GuidedCoachBanner(
                stepTag: "新手導覽 5/5・對照完成",
                title: "太棒了！你親眼見證了超參數如何改變表現",
                bullets: [
                    String(format: "Validation Accuracy 已提升至 %.1f%%（目標 ≥ 85%%），且已完成 %d 組不同配置對照！", valAccuracy * 100, uniqueConfigCount),
                    "按下「提交最終測試」就會打開全程隔離的 Test Dataset（考完即鎖定提交模型，防止偷看期末考重調參數作弊）。"
                ],
                actionHint: "可以點擊「提交最終測試」完成本關，或先免費按「Replay」把 LR 拉到 1.0 體驗震盪發散！",
                tint: .green
            )
        } else {
            GuidedCoachBanner(
                stepTag: "新手導覽 5/5・繼續調校",
                title: "已累積 \(uniqueConfigCount) 組配置，再試試調高 LR 或 Epochs",
                bullets: [
                    String(format: "目前 Validation Accuracy 為 %.1f%%（需 ≥ 85%% 才算達標）。", valAccuracy * 100),
                    "若原本 LR 太小（≤ 0.003）或 Epochs ≤ 10，會還沒走到收斂點；若 LR ≥ 0.3 則可能步幅過大產生震盪。"
                ],
                actionHint: "建議按下方「Replay Same Experiment」，將 LR 設為 0.03、Epochs 設為 20 再跑一次！",
                tint: .orange
            )
        }
    }

    // MARK: - 2. Diagnosis Phase (Section 16: Player guesses before revealing label)

    @ViewBuilder
    private var diagnosisBody: some View {
        NailongStatusView(
            mood: gameState.currentNailongMood,
            subtitleOverride: gameState.diagnosisGuessSubmitted
                ? "診斷結果已揭曉，請參考證據與建議調整下一輪實驗。"
                : "請先依據學習曲線與指標判斷目前發生了什麼問題！",
            compact: true
        )

        if !gameState.diagnosisGuessSubmitted {
            VStack(alignment: .leading, spacing: 10) {
                Text("初步診斷推理（請先選擇你的判斷）")
                    .font(.headline)
                Text("為避免直接洩漏答案，系統將在你提交初步推論後揭示完整診斷與因果證據。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                let quickOptions: [DiagnosisCategory] = [
                    .healthy, .overfitting, .underfitting, .unstableTraining, .insufficientCapacity, .classImbalance, .labelNoise, .dataLeakage, .slowConvergence
                ]
                ForEach(quickOptions, id: \.self) { category in
                    Button {
                        gameState.submitDiagnosisGuess(category)
                    } label: {
                        HStack {
                            Text(category.displayTitle)
                                .font(.subheadline)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                        }
                        .padding(12)
                        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))

            LossChartView(snapshots: gameState.trainingSnapshots, bestEpoch: gameState.bestCheckpoint?.epoch)
        } else {
            if let guess = gameState.playerDiagnosisGuess {
                let matched = gameState.activeDiagnosisFindings.contains { $0.category == guess }
                HStack {
                    Image(systemName: matched ? "checkmark.circle.fill" : "lightbulb.fill")
                        .foregroundStyle(matched ? .green : .orange)
                    Text("你的推論：\(guess.displayTitle)（\(matched ? "與系統證據相符！" : "可對照下方證據再比較")）")
                        .font(.caption.bold())
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background((matched ? Color.green : Color.orange).opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }

            ForEach(gameState.activeDiagnosisFindings) { finding in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: finding.severity == .critical ? "exclamationmark.octagon.fill" : (finding.severity == .warning ? "exclamationmark.triangle.fill" : "checkmark.seal.fill"))
                            .foregroundStyle(finding.severity == .critical ? .red : (finding.severity == .warning ? .orange : .green))
                        Text(finding.title)
                            .font(.subheadline.bold())
                    }
                    Text(finding.explanation)
                        .font(.caption)
                    if !finding.evidence.isEmpty {
                        Text("觀測證據：")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                        ForEach(finding.evidence, id: \.self) { ev in
                            Text("• \(ev)").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    if !finding.suggestedActions.isEmpty {
                        Text("建議改善策略：")
                            .font(.caption2.bold())
                            .foregroundStyle(.teal)
                        ForEach(finding.suggestedActions, id: \.self) { act in
                            Text("→ \(act)").font(.caption2).foregroundStyle(.teal)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            }

            LossChartView(snapshots: gameState.trainingSnapshots, bestEpoch: gameState.bestCheckpoint?.epoch)

            HStack(spacing: 10) {
                Button("返回驗證") {
                    gameState.navigate(to: .validation)
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)

                Button("調整超參數重練") {
                    gameState.replaySameExperiment(goTo: .configuration)
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)
                .disabled(gameState.isTimeExpired)
            }

            if gameState.bestCheckpoint != nil {
                Button("仍以此 Checkpoint 提交最終測試") {
                    showSubmitTestConfirm = true
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
                .disabled(gameState.isActiveCheckpointStaleForCurrentDataset && !gameState.isTimeExpired)
            }
        }
    }

    // MARK: - 3. Final Testing Phase (Locked Submission)

    @ViewBuilder
    private var finalTestingBody: some View {
        if let test = gameState.testMetrics, let cp = gameState.activeEvaluationCheckpoint {
            let trainAcc = cp.trainingMetrics.accuracy ?? 0.0
            let testAcc = test.accuracy ?? 0.0
            let matchedDataset = gameState.datasetMatched(to: cp)

            NailongStatusView(
                mood: .ready,
                subtitleOverride: gameState.isPracticeEvaluation
                    ? "非正式練習評估（此測試集先前已曝光）"
                    : "正式獨立 Test Dataset 評估已完成並鎖定",
                compact: true
            )

            if let submission = gameState.officialTestSubmission {
                HStack {
                    Image(systemName: submission.isOfficialEvaluation ? "lock.shield.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(submission.isOfficialEvaluation ? .teal : .orange)
                    Text(
                        submission.isOfficialEvaluation
                            ? String(format: "已鎖定提交：Checkpoint E%@ (Dataset v%@) • Threshold %.2f", "\(cp.epoch)", "\(submission.datasetVersion)", submission.lockedThreshold)
                            : "非正式練習紀錄：測試集已於先前回合曝光，不計入正式通關與排行榜。"
                    )
                    .font(.caption)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background((submission.isOfficialEvaluation ? Color.teal : Color.orange).opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                MetricCardView(title: "Test Loss", valueText: String(format: "%.3f", test.loss), tint: .orange)
                MetricCardView.percentage(title: "Test Accuracy", value: test.accuracy, tint: .teal)
                MetricCardView.percentage(title: "Test Precision", value: test.precision, naReason: test.precisionNAReason, tint: .blue)
                MetricCardView.percentage(title: "Test Recall", value: test.recall, naReason: test.recallNAReason, tint: .purple)
                MetricCardView.percentage(title: "Test F1-score", value: test.f1Score, naReason: test.f1NAReason, tint: .green)
                MetricCardView(
                    title: "Train-Test Gap",
                    valueText: String(format: "%+.1f%%", (trainAcc - testAcc) * 100),
                    tint: (trainAcc - testAcc) > 0.12 ? .orange : .primary
                )
            }

            ConfusionMatrixView(matrix: test.confusionMatrix, title: "Test Confusion Matrix (獨立評估)")

            DecisionBoundaryView(
                grid: cp.decisionBoundary,
                threshold: cp.threshold,
                samples: matchedDataset.samples,
                showTestSamples: true,
                showTrainingSamples: false,
                showValidationSamples: false,
                title: "Test Dataset 預測分佈（已解鎖測試點・Dataset v\(cp.datasetVersion)）"
            )
            .padding(12)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))

            requirementsChecklistCard

            Button {
                gameState.proceedToDeployment()
            } label: {
                Label("前往模型部署 (Deployment)", systemImage: "rocket.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)

            if !gameState.isTimeExpired {
                Button {
                    gameState.prepareFreshIndependentTestSetForNewOfficialAttempt()
                } label: {
                    Label("改用全新獨立 Test Dataset 再訓練一次", systemImage: "arrow.triangle.branch")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: - 4. Deployment Phase (Distribution Shift Monitoring)

    @ViewBuilder
    private var deploymentBody: some View {
        NailongStatusView(
            mood: .deployed,
            subtitleOverride: "nailong 已正式部署上線！請注意環境資料是否發生變化。",
            compact: false
        )
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))

        if gameState.effectiveMission.supportsDistributionShift || gameState.hasTriggeredDistributionShiftEvent {
            VStack(alignment: .leading, spacing: 10) {
                Label("上線後監測：Distribution Shift 模擬", systemImage: "waveform.path.ecg")
                    .font(.headline)
                Text("真實世界環境的輸入特徵分布與標籤關係可能隨時間改變（Dataset E）。檢視模型在偏移環境下的真實表現衰減。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button {
                    gameState.simulateDeploymentDistributionShift()
                } label: {
                    Label("模擬上線後環境變化 (Distribution Shift)", systemImage: "arrow.triangle.2.circlepath")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)

                if let shiftMetrics = gameState.deploymentMetrics, let cp = gameState.activeEvaluationCheckpoint {
                    let testAcc = gameState.testMetrics?.accuracy ?? 0
                    let shiftAcc = shiftMetrics.accuracy ?? 0
                    HStack(spacing: 8) {
                        MetricCardView.percentage(title: "上線時 Test Acc", value: gameState.testMetrics?.accuracy, tint: .teal)
                        MetricCardView.percentage(title: "偏移後 Acc", value: shiftMetrics.accuracy, tint: shiftAcc < testAcc - 0.1 ? .red : .orange)
                    }

                    DecisionBoundaryView(
                        grid: cp.decisionBoundary,
                        threshold: cp.threshold,
                        samples: gameState.deploymentSamples,
                        showTestSamples: true,
                        showTrainingSamples: false,
                        showValidationSamples: false,
                        title: "偏移後線上資料分佈 (Shifted Environment)"
                    )

                    Text("監測提醒：當線上表現下降時，需要收集新分布資料並啟動新一輪資料處理與再訓練循環，而非直接修改舊閾值。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        }

        HStack(spacing: 10) {
            if gameState.deploymentMetrics != nil && !gameState.isTimeExpired {
                Button("蒐集新資料再訓練") {
                    gameState.prepareFreshIndependentTestSetForNewOfficialAttempt()
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
            }

            Button {
                gameState.startResearchDefense()
            } label: {
                Label("前往 Research Defense", systemImage: "graduationcap.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var requirementsChecklistCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("任務目標檢查清單")
                    .font(.subheadline.bold())
                Spacer()
                if gameState.hasTriggeredRequirementChangeEvent {
                    Text("需求已動態變更")
                        .font(.caption2.bold())
                        .foregroundStyle(.orange)
                }
            }
            ForEach(gameState.requirementChecks) { check in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: check.isMet ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(check.isMet ? .green : .secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(check.description)
                            .font(.caption.bold())
                        Text(check.detail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}
