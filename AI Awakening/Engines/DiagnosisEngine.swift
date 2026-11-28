import Foundation

/// Rule-based evidence-driven Diagnosis Engine (Sections 6.6, 6.7, 6.8, 8.5, 16).
/// Never concludes Underfitting merely from low accuracy and respects causal evidence.
public enum DiagnosisEngine {

    public static func analyze(
        snapshots: [EpochSnapshot],
        finalState: TrainingState,
        bestCheckpoint: Checkpoint,
        finalCheckpoint: Checkpoint,
        dataset: Dataset,
        healthReport: DatasetHealthReport,
        configuration: ModelConfiguration
    ) -> [DiagnosisFinding] {
        var findings: [DiagnosisFinding] = []

        let trainAcc = finalCheckpoint.trainingMetrics.accuracy ?? 0.0
        let valAcc = finalCheckpoint.validationMetrics.accuracy ?? 0.0
        let trainLoss = finalCheckpoint.trainingMetrics.loss
        let valLoss = finalCheckpoint.validationMetrics.loss
        let accGap = trainAcc - valAcc
        let lossGap = valLoss - trainLoss

        // 1. Data Leakage Check
        if healthReport.leakage.hasLeakageRisk {
            findings.append(DiagnosisFinding(
                category: .dataLeakage,
                severity: healthReport.leakage.hasSevereLeakage ? .critical : .warning,
                title: DiagnosisCategory.dataLeakage.displayTitle,
                explanation: "資料分割存在跨集合重複來源（\(healthReport.leakage.leakageCount) 組），模型記憶訓練樣本後會在驗證或測試集上出現虛高樂觀的表現。",
                evidence: [
                    healthReport.leakage.summary,
                    "建議移除重複樣本並啟用 Group-aware Split 重新分割資料。"
                ],
                suggestedActions: ["回到資料室執行 Remove Duplicates", "啟用 Group-aware Split 重新分割"]
            ))
        }

        // 2. Compute Exhausted
        if finalState.stopReason == .computeExhausted {
            findings.append(DiagnosisFinding(
                category: .computeExhausted,
                severity: .warning,
                title: DiagnosisCategory.computeExhausted.displayTitle,
                explanation: "運算資源在預定 Epochs 完成前耗盡，訓練提前中止。若目前保留的 Checkpoint 已達任務需求，仍可繼續評估與提交。",
                evidence: [
                    "完成至 Epoch \(finalState.currentEpoch) / \(configuration.epochs)",
                    "最佳驗證 Loss 出現在 Epoch \(bestCheckpoint.epoch)：\(String(format: "%.3f", bestCheckpoint.validationMetrics.loss))"
                ],
                suggestedActions: ["使用現有最佳 Checkpoint 評估是否已達標", "若要再訓練，可減少 Epochs、增大 Batch Size 或改用較輕量模型"]
            ))
        }

        // 3. Unstable Training / Oscillation / Divergence
        let unstableCount = snapshots.filter(\.isUnstable).count
        if finalState.isDiverged || finalState.isUnstable || unstableCount >= 2 || finalState.instability >= 0.45 {
            findings.append(DiagnosisFinding(
                category: .unstableTraining,
                severity: .critical,
                title: DiagnosisCategory.unstableTraining.displayTitle,
                explanation: "Learning Rate 相對於模型基準值（\(String(format: "%.4f", finalState.referenceLearningRate))）過高，導致預測分數在正負方向間劇烈震盪，難以穩定收斂。",
                evidence: [
                    "相對 Learning Rate r = \(String(format: "%.2f", finalState.relativeLearningRate))，不穩定度 u = \(String(format: "%.2f", finalState.instability))",
                    "偵測到 \(unstableCount) 個不穩定 Epoch"
                ],
                suggestedActions: ["調降 Learning Rate（例如接近 \(String(format: "%.4f", finalState.referenceLearningRate))）", "適度增大 Batch Size 減少更新波動"]
            ))
        }

        // 4. Overfitting (curve trajectory + memorization + gap, never gap alone; never for Linear Classifier)
        if configuration.modelType != .linearClassifier {
            let minValLossEpoch = snapshots.min(by: { $0.validationLoss < $1.validationLoss })
            let valLossRebounded = (minValLossEpoch.map { valLoss - $0.validationLoss > 0.04 && $0.epoch < finalCheckpoint.epoch } ?? false)
            let significantMemorization = finalState.m >= 0.25 && (accGap >= 0.07 || lossGap >= 0.12 || valLossRebounded)

            if significantMemorization || (valLossRebounded && trainLoss < valLoss - 0.08) {
                var evidence: [String] = [
                    "Training Loss 降至 \(String(format: "%.3f", trainLoss))，但 Validation Loss 為 \(String(format: "%.3f", valLoss))",
                    "Training / Validation Accuracy 落差為 \(String(format: "%.1f%%", accGap * 100))"
                ]
                if let bestEpoch = minValLossEpoch {
                    evidence.append("Validation Loss 在 Epoch \(bestEpoch.epoch) 達到最低點 \(String(format: "%.3f", bestEpoch.validationLoss)) 後開始回升")
                }
                findings.append(DiagnosisFinding(
                    category: .overfitting,
                    severity: .warning,
                    title: DiagnosisCategory.overfitting.displayTitle,
                    explanation: "高容量模型在小樣本或含雜訊的訓練資料上開始死記硬背訓練樣本（甚至包含錯誤標註），導致訓練指標極佳但對未見過的驗證資料泛化能力下降。",
                    evidence: evidence,
                    suggestedActions: [
                        "提高 Regularization（例如 0.5 或 1.0）",
                        "開啟 Early Stopping 保留最佳 Checkpoint",
                        "蒐集更多乾淨資料、檢查標註錯誤，或改用較低容量的模型"
                    ]
                ))
            }
        }

        // 5. Severe Label Noise / Insufficient Training Signal
        let predState = finalCheckpoint.predictionState
        let weakSignal = abs(predState.empiricalLinearStrength) < 0.15 && abs(predState.empiricalXorStrength) < 0.15
        if weakSignal && !dataset.effectiveTrainingSamples.isEmpty && configuration.modelType != .linearClassifier || (weakSignal && dataset.isLinearTask) {
            if dataset.trainingNoiseRatio >= 0.35 || healthReport.trainingCount < 12 {
                findings.append(DiagnosisFinding(
                    category: .labelNoise,
                    severity: .warning,
                    title: DiagnosisCategory.labelNoise.displayTitle,
                    explanation: "Training Set 中有效分類訊號極微弱（可能因大量錯誤／隨機標註或有效樣本過少），模型無法從訓練資料歸納出可泛化至驗證集的規則。",
                    evidence: [
                        "Training 有效樣本數：\(healthReport.trainingCount) 筆",
                        "Validation Accuracy：\(String(format: "%.1f%%", valAcc * 100))（接近無規律基線）"
                    ],
                    suggestedActions: ["回到資料室檢查與修正錯誤標註", "蒐集更多高品質訓練資料"]
                ))
            }
        }

        // 6. Insufficient Capacity vs Underfitting vs Slow Convergence
        let capacityRestricted = !dataset.isLinearTask && configuration.modelType == .linearClassifier
        if capacityRestricted {
            findings.append(DiagnosisFinding(
                category: .insufficientCapacity,
                severity: .warning,
                title: DiagnosisCategory.insufficientCapacity.displayTitle,
                explanation: "目前任務為非線性 XOR 分布，但選用了僅能表示單一線性超平面的 Linear Classifier（z = wₓx + wᵧy + b），受限於模型容量而無法切分對角象限。",
                evidence: [
                    "Training Accuracy \(String(format: "%.1f%%", trainAcc * 100)) 與 Validation Accuracy \(String(format: "%.1f%%", valAcc * 100)) 同步受限",
                    "Linear Classifier 僅具單一線性決策邊界，非線性適配係數 F = 0.35"
                ],
                suggestedActions: ["切換至 Small Neural Network 或 Large Neural Network"]
            ))
        } else if trainAcc < 0.78 && valAcc < 0.78 {
            if finalState.q < 0.55 && !finalState.isUnstable {
                findings.append(DiagnosisFinding(
                    category: .slowConvergence,
                    severity: .warning,
                    title: DiagnosisCategory.slowConvergence.displayTitle,
                    explanation: "模型的模擬學習進度仍偏低（q = \(String(format: "%.2f", finalState.q))），尚未有足夠更新次數接近任務潛在能力上限。",
                    evidence: [
                        "相對 Learning Rate r = \(String(format: "%.2f", finalState.relativeLearningRate))",
                        "訓練了 \(finalState.currentEpoch) Epochs，Train Loss 仍為 \(String(format: "%.3f", trainLoss))"
                    ],
                    suggestedActions: ["適度提高 Learning Rate 或增加 Epochs", "檢查 Regularization 是否過強（目前 λ = \(configuration.regularization)）"]
                ))
            } else {
                var reasons: [String] = []
                if configuration.regularization >= 0.5 {
                    reasons.append("Regularization 過強（λ = \(configuration.regularization)）抑制了特徵強度")
                }
                if healthReport.missingValueCount > 0 || healthReport.suspiciousCount > 0 {
                    reasons.append("資料中仍存在缺失值（\(healthReport.missingValueCount)）或可疑標註（\(healthReport.suspiciousCount)）")
                }
                if reasons.isEmpty {
                    reasons.append("訓練進度 q = \(String(format: "%.2f", finalState.q))，雙集合 Loss 偏高（Train \(String(format: "%.3f", trainLoss)) / Val \(String(format: "%.3f", valLoss))）")
                }
                findings.append(DiagnosisFinding(
                    category: .underfitting,
                    severity: .warning,
                    title: DiagnosisCategory.underfitting.displayTitle,
                    explanation: "Training 與 Validation 表現同步不理想，模型尚未學到足夠有效的決策邊界。",
                    evidence: reasons,
                    suggestedActions: ["檢查資料品質與缺失值處理", "調整模型容量或適度降低過強的 Regularization", "增加訓練 Epochs 或調整 Learning Rate"]
                ))
            }
        }

        // 7. Class Imbalance Blind Spot
        let valPos = healthReport.validationPositiveCount
        let valNeg = healthReport.validationNegativeCount
        let isImbalanced = valPos > 0 && valNeg > 0 && (Double(min(valPos, valNeg)) / Double(valPos + valNeg) <= 0.20)
        if isImbalanced {
            let recallVal = finalCheckpoint.validationMetrics.recall ?? 0.0
            if recallVal < 0.70 {
                findings.append(DiagnosisFinding(
                    category: .classImbalance,
                    severity: .warning,
                    title: DiagnosisCategory.classImbalance.displayTitle,
                    explanation: "少數類比例偏低使預測偏移負類。即使整體 Accuracy 看似很高，少數類 Recall（目前 \(finalCheckpoint.validationMetrics.recall.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A")）仍嚴重不足。",
                    evidence: [
                        "Validation 正類僅佔 \(valPos) / \(valPos + valNeg) 筆",
                        "TN = \(finalCheckpoint.validationMetrics.confusionMatrix.tn), FN = \(finalCheckpoint.validationMetrics.confusionMatrix.fn)"
                    ],
                    suggestedActions: [
                        "在 Validation 頁面下調 Classification Threshold（例如 0.20–0.35）以提升 Recall",
                        "於資料處理室使用 Balance Classes 補充 Training 少數類樣本"
                    ]
                ))
            }
        }

        // 8. Healthy state if no critical or warning findings
        if findings.isEmpty {
            findings.append(DiagnosisFinding(
                category: .healthy,
                severity: .info,
                title: DiagnosisCategory.healthy.displayTitle,
                explanation: "Training 與 Validation 曲線同步穩定收斂，沒有明顯的震盪或嚴重過擬合跡象。",
                evidence: [
                    "Best Validation Loss：\(String(format: "%.3f", bestCheckpoint.validationMetrics.loss))（Epoch \(bestCheckpoint.epoch)）",
                    "Validation Accuracy：\(String(format: "%.1f%%", (bestCheckpoint.validationMetrics.accuracy ?? 0) * 100))"
                ],
                suggestedActions: ["若已達任務要求，可進入最終測試（Final Testing）提交模型"]
            ))
        }

        return findings
    }

    // MARK: - Controlled-Variable Experiment Verification (P2-11)

    public static func analyzeControlledExperiments(in experiments: [ExperimentRecord]) -> (validPairCount: Int, summary: String) {
        guard experiments.count >= 2 else {
            return (0, "目前僅完成 \(experiments.count) 次實驗，尚無法構成控制變因對照。")
        }

        var validPairs = 0
        var latestPairNote = ""
        for i in 0..<experiments.count {
            for j in (i + 1)..<experiments.count {
                let cmp = ExperimentRecord.compareControlledVariables(base: experiments[i], candidate: experiments[j])
                if cmp.isControlledSingleOrDataExperiment {
                    validPairs += 1
                    latestPairNote = "實驗 #\(experiments[i].experimentNumber) vs #\(experiments[j].experimentNumber)：\(cmp.summary)"
                }
            }
        }

        if validPairs > 0 {
            return (validPairs, latestPairNote)
        }
        return (0, "已完成 \(experiments.count) 次實驗，但設定與資料完全重複或同時變動過多因子，尚未形成有效的控制變因對照。")
    }

    public static func hasValidControlledExperimentPair(in experiments: [ExperimentRecord]) -> Bool {
        analyzeControlledExperiments(in: experiments).validPairCount > 0
    }

    /// Infers the visual nailong mood strictly from current simulation & checkpoint state (Section 16).
    public static func inferNailongMood(
        phase: GamePhase,
        snapshots: [EpochSnapshot],
        trainingState: TrainingState?,
        findings: [DiagnosisFinding],
        maskDiagnosis: Bool
    ) -> NailongMood {
        if phase == .deployment || phase == .result || phase == .researchDefense {
            return .deployed
        }
        if snapshots.count <= 1 && (trainingState?.currentEpoch ?? 0) == 0 {
            return .untrained
        }
        if maskDiagnosis {
            return .learning
        }
        if let state = trainingState, state.isDiverged || state.isUnstable || findings.contains(where: { $0.category == .unstableTraining }) {
            return .unstable
        }
        if findings.contains(where: { $0.category == .overfitting }) {
            return .overfittingSuspected
        }
        if phase == .training || phase == .paused {
            if let q = trainingState?.q, q >= 0.55 {
                return .converging
            }
            return .learning
        }
        if findings.contains(where: { $0.category == .healthy }) {
            return .ready
        }
        return .converging
    }
}
