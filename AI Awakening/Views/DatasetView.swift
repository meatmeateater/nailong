import SwiftUI

/// Interactive Data Preparation Lab (Section 4): inspection, cleaning, splitting,
/// leakage detection, baseline inspection, and Sandbox custom generator.
public struct DatasetView: View {
    @Environment(GameState.self) private var gameState

    @State private var selectedRatio: SplitRatio = .r60_20_20
    @State private var stratifiedSplit = true
    @State private var groupAwareSplit = true
    @State private var showSampleInspector = false
    @State private var showMissingDialog = false
    @State private var sandboxType: DatasetType = .nonLinear
    @State private var sandboxRule: DatasetType = .nonLinear
    @State private var sandboxNoise: Double = 0.05
    @State private var sandboxDup: Double = 0.05
    @State private var sandboxMissing: Double = 0.03

    public init() {}

    public var body: some View {
        let health = gameState.datasetHealth

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let msg = gameState.statusMessage {
                    statusBanner(msg)
                }

                if !gameState.canPerformDataOperations {
                    statusBanner(
                        gameState.isTimeExpired
                            ? "挑戰時間已結束，資料操作已鎖定；請前往使用現有有效 Checkpoint 提交測試。"
                            : "正式測試後已鎖定資料集與模型，若需重新實驗請生成新獨立測試集。"
                    )
                }

                // Leakage & Health Warnings
                if !health.warnings.isEmpty {
                    warningsCard(health)
                }

                // Chapter 0 Beginner Coach
                if gameState.currentMission.id == "ch0" {
                    GuidedCoachBanner(
                        stepTag: "新手導覽 1/5",
                        title: "認識資料三切分 (Train / Val / Test)",
                        bullets: [
                            "Training（課本練習題）：真正用來讓 nailong 學習分類邊界的訓練資料。",
                            "Validation（模擬考）：訓練結束後用來驗收表現、決定要不要調參數重練的考卷。",
                            "Test（保密期末考）：全程隱藏標註與點位，只有按「提交最終測試」後才會一次打開評分。"
                        ],
                        actionHint: "這關資料已預先清理並分割（免費無消耗）。你可切換上方切分比例體驗筆數變化，或直接點最下方「下一步：認識模型架構」。",
                        tint: .teal
                    )
                }

                // Sandbox Custom Generator
                if gameState.currentMission.mode == .sandbox {
                    sandboxGeneratorCard
                }

                // Visual 2D preview (strictly hides Test labels & points)
                DecisionBoundaryView(
                    grid: nil,
                    threshold: gameState.modelConfiguration.classificationThreshold,
                    samples: gameState.currentDataset.samples,
                    showTestSamples: false,
                    showTrainingSamples: true,
                    showValidationSamples: true,
                    title: "資料分布檢視 (Training & Validation)"
                )
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                // Partition & Class Summary
                partitionSummaryCard(health)

                // Chapter 5 All-Negative Baseline Inspection
                if gameState.currentMission.requiresBaselineInspection {
                    baselineInspectionCard
                }

                // Data Lab Operations (Section 4.4 & 10.2)
                dataOperationsCard(health)

                // Split Configuration (Section 4.3)
                splitConfigurationCard

                // Next Step CTA
                Button {
                    if gameState.currentMission.id == "ch0" {
                        gameState.navigate(to: .modelSelection)
                    } else if gameState.currentMission.isModelLocked {
                        if gameState.currentMission.isHyperparamLocked {
                            gameState.prepareEpoch0Preview()
                            gameState.navigate(to: .training)
                        } else {
                            gameState.navigate(to: .configuration)
                        }
                    } else {
                        gameState.navigate(to: .modelSelection)
                    }
                } label: {
                    Text(
                        gameState.currentMission.id == "ch0"
                            ? "下一步：認識模型架構"
                            : (gameState.currentMission.isModelLocked ? "下一步：模型超參數／訓練" : "下一步：選擇模型架構")
                    )
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!health.isValidForTraining)
            }
            .padding()
        }
        .onAppear {
            selectedRatio = gameState.currentDataset.splitRatio
            stratifiedSplit = gameState.currentDataset.isStratified
            groupAwareSplit = gameState.currentDataset.isGroupAware
        }
        .confirmationDialog("選擇缺失資料處理策略", isPresented: $showMissingDialog) {
            Button("以 Training 平均數補值（無洩漏）— 5 Credits") {
                gameState.handleMissingValues(strategy: .imputeTrainingMean)
            }
            Button("移除含有缺失值的資料 — 5 Credits", role: .destructive) {
                gameState.handleMissingValues(strategy: .removeRows)
            }
            Button("取消", role: .cancel) {}
        }
        .sheet(isPresented: $showSampleInspector) {
            SampleInspectorSheet()
                .environment(gameState)
        }
    }

    private func statusBanner(_ msg: String) -> some View {
        HStack {
            Image(systemName: "info.circle.fill").foregroundStyle(.teal)
            Text(msg).font(.caption)
            Spacer()
        }
        .padding(10)
        .background(.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    private func warningsCard(_ health: DatasetHealthReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(health.leakage.hasLeakageRisk ? "偵測到資料品質／洩漏警告" : "資料品質提醒", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.bold())
                .foregroundStyle(health.leakage.hasSevereLeakage ? .red : .orange)
            ForEach(health.warnings, id: \.self) { w in
                Text("• \(w)")
                    .font(.caption)
                    .foregroundStyle(.primary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            (health.leakage.hasSevereLeakage ? Color.red : Color.orange).opacity(0.12),
            in: RoundedRectangle(cornerRadius: 14)
        )
    }

    private func partitionSummaryCard(_ health: DatasetHealthReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("資料集統計（共 \(health.totalCount) 筆・v\(gameState.currentDataset.version)）")
                    .font(.subheadline.bold())
                Spacer()
                Text(gameState.currentDataset.type.shortName)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.teal.opacity(0.15), in: Capsule())
            }

            HStack(spacing: 8) {
                partitionBox("Training", count: health.trainingCount, pos: health.trainingPositiveCount, neg: health.trainingNegativeCount, color: .blue)
                partitionBox("Validation", count: health.validationCount, pos: health.validationPositiveCount, neg: health.validationNegativeCount, color: .orange)
                partitionBox("Test (隔離)", count: health.testCount, pos: nil, neg: nil, color: .purple)
            }

            HStack(spacing: 12) {
                Label("缺失值：\(health.missingValueCount)", systemImage: "questionmark.diamond")
                Label("重複樣本：\(health.duplicateCount)", systemImage: "doc.on.doc")
                Label("可疑標註：\(health.suspiciousCount)", systemImage: "exclamationmark.bubble")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func partitionBox(_ title: String, count: Int, pos: Int?, neg: Int?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2.bold()).foregroundStyle(color)
            Text("\(count) 筆").font(.subheadline.bold().monospacedDigit())
            if let pos, let neg {
                Text("1:\(pos) / 0:\(neg)")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
            } else {
                Text("標註保密中")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    private var baselineInspectionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("全負類 Baseline 檢視（Chapter 5 必看）", systemImage: "eye.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(.purple)
                Spacer()
                Button("檢視 Baseline") {
                    gameState.inspectAllNegativeBaseline()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            if let base = gameState.allNegativeBaselineMetrics {
                HStack(spacing: 8) {
                    MetricCardView.percentage(title: "Accuracy", value: base.accuracy, tint: .teal)
                    MetricCardView.percentage(title: "Precision", value: base.precision, naReason: base.precisionNAReason)
                    MetricCardView.percentage(title: "Recall", value: base.recall, naReason: base.recallNAReason, tint: .red)
                }
                Text("觀察：全部猜 Class 0 可取得約 90% Accuracy，但 Recall 為 0%（漏掉全部正類），且 Precision 因 TP+FP=0 而呈現 N/A！")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("點擊「檢視 Baseline」觀察不平衡資料集上「全部預測負類」的真實指標。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(Color.purple.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
    }

    private func dataOperationsCard(_ health: DatasetHealthReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("資料處理工具箱 (Data Lab)")
                .font(.subheadline.bold())

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                opButton(title: "檢查 20 筆標註", cost: 20, icon: "magnifyingglass") {
                    gameState.reviewLabelsBatch()
                }
                opButton(title: "標註修正器 (\(health.suspiciousCount))", cost: 2, icon: "pencil.and.outline") {
                    showSampleInspector = true
                }
                opButton(title: "移除重複資料 (\(health.duplicateCount))", cost: 5, icon: "trash.slash") {
                    gameState.removeDuplicates()
                }
                opButton(title: "處理缺失資料 (\(health.missingValueCount))", cost: 5, icon: "bandage") {
                    showMissingDialog = true
                }
                opButton(title: "蒐集 50 一般資料", cost: 60, icon: "plus.circle") {
                    gameState.collectData(highQuality: false)
                }
                opButton(title: "蒐集 50 高品質資料", cost: 120, icon: "star.circle.fill") {
                    gameState.collectData(highQuality: true)
                }
            }

            Button {
                gameState.balanceTrainingClasses()
            } label: {
                HStack {
                    Label("補充 20 筆 Training 少數類（防洩漏）", systemImage: "scale.3d")
                    Spacer()
                    Text("50 Credits").font(.caption.bold())
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        .disabled(!gameState.canPerformDataOperations)
        .opacity(gameState.canPerformDataOperations ? 1.0 : 0.55)
    }

    private func opButton(title: String, cost: Int, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: icon).foregroundStyle(.teal)
                    Spacer()
                    Text("\(cost) Cr").font(.caption2.bold()).foregroundStyle(.secondary)
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    private var splitConfigurationCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("資料分割設定 (Split Dataset)")
                .font(.subheadline.bold())

            Picker("分割比例", selection: $selectedRatio) {
                ForEach(SplitRatio.allCases, id: \.self) { ratio in
                    Text(ratio.displayName).tag(ratio)
                }
            }
            .pickerStyle(.segmented)

            Toggle("Stratified Split（維持各集合類別比例）", isOn: $stratifiedSplit)
                .font(.caption)
            Toggle("Group-aware Split（避免重複來源跨集合）", isOn: $groupAwareSplit)
                .font(.caption)

            Button {
                gameState.splitDataset(ratio: selectedRatio, stratified: stratifiedSplit, groupAware: groupAwareSplit)
            } label: {
                Label("套用分割設定 (Split Dataset)", systemImage: "rectangle.split.3x1")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.teal)
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        .disabled(!gameState.canPerformDataOperations)
        .opacity(gameState.canPerformDataOperations ? 1.0 : 0.55)
    }

    private var sandboxGeneratorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sandbox 自訂資料生成器")
                .font(.subheadline.bold())
            Picker("資料類型", selection: $sandboxType) {
                ForEach(DatasetType.allCases, id: \.self) { t in
                    Text(t.shortName).tag(t)
                }
            }
            .pickerStyle(.segmented)

            if sandboxType == .noisy || sandboxType == .distributionShift {
                Picker("底層分類規則", selection: $sandboxRule) {
                    Text("Linear").tag(DatasetType.linear)
                    Text("Non-linear (XOR)").tag(DatasetType.nonLinear)
                }
                .pickerStyle(.segmented)
            }

            HStack {
                Text(String(format: "噪聲 %.0f%%", sandboxNoise * 100)).font(.caption2)
                Slider(value: $sandboxNoise, in: 0...0.25, step: 0.05)
            }
            HStack {
                Text(String(format: "重複 %.0f%%", sandboxDup * 100)).font(.caption2)
                Slider(value: $sandboxDup, in: 0...0.15, step: 0.03)
            }
            HStack {
                Text(String(format: "缺失 %.0f%%", sandboxMissing * 100)).font(.caption2)
                Slider(value: $sandboxMissing, in: 0...0.10, step: 0.02)
            }

            Button("生成新資料集") {
                gameState.regenerateSandboxDataset(
                    type: sandboxType,
                    baseRule: sandboxRule,
                    count: 300,
                    noiseRatio: sandboxNoise,
                    duplicateRatio: sandboxDup,
                    missingRatio: sandboxMissing
                )
            }
            .buttonStyle(.bordered)
        }
        .padding(12)
        .background(Color.purple.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Interactive Label Inspector allowing players to review suspicious clues and relabel samples
/// without ever revealing ground-truth `trueLabel`.
private struct SampleInspectorSheet: View {
    @Environment(GameState.self) private var gameState
    @Environment(\.dismiss) private var dismiss

    var inspectableSamples: [DataSample] {
        gameState.currentDataset.samples
            .filter { $0.partition != .test && !$0.hasMissingValue }
            .sorted { a, b in
                let aSus = a.qualityHint == .suspiciousLabel ? 0 : 1
                let bSus = b.qualityHint == .suspiciousLabel ? 0 : 1
                if aSus != bSus { return aSus < bSus }
                return a.sourceID < b.sourceID
            }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("點擊「翻轉標註 (2 Cr)」可修正可疑標註（僅顯示觀測標註與線索，不提供標準答案）") {
                    ForEach(inspectableSamples.prefix(60)) { sample in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(sample.sourceID).font(.caption.bold())
                                    Text(sample.partition.displayName)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text(sample.qualityHint.displayName)
                                        .font(.caption2.bold())
                                        .foregroundStyle(sample.qualityHint == .suspiciousLabel ? .red : .teal)
                                }
                                Text(String(format: "x=%.2f, y=%.2f | 目前標註: Class %d", sample.featureX, sample.featureY, sample.observedLabel))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("翻轉標註") {
                                gameState.relabelSample(sampleID: sample.id, newLabel: 1 - sample.observedLabel)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }
            .navigationTitle("標註檢查室")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
