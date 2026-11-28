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
/// For `.linearClassifier`, prediction strictly uses affine logit `linearWeightX * x + linearWeightY * y + linearBias`
/// with zero Gaussian kernel, zero trigonometric perturbation, and zero spatial noise.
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

    // Affine linear parameters used strictly by `.linearClassifier`
    public let linearWeightX: Double
    public let linearWeightY: Double
    public let linearBias: Double

    // Training-derived empirical structural signals for Neural Network simulation
    public let empiricalLinearDirX: Double
    public let empiricalLinearDirY: Double
    public let empiricalLinearCenterX: Double
    public let empiricalLinearCenterY: Double
    public let empiricalLinearStrength: Double
    public let empiricalXorStrength: Double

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
        sigma: Double = EngineConstants.defaultKernelSigma,
        linearWeightX: Double = 0.0,
        linearWeightY: Double = 0.0,
        linearBias: Double = 0.0,
        empiricalLinearDirX: Double = 1.0,
        empiricalLinearDirY: Double = 0.0,
        empiricalLinearCenterX: Double = 0.0,
        empiricalLinearCenterY: Double = 0.0,
        empiricalLinearStrength: Double = 1.0,
        empiricalXorStrength: Double = 0.0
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
        self.linearWeightX = linearWeightX
        self.linearWeightY = linearWeightY
        self.linearBias = linearBias
        self.empiricalLinearDirX = empiricalLinearDirX
        self.empiricalLinearDirY = empiricalLinearDirY
        self.empiricalLinearCenterX = empiricalLinearCenterX
        self.empiricalLinearCenterY = empiricalLinearCenterY
        self.empiricalLinearStrength = empiricalLinearStrength
        self.empiricalXorStrength = empiricalXorStrength
    }

    private enum CodingKeys: String, CodingKey {
        case isLinearTask, modelType, q, m, A, bias, initialPhase, oscillation
        case batchNoise, epoch, trainingNoiseSeed, memoryPoints, sigma
        case linearWeightX, linearWeightY, linearBias
        case empiricalLinearDirX, empiricalLinearDirY
        case empiricalLinearCenterX, empiricalLinearCenterY
        case empiricalLinearStrength, empiricalXorStrength
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.isLinearTask = try c.decode(Bool.self, forKey: .isLinearTask)
        self.modelType = try c.decode(ModelType.self, forKey: .modelType)
        self.q = try c.decode(Double.self, forKey: .q)
        self.m = try c.decode(Double.self, forKey: .m)
        self.A = try c.decode(Double.self, forKey: .A)
        self.bias = try c.decode(Double.self, forKey: .bias)
        self.initialPhase = try c.decode(Double.self, forKey: .initialPhase)
        self.oscillation = try c.decode(Double.self, forKey: .oscillation)
        self.batchNoise = try c.decode(Double.self, forKey: .batchNoise)
        self.epoch = try c.decode(Int.self, forKey: .epoch)
        self.trainingNoiseSeed = try c.decode(UInt64.self, forKey: .trainingNoiseSeed)
        self.memoryPoints = try c.decode([MemorySupportPoint].self, forKey: .memoryPoints)
        self.sigma = try c.decodeIfPresent(Double.self, forKey: .sigma) ?? EngineConstants.defaultKernelSigma
        self.linearWeightX = try c.decodeIfPresent(Double.self, forKey: .linearWeightX) ?? 0.0
        self.linearWeightY = try c.decodeIfPresent(Double.self, forKey: .linearWeightY) ?? 0.0
        self.linearBias = try c.decodeIfPresent(Double.self, forKey: .linearBias) ?? 0.0
        self.empiricalLinearDirX = try c.decodeIfPresent(Double.self, forKey: .empiricalLinearDirX) ?? 1.0
        self.empiricalLinearDirY = try c.decodeIfPresent(Double.self, forKey: .empiricalLinearDirY) ?? 0.0
        self.empiricalLinearCenterX = try c.decodeIfPresent(Double.self, forKey: .empiricalLinearCenterX) ?? 0.0
        self.empiricalLinearCenterY = try c.decodeIfPresent(Double.self, forKey: .empiricalLinearCenterY) ?? 0.0
        self.empiricalLinearStrength = try c.decodeIfPresent(Double.self, forKey: .empiricalLinearStrength) ?? (isLinearTask ? 1.0 : 0.0)
        self.empiricalXorStrength = try c.decodeIfPresent(Double.self, forKey: .empiricalXorStrength) ?? (isLinearTask ? 0.0 : 1.0)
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

/// Saved model checkpoint preserving prediction state, dataset version binding,
/// and cached Training/Validation probabilities so Classification Threshold adjustments
/// synchronously update both sets without changing BCE Loss or consuming Compute Units.
public struct Checkpoint: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let epoch: Int
    public let predictionState: PredictionState
    public var trainingMetrics: EvaluationMetrics
    public var validationMetrics: EvaluationMetrics
    public let trainingProbabilities: [Double]
    public let trainingReferenceLabels: [Int]
    public let validationProbabilities: [Double]
    public let validationReferenceLabels: [Int]
    public let decisionBoundary: DecisionBoundaryGrid
    public var threshold: Double
    public let computeUnitsUsed: Int
    public let datasetID: UUID
    public let datasetVersion: Int
    public let hasFreshDecisionBoundary: Bool

    public init(
        id: UUID = UUID(),
        epoch: Int,
        predictionState: PredictionState,
        trainingMetrics: EvaluationMetrics,
        validationMetrics: EvaluationMetrics,
        trainingProbabilities: [Double] = [],
        trainingReferenceLabels: [Int] = [],
        validationProbabilities: [Double],
        validationReferenceLabels: [Int],
        decisionBoundary: DecisionBoundaryGrid,
        threshold: Double,
        computeUnitsUsed: Int,
        datasetID: UUID = UUID(),
        datasetVersion: Int = 1,
        hasFreshDecisionBoundary: Bool = true
    ) {
        self.id = id
        self.epoch = epoch
        self.predictionState = predictionState
        self.trainingMetrics = trainingMetrics
        self.validationMetrics = validationMetrics
        self.trainingProbabilities = trainingProbabilities
        self.trainingReferenceLabels = trainingReferenceLabels
        self.validationProbabilities = validationProbabilities
        self.validationReferenceLabels = validationReferenceLabels
        self.decisionBoundary = decisionBoundary
        self.threshold = threshold
        self.computeUnitsUsed = computeUnitsUsed
        self.datasetID = datasetID
        self.datasetVersion = datasetVersion
        self.hasFreshDecisionBoundary = hasFreshDecisionBoundary
    }

    private enum CodingKeys: String, CodingKey {
        case id, epoch, predictionState, trainingMetrics, validationMetrics
        case trainingProbabilities, trainingReferenceLabels
        case validationProbabilities, validationReferenceLabels
        case decisionBoundary, threshold, computeUnitsUsed
        case datasetID, datasetVersion, hasFreshDecisionBoundary
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.epoch = try c.decode(Int.self, forKey: .epoch)
        self.predictionState = try c.decode(PredictionState.self, forKey: .predictionState)
        self.trainingMetrics = try c.decode(EvaluationMetrics.self, forKey: .trainingMetrics)
        self.validationMetrics = try c.decode(EvaluationMetrics.self, forKey: .validationMetrics)
        self.trainingProbabilities = try c.decodeIfPresent([Double].self, forKey: .trainingProbabilities) ?? []
        self.trainingReferenceLabels = try c.decodeIfPresent([Int].self, forKey: .trainingReferenceLabels) ?? []
        self.validationProbabilities = try c.decode([Double].self, forKey: .validationProbabilities)
        self.validationReferenceLabels = try c.decode([Int].self, forKey: .validationReferenceLabels)
        self.decisionBoundary = try c.decode(DecisionBoundaryGrid.self, forKey: .decisionBoundary)
        self.threshold = try c.decode(Double.self, forKey: .threshold)
        self.computeUnitsUsed = try c.decode(Int.self, forKey: .computeUnitsUsed)
        self.datasetID = try c.decodeIfPresent(UUID.self, forKey: .datasetID) ?? UUID()
        self.datasetVersion = try c.decodeIfPresent(Int.self, forKey: .datasetVersion) ?? 1
        self.hasFreshDecisionBoundary = try c.decodeIfPresent(Bool.self, forKey: .hasFreshDecisionBoundary) ?? true
    }
}

/// Immutable record locking the submitted model, threshold, and dataset version upon Final Testing.
public struct OfficialTestSubmission: Codable, Equatable, Sendable {
    public let submissionID: UUID
    public let checkpointID: UUID
    public let predictionState: PredictionState
    public let lockedThreshold: Double
    public let datasetID: UUID
    public let datasetVersion: Int
    public let testFingerprint: String
    public let testMetrics: EvaluationMetrics
    public let isOfficialEvaluation: Bool
    public let submittedAt: Date

    public init(
        submissionID: UUID = UUID(),
        checkpointID: UUID,
        predictionState: PredictionState,
        lockedThreshold: Double,
        datasetID: UUID,
        datasetVersion: Int,
        testFingerprint: String,
        testMetrics: EvaluationMetrics,
        isOfficialEvaluation: Bool,
        submittedAt: Date = Date()
    ) {
        self.submissionID = submissionID
        self.checkpointID = checkpointID
        self.predictionState = predictionState
        self.lockedThreshold = lockedThreshold
        self.datasetID = datasetID
        self.datasetVersion = datasetVersion
        self.testFingerprint = testFingerprint
        self.testMetrics = testMetrics
        self.isOfficialEvaluation = isOfficialEvaluation
        self.submittedAt = submittedAt
    }
}
