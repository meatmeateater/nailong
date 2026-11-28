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

        // 5. Controlled-variable experiment check for multi-experiment chapters (P2-11; Ch0 uses beginner contrast check below)
        if mission.minExperimentsRequired >= 2 && mission.minDistinctModelsRequired <= 1 && !mission.requiresOverfittingImprovement && mission.id != "ch0" {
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

        // 11. Chapter 0 improvement & beginner two-run parameter contrast check
        if mission.id == "ch0" {
            var uniqueConfigs: [ModelConfiguration] = []
            for exp in experiments where !uniqueConfigs.contains(exp.configuration) {
                uniqueConfigs.append(exp.configuration)
            }
            checks.append(MissionRequirementCheck(
                id: "req_ch0_param_contrast",
                description: "完成至少 2 次不同超參數配置的對照訓練（親自體會參數影響）",
                isMet: experiments.count >= 2 && uniqueConfigs.count >= 2,
                detail: uniqueConfigs.count >= 2
                    ? "已比較 \(uniqueConfigs.count) 組不同超參數配置（共 \(experiments.count) 次實驗）"
                    : "目前僅有 \(uniqueConfigs.count) 組不重複配置：請先完成預設實驗，再用 Replay 調整 LR／Epochs／Batch Size 進行第 2 次對照"
            ))

            if let exp = experiments.last, let firstSnap = exp.snapshots.first, let lastSnap = exp.snapshots.last {
                let improved = lastSnap.validationAccuracy > firstSnap.validationAccuracy || lastSnap.validationLoss < firstSnap.validationLoss
                checks.append(MissionRequirementCheck(
                    id: "req_ch0_improve",
                    description: "觀察訓練前後的 Loss 下降與分類能力改善",
                    isMet: improved,
                    detail: "Epoch 0 Acc \(String(format: "%.1f%%", firstSnap.validationAccuracy * 100)) → 訓練後 \(String(format: "%.1f%%", lastSnap.validationAccuracy * 100))"
                ))
            }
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
        let valAccText = latest.flatMap(\.restoredCheckpoint.validationMetrics.accuracy).map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
        let lrText = latest.map { String($0.configuration.learningRate) } ?? "0.01"
        let batchText = latest.map { "\($0.configuration.batchSize)" } ?? "16"
        let epochsText = latest.map { "\($0.configuration.epochs)" } ?? "20"

        let chapterSeed = (mission.fixedScenarioSeed ?? dataset.datasetSeed)
            ^ (UInt64(max(1, mission.chapterNumber + 1)) &* 0x9E37_79B9_7F4A_7C15)

        let hasOverfitHistory = experiments.contains { exp in
            exp.diagnosisFindings.contains { $0.category == .overfitting }
        }
        let hasUnstableHistory = experiments.contains { exp in
            exp.diagnosisFindings.contains { $0.category == .unstableTraining }
        }

        switch mission.id {
        case "ch0":
            let epoch0Acc = experiments.first?.snapshots.first.map { String(format: "%.1f%%", $0.validationAccuracy * 100) } ?? "約 50%"
            return [
                makeShuffledQuestion(
                    id: "def_ch0_split",
                    category: .workflowOrdering,
                    prompt: "在資料處理室看到的 Training、Validation 與 Test 三個集合分別扮演什麼角色？",
                    evidenceContext: "你在 Chapter 0 共使用了 \(healthReport.totalCount) 筆資料（比例 \(dataset.splitRatio.displayName)：Training \(healthReport.trainingCount) / Validation \(healthReport.validationCount) / Test \(healthReport.testCount)）。",
                    correctOption: "Training 讓模型學習規則；Validation 用於觀察表現與重調超參數；Test 全程保密，直到最後一次性檢驗真正泛化能力",
                    distractors: [
                        "三個集合內容完全相同，只是為了把訓練動畫放慢三倍",
                        "Test 用於反覆調參數拿最高分，Training 留到最後再打開",
                        "Validation 比 Test 更重要，所以必須對玩家隱藏 Validation 標籤"
                    ],
                    explanation: "只有把 Training（練習題）、Validation（模擬考）與 Test（保密期末考）職責分開，才能避免調參時無意間針對考題作弊。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_ch0_epoch0_loss",
                    category: .curveReading,
                    prompt: "為什麼剛進入訓練頁（Epoch 0）時 Loss 偏高、Accuracy 接近 50%，而正確訓練後 Loss 會下降且決策直線能分開兩類點？",
                    evidenceContext: "你的實驗起點 Epoch 0 Val Accuracy 為 \(epoch0Acc)，最新實驗最終 Val Accuracy 為 \(valAccText)（Val Loss \(valLossText)）。",
                    correctOption: "Epoch 0 參數為隨機初始化尚未看過資料；訓練透過反覆比對 Training 標籤修正邊界，降低預測機率與真實標籤的誤差（Loss）",
                    distractors: [
                        "因為 Loss 的定義就是「答對比例」，所以訓練越久 Loss 應該越低",
                        "因為 Epoch 0 預設會故意把所有點預測成同一類來節省算力",
                        "因為 Validation Set 在訓練中直接參與計算梯度更新直線斜率"
                    ],
                    explanation: "Loss 衡量機率預測與標籤的誤差大小（越低越好）；訓練會依 Training 樣本調整邊界，讓兩類樣本各自落到直線的正確一側。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_ch0_lr_epochs",
                    category: .causalReasoning,
                    prompt: "在本次兩組對照實驗中，Learning Rate (η) 與 Epochs 是如何互相影響模型學習的？",
                    evidenceContext: "你在 Chapter 0 完成了 \(experiments.count) 次實驗（最新配置：LR = \(lrText)、Epochs = \(epochsText)）。",
                    correctOption: "Learning Rate 決定每步跨出的幅度、Epochs 決定走幾輪：LR 太小又只跑很少輪會來不及學會，LR 過大則容易跨過最佳點而震盪",
                    distractors: [
                        "Learning Rate 只控制畫面動畫播放速度（1x / 4x），完全不影響分類準確率",
                        "Epochs 越少代表模型學得越精簡，因此 5 Epochs 永遠比 20 Epochs 更準確",
                        "Learning Rate 設到最大（1.0）就能省去所有 Epochs，一瞬間達成 100% 準確率"
                    ],
                    explanation: "超參數彼此連動：步幅（LR）過小需搭配非常多 Epochs 才能慢慢收斂；步幅過大則會來回震盪甚至發散；適中 LR 搭配合理輪數才能穩定學會。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_ch0_batch_size",
                    category: .metricSelection,
                    prompt: "調整 Batch Size 時，對每一次訓練的更新次數、曲線波動與預估運算成本（Compute Units）會產生什麼連鎖變化？",
                    evidenceContext: "你在最新實驗設定 Batch Size = \(batchText)、預估單輪與整體成本會隨每輪更新次數連動改變。",
                    correctOption: "Batch Size 越小，每個 Epoch 切出的更新次數越多，預估 Compute Units 較高且訓練曲線波動較明顯；越大則單輪較省算力但更新次數減少",
                    distractors: [
                        "Batch Size 是用來決定要把幾% 資料切進 Test Dataset 的參數",
                        "Batch Size 越小完全不耗 Compute Units，而且曲線一定比大 Batch 更平滑",
                        "Batch Size 改變後會永久修改資料集裡每一筆樣本的座標特徵"
                    ],
                    explanation: "小 Batch 讓每個 Epoch 執行更多次小步更新（增加算力消耗與梯度／更新雜訊），大 Batch 則每次看較多樣本、更新次數較少。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_ch0_test_isolation",
                    category: .improvementStrategy,
                    prompt: "為什麼按下「提交最終測試」評估 Test Dataset 之後，系統會鎖定模型與超參數、不讓你看完考題分數再改一次參數重考同一份測驗？",
                    evidenceContext: "這關你已完成 \(experiments.count) 次參數對照，並已執行最終 Test Dataset 評估。",
                    correctOption: "為維持 Test Dataset 的獨立客觀性（Test Isolation）：若看了最終分數再回頭調參數，Test 就退化成另一份 Validation 失去公信力",
                    distractors: [
                        "因為 Test Dataset 的資料只能讀取一次，讀完後檔案就會從硬碟永久刪除",
                        "因為這代表訓練已經結束，即使在後續關卡也無法再開新實驗",
                        "因為提交測試時系統順便把 Training Label 全部改寫為 1"
                    ],
                    explanation: "正式測試必須是一次性驗證；若要再度衝刺正式評分，必須使用未曝光過的新獨立 Test Dataset 重新訓練與評估。",
                    seed: chapterSeed
                )
            ]

        case "ch1":
            return [
                makeShuffledQuestion(
                    id: "def_workflow",
                    category: .workflowOrdering,
                    prompt: "在處理含有雜訊與重複樣本的真實感測資料時，最正確的工作流程順序為何？",
                    evidenceContext: "你在 \(mission.title) 共處理了 \(healthReport.totalCount) 筆資料（\(dataset.splitRatio.displayName)），並完成 \(experiments.count) 次實驗。",
                    correctOption: "資料清理與防洩漏分割 → 模型訓練 → Validation 檢視與調整 → 獨立 Test 一次性評估 → 部署",
                    distractors: [
                        "先對全部資料做隨機分割後都不清理，直接看 Test 分數挑選最佳訓練輪數",
                        "用 Validation 訓練模型，再用 Training 計算 Test Accuracy",
                        "先用所有含 Test 的資料統計平均數補值，再直接拿 Test 當作訓練集"
                    ],
                    explanation: "先清理重複與缺失並以正確策略分割資料，再於 Training 上訓練、Validation 上評估，最後才交由獨立 Test 驗收。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_ch1_noise_clean",
                    category: .curveReading,
                    prompt: "面對約 15% 錯誤標註、10% 重複與 5% 缺失值的資料集時，為何單靠增加 Epochs 無法獲得乾淨資料的表現？",
                    evidenceContext: "最新實驗 Training Loss \(trainLossText)，Validation Loss \(valLossText)（Val Acc \(valAccText)）。",
                    correctOption: "錯誤標註與缺失雜訊會誤導模型學到偏差規則（Garbage In, Garbage Out），必須回到資料室進行清理與修正",
                    distractors: [
                        "因為增加 Epochs 會自動刪除所有重複與缺失資料",
                        "因為 Linear Classifier 只要超過 10 Epochs 就會自動修正錯標標籤",
                        "因為 Validation Loss 永遠只看樣本總筆數，與標註品質無關"
                    ],
                    explanation: "資料品質決定模型上限；雜訊與錯誤標註必須透過資料工程清理，而非單純拉長訓練。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_ch1_imputation",
                    category: .causalReasoning,
                    prompt: "在資料已經分割為 Training / Validation / Test 後，為何缺失值平均數補值只能使用「Training Dataset」的統計量？",
                    evidenceContext: "你的資料集版本為 v\(dataset.version)，已處理缺失資料筆數：\(dataset.handledMissingCount) 筆。",
                    correctOption: "若把 Validation 或 Test 的平均值混入 Training 補值參數，會把未知考題的分布資訊提前洩漏（Data Leakage）給訓練集",
                    distractors: [
                        "因為 Validation 與 Test 在分割後都沒有 featureX 與 featureY 數值",
                        "因為 Training 的平均數保證永遠等於 0.000",
                        "因為若讀取 Validation 平均數會讓程式碼出現除零錯誤"
                    ],
                    explanation: "任何前處理統計量（補值平均數、標準化參數）在分割後都必須嚴格只由 Training 估計，才符合無洩漏原則。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_metric_leakage",
                    category: .metricSelection,
                    prompt: "若 Training 與 Validation（或 Test）之間共有多組相同 sourceID 或重複樣本，會對評估指標造成什麼影響？",
                    evidenceContext: "本任務檢測狀態：\(healthReport.leakage.summary)",
                    correctOption: "模型會因見過極相似的重複樣本而使驗證指標過度樂觀，無法真實反映對全新資料的泛化力",
                    distractors: [
                        "會讓 Binary Cross-Entropy Loss 強制變成無限大",
                        "只會讓動畫速度變慢，不會影響 Validation Accuracy",
                        "會自動幫模型消除錯誤標註帶來的影響"
                    ],
                    explanation: "Data Leakage 讓驗證或測試集失去獨立性，導致評估分數虛高失真。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_ch1_split_options",
                    category: .improvementStrategy,
                    prompt: "在分割資料時同時開啟 Stratified Split 與 Group-aware Split 各自解決了什麼問題？",
                    evidenceContext: "目前設定：Stratified = \(dataset.isStratified ? "開啟" : "關閉")，Group-aware = \(dataset.isGroupAware ? "開啟" : "關閉")。",
                    correctOption: "Stratified 維持各集合的正負類比例一致；Group-aware 確保同一原始來源或重複群組不會橫跨不同集合造成洩漏",
                    distractors: [
                        "Stratified 用來放大 Learning Rate；Group-aware 用來加快動畫倍速",
                        "兩者都會強制把全部樣本放入 Training，不保留 Validation 與 Test",
                        "Stratified 專門刪除錯標樣本；Group-aware 專門修補缺失值"
                    ],
                    explanation: "配合這兩項分割選項能同時維持評估代表性並防止重複樣本跨集合洩漏。",
                    seed: chapterSeed
                )
            ]

        case "ch2":
            return [
                makeShuffledQuestion(
                    id: "def_ch2_workflow",
                    category: .workflowOrdering,
                    prompt: "在比較 Linear Classifier 與 Neural Network 表現時，應依據哪個流程選出最終提交模型？",
                    evidenceContext: "你在 Chapter 2 比較了 \(Set(experiments.map(\.configuration.modelType)).count) 種模型架構並完成 \(experiments.count) 次實驗。",
                    correctOption: "在相同資料切分下於 Training 訓練候選模型，透過 Validation 指標與運算成本比較選出贏家後，再一次交由 Test 驗證",
                    distractors: [
                        "把每個候選模型都先送進 Test Dataset 跑一次，直接挑 Test 分數最高的那個當答案",
                        "永遠忽略所有圖表與指標，直接挑選名字聽起來最大的模型",
                        "用 Linear Classifier 在 Test 上訓練，再讓 Neural Network 在 Validation 上微調"
                    ],
                    explanation: "候選模型選擇屬於模型開發決策，必須使用 Validation 比較，絕不能用 Test 反覆挑選。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_curve_general",
                    category: .curveReading,
                    prompt: "在本任務觀察 Linear Classifier 訓練曲線時，為何不能單憑 Generalization Gap（Train Acc - Val Acc）接近 0 就斷定模型表現優良？",
                    evidenceContext: "最新模型（\(modelName)）的 Restored Validation Loss 為 \(valLossText)、Val Acc 為 \(valAccText)。",
                    correctOption: "若模型發生 Underfitting 或容量不足，Training 與 Validation 表現可能同時很差（例如都在 50% 上下），兩者落差也很小",
                    distractors: [
                        "因為 Accuracy 總是嚴格等於 1 - Loss",
                        "因為只要把 Epochs 調成 80 就保證能解決所有線性不可分問題",
                        "因為 Generalization Gap 是用 Test Label 減去 Training Label 算出的"
                    ],
                    explanation: "欠擬合或模型容量受限時，訓練與驗證同步表現不佳，因此低 Gap 並不代表學會任務。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_causal_nonlinear",
                    category: .causalReasoning,
                    prompt: "在本次非線性（XOR 類型）資料分布下，為什麼 Linear Classifier 的分類準確率會明顯受限？",
                    evidenceContext: "本任務資料規則呈現對角象限分布（f(x, y) = x × y），你最終使用了 \(modelName)。",
                    correctOption: "Linear Classifier 只能形成單一線性邊界（wₓx + wᵧy + b = 0），無法同時切分對角線上的兩個正類象限",
                    distractors: [
                        "Linear Classifier 的預設 Learning Rate 太小所以永遠沒辦法收斂",
                        "Linear Classifier 只能處理含有缺失值的資料集",
                        "Linear Classifier 因為算力耗盡而被迫在 Epoch 1 停止"
                    ],
                    explanation: "XOR 問題並非線性可分，單一直線必然分錯至少一個象限，必須使用具非線性表達力的神經網路模型。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_ch2_capacity_cost",
                    category: .metricSelection,
                    prompt: "既然 Large Neural Network 容量最大，為什麼在設計實驗時不該盲目所有任務都選最大模型？",
                    evidenceContext: "Small NN 算力倍率為 2.0x、Large NN 為 4.0x；資源效率佔最終總分 15%。",
                    correctOption: "高容量模型每輪消耗更多 Compute Units，且在小樣本或含雜訊任務更容易死記雜訊（Overfitting），應考量性價比",
                    distractors: [
                        "因為 Large Neural Network 只能做二元分類且無法訓練超過 20 Epochs",
                        "因為 Linear Classifier 的測試分數固定是 Large NN 的兩倍",
                        "因為選 Large Neural Network 會導致 Test Dataset 自動清空"
                    ],
                    explanation: "挑選「足夠解決任務但不過度浪費算力」的模型，兼顧準確率、穩定性與資源效率。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_ch2_strategy",
                    category: .improvementStrategy,
                    prompt: "當一個線性模型在訓練與驗證集上的準確率雙雙卡在 50% 左右，且訓練輪數再多也沒有起色時，最合理的下一步為何？",
                    evidenceContext: "請對照你剛剛在 Chapter 2 比較不同模型後的結果反推策略。",
                    correctOption: "檢視決策邊界與資料分布是否非線性，換用具備較高容量／非線性表達力的模型（如 Small Neural Network）再評估",
                    distractors: [
                        "直接保留 Linear Classifier 並連續重按十次相同參數訓練",
                        "刪除所有負類樣本直到 Training Accuracy 變成 100%",
                        "直接跳過 Validation 提交目前的隨機猜測模型進部署"
                    ],
                    explanation: "模型容量不足（Underfitting due to linear limit）必須透過提升模型表達力解決，而非重複執行相同線性訓練。",
                    seed: chapterSeed
                )
            ]

        case "ch3":
            return [
                makeShuffledQuestion(
                    id: "def_ch3_controlled",
                    category: .workflowOrdering,
                    prompt: "為了真正找出「是哪一個超參數改變導致訓練變好或變差」，一組嚴格的控制變因實驗應該怎麼做？",
                    evidenceContext: "你在 Chapter 3 共進行了 \(experiments.count) 次實驗（最新使用 LR = \(lrText)、Batch Size = \(batchText)、Epochs = \(epochsText)）。",
                    correctOption: "固定同一份 Dataset、資料分割與 Random Seed，每次只改變 1–2 個超參數再對照結果差異",
                    distractors: [
                        "同時重新生成資料集、換模型架構、改 Batch Size 與改變 Learning Rate",
                        "不改變任何設定連按兩次開始訓練，直接拿完全重複的兩份紀錄當作對照",
                        "一邊看 Test Accuracy 一邊改 Validation 的資料切分比例"
                    ],
                    explanation: "只有控制資料與種子固定、單次變動少數因子，才能將實驗曲線的變化正確歸因於該超參數。",
                    seed: chapterSeed
                ),
                hasUnstableHistory
                    ? makeShuffledQuestion(
                        id: "def_curve_unstable",
                        category: .curveReading,
                        prompt: "實驗過程中出現 Validation Loss 劇烈震盪甚至無法收斂，最常見的直接原因為何？",
                        evidenceContext: "你的實驗紀錄中曾出現震盪／發散訊號（最新 LR = \(lrText)）。",
                        correctOption: "Learning Rate 相對基準值過大，造成每次更新步幅過度跨越穩定區域",
                        distractors: [
                            "Batch Size 太大讓每個 Epoch 的更新過於平穩",
                            "資料集裡只有 Linear 分布而不是 XOR",
                            "因為 Validation Set 在訓練前就已獨立分割"
                        ],
                        explanation: "過高 LR 會造成不穩定度 u 升高與劇烈震盪；調低 LR 通常能讓訓練重回平穩收斂。",
                        seed: chapterSeed
                    )
                    : makeShuffledQuestion(
                        id: "def_ch3_lr_curve",
                        category: .curveReading,
                        prompt: "對比兩組 LR 曲線時，如何從曲線形狀分辨「LR 過小」與「LR 過大」？",
                        evidenceContext: "最新實驗 LR = \(lrText)、Restored Train Loss \(trainLossText) / Val Loss \(valLossText)。",
                        correctOption: "LR 過小時 Loss 下降極緩慢、學習進度 q 停滯；LR 過大時曲線會上下劇烈震盪甚至發散",
                        distractors: [
                            "LR 過小會讓算力消耗變成 0；LR 過大會讓模型自動退化成線性模型",
                            "兩者曲線完全一模一樣，只能透過猜測來分辨",
                            "LR 過大一定會讓 Validation Loss 單調平滑降到 0"
                        ],
                        explanation: "LR 決定更新步幅：過小則進展龜速，過大則來回震盪；找出穩定且能於合理輪數收斂的 LR 是調參核心。",
                        seed: chapterSeed
                    ),
                makeShuffledQuestion(
                    id: "def_causal_nonlinear",
                    category: .causalReasoning,
                    prompt: "本章任務仍採用 XOR 分布，為何我們要選擇 Small / Large Neural Network 來配合超參數調校？",
                    evidenceContext: "目前選用架構為 \(modelName)，可透過學習進度 q 與非線性邊界擬合對角象限。",
                    correctOption: "Neural Network 具備非線性邊界表達能力，能同時包夾對角線正負類象限；搭配合適 LR 才能讓潛在能力穩定發揮",
                    distractors: [
                        "因為 Neural Network 不需要調整 Learning Rate 就能無視一切資料規律",
                        "因為 Linear Classifier 無法使用不同的 Batch Size",
                        "因為只有 Neural Network 可以顯示 Loss 數字"
                    ],
                    explanation: "先選對有能力解該問題的模型家族，再用控制變因調校出收斂穩健且省算力的超參數。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_ch3_batch_tradeoff",
                    category: .metricSelection,
                    prompt: "在有限算力下比較 Batch Size（例如 8 vs 32 vs 64）時，應如何權衡選擇？",
                    evidenceContext: "最新設定 Batch Size = \(batchText)，累計已進行 \(experiments.count) 次實驗。",
                    correctOption: "較小 Batch（如 8）每輪更新多、收斂步幅快但波動大且算力貴；較大 Batch（如 32/64）省算力與波動小但推進較慢，常選折衷值（如 16/32）",
                    distractors: [
                        "Batch Size 只影響圖表顏色，對每輪 Compute Cost 毫無關聯",
                        "Batch Size 越小一定越省算力，且永遠不會產生任何雜訊波動",
                        "Batch Size = 64 會讓每輪參數更新次數增加為 64 倍"
                    ],
                    explanation: "Batch Size 決定每輪更新次數 = ceil(N / BatchSize)，同時牽動訓練效率、曲線穩定度與 Compute Cost。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_ch3_strategy",
                    category: .improvementStrategy,
                    prompt: "在控制變因測試中發現目前配置讓 nailong 出現嚴重震盪停機時，下一步最有效且科學的修正做法為何？",
                    evidenceContext: "結合本關控制變因目標思考下一步微調策略。",
                    correctOption: "按 Replay 保留相同資料與 Seed，單獨將 Learning Rate 往下調一至兩檔（例如調回 0.01）再次驗證是否恢復平穩收斂",
                    distractors: [
                        "維持過高 LR 不變，把 Epochs 再增加一倍賭它會自己變穩",
                        "直接跳過重新訓練，拿發散的 Checkpoint 送進部署",
                        "在完全不記錄的原因下一次隨機改動全部五個參數"
                    ],
                    explanation: "震盪發散的直接主因通常是 LR 過高，單因素下調 LR 最能快速確認因果關係。",
                    seed: chapterSeed
                )
            ]

        case "ch4":
            return [
                makeShuffledQuestion(
                    id: "def_workflow",
                    category: .workflowOrdering,
                    prompt: "在本關驗證「抗過擬合改善是否真的有效」的正確實驗程序為何？",
                    evidenceContext: "你在 Chapter 4 完成了 \(experiments.count) 次實驗（小樣本 + 20% 噪聲環境）。",
                    correctOption: "先以基準高容量設定觀察並記錄 Overfitting 現象，再透過控制對照採取抗過擬合措施，最後依 Validation 決定模型並交由 Test 驗收",
                    distractors: [
                        "直接跳過過擬合觀察，只在 Test Set 上反覆試不同的 Regularization 值",
                        "看到 Training Loss 降到接近 0 就認定完全沒有問題，直接部署",
                        "故意只選取 Training Accuracy 最高的那一輪 Epoch 來提交測試"
                    ],
                    explanation: "科學調參需先確認問題確實發生（Overfitting Baseline），再用 Validation 驗證緩解手段是否真正改善泛化力。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_curve_overfit",
                    category: .curveReading,
                    prompt: "當實驗曲線呈現「Training Loss 持續下降，但 Validation Loss 在中後期反而回升」時，這代表什麼現象？",
                    evidenceContext: "你的過擬合基準與後續對照紀錄（最新 Restored Train Loss: \(trainLossText), Val Loss: \(valLossText)）。",
                    correctOption: "Overfitting：模型開始死記訓練資料中的細節與錯誤雜訊，對未見過驗證資料的泛化能力反而變差",
                    distractors: [
                        "Underfitting：模型完全沒有在學習訓練資料",
                        "Learning Rate 太小導致 80 Epochs 還沒動",
                        "Test Dataset 的類別全部被反轉"
                    ],
                    explanation: "小樣本 + 高噪聲 + 過高容量會誘發模型記憶訓練標籤（包含錯標），使訓練表現虛高而驗證表現惡化。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_ch4_cause",
                    category: .causalReasoning,
                    prompt: "為什麼一開始的預設設定（約 80 筆含 20% 雜訊訓練資料 + Large NN + 80 Epochs）特別容易引發 Overfitting？",
                    evidenceContext: "這關初始總樣本僅 134 筆，卻搭配容量係數 C = 1.00 的 Large NN 與無正則化。",
                    correctOption: "模型記憶容量遠大於乾淨資料量且訓練過久，高記憶強度 m 把約 20% 的錯誤標註也一併記住，損害對真實規律的判斷",
                    distractors: [
                        "因為 Large NN 在前 5 個 Epochs 就保證會發生數學發散",
                        "因為這關採用的線性規則無法用任何模型分類",
                        "因為 Epochs = 80 會讓系統強制關閉 Training Set 讀取權限"
                    ],
                    explanation: "過度龐大的容量搭配少且髒的訓練資料，模型不必歸納通用邊界就能硬記特例。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_ch4_early_stop_cost",
                    category: .metricSelection,
                    prompt: "開啟 Early Stopping 後，Best Checkpoint、Last Executed Checkpoint 與實際算力消耗（Actual Compute Units）之間的關係為何？",
                    evidenceContext: latest.map { "你最新實驗共執行至 E\($0.finalCheckpoint.epoch)，還原至 Best E\($0.bestCheckpoint.epoch)，實際消耗 \($0.actualComputeUnitsUsed) CU。" }
                        ?? "系統會完整區分 Best、Last Executed 與 Restored Checkpoint。",
                    correctOption: "模型會回復並使用驗證表現最佳的 Best Checkpoint，但算力仍依實際跑過（含觀察 Patience 到 Last Executed）的輪數全額消耗，不退費",
                    distractors: [
                        "開啟 Early Stopping 後會免費退還從 Best Epoch 之後到停止前所花的所有 Compute Units",
                        "系統最終只能提交最後一個變差的 Last Executed Epoch，不能回復 Best Epoch",
                        "Early Stopping 會在 Training Loss 達到最低時觸發，完全忽略 Validation Loss"
                    ],
                    explanation: "必須真的多跑幾個 Patience Epochs 確認驗證分數不再創新低後才會觸發早停，因此已執行的算力確實已花費。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_ch4_mitigation",
                    category: .improvementStrategy,
                    prompt: "面對本章已確認的 Overfitting 問題，下列哪組策略能從成因上有效改善 Validation Loss？",
                    evidenceContext: "請結合你的改善實驗結果作答。",
                    correctOption: "調高 Regularization (λ)、開啟 Early Stopping、改用較低容量模型，或回到資料室擴充乾淨資料與修正錯誤標註",
                    distractors: [
                        "把 Regularization 維持 0 並把 Epochs 再從 80 加倍到 160",
                        "把同一份含 20% 錯誤標註的 Training Data 原封不動複製貼上五倍",
                        "直接改用 Learning Rate = 1.0 強迫模型每個 Epoch 劇烈震盪"
                    ],
                    explanation: "抑制過度記憶（正則化／早停／降低容量）與改善資料訊噪比（更多乾淨資料）才是針對過擬合的根本解法。",
                    seed: chapterSeed
                )
            ]

        case "ch5":
            let precStr = testMetrics?.precision.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
            let recStr = testMetrics?.recall.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
            let threshStr = String(format: "%.2f", latest?.restoredCheckpoint.threshold ?? 0.5)
            return [
                makeShuffledQuestion(
                    id: "def_workflow",
                    category: .workflowOrdering,
                    prompt: "在處理類別極度不平衡（10% 正類、90% 負類）的偵測任務時，調校 Threshold 與正式測試應遵循哪個順序？",
                    evidenceContext: "你在 Chapter 5 共完成 \(experiments.count) 次實驗並檢視 Baseline 與 Validation Threshold。",
                    correctOption: "先檢視 Baseline → 訓練模型 → 僅在 Validation Set 上搜尋合適 Threshold → 鎖定 Threshold 後一次交由 Test 評估",
                    distractors: [
                        "先在 Test Set 上滑動 Threshold 直到 Recall 達標再訓練模型",
                        "跳過 Baseline 與 Validation，永遠固定使用 Threshold = 0.50",
                        "為了拉高正類比例，直接把 Test Dataset 的負類全部刪掉"
                    ],
                    explanation: "Threshold 也是模型決策規則的一部份，必須僅在 Validation Set 上決定，不可偷看 Test 來回調校。",
                    seed: chapterSeed
                ),
                hasOverfitHistory
                    ? makeShuffledQuestion(
                        id: "def_curve_overfit",
                        category: .curveReading,
                        prompt: "當實驗紀錄呈現「Training Loss 持續下降，但 Validation Loss 在中後期反而上升」時，這代表什麼現象？",
                        evidenceContext: "你的紀錄顯示曾出現過擬合警訊（Restored Train Loss: \(trainLossText), Val Loss: \(valLossText)）。",
                        correctOption: "Overfitting：模型記憶了訓練資料細節與雜訊，對驗證集泛化下降",
                        distractors: [
                            "Learning Rate 過小導致完全沒學到",
                            "Threshold 調太低讓 BCE Loss 暴漲",
                            "代表模型已經完全準備好在 Test 拿 100% Recall"
                        ],
                        explanation: "Train/Val Loss 分道揚鑣是典型的過擬合警訊。",
                        seed: chapterSeed
                    )
                    : makeShuffledQuestion(
                        id: "def_curve_general",
                        category: .curveReading,
                        prompt: "在不平衡資料訓練中，若看到「Accuracy 高達 90% 且 Train-Val Accuracy Gap 接近 0%」，為何仍必須點開 Confusion Matrix 與 Recall？",
                        evidenceContext: "Chapter 5 負類佔比約 90%，僅看 Accuracy 容易被多數類掩蓋盲點。",
                        correctOption: "因為模型可能幾乎把所有樣本都猜成負類（少數正類漏接嚴重），只有檢視 TP / FN 與 Recall 才能看清正類檢出率",
                        distractors: [
                            "因為系統在 90% Accuracy 時會故意把 Validation Loss 顯示錯誤",
                            "因為 Confusion Matrix 會自動幫模型重新訓練一輪",
                            "因為 Accuracy 在不平衡任務上必定顯示為 N/A"
                        ],
                        explanation: "多數類佔 90% 時 Accuracy 會對少數類失明，必須搭配 Confusion Matrix 的 TP/FP/FN/TN 診斷。",
                        seed: chapterSeed
                    ),
                makeShuffledQuestion(
                    id: "def_causal_threshold",
                    category: .causalReasoning,
                    prompt: "在評估階段滑動 Classification Threshold 時，為什麼 Training 與 Validation 的 Precision／Recall 會改變，但 BCE Loss 卻不會跟著改變？",
                    evidenceContext: "你在實驗中最終選定 Threshold = \(threshStr)。",
                    correctOption: "BCE Loss 直接計算模型輸出的連續機率 p 與標籤的距離；Threshold 僅決定如何把 p 離散化為類別 0/1，不改模型參數或輸出機率",
                    distractors: [
                        "因為 Threshold 調整只作用在 Training Set，對 Validation 沒有任何效果",
                        "因為 UI 在調整滑桿時刻意鎖住顯示相同的假數字",
                        "因為 BCE Loss 只計算 TP 與 TN 的個數總和"
                    ],
                    explanation: "Threshold 改變分類邊界切點，會同步改變 Training 與 Validation 的混淆矩陣指標，但機率預測 p 與模型本身未變。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_metric_imbalance",
                    category: .metricSelection,
                    prompt: "針對 90% 負類、10% 正類的任務，為何「90% Accuracy」不足以算成功？F1-score 又是如何定義的？",
                    evidenceContext: "本任務 Test 評估結果為 Precision \(precStr)、Recall \(recStr)。",
                    correctOption: "全猜負類即可達 90% Accuracy 卻會漏光正類（Recall = 0%）；必須配合 Recall、Precision 與 F1 = 2TP / (2TP + FP + FN)（分母為 0 才為 N/A）",
                    distractors: [
                        "因為 F1 定義為 Accuracy × 0.9，與 Confusion Matrix 無關",
                        "因為全猜負類時 Recall 保證是 100%，只有 Accuracy 變成 0%",
                        "因為只要 TP = 0 就必定表示發生嚴重 Data Leakage"
                    ],
                    explanation: "依定義 F1 = 2TP / (2TP + FP + FN)；極端不平衡任務必須以 Recall、Precision 與 F1 作為核心指標。",
                    seed: chapterSeed
                ),
                makeShuffledQuestion(
                    id: "def_ch5_threshold_tradeoff",
                    category: .improvementStrategy,
                    prompt: "當模型已經能把正類排出較高機率，但預設 Threshold = 0.50 下 Recall 偏低時，為何調低 Threshold（如 0.15–0.25）會產生「Recall ↑、Precision 可能 ↓」的權衡？",
                    evidenceContext: "目標需求：Test Recall ≥ 80% 且 Test Precision ≥ 60%。",
                    correctOption: "門檻降低後更多正類得以被抓出（TP ↑、FN ↓ → Recall ↑），但邊界附近部分負類也更容易被誤判為正類（FP ↑），需在 Validation 找到平衡點",
                    distractors: [
                        "因為調低 Threshold 會讓正類樣本的真實標籤 trueLabel 自動翻轉成負類",
                        "因為降低 Threshold 一定會同時讓 Precision 與 Recall 都歸零",
                        "因為每往下調 0.05 就會額外消耗 100 Compute Units 重新訓練模型"
                    ],
                    explanation: "理解 Precision-Recall Trade-off 並在不重訓的情況下於 Validation 選擇合理門檻，是實務異常偵測的關鍵技能。",
                    seed: chapterSeed
                )
            ]

        default:
            // Chapter 6, Challenge Mode, Sandbox Mode (Full Lifecycle Capstone)
            var result: [DefenseQuestion] = [
                makeShuffledQuestion(
                    id: "def_workflow",
                    category: .workflowOrdering,
                    prompt: "在完整的監督式機器學習工作流程中，以下哪個順序最能確保資料隔離與實驗可靠性？",
                    evidenceContext: "你在 \(mission.title) 共處理了 \(healthReport.totalCount) 筆資料（\(dataset.splitRatio.displayName)），並完成 \(experiments.count) 次實驗。",
                    correctOption: "資料清理與分割 → 模型與超參數訓練 → Validation 調校與診斷 → 獨立 Test 一次性評估 → 部署監測",
                    distractors: [
                        "先在 Test Dataset 上反覆調整 Threshold → 再分割 Training Set → 最後訓練模型",
                        "用 Validation 訓練模型 → 用 Training 調整超參數 → 隨機猜測 Test 結果",
                        "直接對未分割資料補值與擴增後 → 再任意切成三份立即上線"
                    ],
                    explanation: "Test Dataset 必須維持隔離直到最終評估；補值統計量與少數類擴增也應限定在 Training Set 內，才能避免 Data Leakage。",
                    seed: chapterSeed
                )
            ]

            if hasOverfitHistory {
                result.append(makeShuffledQuestion(
                    id: "def_curve_overfit",
                    category: .curveReading,
                    prompt: "當實驗紀錄呈現「Training Loss 持續下降，但 Validation Loss 在中後期反而上升」時，這代表什麼現象？",
                    evidenceContext: "你的實驗紀錄顯示曾出現過擬合警訊（Restored Train Loss: \(trainLossText), Val Loss: \(valLossText)）。",
                    correctOption: "Overfitting：模型記憶了訓練資料的雜訊與細節，對未見過的驗證資料泛化下降",
                    distractors: [
                        "Learning Rate 過小導致模型完全沒有在學習",
                        "Test Dataset 沒有正確加入記憶場導致 Loss 偏高",
                        "Training Accuracy 越接近 100% 就必定代表模型已準備好部署"
                    ],
                    explanation: "當高容量模型搭配較少資料或標註雜訊時，過度擬合訓練標籤會讓 Training Loss 下降而 Validation Loss 上升。",
                    seed: chapterSeed
                ))
            } else if hasUnstableHistory {
                result.append(makeShuffledQuestion(
                    id: "def_curve_unstable",
                    category: .curveReading,
                    prompt: "實驗過程中出現 Validation Loss 劇烈震盪甚至無法收斂，最常見的直接原因為何？",
                    evidenceContext: "你的實驗紀錄中曾使用 LR = \(lrText) 並出現震盪訊號。",
                    correctOption: "Learning Rate 相對基準值過大，造成參數更新步幅過度跨越穩定區域",
                    distractors: [
                        "Batch Size 過大導致模型完全不會震盪",
                        "分類門檻（Threshold）從 0.5 調整成 0.3",
                        "因為沒有在 Validation Set 進行過採樣"
                    ],
                    explanation: "過高的 Learning Rate 會使訓練步幅過大而來回震盪（在模擬器中對應不穩定度 u 升高），使訓練難以收斂。",
                    seed: chapterSeed
                ))
            } else {
                result.append(makeShuffledQuestion(
                    id: "def_curve_general",
                    category: .curveReading,
                    prompt: "觀察本任務的訓練曲線時，為何不能單憑 Generalization Gap（Train Acc - Val Acc）接近 0 就斷定模型表現優良？",
                    evidenceContext: "最新實驗（\(modelName)）的 Restored Validation Loss 為 \(valLossText)。",
                    correctOption: "若模型發生 Underfitting，Training 與 Validation 表現可能同時很差，兩者落差也很小",
                    distractors: [
                        "因為 Accuracy 總是等於 1 - Loss",
                        "因為只要增加 Epoch 數量就保證能提升泛化能力",
                        "因為 Generalization Gap 是用 Test Label 計算的"
                    ],
                    explanation: "欠擬合的模型在 Training 與 Validation 上表現同樣不佳，因此 Gap 很小並不代表模型已經學會任務。",
                    seed: chapterSeed
                ))
            }

            if mission.baseRule == .nonLinear {
                result.append(makeShuffledQuestion(
                    id: "def_causal_nonlinear",
                    category: .causalReasoning,
                    prompt: "在本次非線性（XOR 類型）資料分布下，為什麼 Linear Classifier 的分類準確率會明顯受限？",
                    evidenceContext: "本任務資料規則呈現對角象限分布（f(x, y) = x × y），你最終使用了 \(modelName)。",
                    correctOption: "Linear Classifier 只能形成單一線性邊界（wₓx + wᵧy + b = 0），無法同時切分對角線上的兩個正類象限",
                    distractors: [
                        "Linear Classifier 的預設 Learning Rate 太小所以永遠學不會",
                        "Linear Classifier 只能處理缺失值較多的資料",
                        "Linear Classifier 計算成本太高導致算力提早歸零"
                    ],
                    explanation: "XOR 問題並非線性可分，單一直線必然會將至少一個象限分錯，必須仰賴具非線性表達力的神經網路模型。",
                    seed: chapterSeed
                ))
            } else {
                result.append(makeShuffledQuestion(
                    id: "def_causal_threshold",
                    category: .causalReasoning,
                    prompt: "在評估階段調整 Classification Threshold 時，為什麼 Binary Cross-Entropy Loss 不會跟著改變？",
                    evidenceContext: "你在實驗中設定 Threshold = \(String(format: "%.2f", latest?.restoredCheckpoint.threshold ?? 0.5))。",
                    correctOption: "BCE Loss 直接計算模型輸出的連續機率 p 與標籤的距離，Threshold 僅決定如何將 p 離散化為類別 0/1",
                    distractors: [
                        "因為 Threshold 調整只會影響 Training Set，不會影響 Validation Set",
                        "因為調整 Threshold 時系統會自動凍結 Confusion Matrix",
                        "因為 BCE Loss 只看預測的 TP 與 TN 數量"
                    ],
                    explanation: "Threshold 屬於預測決策規則，調整它會同步改變 Training 與 Validation 的 Confusion Matrix、Precision 與 Recall，但不會改變已訓練模型的內部參數或輸出機率 p。",
                    seed: chapterSeed
                ))
            }

            if mission.datasetType == .imbalanced || mission.isImbalancedScoring {
                let precStr = testMetrics?.precision.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
                let recStr = testMetrics?.recall.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
                result.append(makeShuffledQuestion(
                    id: "def_metric_imbalance",
                    category: .metricSelection,
                    prompt: "當資料中有 90% 負類與 10% 正類時，為何「90% Accuracy」不足以代表模型已經成功？",
                    evidenceContext: "本任務 Test 評估結果為 Precision \(precStr)、Recall \(recStr)。",
                    correctOption: "全部猜負類的無用模型也能拿到 90% Accuracy，卻完全漏掉所有正類（Recall = 0%），因此必須看 Recall、Precision 與 F1-score",
                    distractors: [
                        "因為 90% Accuracy 代表有 10% 的資料洩漏到測試集",
                        "因為不平衡資料集的 Accuracy 分母一定為 0 而顯示 N/A",
                        "因為只有 Precision 達到 100% 才算不平衡分類成功"
                    ],
                    explanation: "在極端類別不平衡情境下，Accuracy 會被多數類掩蓋；必須配合 Confusion Matrix 檢視 Recall、Precision 與 F1 = 2TP/(2TP+FP+FN)。",
                    seed: chapterSeed
                ))
            } else {
                result.append(makeShuffledQuestion(
                    id: "def_metric_leakage",
                    category: .metricSelection,
                    prompt: "若兩個分割集合（如 Training 與 Validation）之間共有多組相同 sourceID 或重複樣本，會對評估指標造成什麼影響？",
                    evidenceContext: "本任務檢測狀態：\(healthReport.leakage.summary)",
                    correctOption: "模型可能因記憶相近的重複訓練樣本而使驗證指標過度樂觀，無法真實反映對全新資料的泛化力",
                    distractors: [
                        "會讓 Binary Cross-Entropy Loss 強制變成無限大",
                        "只會讓 Training Speed 變慢，不會影響評估分數",
                        "會自動改善模型在 Distribution Shift 下的表現"
                    ],
                    explanation: "Data Leakage 讓驗證或測試集不再真正獨立，使評估分數失去預測真實世界表現的可信度。",
                    seed: chapterSeed
                ))
            }

            result.append(makeShuffledQuestion(
                id: "def_strategy_next",
                category: .improvementStrategy,
                prompt: "假設模型在驗證階段一切正常，但正式上線（Deployment）後出現 Distribution Shift 導致準確率明顯滑落，下一步最合理的工程策略為何？",
                evidenceContext: "請結合 nailong 生命週期思考部署後的持續維運流程。",
                correctOption: "收集反映新環境分布的真實資料並重新標註、分割、訓練與驗證模型，再部署新版本",
                distractors: [
                    "直接把 Classification Threshold 設成 0.05 強迫所有樣本通過",
                    "重複複製現有的舊 Training Data 直到資料量變兩倍再重新訓練",
                    "修改 Test Dataset 的 trueLabel 使它符合舊模型的預測"
                ],
                explanation: "當環境分布已發生改變（Covariate / Concept Shift），單純重複舊資料或竄改標籤都無效，必須透過持續監測蒐集新分布資料並迭代訓練。",
                seed: chapterSeed
            ))

            return result
        }
    }

    private static func makeShuffledQuestion(
        id: String,
        category: DefenseQuestionCategory,
        prompt: String,
        evidenceContext: String,
        correctOption: String,
        distractors: [String],
        explanation: String,
        seed: UInt64
    ) -> DefenseQuestion {
        var idHash: UInt64 = 14695981039346656037
        for byte in id.utf8 {
            idHash ^= UInt64(byte)
            idHash &*= 1099511628211
        }
        var rng = SeededRandomGenerator(seed: seed ^ idHash)
        var tagged: [(text: String, isCorrect: Bool)] = [(correctOption, true)] + distractors.map { ($0, false) }
        tagged.shuffle(using: &rng)
        let correctIdx = tagged.firstIndex(where: { $0.isCorrect }) ?? 0
        return DefenseQuestion(
            id: id,
            category: category,
            prompt: prompt,
            evidenceContext: evidenceContext,
            options: tagged.map(\.text),
            correctIndex: correctIdx,
            explanation: explanation
        )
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
            id: "ch0", chapterNumber: 0, title: "Hello, nailong", subtitle: "新手導覽：認識資料、超參數連動與第一次對照訓練", mode: .story,
            briefingStory: "歡迎來到 AI Awakening 實驗室！這是一場零壓力的互動新手教學（資源無限制）。你將帶領 AI 夥伴 nailong 完整走過資料切分、模型認識、超參數調校與獨立測試，並透過兩組不同參數的對照實驗，親眼看見 Learning Rate、Epochs 與 Batch Size 如何左右學習成敗。",
            learningObjectives: [
                "認識 Training / Validation / Test 資料三切分與隔離原則",
                "比較至少兩組不同超參數配置，體會 Learning Rate、Epochs 與 Batch Size 的互相影響",
                "觀察 Epoch 0 到收斂後的 Loss、Accuracy 與 Decision Boundary 變化"
            ],
            datasetType: .linear, baseRule: .linear, initialSampleCount: 300, labelNoiseRatio: 0, duplicateRatio: 0, missingRatio: 0,
            initialSplitRatio: .r60_20_20, preSplit: true, allowedModels: [.linearClassifier],
            defaultConfiguration: ModelConfiguration(modelType: .linearClassifier, learningRate: 0.001, epochs: 5, batchSize: 16),
            isModelLocked: true, isHyperparamLocked: false, unlockedHyperparams: [.learningRate, .epochs, .batchSize],
            initialCredits: 9999, initialComputeUnits: 9999, isUnlimitedResources: true, timeLimitSeconds: nil,
            minExperimentsRequired: 2, minDistinctModelsRequired: 1, targetValidationAccuracy: 0.85, targetTestAccuracy: 0.80,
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
