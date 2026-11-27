import Foundation

/// 2x2 Binary Classification Confusion Matrix (Section 8.2).
public struct ConfusionMatrix: Codable, Equatable, Sendable {
    public let tp: Int
    public let tn: Int
    public let fp: Int
    public let fn: Int

    public init(tp: Int, tn: Int, fp: Int, fn: Int) {
        self.tp = tp
        self.tn = tn
        self.fp = fp
        self.fn = fn
    }

    public var total: Int { tp + tn + fp + fn }
}

/// Complete evaluation metrics computed consistently from one `ConfusionMatrix` (Section 8.3).
/// Denominator-zero metrics remain `nil` (displayed as "N/A") with an explicit explanation.
public struct EvaluationMetrics: Codable, Equatable, Sendable {
    public let loss: Double
    public let confusionMatrix: ConfusionMatrix
    public let accuracy: Double?
    public let precision: Double?
    public let recall: Double?
    public let f1Score: Double?
    public let precisionNAReason: String?
    public let recallNAReason: String?
    public let f1NAReason: String?

    public init(
        loss: Double,
        confusionMatrix: ConfusionMatrix,
        accuracy: Double?,
        precision: Double?,
        recall: Double?,
        f1Score: Double?,
        precisionNAReason: String? = nil,
        recallNAReason: String? = nil,
        f1NAReason: String? = nil
    ) {
        self.loss = loss
        self.confusionMatrix = confusionMatrix
        self.accuracy = accuracy
        self.precision = precision
        self.recall = recall
        self.f1Score = f1Score
        self.precisionNAReason = precisionNAReason
        self.recallNAReason = recallNAReason
        self.f1NAReason = f1NAReason
    }
}

/// Support point in the Gaussian kernel training memorization field (Section 7.4).
/// Strictly constructed from Training Dataset `observedLabel`s only.
public struct MemorySupportPoint: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let residual: Double

    public init(x: Double, y: Double, residual: Double) {
        self.x = x
        self.y = y
        self.residual = residual
    }
}

/// Immutable simulation predictor snapshot ensuring consistent inference and boundary rendering.
public struct PredictionState: Codable, Equatable, Sendable {
    public let isLinearTask: Bool
    public let modelType: ModelType
    public let q: Double
    public let m: Double
    public let A: Double
    public let bias: Double
    public let initialPhase: Double
    public let oscillation: Double
    public let batchNoise: Double
    public let epoch: Int
    public let trainingNoiseSeed: UInt64
    public let memoryPoints: [MemorySupportPoint]
    public let sigma: Double

    public init(
        isLinearTask: Bool,
        modelType: ModelType,
        q: Double,
        m: Double,
        A: Double,
        bias: Double,
        initialPhase: Double,
        oscillation: Double,
        batchNoise: Double,
        epoch: Int,
        trainingNoiseSeed: UInt64,
        memoryPoints: [MemorySupportPoint],
        sigma: Double = EngineConstants.defaultKernelSigma
    ) {
        self.isLinearTask = isLinearTask
        self.modelType = modelType
        self.q = q
        self.m = m
        self.A = A
        self.bias = bias
        self.initialPhase = initialPhase
        self.oscillation = oscillation
        self.batchNoise = batchNoise
        self.epoch = epoch
        self.trainingNoiseSeed = trainingNoiseSeed
        self.memoryPoints = memoryPoints
        self.sigma = sigma
    }
}

/// 40x40 precomputed probability heatmap grid produced directly by `PredictionEngine` (Section 7.6).
public struct DecisionBoundaryGrid: Codable, Equatable, Sendable {
    public let resolution: Int
    public let probabilities: [Double]

    public init(resolution: Int = EngineConstants.defaultGridResolution, probabilities: [Double]) {
        self.resolution = resolution
        self.probabilities = probabilities
    }
}

/// Saved model checkpoint preserving both prediction state and cached validation probabilities
/// so Classification Threshold adjustments never recompute Loss or consume Compute Units.
public struct Checkpoint: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let epoch: Int
    public let predictionState: PredictionState
    public var trainingMetrics: EvaluationMetrics
    public var validationMetrics: EvaluationMetrics
    public let validationProbabilities: [Double]
    public let validationReferenceLabels: [Int]
    public let decisionBoundary: DecisionBoundaryGrid
    public var threshold: Double
    public let computeUnitsUsed: Int

    public init(
        id: UUID = UUID(),
        epoch: Int,
        predictionState: PredictionState,
        trainingMetrics: EvaluationMetrics,
        validationMetrics: EvaluationMetrics,
        validationProbabilities: [Double],
        validationReferenceLabels: [Int],
        decisionBoundary: DecisionBoundaryGrid,
        threshold: Double,
        computeUnitsUsed: Int
    ) {
        self.id = id
        self.epoch = epoch
        self.predictionState = predictionState
        self.trainingMetrics = trainingMetrics
        self.validationMetrics = validationMetrics
        self.validationProbabilities = validationProbabilities
        self.validationReferenceLabels = validationReferenceLabels
        self.decisionBoundary = decisionBoundary
        self.threshold = threshold
        self.computeUnitsUsed = computeUnitsUsed
    }
}
