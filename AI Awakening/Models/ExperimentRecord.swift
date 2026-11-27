import Foundation

/// Diagnosis categories emitted by `DiagnosisEngine`.
public enum DiagnosisCategory: String, Codable, CaseIterable, Sendable {
    case underfitting
    case overfitting
    case unstableTraining
    case slowConvergence
    case insufficientCapacity
    case labelNoise
    case classImbalance
    case dataLeakage
    case computeExhausted
    case healthy

    public var displayTitle: String {
        switch self {
        case .underfitting: return "欠擬合 (Underfitting)"
        case .overfitting: return "過擬合 (Overfitting)"
        case .unstableTraining: return "訓練不穩定／震盪發散 (Unstable Training)"
        case .slowConvergence: return "收斂過慢 (Slow Convergence)"
        case .insufficientCapacity: return "模型容量不足 (Insufficient Capacity)"
        case .labelNoise: return "資料標註雜訊過高 (Label Noise)"
        case .classImbalance: return "類別嚴重不平衡 (Class Imbalance)"
        case .dataLeakage: return "資料洩漏風險 (Data Leakage)"
        case .computeExhausted: return "運算資源耗盡 (Compute Exhausted)"
        case .healthy: return "訓練健康收斂 (Healthy Convergence)"
        }
    }
}

public enum DiagnosisSeverity: String, Codable, Sendable {
    case info
    case warning
    case critical
}

public struct DiagnosisFinding: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let category: DiagnosisCategory
    public let severity: DiagnosisSeverity
    public let title: String
    public let explanation: String
    public let evidence: [String]
    public let suggestedActions: [String]

    public init(
        id: UUID = UUID(),
        category: DiagnosisCategory,
        severity: DiagnosisSeverity,
        title: String,
        explanation: String,
        evidence: [String],
        suggestedActions: [String]
    ) {
        self.id = id
        self.category = category
        self.severity = severity
        self.title = title
        self.explanation = explanation
        self.evidence = evidence
        self.suggestedActions = suggestedActions
    }
}

/// Snapshot of dataset preparation state at the time an experiment ran.
public struct DatasetSummarySnapshot: Codable, Equatable, Sendable {
    public let datasetType: DatasetType
    public let baseRule: DatasetType
    public let totalSamples: Int
    public let trainingCount: Int
    public let validationCount: Int
    public let testCount: Int
    public let splitRatio: SplitRatio
    public let isStratified: Bool
    public let isGroupAware: Bool
    public let missingRemaining: Int
    public let duplicatesRemaining: Int
    public let relabeledCount: Int
    public let removedDuplicateCount: Int
    public let handledMissingCount: Int
    public let balancedClassCount: Int
    public let collectedExtraCount: Int
    public let hasLeakageRisk: Bool
    public let hasSevereLeakage: Bool

    public init(from dataset: Dataset, health: DatasetHealthReport) {
        self.datasetType = dataset.type
        self.baseRule = dataset.baseRule
        self.totalSamples = health.totalCount
        self.trainingCount = health.trainingCount
        self.validationCount = health.validationCount
        self.testCount = health.testCount
        self.splitRatio = dataset.splitRatio
        self.isStratified = dataset.isStratified
        self.isGroupAware = dataset.isGroupAware
        self.missingRemaining = health.missingValueCount
        self.duplicatesRemaining = health.duplicateCount
        self.relabeledCount = dataset.relabeledCount
        self.removedDuplicateCount = dataset.removedDuplicateCount
        self.handledMissingCount = dataset.handledMissingCount
        self.balancedClassCount = dataset.balancedClassCount
        self.collectedExtraCount = dataset.collectedExtraCount
        self.hasLeakageRisk = health.leakage.hasLeakageRisk
        self.hasSevereLeakage = health.leakage.hasSevereLeakage
    }
}

/// Immutable record of a completed or interrupted training experiment (Section 14 & 15.4).
public struct ExperimentRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let experimentNumber: Int
    public let timestamp: Date
    public let missionID: String
    public let datasetSeed: UInt64
    public let modelInitSeed: UInt64
    public let trainingNoiseSeed: UInt64
    public let configuration: ModelConfiguration
    public let datasetSummary: DatasetSummarySnapshot
    public let snapshots: [EpochSnapshot]
    public let bestCheckpoint: Checkpoint
    public let finalCheckpoint: Checkpoint
    public let stopReason: TrainingStopReason
    public let computeUnitsUsed: Int
    public let diagnosisFindings: [DiagnosisFinding]
    public var notes: String

    public init(
        id: UUID = UUID(),
        experimentNumber: Int,
        timestamp: Date = Date(),
        missionID: String,
        datasetSeed: UInt64,
        modelInitSeed: UInt64,
        trainingNoiseSeed: UInt64,
        configuration: ModelConfiguration,
        datasetSummary: DatasetSummarySnapshot,
        snapshots: [EpochSnapshot],
        bestCheckpoint: Checkpoint,
        finalCheckpoint: Checkpoint,
        stopReason: TrainingStopReason,
        computeUnitsUsed: Int,
        diagnosisFindings: [DiagnosisFinding],
        notes: String = ""
    ) {
        self.id = id
        self.experimentNumber = experimentNumber
        self.timestamp = timestamp
        self.missionID = missionID
        self.datasetSeed = datasetSeed
        self.modelInitSeed = modelInitSeed
        self.trainingNoiseSeed = trainingNoiseSeed
        self.configuration = configuration
        self.datasetSummary = datasetSummary
        self.snapshots = snapshots
        self.bestCheckpoint = bestCheckpoint
        self.finalCheckpoint = finalCheckpoint
        self.stopReason = stopReason
        self.computeUnitsUsed = computeUnitsUsed
        self.diagnosisFindings = diagnosisFindings
        self.notes = notes
    }

    public var generalizationGapAccuracy: Double {
        let trainAcc = bestCheckpoint.trainingMetrics.accuracy ?? 0
        let valAcc = bestCheckpoint.validationMetrics.accuracy ?? 0
        return trainAcc - valAcc
    }

    public var generalizationGapLoss: Double {
        bestCheckpoint.validationMetrics.loss - bestCheckpoint.trainingMetrics.loss
    }
}
