import Foundation

/// Unified simulation prediction mechanism (Section 7).
/// - `.linearClassifier`: strictly affine linear logit `z(x, y) = w_x * x + w_y * y + b`
///   with zero Gaussian kernel, zero trigonometric perturbation, and zero spatial jitter (P0-2).
/// - Neural Networks: learn empirical structure from Training `observedLabel`s (never `trueLabel`s)
///   plus Gaussian kernel memorization field (P0-3).
public enum PredictionEngine {

    /// Empirical structural statistics estimated strictly from effective Training Set `observedLabel`s.
    public struct EmpiricalTrainingSignal: Sendable {
        public let linearDirX: Double
        public let linearDirY: Double
        public let linearCenterX: Double
        public let linearCenterY: Double
        public let linearStrength: Double
        public let xorStrength: Double
        public let minClassCount: Int
        public let sampleCount: Int
    }

    public static func estimateTrainingSignal(from trainingSamples: [DataSample]) -> EmpiricalTrainingSignal {
        let valid = trainingSamples.filter { $0.partition == .training && !$0.hasMissingValue }
        let pos = valid.filter { $0.observedLabel == 1 }
        let neg = valid.filter { $0.observedLabel == 0 }
        let minClass = min(pos.count, neg.count)

        guard !pos.isEmpty, !neg.isEmpty else {
            return EmpiricalTrainingSignal(
                linearDirX: 1.0,
                linearDirY: 0.0,
                linearCenterX: 0.0,
                linearCenterY: 0.0,
                linearStrength: 0.0,
                xorStrength: 0.0,
                minClassCount: minClass,
                sampleCount: valid.count
            )
        }

        func median(_ vals: [Double]) -> Double {
            let sorted = vals.sorted()
            let mid = sorted.count / 2
            return sorted.count % 2 == 0 ? 0.5 * (sorted[mid - 1] + sorted[mid]) : sorted[mid]
        }

        let posMedX = median(pos.map(\.featureX))
        let posMedY = median(pos.map(\.featureY))
        let negMedX = median(neg.map(\.featureX))
        let negMedY = median(neg.map(\.featureY))

        let centerX = 0.5 * (posMedX + negMedX)
        let centerY = 0.5 * (posMedY + negMedY)

        let diffX = posMedX - negMedX
        let diffY = posMedY - negMedY
        let norm = hypot(diffX, diffY)

        let dirX: Double
        let dirY: Double
        let rawLinearEdge: Double
        if norm > 1e-6 {
            dirX = diffX / norm
            dirY = diffY / norm

            var posCorrect = 0
            var negCorrect = 0
            for s in pos {
                if dirX * (s.featureX - centerX) + dirY * (s.featureY - centerY) >= 0 {
                    posCorrect += 1
                }
            }
            for s in neg {
                if dirX * (s.featureX - centerX) + dirY * (s.featureY - centerY) < 0 {
                    negCorrect += 1
                }
            }
            let balAcc = 0.5 * (Double(posCorrect) / Double(pos.count) + Double(negCorrect) / Double(neg.count))
            rawLinearEdge = 2.0 * (balAcc - 0.5)
        } else {
            dirX = 1.0
            dirY = 0.0
            rawLinearEdge = 0.0
        }

        // Balanced signed XOR interaction edge computed strictly from Training observedLabel
        var xorPosCorrect = 0
        var xorNegCorrect = 0
        for s in pos where (s.featureX * s.featureY) >= 0 { xorPosCorrect += 1 }
        for s in neg where (s.featureX * s.featureY) < 0 { xorNegCorrect += 1 }
        let xorBalAcc = 0.5 * (Double(xorPosCorrect) / Double(pos.count) + Double(xorNegCorrect) / Double(neg.count))
        let rawXorEdge = 2.0 * (xorBalAcc - 0.5)

        // Finite-sample null-hypothesis shrinkage accounts for 2D direction degrees of freedom
        // so random/shuffled labels or tiny sample counts cannot produce spurious generalization.
        let effectiveN = min(valid.count, 4 * minClass)
        let noiseFloor = min(0.50, 2.00 / sqrt(Double(max(1, effectiveN))))

        let linearStrength = shrinkSignal(rawLinearEdge, floor: noiseFloor)
        let xorStrength = shrinkSignal(rawXorEdge, floor: noiseFloor)

        return EmpiricalTrainingSignal(
            linearDirX: dirX,
            linearDirY: dirY,
            linearCenterX: centerX,
            linearCenterY: centerY,
            linearStrength: linearStrength,
            xorStrength: xorStrength,
            minClassCount: minClass,
            sampleCount: valid.count
        )
    }

    private static func shrinkSignal(_ value: Double, floor: Double) -> Double {
        let mag = abs(value)
        guard mag > floor else { return 0.0 }
        let scaled = (mag - floor) / max(0.20, 1.0 - floor)
        return value >= 0 ? min(1.0, scaled) : -min(1.0, scaled)
    }

    /// Data-driven base feature function `F(x, y)` for Neural Networks.
    /// Reflects empirical linear direction + signed XOR interaction learned from Training observed labels.
    public static func baseFeature(x: Double, y: Double, state: PredictionState) -> Double {
        if state.modelType == .linearClassifier {
            // Normalized affine linear feature for compatibility helpers
            return state.empiricalLinearStrength * (
                state.empiricalLinearDirX * (x - state.empiricalLinearCenterX)
                + state.empiricalLinearDirY * (y - state.empiricalLinearCenterY)
            )
        }

        let linInput = state.empiricalLinearDirX * (x - state.empiricalLinearCenterX)
            + state.empiricalLinearDirY * (y - state.empiricalLinearCenterY)
        let linearComp = state.empiricalLinearStrength * tanh(2.0 * linInput)
        let xorFit = state.modelType.fitFactor(isLinearTask: false)
        let xorComp = xorFit * state.empiricalXorStrength * tanh(3.0 * x * y)

        let totalWeight = max(1.0, abs(state.empiricalLinearStrength) + abs(xorFit * state.empiricalXorStrength))
        return (linearComp + xorComp) / totalWeight
    }

    /// Initial prediction perturbation `R(x, y) = sin(4x + 3y + φ)` used only by Neural Networks.
    public static func initialPerturbation(x: Double, y: Double, phase: Double) -> Double {
        sin(4.0 * x + 3.0 * y + phase)
    }

    /// Class imbalance logit offset `bias = 0.5 * q * ln(π / (1 - π))` (Section 7.2).
    public static func classImbalanceBias(q: Double, positiveRatio: Double) -> Double {
        let piClamped = min(0.98, max(0.02, positiveRatio))
        return 0.5 * q * log(piClamped / (1.0 - piClamped))
    }

    /// Base logit before Gaussian memorization field and instability terms.
    public static func baseLogit(x: Double, y: Double, state: PredictionState) -> Double {
        if state.modelType == .linearClassifier {
            return state.linearWeightX * x + state.linearWeightY * y + state.linearBias
        }
        let f = baseFeature(x: x, y: y, state: state)
        let r = initialPerturbation(x: x, y: y, phase: state.initialPhase)
        return state.A * f + 0.6 * (1.0 - state.q) * r + state.bias
    }

    /// Constructs Gaussian kernel support points strictly from Training Dataset `observedLabel`s (Section 7.4).
    /// Linear Classifier returns empty array (`[]`) to preserve strict linearity.
    public static func buildMemorySupportPoints(
        trainingSamples: [DataSample],
        state: PredictionState
    ) -> [MemorySupportPoint] {
        guard state.modelType != .linearClassifier else { return [] }
        return trainingSamples.compactMap { sample in
            guard sample.partition == .training, !sample.hasMissingValue else { return nil }
            let base = baseLogit(x: sample.featureX, y: sample.featureY, state: state)
            let target = 5.0 * (2.0 * Double(sample.observedLabel) - 1.0)
            let residual = target - base
            return MemorySupportPoint(x: sample.featureX, y: sample.featureY, residual: residual)
        }
    }

    /// Gaussian kernel memorization field `M(x)` (Section 7.4).
    public static func memorizationField(
        x: Double,
        y: Double,
        memoryPoints: [MemorySupportPoint],
        sigma: Double
    ) -> Double {
        guard !memoryPoints.isEmpty else { return 0.0 }
        let twoSigmaSq = 2.0 * sigma * sigma
        let cutoffSq = 12.5 * twoSigmaSq

        var weightedSum = 0.0
        var kernelSum = 0.0
        for pt in memoryPoints {
            let dx = x - pt.x
            let dy = y - pt.y
            let distSq = dx * dx + dy * dy
            if distSq > cutoffSq { continue }
            let k = exp(-distSq / twoSigmaSq)
            weightedSum += k * pt.residual
            kernelSum += k
        }
        return weightedSum / max(1.0, kernelSum)
    }

    /// Deterministic spatial batch-noise term used only by Neural Networks.
    public static func batchNoiseTerm(x: Double, y: Double, state: PredictionState) -> Double {
        guard state.modelType != .linearClassifier, state.epoch > 0, state.batchNoise > 0 else { return 0.0 }
        let ix = Int64((x * 1000.0).rounded())
        let iy = Int64((y * 1000.0).rounded())
        let mixed = state.trainingNoiseSeed
            ^ UInt64(bitPattern: Int64(state.epoch)) &* 0x9E37_79B9_7F4A_7C15
            ^ UInt64(bitPattern: ix) &* 0xBF58_476D_1CE4_E5B9
            ^ UInt64(bitPattern: iy) &* 0x94D0_49BB_1331_11EB
        var rng = SeededRandomGenerator(seed: mixed)
        let normalLike = rng.nextDouble(in: -1.0...1.0)
        return state.batchNoise * 3.0 * normalLike
    }

    /// Raw model logit `z(x, y)` before clamping and Sigmoid.
    /// For `.linearClassifier`, strictly affine linear: `linearWeightX * x + linearWeightY * y + linearBias`.
    public static func predictRawLogit(x: Double, y: Double, state: PredictionState) -> Double {
        if state.modelType == .linearClassifier {
            return state.linearWeightX * x + state.linearWeightY * y + state.linearBias
        }
        let base = baseLogit(x: x, y: y, state: state)
        let mem = state.m > 0.0001
            ? state.m * memorizationField(x: x, y: y, memoryPoints: state.memoryPoints, sigma: state.sigma)
            : 0.0
        let noise = batchNoiseTerm(x: x, y: y, state: state)
        return base + mem + state.oscillation + noise
    }

    /// Computes positive-class probability `p` in `(0, 1)` for a point `(x, y)` (Section 7.4 & 7.5).
    public static func predictProbability(x: Double, y: Double, state: PredictionState) -> Double {
        let rawZ = predictRawLogit(x: x, y: y, state: state)
        let z = min(20.0, max(-20.0, rawZ))
        return 1.0 / (1.0 + exp(-z))
    }

    /// Generates a 40x40 grid of probabilities directly from `predictProbability` (Section 7.6).
    public static func computeDecisionBoundary(
        state: PredictionState,
        resolution: Int = EngineConstants.defaultGridResolution
    ) -> DecisionBoundaryGrid {
        var probs = [Double](repeating: 0.5, count: resolution * resolution)
        let step = 2.0 / Double(resolution)
        for row in 0..<resolution {
            let y = 1.0 - (Double(row) + 0.5) * step
            for col in 0..<resolution {
                let x = -1.0 + (Double(col) + 0.5) * step
                probs[row * resolution + col] = predictProbability(x: x, y: y, state: state)
            }
        }
        return DecisionBoundaryGrid(resolution: resolution, probabilities: probs)
    }

    /// Guarantees `checkpoint.decisionBoundary` matches `checkpoint.predictionState` (P1-8).
    public static func ensureFreshDecisionBoundary(for checkpoint: Checkpoint) -> Checkpoint {
        guard !checkpoint.hasFreshDecisionBoundary else { return checkpoint }
        return Checkpoint(
            id: checkpoint.id,
            epoch: checkpoint.epoch,
            predictionState: checkpoint.predictionState,
            trainingMetrics: checkpoint.trainingMetrics,
            validationMetrics: checkpoint.validationMetrics,
            trainingProbabilities: checkpoint.trainingProbabilities,
            trainingReferenceLabels: checkpoint.trainingReferenceLabels,
            validationProbabilities: checkpoint.validationProbabilities,
            validationReferenceLabels: checkpoint.validationReferenceLabels,
            decisionBoundary: computeDecisionBoundary(state: checkpoint.predictionState),
            threshold: checkpoint.threshold,
            computeUnitsUsed: checkpoint.computeUnitsUsed,
            datasetID: checkpoint.datasetID,
            datasetVersion: checkpoint.datasetVersion,
            hasFreshDecisionBoundary: true
        )
    }
}
