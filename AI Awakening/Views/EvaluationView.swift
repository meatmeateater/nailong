import SwiftUI

/// Handles post-training phases cleanly:
/// `validation` (Threshold tuning + metrics), `diagnosis` (blind player check + causal evidence),
/// `finalTesting` (first-time Test Dataset reveal), and `deployment` (post-deploy Distribution Shift).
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
            Text("提交後將使用目前選定的 Checkpoint 對隔離的 Test Dataset 進行一次性測試，並鎖定 Threshold 不再調整。")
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

            NailongStatusView(
                mood: gameState.currentNailongMood,
                subtitleOverride: "正在使用 Checkpoint Epoch \(cp.epoch) 進行驗證評估",
                compact: true
            )

            // Best vs Final Checkpoint Picker
            Picker("Checkpoint", selection: $bindableState.selectedEvaluationCheckpointKind) {
                ForEach(GameState.EvaluationCheckpointChoice.allCases, id: \.self) { choice in
                    Text(choice.rawValue).tag(choice)
                }
            }
            .pickerStyle(.segmented)

            // Classification Threshold Slider (Section 8.4: zero Loss & zero Compute change!)
            if gameState.currentMission.unlockedHyperparams.contains(.threshold) || gameState.currentMission.mode == .sandbox {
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
                    Text("調整 Threshold 僅更新預測門檻、Confusion Matrix 與 Recall/Precision，不會重新訓練、不會改變 Loss，也不會消耗 Compute Units。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            }

            // Metrics Grid
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                MetricCardView(title: "Validation Loss", valueText: String(format: "%.3f", val.loss), tint: .orange)
                MetricCardView.percentage(title: "Val Accuracy", value: val.accuracy, tint: .teal)
                MetricCardView.percentage(title: "Precision", value: val.precision, naReason: val.precisionNAReason, tint: .blue)
                MetricCardView.percentage(title: "Recall", value: val.recall, naReason: val.recallNAReason, tint: .purple)
                MetricCardView.percentage(title: "F1-score", value: val.f1Score, naReason: val.f1NAReason, tint: .green)
                MetricCardView(
                    title: "Gen Gap (Train-Val)",
                    valueText: String(format: "%+.1f%%", gap.accuracyGap * 100),
                    tint: gap.accuracyGap > 0.12 ? .orange : .primary
                )
            }

            ConfusionMatrixView(matrix: val.confusionMatrix, title: "Validation Confusion Matrix")

            DecisionBoundaryView(
                grid: cp.decisionBoundary,
                threshold: cp.threshold,
                samples: gameState.currentDataset.samples,
                showTestSamples: false,
                title: "決策邊界與 Validation 樣本"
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
                    }

                    Button("調整超參數") {
                        gameState.navigate(to: .configuration)
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                }

                Button {
                    gameState.replaySameExperiment(goTo: .configuration)
                } label: {
                    Label("Replay Same Experiment（保留資料與 Seed 對照實驗）", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        } else {
            ContentUnavailableView("尚無可評估的 Checkpoint", systemImage: "exclamationmark.triangle")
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
                    .healthy, .overfitting, .underfitting, .unstableTraining, .insufficientCapacity, .classImbalance, .dataLeakage, .slowConvergence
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
            }

            if gameState.bestCheckpoint != nil {
                Button("仍以此 Checkpoint 提交最終測試") {
                    showSubmitTestConfirm = true
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - 3. Final Testing Phase (First-time Test reveal)

    @ViewBuilder
    private var finalTestingBody: some View {
        if let test = gameState.testMetrics, let cp = gameState.activeEvaluationCheckpoint {
            let trainAcc = cp.trainingMetrics.accuracy ?? 0.0
            let testAcc = test.accuracy ?? 0.0

            NailongStatusView(
                mood: .ready,
                subtitleOverride: "獨立 Test Dataset 評估已完成",
                compact: true
            )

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
                samples: gameState.currentDataset.samples,
                showTestSamples: true,
                showTrainingSamples: false,
                showValidationSamples: false,
                title: "Test Dataset 預測分佈（已解鎖測試點）"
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

        if gameState.currentMission.supportsDistributionShift || gameState.activeEvents.contains(where: { $0.type == .distributionShift }) {
            VStack(alignment: .leading, spacing: 10) {
                Label("上線後監測：Distribution Shift 模擬", systemImage: "waveform.path.ecg")
                    .font(.headline)
                Text("真實世界環境的輸入特徵分布與標籤關係可能隨時間改變（Dataset E）。點擊下方模擬上線一段時間後的資料分布偏移。")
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
            if gameState.deploymentMetrics != nil {
                Button("蒐集新資料再訓練") {
                    gameState.replaySameExperiment(goTo: .dataPreparation)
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
            Text("任務目標檢查清單")
                .font(.subheadline.bold())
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
