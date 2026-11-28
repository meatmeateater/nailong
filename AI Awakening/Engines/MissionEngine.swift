import Foundation

/// Loads mission specs, tracks completion criteria, builds evidence-bound Research Defense quizzes,
/// and generates the final nailong Training Report (Sections 12 & 14).
public enum MissionEngine {

    public static func loadMissions() -> [Mission] {
        let candidateURLs: [URL?] = [
            Bundle.main.url(forResource: "missions", withExtension: "json", subdirectory: "MissionConfigurations"),
            Bundle.main.url(forResource: "missions", withExtension: "json"),
            Bundle(for: BundleToken.self).url(forResource: "missions", withExtension: "json", subdirectory: "MissionConfigurations"),
            Bundle(for: BundleToken.self).url(forResource: "missions", withExtension: "json")
        ]

        for case let url? in candidateURLs {
            if let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode([Mission].self, from: data),
               !decoded.isEmpty {
                return decoded.sorted { $0.chapterNumber < $1.chapterNumber }
            }
        }
        return fallbackMissions
    }

    /// Evaluates current mission requirements against real experiment, dataset, defense, and test state.
    public static func evaluateRequirements(
        mission: Mission,
        experiments: [ExperimentRecord],
        dataset: Dataset,
        healthReport: DatasetHealthReport,
        bestCheckpoint: Checkpoint?,
        testMetrics: EvaluationMetrics?,
        hasInspectedBaseline: Bool,
        hasEvaluatedShift: Bool = false,
        hasDistributionShiftEventTriggered: Bool = false,
        defenseCorrectCount: Int? = nil,
        defenseTotalCount: Int? = nil,
        isOfficialTestResult: Bool = true
    ) -> [MissionRequirementCheck] {
        var checks: [MissionRequirementCheck] = []

        // 1. Valid dataset split
        checks.append(MissionRequirementCheck(
            id: "req_split",
            description: "完成有效的三集合資料分割（Train / Val / Test）",
            isMet: healthReport.isValidForTraining,
            detail: "Train \(healthReport.trainingCount) / Val \(healthReport.validationCount) / Test \(healthReport.testCount)"
        ))

        // 2. Leakage requirement
        if mission.requiresLeakageFree {
            checks.append(MissionRequirementCheck(
                id: "req_leakage",
                description: "無重大跨集合 Data Leakage",
                isMet: !healthReport.leakage.hasSevereLeakage,
                detail: healthReport.leakage.summary
            ))
        }

        // 3. Baseline inspection (Chapter 5)
        if mission.requiresBaselineInspection {
            checks.append(MissionRequirementCheck(
                id: "req_baseline",
                description: "檢視全負類（All-Negative）Baseline 表現",
                isMet: hasInspectedBaseline,
                detail: hasInspectedBaseline ? "已完成 Baseline 觀察" : "請在資料處理室檢視全負類 Baseline"
            ))
        }

        // 4. Minimum experiment count
        checks.append(MissionRequirementCheck(
            id: "req_exp_count",
            description: "至少完成 \(mission.minExperimentsRequired) 次實驗",
            isMet: experiments.count >= mission.minExperimentsRequired,
            detail: "目前已完成 \(experiments.count) 次實驗"
        ))

        // 5. Controlled-variable experiment check for multi-experiment chapters (P2-11)
        if mission.minExperimentsRequired >= 2 && mission.minDistinctModelsRequired <= 1 && !mission.requiresOverfittingImprovement {
            let analysis = DiagnosisEngine.analyzeControlledExperiments(in: experiments)
            checks.append(MissionRequirementCheck(
                id: "req_controlled_exp",
                description: "至少完成一組控制變因對照實驗（固定資料與 Seed 比較參數，或固定配置比較資料）",
                isMet: analysis.validPairCount >= 1,
                detail: analysis.summary
            ))
        }

        // 6. Minimum distinct models (Chapter 2)
        if mission.minDistinctModelsRequired > 1 {
            let distinctModels = Set(experiments.map { $0.configuration.modelType }).count
            checks.append(MissionRequirementCheck(
                id: "req_distinct_models",
                description: "至少比較 \(mission.minDistinctModelsRequired) 種不同模型架構",
                isMet: distinctModels >= mission.minDistinctModelsRequired,
                detail: "目前已比較 \(distinctModels) 種模型"
            ))
        }

        // 7. Overfitting observation & genuine mitigation verification (Chapter 4 / P2-12)
        if mission.requiresOverfittingImprovement {
            let checkResult = evaluateChapter4OverfittingProgress(experiments: experiments)
            checks.append(MissionRequirementCheck(
                id: "req_overfit_observed",
                description: "先觀察到真實 Overfitting 現象（Train Loss 下降、Val Loss 回升）",
                isMet: checkResult.observedOverfitting,
                detail: checkResult.observedDetail
            ))
            checks.append(MissionRequirementCheck(
                id: "req_overfit_improve",
                description: "執行對照改善操作並顯著降低 Validation Loss",
                isMet: checkResult.mitigatedOverfitting,
                detail: checkResult.mitigationDetail
            ))
        }

        // 8. Target Validation Accuracy (pre-submission guide)
        if let targetValAcc = mission.targetValidationAccuracy, let cp = bestCheckpoint {
            let valAcc = cp.validationMetrics.accuracy ?? 0.0
            checks.append(MissionRequirementCheck(
                id: "req_val_acc",
                description: "Validation Accuracy ≥ \(Int((targetValAcc * 100).rounded()))%",
                isMet: valAcc >= targetValAcc,
                detail: "目前 Validation Accuracy：\(String(format: "%.1f%%", valAcc * 100))"
            ))
        }

        // 9. Official Test Isolation Check (P0-1)
        if testMetrics != nil && !isOfficialTestResult {
            checks.append(MissionRequirementCheck(
                id: "req_official_test",
                description: "使用未曾曝光的獨立 Test Dataset 進行正式測試",
                isMet: false,
                detail: "目前為「非正式練習」評估（測試集已於先前測試曝光，請生成新獨立測試集再重新訓練）"
            ))
        }

        // 10. Final Test Metrics (evaluated once submitted)
        if let test = testMetrics {
            if let targetAcc = mission.targetTestAccuracy {
                let acc = test.accuracy ?? 0.0
                checks.append(MissionRequirementCheck(
                    id: "req_test_acc",
                    description: "Test Accuracy ≥ \(Int((targetAcc * 100).rounded()))%",
                    isMet: acc >= targetAcc,
                    detail: "Test Accuracy：\(String(format: "%.1f%%", acc * 100))"
                ))
            }
            if let targetRecall = mission.targetTestRecall {
                let rec = test.recall ?? 0.0
                checks.append(MissionRequirementCheck(
                    id: "req_test_recall",
                    description: "Test Recall ≥ \(Int((targetRecall * 100).rounded()))%",
                    isMet: rec >= targetRecall,
                    detail: test.recall.map { "Test Recall：\(String(format: "%.1f%%", $0 * 100))" } ?? "Test Recall：N/A"
                ))
            }
            if let targetPrecision = mission.targetTestPrecision {
                let prec = test.precision ?? 0.0
                checks.append(MissionRequirementCheck(
                    id: "req_test_precision",
                    description: "Test Precision ≥ \(Int((targetPrecision * 100).rounded()))%",
                    isMet: prec >= targetPrecision,
                    detail: test.precision.map { "Test Precision：\(String(format: "%.1f%%", $0 * 100))" } ?? "Test Precision：N/A"
                ))
            }
            if let targetF1 = mission.targetTestF1 {
                let f1 = test.f1Score ?? 0.0
                checks.append(MissionRequirementCheck(
                    id: "req_test_f1",
                    description: "Test F1-score ≥ \(Int((targetF1 * 100).rounded()))%",
                    isMet: f1 >= targetF1,
                    detail: test.f1Score.map { "Test F1-score：\(String(format: "%.1f%%", $0 * 100))" } ?? "Test F1-score：N/A"
                ))
            }
        }

        // 11. Chapter 0 improvement check
        if mission.id == "ch0", let exp = experiments.last, let firstSnap = exp.snapshots.first, let lastSnap = exp.snapshots.last {
            let improved = lastSnap.validationAccuracy > firstSnap.validationAccuracy || lastSnap.validationLoss < firstSnap.validationLoss
            checks.append(MissionRequirementCheck(
                id: "req_ch0_improve",
                description: "觀察訓練前後的 Loss 下降與分類能力改善",
                isMet: improved,
                detail: "Epoch 0 Acc \(String(format: "%.1f%%", firstSnap.validationAccuracy * 100)) → 訓練後 \(String(format: "%.1f%%", lastSnap.validationAccuracy * 100))"
            ))
        }

        // 12. Distribution Shift monitoring requirement (P2-13)
        if hasDistributionShiftEventTriggered {
            checks.append(MissionRequirementCheck(
                id: "req_shift_event",
                description: "回應 Distribution Shift 事件並完成上線偏移監測",
                isMet: hasEvaluatedShift,
                detail: hasEvaluatedShift ? "已完成線上分布偏移實測與監測評估" : "請於 Deployment 階段檢視 Distribution Shift 監測結果"
            ))
        } else if mission.id == "ch6" && mission.supportsDistributionShift {
            checks.append(MissionRequirementCheck(
                id: "req_shift_observe",
                description: "（部署後）檢視 Distribution Shift 監測趨勢",
                isMet: hasEvaluatedShift || testMetrics != nil,
                detail: hasEvaluatedShift ? "已模擬部署後分布偏移監測" : "將於部署階段進行"
            ))
        }

        // 13. Research Defense minimum pass requirement (P2-15)
        if let total = defenseTotalCount, total > 0, let correct = defenseCorrectCount {
            let ratio = Double(correct) / Double(total)
            let pctRequired = Int((EngineConstants.minimumDefensePassRatio * 100).rounded())
            checks.append(MissionRequirementCheck(
                id: "req_defense_pass",
                description: "Research Defense 達標（答對率 ≥ \(pctRequired)%）",
                isMet: ratio >= EngineConstants.minimumDefensePassRatio,
                detail: "答對 \(correct) / \(total) 題（\(Int((ratio * 100).rounded()))%）"
            ))
        }

        return checks
    }

    private static func evaluateChapter4OverfittingProgress(
        experiments: [ExperimentRecord]
    ) -> (observedOverfitting: Bool, observedDetail: String, mitigatedOverfitting: Bool, mitigationDetail: String) {
        guard !experiments.isEmpty else {
            return (false, "尚未執行任何實驗（請先以預設高容量設定執行初始過擬合觀察）。", false, "等待初始過擬合對照實驗。")
        }

        var overfitIndex: Int?
        for (idx, exp) in experiments.enumerated() {
            let hasFinding = exp.diagnosisFindings.contains { $0.category == .overfitting }
            let minValLoss = exp.snapshots.map(\.validationLoss).min() ?? exp.finalCheckpoint.validationMetrics.loss
            let finalValLoss = exp.finalCheckpoint.validationMetrics.loss
            let finalTrainLoss = exp.finalCheckpoint.trainingMetrics.loss
            let rebounded = (finalValLoss - minValLoss > 0.03) && (finalTrainLoss < finalValLoss - 0.05)
            if hasFinding || rebounded {
                overfitIndex = idx
                break
            }
        }

        guard let firstOverfitIdx = overfitIndex else {
            return (
                false,
                "尚未偵測到明確的過擬合曲線（需先觀察 Train Loss 下降但 Val Loss 回升的基準實驗）。",
                false,
                "請先完成過擬合基準實驗後，再進行對照改善。"
            )
        }

        let overfitExp = experiments[firstOverfitIdx]
        let overfitFinalValLoss = overfitExp.finalCheckpoint.validationMetrics.loss
        let overfitDetail = "已在實驗 #\(overfitExp.experimentNumber) 觀察到 Overfitting（最終 Train Loss \(String(format: "%.3f", overfitExp.finalCheckpoint.trainingMetrics.loss))，Val Loss \(String(format: "%.3f", overfitFinalValLoss))）。"

        let followUps = Array(experiments.dropFirst(firstOverfitIdx + 1))
        guard !followUps.isEmpty else {
            return (true, overfitDetail, false, "請針對過擬合原因調整超參數／模型／資料並進行對照改善實驗。")
        }

        for cand in followUps {
            let appliedMitigation =
                cand.configuration.regularization > overfitExp.configuration.regularization
                || (cand.configuration.earlyStoppingEnabled && !overfitExp.configuration.earlyStoppingEnabled)
                || cand.configuration.modelType.memoryCapacity < overfitExp.configuration.modelType.memoryCapacity
                || cand.configuration.epochs < overfitExp.configuration.epochs
                || cand.datasetSummary.trainingCount > overfitExp.datasetSummary.trainingCount
                || cand.datasetSummary.relabeledCount > overfitExp.datasetSummary.relabeledCount

            let candRestoredLoss = cand.restoredCheckpoint.validationMetrics.loss
            let lossImproved = candRestoredLoss <= overfitFinalValLoss - 0.05
            let candAcc = cand.restoredCheckpoint.validationMetrics.accuracy ?? 0
            let overfitAcc = overfitExp.finalCheckpoint.validationMetrics.accuracy ?? 0
            let qualityImproved = candAcc >= overfitAcc || cand.generalizationGapLoss < overfitExp.generalizationGapLoss

            if appliedMitigation && lossImproved && qualityImproved {
                return (
                    true,
                    overfitDetail,
                    true,
                    "實驗 #\(cand.experimentNumber) 採用抗過擬合調整，Restored Val Loss 由 \(String(format: "%.3f", overfitFinalValLoss)) 降至 \(String(format: "%.3f", candRestoredLoss))。"
                )
            }
        }

        return (
            true,
            overfitDetail,
            false,
            "後續實驗尚未同時完成有效的抗過擬合策略與 Validation Loss 顯著下降（需比過擬合基準改善至少 0.05）。"
        )
    }

    // MARK: - Dynamic Evidence-Bound Research Defense (Section 14)

    public static func generateDefenseQuestions(
        mission: Mission,
        experiments: [ExperimentRecord],
        dataset: Dataset,
        healthReport: DatasetHealthReport,
        testMetrics: EvaluationMetrics?
    ) -> [DefenseQuestion] {
        let latest = experiments.last
        let modelName = latest?.configuration.modelType.displayName ?? "所選模型"
        let valLossText = latest.map { String(format: "%.3f", $0.restoredCheckpoint.validationMetrics.loss) } ?? "N/A"
        let trainLossText = latest.map { String(format: "%.3f", $0.restoredCheckpoint.trainingMetrics.loss) } ?? "N/A"
        let lrText = latest.map { String($0.configuration.learningRate) } ?? "0.01"

        var questions: [DefenseQuestion] = []

        // 1. 流程排序
        questions.append(DefenseQuestion(
            id: "def_workflow",
            category: .workflowOrdering,
            prompt: "在完整的監督式機器學習工作流程中，以下哪個順序最能確保資料隔離與實驗可靠性？",
            evidenceContext: "你在 \(mission.title) 共處理了 \(healthReport.totalCount) 筆資料（\(dataset.splitRatio.displayName)），並完成 \(experiments.count) 次實驗。",
            options: [
                "資料清理與分割 → 模型與超參數訓練 → Validation 調校與診斷 → 獨立 Test 一次性評估 → 部署監測",
                "先在 Test Dataset 上反覆調整 Threshold → 再分割 Training Set → 最後訓練模型",
                "用 Validation 訓練模型 → 用 Training 調整超參數 → 隨機猜測 Test 結果",
                "直接對未分割資料補值與擴增後 → 再任意切成三份立即上線"
            ],
            correctIndex: 0,
            explanation: "Test Dataset 必須維持隔離直到最終評估；補值統計量與少數類擴增也應限定在 Training Set 內，才能避免 Data Leakage。"
        ))

        // 2. 曲線判讀 (bound to player's actual numbers)
        let hasOverfitHistory = experiments.contains { exp in
            exp.diagnosisFindings.contains { $0.category == .overfitting }
        }
        let hasUnstableHistory = experiments.contains { exp in
            exp.diagnosisFindings.contains { $0.category == .unstableTraining }
        }

        if hasOverfitHistory {
            questions.append(DefenseQuestion(
                id: "def_curve_overfit",
                category: .curveReading,
                prompt: "當實驗紀錄呈現「Training Loss 持續下降，但 Validation Loss 在中後期反而上升」時，這代表什麼現象？",
                evidenceContext: "你的實驗紀錄顯示曾出現過擬合警訊（Restored Train Loss: \(trainLossText), Val Loss: \(valLossText)）。",
                options: [
                    "Overfitting：模型記憶了訓練資料的雜訊與細節，對未見過的驗證資料泛化下降",
                    "Learning Rate 過小導致模型完全沒有在學習",
                    "Test Dataset 沒有正確加入記憶場導致 Loss 偏高",
                    "Training Accuracy 越接近 100% 就必定代表模型已準備好部署"
                ],
                correctIndex: 0,
                explanation: "當高容量模型搭配較少資料或標註雜訊時，過度擬合／記憶訓練標籤（包含錯誤標註）會讓 Training Loss 下降而 Validation Loss 上升。"
            ))
        } else if hasUnstableHistory {
            questions.append(DefenseQuestion(
                id: "def_curve_unstable",
                category: .curveReading,
                prompt: "實驗過程中出現 Validation Loss 劇烈震盪甚至無法收斂，最常見的直接原因為何？",
                evidenceContext: "你的實驗紀錄中曾使用 LR = \(lrText) 並出現震盪訊號。",
                options: [
                    "Learning Rate 相對基準值過大，造成參數更新步幅過度跨越穩定區域",
                    "Batch Size 過大導致模型完全不會震盪",
                    "分類門檻（Threshold）從 0.5 調整成 0.3",
                    "因為沒有在 Validation Set 進行過採樣"
                ],
                correctIndex: 0,
                explanation: "過高的 Learning Rate 會使訓練步幅過大而來回震盪（在模擬器中對應不穩定度 u 升高），使訓練難以收斂。"
            ))
        } else {
            questions.append(DefenseQuestion(
                id: "def_curve_general",
                category: .curveReading,
                prompt: "觀察本任務的訓練曲線時，為何不能單憑 Generalization Gap（Train Acc - Val Acc）接近 0 就斷定模型表現優良？",
                evidenceContext: "最新實驗（\(modelName)）的 Restored Validation Loss 為 \(valLossText)。",
                options: [
                    "若模型發生 Underfitting，Training 與 Validation 表現可能同時很差，兩者落差也很小",
                    "因為 Accuracy 總是等於 1 - Loss",
                    "因為只要增加 Epoch 數量就保證能提升泛化能力",
                    "因為 Generalization Gap 是用 Test Label 計算的"
                ],
                correctIndex: 0,
                explanation: "欠擬合的模型在 Training 與 Validation 上表現同樣不佳，因此 Gap 很小並不代表模型已經學會任務。"
            ))
        }

        // 3. 原因推論
        if mission.baseRule == .nonLinear {
            questions.append(DefenseQuestion(
                id: "def_causal_nonlinear",
                category: .causalReasoning,
                prompt: "在本次非線性（XOR 類型）資料分布下，為什麼 Linear Classifier 的分類準確率會明顯受限？",
                evidenceContext: "本任務資料規則呈現對角象限分布（f(x, y) = x × y），你最終使用了 \(modelName)。",
                options: [
                    "Linear Classifier 只能形成單一線性邊界（wₓx + wᵧy + b = 0），無法同時切分對角線上的兩個正類象限",
                    "Linear Classifier 的預設 Learning Rate 太小所以永遠學不會",
                    "Linear Classifier 只能處理缺失值較多的資料",
                    "Linear Classifier 計算成本太高導致算力提早歸零"
                ],
                correctIndex: 0,
                explanation: "XOR 問題並非線性可分，單一直線必然會將至少一個象限分錯，必須仰賴具非線性表達力的神經網路模型。"
            ))
        } else {
            questions.append(DefenseQuestion(
                id: "def_causal_threshold",
                category: .causalReasoning,
                prompt: "在評估階段調整 Classification Threshold 時，為什麼 Binary Cross-Entropy Loss 不會跟著改變？",
                evidenceContext: "你在實驗中設定 Threshold = \(String(format: "%.2f", latest?.restoredCheckpoint.threshold ?? 0.5))。",
                options: [
                    "BCE Loss 直接計算模型輸出的連續機率 p 與標籤的距離，Threshold 僅決定如何將 p 離散化為類別 0/1",
                    "因為 Threshold 調整只會影響 Training Set，不會影響 Validation Set",
                    "因為調整 Threshold 時系統會自動凍結 Confusion Matrix",
                    "因為 BCE Loss 只看預測的 TP 與 TN 數量"
                ],
                correctIndex: 0,
                explanation: "Threshold 屬於預測決策規則，調整它會同步改變 Training 與 Validation 的 Confusion Matrix、Precision 與 Recall，但不會改變模型權重或輸出機率 p。"
            ))
        }

        // 4. 指標選擇
        if mission.datasetType == .imbalanced || mission.isImbalancedScoring {
            let precStr = testMetrics?.precision.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
            let recStr = testMetrics?.recall.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
            questions.append(DefenseQuestion(
                id: "def_metric_imbalance",
                category: .metricSelection,
                prompt: "當資料中有 90% 負類與 10% 正類時，為何「90% Accuracy」不足以代表模型已經成功？",
                evidenceContext: "本任務 Test 評估結果為 Precision \(precStr)、Recall \(recStr)。",
                options: [
                    "全部猜負類的無用模型也能拿到 90% Accuracy，卻完全漏掉所有正類（Recall = 0%），因此必須看 Recall、Precision 與 F1-score",
                    "因為 90% Accuracy 代表有 10% 的資料洩漏到測試集",
                    "因為不平衡資料集的 Accuracy 分母一定為 0 而顯示 N/A",
                    "因為只有 Precision 達到 100% 才算不平衡分類成功"
                ],
                correctIndex: 0,
                explanation: "在極端類別不平衡情境下，Accuracy 會被多數類掩蓋；必須配合 Confusion Matrix 檢視 Recall、Precision 與 F1 = 2TP/(2TP+FP+FN)。"
            ))
        } else {
            questions.append(DefenseQuestion(
                id: "def_metric_leakage",
                category: .metricSelection,
                prompt: "若兩個分割集合（如 Training 與 Validation）之間共有多組相同 sourceID 或重複樣本，會對評估指標造成什麼影響？",
                evidenceContext: "本任務檢測狀態：\(healthReport.leakage.summary)",
                options: [
                    "模型可能因記憶相近的重複訓練樣本而使驗證指標過度樂觀，無法真實反映對全新資料的泛化力",
                    "會讓 Binary Cross-Entropy Loss 強制變成無限大",
                    "只會讓 Training Speed 變慢，不會影響評估分數",
                    "會自動改善模型在 Distribution Shift 下的表現"
                ],
                correctIndex: 0,
                explanation: "Data Leakage 讓驗證或測試集不再真正獨立，使評估分數失去預測真實世界表現的可信度。"
            ))
        }

        // 5. 改善策略
        questions.append(DefenseQuestion(
            id: "def_strategy_next",
            category: .improvementStrategy,
            prompt: "假設模型在驗證階段一切正常，但正式上線（Deployment）後出現 Distribution Shift 導致準確率明顯滑落，下一步最合理的工程策略為何？",
            evidenceContext: "請結合 nailong 生命週期思考部署後的持續維運流程。",
            options: [
                "收集反映新環境分布的真實資料並重新標註、分割、訓練與驗證模型，再部署新版本",
                "直接把 Classification Threshold 設成 0.05 強迫所有樣本通過",
                "重複複製現有的舊 Training Data 直到資料量變兩倍再重新訓練",
                "修改 Test Dataset 的 trueLabel 使它符合舊模型的預測"
            ],
            correctIndex: 0,
            explanation: "當環境分布已發生改變（Covariate / Concept Shift），單純重複舊資料或竄改標籤都無效，必須透過持續監測蒐集新分布資料並迭代訓練。"
        ))

        return questions
    }

    // MARK: - Final Training Report (Section 14)

    public static func generateTrainingReport(
        mission: Mission,
        dataset: Dataset,
        healthReport: DatasetHealthReport,
        experiments: [ExperimentRecord],
        testMetrics: EvaluationMetrics?,
        deploymentMetrics: EvaluationMetrics?,
        score: ScoreBreakdown
    ) -> NailongTrainingReport {
        let bestExp = experiments.min {
            $0.restoredCheckpoint.validationMetrics.loss < $1.restoredCheckpoint.validationMetrics.loss
        } ?? experiments.last

        var reqLines = ["關卡目標：\(mission.title)（\(mission.subtitle)）"]
        if let acc = mission.targetTestAccuracy { reqLines.append("• Test Accuracy ≥ \(Int((acc * 100).rounded()))%") }
        if let rec = mission.targetTestRecall { reqLines.append("• Test Recall ≥ \(Int((rec * 100).rounded()))%") }
        if let prec = mission.targetTestPrecision { reqLines.append("• Test Precision ≥ \(Int((prec * 100).rounded()))%") }
        if let f1 = mission.targetTestF1 { reqLines.append("• Test F1-score ≥ \(Int((f1 * 100).rounded()))%") }

        let dataSummary = """
        資料集類型：\(dataset.type.displayName)（版本 v\(dataset.version)），共 \(healthReport.totalCount) 筆（Train \(healthReport.trainingCount) / Val \(healthReport.validationCount) / Test \(healthReport.testCount)）。
        分割方式：\(dataset.splitRatio.displayName)，Stratified=\(dataset.isStratified ? "開啟" : "關閉")，Group-aware=\(dataset.isGroupAware ? "開啟" : "關閉")。
        清洗統計：檢查標註 \(dataset.reviewedCount) 筆、修正標註 \(dataset.relabeledCount) 筆、移除重複 \(dataset.removedDuplicateCount) 筆、處理缺失 \(dataset.handledMissingCount) 筆、Training 平衡補樣 \(dataset.balancedClassCount) 筆、額外蒐集 \(dataset.collectedExtraCount) 筆。
        洩漏檢測：\(healthReport.leakage.summary)
        """

        let modelRationale: String
        let hpSummary: String
        if let exp = bestExp {
            modelRationale = "採用 \(exp.configuration.modelType.displayName)（容量係數 C=\(exp.configuration.modelType.memoryCapacity)，運算係數 \(exp.configuration.modelType.computeCostFactor)x）。\(exp.configuration.modelType.summaryDescription)"
            hpSummary = "Learning Rate=\(exp.configuration.learningRate), Epochs=\(exp.configuration.epochs), Batch Size=\(exp.configuration.batchSize), Regularization=\(exp.configuration.regularization), Early Stopping=\(exp.configuration.earlyStoppingEnabled ? "開啟 (Patience \(exp.configuration.patience))" : "關閉"), Threshold=\(String(format: "%.2f", exp.restoredCheckpoint.threshold))"
        } else {
            modelRationale = "未紀錄有效模型配置。"
            hpSummary = "無超參數紀錄。"
        }

        let expLines = experiments.map { exp -> String in
            let vAcc = exp.restoredCheckpoint.validationMetrics.accuracy.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
            return "實驗 #\(exp.experimentNumber)：\(exp.configuration.modelType.shortName) | LR=\(exp.configuration.learningRate) | Restored E\(exp.restoredCheckpoint.epoch) (Best E\(exp.bestCheckpoint.epoch) / Last E\(exp.finalCheckpoint.epoch)) | Val Loss=\(String(format: "%.3f", exp.restoredCheckpoint.validationMetrics.loss)) | Val Acc=\(vAcc) | Actual CU=\(exp.actualComputeUnitsUsed)"
        }.joined(separator: "\n")

        let diagLines = (bestExp?.diagnosisFindings ?? []).map { "• \($0.title)：\($0.explanation)" }.joined(separator: "\n")

        let testSummary: String
        if let test = testMetrics {
            let acc = test.accuracy.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
            let prec = test.precision.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
            let rec = test.recall.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
            let f1 = test.f1Score.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
            testSummary = "Loss=\(String(format: "%.3f", test.loss)) | Accuracy=\(acc) | Precision=\(prec) | Recall=\(rec) | F1=\(f1)\nConfusion Matrix: TP=\(test.confusionMatrix.tp), TN=\(test.confusionMatrix.tn), FP=\(test.confusionMatrix.fp), FN=\(test.confusionMatrix.fn)"
        } else {
            testSummary = "尚未執行獨立 Test Dataset 評估。"
        }

        var monitorText = "建議於部署後定期監測輸入特徵分布偏移（Covariate Shift）與預測正類比例變化，並保存新資料以便必要時重新訓練。"
        if let deploy = deploymentMetrics, let deployAcc = deploy.accuracy {
            monitorText += "\n本次部署後 Distribution Shift 實測 Accuracy 為 \(String(format: "%.1f%%", deployAcc * 100))。"
        }

        let oralOutline = [
            "1. 問題定義與資料現況：說明本任務目標（\(mission.title)）及初始資料存在的雜訊／重複／不平衡特徵。",
            "2. 資料處理與防洩漏策略：說明為何採用 \(dataset.isGroupAware ? "Group-aware " : "")分割與訓練集專屬處理，確保 Test Set 完全隔離。",
            "3. 模型與超參數演進：對比你執行的 \(experiments.count) 輪實驗數據，說明控制變因下為何選擇最終配置。",
            "4. 診斷與評估取捨：說明如何解讀 Learning Curve、Confusion Matrix 與 Threshold 對 Precision/Recall 的影響。",
            "5. 上線監測與模擬限制認知：描述面對 Distribution Shift 時的再訓練循環，並明確區分真實 ML 評估指標與遊戲經驗模擬公式（本模擬器不執行真實反向傳播）。"
        ]

        return NailongTrainingReport(
            missionTitle: mission.title,
            generatedAt: Date(),
            taskRequirements: reqLines.joined(separator: "\n"),
            datasetProcessingSummary: dataSummary,
            modelSelectionRationale: modelRationale,
            hyperparameterSummary: hpSummary,
            keyExperimentResults: expLines.isEmpty ? "尚無實驗紀錄" : expLines,
            diagnosisAndStrategy: diagLines.isEmpty ? "訓練狀態健康，無異常警訊。" : diagLines,
            finalTestMetricsSummary: testSummary + "\n總分：\(String(format: "%.1f", score.finalScore))（\(score.isPassed ? "通關" : "未達標")）",
            monitoringRecommendations: monitorText,
            oralDefenseOutline: oralOutline
        )
    }

    private final class BundleToken {}

    // Compiled-in fallback matching `missions.json` so unit tests & bundle edge cases never fail.
    public static let fallbackMissions: [Mission] = [
        Mission(
            id: "ch0", chapterNumber: 0, title: "Hello, nailong", subtitle: "初見資料與第一次模型訓練", mode: .story,
            briefingStory: "歡迎來到 AI Awakening 實驗室！帶 nailong 認識線性分類世界，觀察訓練前後的決策邊界與 Loss 變化。",
            learningObjectives: ["觀察未訓練模型（Epoch 0）表現", "完成第一次模型訓練", "比較訓練前後的 Loss 與 Decision Boundary"],
            datasetType: .linear, baseRule: .linear, initialSampleCount: 300, labelNoiseRatio: 0, duplicateRatio: 0, missingRatio: 0,
            initialSplitRatio: .r60_20_20, preSplit: true, allowedModels: [.linearClassifier],
            defaultConfiguration: ModelConfiguration(modelType: .linearClassifier, learningRate: 0.03, epochs: 20, batchSize: 16),
            isModelLocked: true, isHyperparamLocked: true, unlockedHyperparams: [],
            initialCredits: 9999, initialComputeUnits: 9999, isUnlimitedResources: true, timeLimitSeconds: nil,
            minExperimentsRequired: 1, minDistinctModelsRequired: 1, targetValidationAccuracy: 0.85, targetTestAccuracy: 0.80,
            targetTestRecall: nil, targetTestPrecision: nil, targetTestF1: nil,
            requiresOverfittingImprovement: false, requiresLeakageFree: false, requiresBaselineInspection: false,
            supportsDistributionShift: false, isImbalancedScoring: false, fixedScenarioSeed: 10001
        ),
        Mission(
            id: "ch1", chapterNumber: 1, title: "The Data Lab", subtitle: "資料清洗、標註檢查與避免 Data Leakage", mode: .story,
            briefingStory: "感測器資料含 15% 錯誤標註、10% 重複與 5% 缺失值！請在資料室清理並正確分割資料集。",
            learningObjectives: ["處理缺失值與重複資料", "使用 Group-aware 與 Stratified Split", "避免 Data Leakage"],
            datasetType: .noisy, baseRule: .linear, initialSampleCount: 300, labelNoiseRatio: 0.15, duplicateRatio: 0.10, missingRatio: 0.05,
            initialSplitRatio: .r60_20_20, preSplit: false, allowedModels: [.linearClassifier],
            defaultConfiguration: ModelConfiguration(modelType: .linearClassifier, learningRate: 0.03, epochs: 20, batchSize: 16),
            isModelLocked: true, isHyperparamLocked: false, unlockedHyperparams: [.learningRate, .epochs],
            initialCredits: 1000, initialComputeUnits: 1000, isUnlimitedResources: false, timeLimitSeconds: nil,
            minExperimentsRequired: 1, minDistinctModelsRequired: 1, targetValidationAccuracy: 0.78, targetTestAccuracy: 0.75,
            targetTestRecall: nil, targetTestPrecision: nil, targetTestF1: nil,
            requiresOverfittingImprovement: false, requiresLeakageFree: true, requiresBaselineInspection: false,
            supportsDistributionShift: false, isImbalancedScoring: false, fixedScenarioSeed: 10002
        ),
        Mission(
            id: "ch2", chapterNumber: 2, title: "Building the Brain", subtitle: "模型容量與非線性分類邊界", mode: .story,
            briefingStory: "本關採用 XOR 非線性資料分布（f(x,y) = x × y），比較 Linear Classifier 與 Neural Network 的表現與成本。",
            learningObjectives: ["觀察線性模型在 XOR 上的限制", "比較至少兩種模型", "達成 80% 以上 Validation Accuracy"],
            datasetType: .nonLinear, baseRule: .nonLinear, initialSampleCount: 300, labelNoiseRatio: 0, duplicateRatio: 0, missingRatio: 0,
            initialSplitRatio: .r60_20_20, preSplit: true, allowedModels: [.linearClassifier, .smallNeuralNetwork, .largeNeuralNetwork],
            defaultConfiguration: ModelConfiguration(modelType: .linearClassifier, learningRate: 0.01, epochs: 40, batchSize: 16),
            isModelLocked: false, isHyperparamLocked: false, unlockedHyperparams: [.learningRate, .epochs],
            initialCredits: 1000, initialComputeUnits: 1000, isUnlimitedResources: false, timeLimitSeconds: nil,
            minExperimentsRequired: 2, minDistinctModelsRequired: 2, targetValidationAccuracy: 0.80, targetTestAccuracy: 0.80,
            targetTestRecall: nil, targetTestPrecision: nil, targetTestF1: nil,
            requiresOverfittingImprovement: false, requiresLeakageFree: true, requiresBaselineInspection: false,
            supportsDistributionShift: false, isImbalancedScoring: false, fixedScenarioSeed: 10003
        ),
        Mission(
            id: "ch3", chapterNumber: 3, title: "The Training Chamber", subtitle: "控制變因與超參數調校實驗", mode: .story,
            briefingStory: "固定資料集與隨機種子，調整 Learning Rate、Epoch 與 Batch Size 完成至少兩次控制變因實驗。",
            learningObjectives: ["辨識 LR 過小與過大現象", "理解 Batch Size 影響", "找出穩定收斂設定"],
            datasetType: .nonLinear, baseRule: .nonLinear, initialSampleCount: 300, labelNoiseRatio: 0.02, duplicateRatio: 0, missingRatio: 0,
            initialSplitRatio: .r60_20_20, preSplit: true, allowedModels: [.smallNeuralNetwork, .largeNeuralNetwork],
            defaultConfiguration: ModelConfiguration(modelType: .smallNeuralNetwork, learningRate: 0.0001, epochs: 20, batchSize: 32),
            isModelLocked: false, isHyperparamLocked: false, unlockedHyperparams: [.learningRate, .epochs, .batchSize],
            initialCredits: 1000, initialComputeUnits: 1200, isUnlimitedResources: false, timeLimitSeconds: nil,
            minExperimentsRequired: 2, minDistinctModelsRequired: 1, targetValidationAccuracy: 0.80, targetTestAccuracy: 0.80,
            targetTestRecall: nil, targetTestPrecision: nil, targetTestF1: nil,
            requiresOverfittingImprovement: false, requiresLeakageFree: true, requiresBaselineInspection: false,
            supportsDistributionShift: false, isImbalancedScoring: false, fixedScenarioSeed: 10004
        ),
        Mission(
            id: "ch4", chapterNumber: 4, title: "The Illusion of Intelligence", subtitle: "識別 Overfitting 與防止死記硬背", mode: .story,
            briefingStory: "約 80 筆訓練樣本含 20% 錯標與 Large NN 訓練 80 Epochs。觀察過擬合曲線並透過資料、模型、Regularization 或 Early Stopping 改善。",
            learningObjectives: ["判讀 Overfitting 學習曲線", "理解高容量模型記憶雜訊風險", "改善 Validation Loss"],
            datasetType: .noisy, baseRule: .linear, initialSampleCount: 134, labelNoiseRatio: 0.20, duplicateRatio: 0, missingRatio: 0,
            initialSplitRatio: .r60_20_20, preSplit: true, allowedModels: [.linearClassifier, .smallNeuralNetwork, .largeNeuralNetwork],
            defaultConfiguration: ModelConfiguration(modelType: .largeNeuralNetwork, learningRate: 0.01, epochs: 80, batchSize: 16),
            isModelLocked: false, isHyperparamLocked: false, unlockedHyperparams: [.learningRate, .epochs, .batchSize, .regularization, .earlyStopping],
            initialCredits: 1000, initialComputeUnits: 1500, isUnlimitedResources: false, timeLimitSeconds: nil,
            minExperimentsRequired: 2, minDistinctModelsRequired: 1, targetValidationAccuracy: 0.72, targetTestAccuracy: 0.70,
            targetTestRecall: nil, targetTestPrecision: nil, targetTestF1: nil,
            requiresOverfittingImprovement: true, requiresLeakageFree: true, requiresBaselineInspection: false,
            supportsDistributionShift: false, isImbalancedScoring: false, fixedScenarioSeed: 10005
        ),
        Mission(
            id: "ch5", chapterNumber: 5, title: "The Reality Check", subtitle: "類別不平衡、Recall 與 Threshold 權衡", mode: .story,
            briefingStory: "10% 正類、90% 負類的不平衡任務！先檢視全負類 Baseline，再訓練模型並調整 Threshold 使 Recall ≥ 0.80、Precision ≥ 0.60。",
            learningObjectives: ["理解 90% Accuracy 陷阱", "觀察 Precision 與 Recall", "於 Validation 調整 Threshold"],
            datasetType: .imbalanced, baseRule: .linear, initialSampleCount: 300, labelNoiseRatio: 0.02, duplicateRatio: 0, missingRatio: 0,
            initialSplitRatio: .r60_20_20, preSplit: true, allowedModels: [.linearClassifier, .smallNeuralNetwork, .largeNeuralNetwork],
            defaultConfiguration: ModelConfiguration(modelType: .smallNeuralNetwork, learningRate: 0.01, epochs: 40, batchSize: 16, regularization: 0.1, earlyStoppingEnabled: true, patience: 5),
            isModelLocked: false, isHyperparamLocked: false, unlockedHyperparams: [.learningRate, .epochs, .batchSize, .regularization, .earlyStopping, .threshold],
            initialCredits: 1000, initialComputeUnits: 1200, isUnlimitedResources: false, timeLimitSeconds: nil,
            minExperimentsRequired: 1, minDistinctModelsRequired: 1, targetValidationAccuracy: nil, targetTestAccuracy: nil,
            targetTestRecall: 0.80, targetTestPrecision: 0.60, targetTestF1: nil,
            requiresOverfittingImprovement: false, requiresLeakageFree: true, requiresBaselineInspection: true,
            supportsDistributionShift: false, isImbalancedScoring: true, fixedScenarioSeed: 10006
        ),
        Mission(
            id: "ch6", chapterNumber: 6, title: "The Awakening of nailong", subtitle: "完整生命週期實戰與上線監測", mode: .story,
            briefingStory: "在有限預算與算力下獨立完成清理、訓練、評估、部署並觀察 Distribution Shift 與完成 Research Defense！",
            learningObjectives: ["整合全流程決策", "遵守 Test 隔離與零洩漏", "觀察部署後 Distribution Shift"],
            datasetType: .noisy, baseRule: .nonLinear, initialSampleCount: 300, labelNoiseRatio: 0.10, duplicateRatio: 0.08, missingRatio: 0.05,
            initialSplitRatio: .r60_20_20, preSplit: false, allowedModels: [.linearClassifier, .smallNeuralNetwork, .largeNeuralNetwork],
            defaultConfiguration: ModelConfiguration(modelType: .smallNeuralNetwork, learningRate: 0.01, epochs: 40, batchSize: 16, regularization: 0.1, earlyStoppingEnabled: true, patience: 5),
            isModelLocked: false, isHyperparamLocked: false, unlockedHyperparams: [.learningRate, .epochs, .batchSize, .regularization, .earlyStopping, .threshold],
            initialCredits: 900, initialComputeUnits: 900, isUnlimitedResources: false, timeLimitSeconds: nil,
            minExperimentsRequired: 1, minDistinctModelsRequired: 1, targetValidationAccuracy: 0.78, targetTestAccuracy: 0.78,
            targetTestRecall: nil, targetTestPrecision: nil, targetTestF1: 0.75,
            requiresOverfittingImprovement: false, requiresLeakageFree: true, requiresBaselineInspection: false,
            supportsDistributionShift: true, isImbalancedScoring: false, fixedScenarioSeed: 10007
        ),
        Mission(
            id: "challenge", chapterNumber: 99, title: "Challenge Mode", subtitle: "限時資源與隨機突發事件挑戰賽", mode: .challenge,
            briefingStory: "限時 360 秒的官方挑戰賽，固定 Scenario Seed 與隨機事件考驗你的資源調度與建模決策！",
            learningObjectives: ["限時高效建模", "應對隨機研究事件", "爭取有效排行榜高分"],
            datasetType: .noisy, baseRule: .nonLinear, initialSampleCount: 300, labelNoiseRatio: 0.12, duplicateRatio: 0.08, missingRatio: 0.05,
            initialSplitRatio: .r60_20_20, preSplit: false, allowedModels: [.linearClassifier, .smallNeuralNetwork, .largeNeuralNetwork],
            defaultConfiguration: ModelConfiguration(modelType: .smallNeuralNetwork, learningRate: 0.01, epochs: 40, batchSize: 16, regularization: 0.1, earlyStoppingEnabled: true, patience: 5),
            isModelLocked: false, isHyperparamLocked: false, unlockedHyperparams: [.learningRate, .epochs, .batchSize, .regularization, .earlyStopping, .threshold],
            initialCredits: 1000, initialComputeUnits: 1000, isUnlimitedResources: false, timeLimitSeconds: 360,
            minExperimentsRequired: 1, minDistinctModelsRequired: 1, targetValidationAccuracy: 0.78, targetTestAccuracy: 0.76,
            targetTestRecall: nil, targetTestPrecision: nil, targetTestF1: 0.74,
            requiresOverfittingImprovement: false, requiresLeakageFree: true, requiresBaselineInspection: false,
            supportsDistributionShift: true, isImbalancedScoring: false, fixedScenarioSeed: 20260401
        ),
        Mission(
            id: "sandbox", chapterNumber: 100, title: "Sandbox Mode", subtitle: "自由實驗室：無時間與資源限制", mode: .sandbox,
            briefingStory: "自由切換資料集與超參數，測試任何想驗證的機器學習因果假設！",
            learningObjectives: ["自由探索資料分布與模型行為", "控制變因比較實驗"],
            datasetType: .nonLinear, baseRule: .nonLinear, initialSampleCount: 300, labelNoiseRatio: 0.05, duplicateRatio: 0.05, missingRatio: 0.03,
            initialSplitRatio: .r60_20_20, preSplit: false, allowedModels: [.linearClassifier, .smallNeuralNetwork, .largeNeuralNetwork],
            defaultConfiguration: ModelConfiguration(modelType: .smallNeuralNetwork, learningRate: 0.01, epochs: 40, batchSize: 16, regularization: 0.1, earlyStoppingEnabled: false, patience: 5),
            isModelLocked: false, isHyperparamLocked: false, unlockedHyperparams: [.learningRate, .epochs, .batchSize, .regularization, .earlyStopping, .threshold],
            initialCredits: 99999, initialComputeUnits: 99999, isUnlimitedResources: true, timeLimitSeconds: nil,
            minExperimentsRequired: 1, minDistinctModelsRequired: 1, targetValidationAccuracy: nil, targetTestAccuracy: nil,
            targetTestRecall: nil, targetTestPrecision: nil, targetTestF1: nil,
            requiresOverfittingImprovement: false, requiresLeakageFree: false, requiresBaselineInspection: false,
            supportsDistributionShift: true, isImbalancedScoring: false, fixedScenarioSeed: nullFallbackSeed
        )
    ]

    private static let nullFallbackSeed: UInt64? = nil
}
