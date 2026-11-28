import Foundation

/// Model evaluation engine computing BCE Loss, Confusion Matrix, and derived metrics (Section 8).
public enum EvaluationEngine {

    public struct EvaluationOutput: Sendable {
        public let metrics: EvaluationMetrics
        public let probabilities: [Double]
        public let referenceLabels: [Int]
    }

    /// Evaluates `samples` using `PredictionEngine`.
    /// - Parameter useObservedLabel: `true` for Training Set; `false` (`trueLabel`) for Validation and Test Sets.
    public static func evaluate(
        samples: [DataSample],
        predictionState: PredictionState,
        threshold: Double,
        useObservedLabel: Bool
    ) -> EvaluationOutput {
        guard !samples.isEmpty else {
            let emptyMatrix = ConfusionMatrix(tp: 0, tn: 0, fp: 0, fn: 0)
            let emptyMetrics = computeMetrics(from: emptyMatrix, loss: 0.0)
            return EvaluationOutput(metrics: emptyMetrics, probabilities: [], referenceLabels: [])
        }

        var probabilities = [Double]()
        var labels = [Int]()
        probabilities.reserveCapacity(samples.count)
        labels.reserveCapacity(samples.count)

        var totalLoss = 0.0
        for sample in samples {
            let p = PredictionEngine.predictProbability(x: sample.featureX, y: sample.featureY, state: predictionState)
            let y = useObservedLabel ? sample.observedLabel : sample.trueLabel
            probabilities.append(p)
            labels.append(y)
            totalLoss += binaryCrossEntropy(probability: p, label: y)
        }

        let avgLoss = totalLoss / Double(samples.count)
        let metrics = recomputeWithThreshold(
            probabilities: probabilities,
            referenceLabels: labels,
            preservedLoss: avgLoss,
            threshold: threshold
        )
        return EvaluationOutput(metrics: metrics, probabilities: probabilities, referenceLabels: labels)
    }

    /// Recomputes Confusion Matrix & classification metrics on cached probabilities when Threshold changes (Section 8.4).
    /// Explicitly preserves `loss` without altering Learning Progress or consuming Compute Units.
    public static func recomputeWithThreshold(
        probabilities: [Double],
        referenceLabels: [Int],
        preservedLoss: Double,
        threshold: Double
    ) -> EvaluationMetrics {
        let clampedThreshold = min(0.95, max(0.05, threshold))
        var tp = 0
        var tn = 0
        var fp = 0
        var fn = 0

        for (p, y) in zip(probabilities, referenceLabels) {
            let predicted = p >= clampedThreshold ? 1 : 0
            switch (predicted, y) {
            case (1, 1): tp += 1
            case (0, 0): tn += 1
            case (1, 0): fp += 1
            case (0, 1): fn += 1
            default: break
            }
        }

        let matrix = ConfusionMatrix(tp: tp, tn: tn, fp: fp, fn: fn)
        return computeMetrics(from: matrix, loss: preservedLoss)
    }

    /// Binary Cross-Entropy Loss with `[0.000001, 0.999999]` probability clamping (Section 8.1).
    public static func binaryCrossEntropy(probability: Double, label: Int) -> Double {
        let p = min(0.999_999, max(0.000_001, probability))
        let y = Double(label)
        return -(y * log(p) + (1.0 - y) * log(1.0 - p))
    }

    /// Derives Accuracy, Precision, Recall, and F1-score strictly from a single `ConfusionMatrix` (Section 8.3 & P1-5).
    /// Uses `F1 = 2TP / (2TP + FP + FN)` so F1 is `nil` ("N/A") ONLY when `2TP + FP + FN == 0`.
    public static func computeMetrics(from matrix: ConfusionMatrix, loss: Double) -> EvaluationMetrics {
        let total = matrix.total
        let accuracy: Double? = total > 0 ? Double(matrix.tp + matrix.tn) / Double(total) : nil

        let precision: Double?
        let precisionReason: String?
        if matrix.tp + matrix.fp > 0 {
            precision = Double(matrix.tp) / Double(matrix.tp + matrix.fp)
            precisionReason = nil
        } else {
            precision = nil
            precisionReason = "TP + FP = 0：模型未曾預測任何樣本為正類，無法計算 Precision。"
        }

        let recall: Double?
        let recallReason: String?
        if matrix.tp + matrix.fn > 0 {
            recall = Double(matrix.tp) / Double(matrix.tp + matrix.fn)
            recallReason = nil
        } else {
            recall = nil
            recallReason = "TP + FN = 0：參考資料中沒有正類樣本，無法計算 Recall。"
        }

        let f1Denominator = 2 * matrix.tp + matrix.fp + matrix.fn
        let f1Score: Double?
        let f1Reason: String?
        if f1Denominator > 0 {
            f1Score = Double(2 * matrix.tp) / Double(f1Denominator)
            f1Reason = nil
        } else {
            f1Score = nil
            f1Reason = "2TP + FP + FN = 0：沒有正類樣本亦沒有正類預測，無法計算 F1-score。"
        }

        return EvaluationMetrics(
            loss: loss,
            confusionMatrix: matrix,
            accuracy: accuracy,
            precision: precision,
            recall: recall,
            f1Score: f1Score,
            precisionNAReason: precisionReason,
            recallNAReason: recallReason,
            f1NAReason: f1Reason
        )
    }

    /// Evaluates the Chapter 5 trivial all-negative baseline (predicts Class 0 for every sample).
    public static func allNegativeBaseline(samples: [DataSample], useObservedLabel: Bool = false) -> EvaluationMetrics {
        guard !samples.isEmpty else {
            return computeMetrics(from: ConfusionMatrix(tp: 0, tn: 0, fp: 0, fn: 0), loss: 0.0)
        }
        let probs = [Double](repeating: 0.05, count: samples.count)
        let labels = samples.map { useObservedLabel ? $0.observedLabel : $0.trueLabel }
        let avgLoss = labels.map { binaryCrossEntropy(probability: 0.05, label: $0) }.reduce(0, +) / Double(labels.count)
        return recomputeWithThreshold(probabilities: probs, referenceLabels: labels, preservedLoss: avgLoss, threshold: 0.5)
    }

    public static func generalizationGap(
        training: EvaluationMetrics,
        validation: EvaluationMetrics
    ) -> (accuracyGap: Double, lossGap: Double) {
        let trainAcc = training.accuracy ?? 0.0
        let valAcc = validation.accuracy ?? 0.0
        return (trainAcc - valAcc, validation.loss - training.loss)
    }
}
