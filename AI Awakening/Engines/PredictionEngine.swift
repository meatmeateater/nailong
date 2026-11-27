import Foundation

/// Unified simulation prediction mechanism (Section 7).
/// Guarantees Decision Boundary grids, Loss, and Evaluation Metrics are derived from one exact function.
public enum PredictionEngine {

    /// Base task feature function `F(x, y)` (Section 7.1).
    /// Note: These pre-defined functions embed structural approximations for simulation,
    /// rather than weights learned via gradient descent.
    public static func baseFeature(
        x: Double,
        y: Double,
        isLinearTask: Bool,
        modelType: ModelType
    ) -> Double {
        if isLinearTask {
            return tanh(2.0 * (x + 0.65 * y) / 1.65)
        }
        switch modelType {
        case .linearClassifier:
            return tanh(2.0 * x)
        case .smallNeuralNetwork, .largeNeuralNetwork:
            return tanh(3.0 * x * y)
        }
    }

    /// Initial prediction perturbation `R(x, y) = sin(4x + 3y + φ)` (Section 6.8).
    public static func initialPerturbation(x: Double, y: Double, phase: Double) -> Double {
        sin(4.0 * x + 3.0 * y + phase)
    }

    /// Class imbalance logit offset `bias = 0.5 * q * ln(π / (1 - π))` (Section 7.2).
    public static func classImbalanceBias(q: Double, positiveRatio: Double) -> Double {
        let piClamped = min(0.98, max(0.02, positiveRatio))
        return 0.5 * q * log(piClamped / (1.0 - piClamped))
    }

    /// Base logit before Gaussian memorization field and instability terms (Section 7.3).
    public static func baseLogit(
        x: Double,
        y: Double,
        isLinearTask: Bool,
        modelType: ModelType,
        q: Double,
        A: Double,
        bias: Double,
        initialPhase: Double
    ) -> Double {
        let f = baseFeature(x: x, y: y, isLinearTask: isLinearTask, modelType: modelType)
        let r = initialPerturbation(x: x, y: y, phase: initialPhase)
        return A * f + 0.6 * (1.0 - q) * r + bias
    }

    /// Constructs Gaussian kernel support points strictly from Training Dataset `observedLabel`s (Section 7.4).
    /// Validation and Test labels must NEVER enter the memorization field.
    public static func buildMemorySupportPoints(
        trainingSamples: [DataSample],
        isLinearTask: Bool,
        modelType: ModelType,
        q: Double,
        A: Double,
        bias: Double,
        initialPhase: Double
    ) -> [MemorySupportPoint] {
        trainingSamples.compactMap { sample in
            guard sample.partition == .training, !sample.hasMissingValue else { return nil }
            let base = baseLogit(
                x: sample.featureX,
                y: sample.featureY,
                isLinearTask: isLinearTask,
                modelType: modelType,
                q: q,
                A: A,
                bias: bias,
                initialPhase: initialPhase
            )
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
        let cutoffSq = 12.5 * twoSigmaSq // exp(-12.5) < 4e-6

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

    /// Deterministic spatial batch-noise term seeded by `trainingNoiseSeed` and `epoch`.
    public static func batchNoiseTerm(x: Double, y: Double, state: PredictionState) -> Double {
        guard state.epoch > 0, state.batchNoise > 0 else { return 0.0 }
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

    /// Computes positive-class probability `p` in `(0, 1)` for a point `(x, y)` (Section 7.4 & 7.5).
    public static func predictProbability(x: Double, y: Double, state: PredictionState) -> Double {
        let base = baseLogit(
            x: x,
            y: y,
            isLinearTask: state.isLinearTask,
            modelType: state.modelType,
            q: state.q,
            A: state.A,
            bias: state.bias,
            initialPhase: state.initialPhase
        )
        let mem = state.m > 0.0001
            ? state.m * memorizationField(x: x, y: y, memoryPoints: state.memoryPoints, sigma: state.sigma)
            : 0.0
        let noise = batchNoiseTerm(x: x, y: y, state: state)
        let rawZ = base + mem + state.oscillation + noise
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
            // Row 0 is top (y near +1), row (resolution-1) is bottom (y near -1)
            let y = 1.0 - (Double(row) + 0.5) * step
            for col in 0..<resolution {
                let x = -1.0 + (Double(col) + 0.5) * step
                probs[row * resolution + col] = predictProbability(x: x, y: y, state: state)
            }
        }
        return DecisionBoundaryGrid(resolution: resolution, probabilities: probs)
    }
}
