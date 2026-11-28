import XCTest
@testable import AIAwakening

final class EvaluationEngineTests: XCTestCase {

    func testBinaryCrossEntropyClampingPreventsInfOrNaN() {
        let lossZero = EvaluationEngine.binaryCrossEntropy(probability: 0.0, label: 1)
        let lossOne = EvaluationEngine.binaryCrossEntropy(probability: 1.0, label: 0)
        XCTAssertTrue(lossZero.isFinite)
        XCTAssertTrue(lossOne.isFinite)
        XCTAssertGreaterThan(lossZero, 10.0)
    }

    func testZeroDenominatorMetricsReturnNilInsteadOfHundredPercent() {
        let probs = [0.1, 0.2, 0.3, 0.4]
        let labels = [0, 0, 0, 1]
        let metrics = EvaluationEngine.recomputeWithThreshold(
            probabilities: probs,
            referenceLabels: labels,
            preservedLoss: 0.42,
            threshold: 0.5
        )

        XCTAssertEqual(metrics.confusionMatrix.tp, 0)
        XCTAssertEqual(metrics.confusionMatrix.fp, 0)
        XCTAssertEqual(metrics.confusionMatrix.fn, 1)
        XCTAssertEqual(metrics.confusionMatrix.tn, 3)
        XCTAssertNil(metrics.precision)
        XCTAssertNotNil(metrics.precisionNAReason)
        XCTAssertEqual(metrics.recall ?? -1, 0.0, accuracy: 1e-9)
        // P1-5: 2TP / (2TP + FP + FN) = 0 / 1 = 0.0 (only nil when 2TP + FP + FN == 0)
        XCTAssertEqual(metrics.f1Score ?? -1, 0.0, accuracy: 1e-9)

        let allNegZeroPos = EvaluationEngine.computeMetrics(
            from: ConfusionMatrix(tp: 0, tn: 5, fp: 0, fn: 0),
            loss: 0.1
        )
        XCTAssertNil(allNegZeroPos.precision)
        XCTAssertNil(allNegZeroPos.recall)
        XCTAssertNil(allNegZeroPos.f1Score)
        XCTAssertNotNil(allNegZeroPos.f1NAReason)
    }

    func testF1FormulaExact2TPOver2TPPlusFPPlusFN() {
        let m = EvaluationEngine.computeMetrics(
            from: ConfusionMatrix(tp: 2, tn: 10, fp: 1, fn: 3),
            loss: 0.3
        )
        // 2*2 / (2*2 + 1 + 3) = 4 / 8 = 0.5
        XCTAssertEqual(m.f1Score ?? -1, 0.5, accuracy: 1e-12)
    }

    func testThresholdMonotonicityAndLossInvariance() {
        let probs = [0.10, 0.22, 0.38, 0.48, 0.62, 0.77, 0.85, 0.92]
        let labels = [0, 1, 0, 1, 0, 1, 1, 1]
        let originalLoss = 0.5123

        let lowThresh = EvaluationEngine.recomputeWithThreshold(
            probabilities: probs,
            referenceLabels: labels,
            preservedLoss: originalLoss,
            threshold: 0.20
        )
        let midThresh = EvaluationEngine.recomputeWithThreshold(
            probabilities: probs,
            referenceLabels: labels,
            preservedLoss: originalLoss,
            threshold: 0.50
        )
        let highThresh = EvaluationEngine.recomputeWithThreshold(
            probabilities: probs,
            referenceLabels: labels,
            preservedLoss: originalLoss,
            threshold: 0.80
        )

        XCTAssertEqual(lowThresh.loss, originalLoss, accuracy: 1e-12)
        XCTAssertEqual(midThresh.loss, originalLoss, accuracy: 1e-12)
        XCTAssertEqual(highThresh.loss, originalLoss, accuracy: 1e-12)

        XCTAssertGreaterThanOrEqual(lowThresh.recall!, midThresh.recall!)
        XCTAssertGreaterThanOrEqual(lowThresh.confusionMatrix.fp, midThresh.confusionMatrix.fp)

        XCTAssertLessThanOrEqual(highThresh.recall!, midThresh.recall!)
        XCTAssertLessThanOrEqual(highThresh.confusionMatrix.fp, midThresh.confusionMatrix.fp)
    }

    func testDecisionBoundaryMatchesPredictionEngine() {
        let state = PredictionState(
            isLinearTask: true,
            modelType: .linearClassifier,
            q: 0.8,
            m: 0.0,
            A: 3.0,
            bias: 0.0,
            initialPhase: 0.5,
            oscillation: 0.0,
            batchNoise: 0.0,
            epoch: 10,
            trainingNoiseSeed: 123,
            memoryPoints: [],
            linearWeightX: 2.5,
            linearWeightY: 1.6,
            linearBias: 0.1
        )
        let grid = PredictionEngine.computeDecisionBoundary(state: state, resolution: 40)
        XCTAssertEqual(grid.probabilities.count, 1600)

        let step = 2.0 / 40.0
        let sampleX = -1.0 + (Double(12) + 0.5) * step
        let sampleY = 1.0 - (Double(7) + 0.5) * step
        let directP = PredictionEngine.predictProbability(x: sampleX, y: sampleY, state: state)
        XCTAssertEqual(grid.probabilities[7 * 40 + 12], directP, accuracy: 1e-12)
    }
}
