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

/// Result of comparing two experiments for controlled-variable validity.
public struct ControlledComparisonReport: Equatable, Sendable {
    public let changedDimensions: [String]
    public let sameSeeds: Bool
    public let sameDataset: Bool
    public let isControlledSingleOrDataExperiment: Bool
    public let summary: String
}

/// Immutable record of a completed or interrupted training experiment (Section 14 & 15.4).
/// Captures full `datasetSnapshot`, `engineVersion`, seeds, `bestCheckpoint`,
/// `finalCheckpoint` (last executed), `restoredCheckpoint`, and `actualComputeUnitsUsed`.
public struct ExperimentRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let experimentNumber: Int
    public let timestamp: Date
    public let missionID: String
    public let engineVersion: String
    public let sessionSeed: UInt64
    public let datasetSeed: UInt64
    public let modelInitSeed: UInt64
    public let trainingNoiseSeed: UInt64
    public let eventSeed: UInt64
    public let datasetVersion: Int
    public let datasetSnapshot: Dataset?
    public let configuration: ModelConfiguration
    public let datasetSummary: DatasetSummarySnapshot
    public let snapshots: [EpochSnapshot]
    public let bestCheckpoint: Checkpoint
    public let finalCheckpoint: Checkpoint
    public let restoredCheckpoint: Checkpoint
    public let stopReason: TrainingStopReason
    public let actualComputeUnitsUsed: Int
    public let computeUnitsUsed: Int
    public let diagnosisFindings: [DiagnosisFinding]
    public var notes: String

    public init(
        id: UUID = UUID(),
        experimentNumber: Int,
        timestamp: Date = Date(),
        missionID: String,
        engineVersion: String = EngineConstants.engineVersion,
        sessionSeed: UInt64 = 0,
        datasetSeed: UInt64,
        modelInitSeed: UInt64,
        trainingNoiseSeed: UInt64,
        eventSeed: UInt64 = 0,
        datasetVersion: Int = 1,
        datasetSnapshot: Dataset? = nil,
        configuration: ModelConfiguration,
        datasetSummary: DatasetSummarySnapshot,
        snapshots: [EpochSnapshot],
        bestCheckpoint: Checkpoint,
        finalCheckpoint: Checkpoint,
        restoredCheckpoint: Checkpoint? = nil,
        stopReason: TrainingStopReason,
        computeUnitsUsed: Int,
        actualComputeUnitsUsed: Int? = nil,
        diagnosisFindings: [DiagnosisFinding],
        notes: String = ""
    ) {
        self.id = id
        self.experimentNumber = experimentNumber
        self.timestamp = timestamp
        self.missionID = missionID
        self.engineVersion = engineVersion
        self.sessionSeed = sessionSeed == 0 ? datasetSeed : sessionSeed
        self.datasetSeed = datasetSeed
        self.modelInitSeed = modelInitSeed
        self.trainingNoiseSeed = trainingNoiseSeed
        self.eventSeed = eventSeed
        self.datasetVersion = datasetSnapshot?.version ?? datasetVersion
        self.datasetSnapshot = datasetSnapshot
        self.configuration = configuration
        self.datasetSummary = datasetSummary
        self.snapshots = snapshots
        self.bestCheckpoint = bestCheckpoint
        self.finalCheckpoint = finalCheckpoint
        let resolvedRestored = restoredCheckpoint ?? (stopReason == .earlyStopped ? bestCheckpoint : finalCheckpoint)
        self.restoredCheckpoint = resolvedRestored
        self.stopReason = stopReason
        let actualCU = actualComputeUnitsUsed ?? computeUnitsUsed
        self.actualComputeUnitsUsed = actualCU
        self.computeUnitsUsed = actualCU
        self.diagnosisFindings = diagnosisFindings
        self.notes = notes
    }

    private enum CodingKeys: String, CodingKey {
        case id, experimentNumber, timestamp, missionID, engineVersion
        case sessionSeed, datasetSeed, modelInitSeed, trainingNoiseSeed, eventSeed
        case datasetVersion, datasetSnapshot, configuration, datasetSummary
        case snapshots, bestCheckpoint, finalCheckpoint, restoredCheckpoint
        case stopReason, actualComputeUnitsUsed, computeUnitsUsed
        case diagnosisFindings, notes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.experimentNumber = try c.decode(Int.self, forKey: .experimentNumber)
        self.timestamp = try c.decode(Date.self, forKey: .timestamp)
        self.missionID = try c.decode(String.self, forKey: .missionID)
        self.engineVersion = try c.decodeIfPresent(String.self, forKey: .engineVersion) ?? "0.2.0"
        let dsSeed = try c.decode(UInt64.self, forKey: .datasetSeed)
        self.sessionSeed = try c.decodeIfPresent(UInt64.self, forKey: .sessionSeed) ?? dsSeed
        self.datasetSeed = dsSeed
        self.modelInitSeed = try c.decode(UInt64.self, forKey: .modelInitSeed)
        self.trainingNoiseSeed = try c.decode(UInt64.self, forKey: .trainingNoiseSeed)
        self.eventSeed = try c.decodeIfPresent(UInt64.self, forKey: .eventSeed) ?? 0
        self.datasetSnapshot = try c.decodeIfPresent(Dataset.self, forKey: .datasetSnapshot)
        self.datasetVersion = try c.decodeIfPresent(Int.self, forKey: .datasetVersion) ?? (datasetSnapshot?.version ?? 1)
        self.configuration = try c.decode(ModelConfiguration.self, forKey: .configuration)
        self.datasetSummary = try c.decode(DatasetSummarySnapshot.self, forKey: .datasetSummary)
        self.snapshots = try c.decode([EpochSnapshot].self, forKey: .snapshots)
        self.bestCheckpoint = try c.decode(Checkpoint.self, forKey: .bestCheckpoint)
        self.finalCheckpoint = try c.decode(Checkpoint.self, forKey: .finalCheckpoint)
        let stop = try c.decode(TrainingStopReason.self, forKey: .stopReason)
        self.stopReason = stop
        self.restoredCheckpoint = try c.decodeIfPresent(Checkpoint.self, forKey: .restoredCheckpoint)
            ?? (stop == .earlyStopped ? self.bestCheckpoint : self.finalCheckpoint)
        let cu = try c.decode(Int.self, forKey: .computeUnitsUsed)
        let actual = try c.decodeIfPresent(Int.self, forKey: .actualComputeUnitsUsed) ?? cu
        self.actualComputeUnitsUsed = actual
        self.computeUnitsUsed = cu
        self.diagnosisFindings = try c.decode([DiagnosisFinding].self, forKey: .diagnosisFindings)
        self.notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
    }

    /// True only when full Dataset Snapshot exists and Engine Version matches current simulator.
    public var isFullReplaySupported: Bool {
        datasetSnapshot != nil && engineVersion == EngineConstants.engineVersion
    }

    public var replayCompatibilityWarning: String? {
        if datasetSnapshot == nil {
            return "舊版歷史紀錄缺少完整 Dataset Snapshot，無法保證完整重現當初的資料處理與分割狀態，僅能以預設生成近似載入。"
        }
        if engineVersion != EngineConstants.engineVersion {
            return "此紀錄建立於引擎版本 v\(engineVersion)（目前為 v\(EngineConstants.engineVersion)），演算法已更新，Replay 結果可能與原紀錄略有差異。"
        }
        return nil
    }

    public var generalizationGapAccuracy: Double {
        let trainAcc = restoredCheckpoint.trainingMetrics.accuracy ?? 0
        let valAcc = restoredCheckpoint.validationMetrics.accuracy ?? 0
        return trainAcc - valAcc
    }

    public var generalizationGapLoss: Double {
        restoredCheckpoint.validationMetrics.loss - restoredCheckpoint.trainingMetrics.loss
    }

    /// Evaluates controlled-variable differences between two experiments (P2-11).
    public static func compareControlledVariables(
        base: ExperimentRecord,
        candidate: ExperimentRecord
    ) -> ControlledComparisonReport {
        let sameSeeds = base.datasetSeed == candidate.datasetSeed
            && base.modelInitSeed == candidate.modelInitSeed
            && base.trainingNoiseSeed == candidate.trainingNoiseSeed

        let sameDataset: Bool
        if let snapA = base.datasetSnapshot, let snapB = candidate.datasetSnapshot {
            sameDataset = snapA.samples == snapB.samples && snapA.version == snapB.version
        } else {
            sameDataset = base.datasetVersion == candidate.datasetVersion && base.datasetSummary == candidate.datasetSummary
        }

        var changed: [String] = []
        if !sameDataset { changed.append("Dataset") }
        if !sameSeeds { changed.append("Random Seed") }
        if base.configuration.modelType != candidate.configuration.modelType { changed.append("Model Type") }
        if base.configuration.learningRate != candidate.configuration.learningRate { changed.append("Learning Rate") }
        if base.configuration.epochs != candidate.configuration.epochs { changed.append("Epochs") }
        if base.configuration.batchSize != candidate.configuration.batchSize { changed.append("Batch Size") }
        if base.configuration.regularization != candidate.configuration.regularization { changed.append("Regularization") }
        if base.configuration.earlyStoppingEnabled != candidate.configuration.earlyStoppingEnabled
            || (base.configuration.earlyStoppingEnabled && base.configuration.patience != candidate.configuration.patience) {
            changed.append("Early Stopping")
        }

        if changed.isEmpty {
            return ControlledComparisonReport(
                changedDimensions: [],
                sameSeeds: sameSeeds,
                sameDataset: sameDataset,
                isControlledSingleOrDataExperiment: false,
                summary: "兩組實驗設定與資料完全相同（重複執行），未構成控制變因對照。"
            )
        }

        // Valid controlled experiment:
        // Case A: Same Dataset & Same Seeds, 1-2 related hyperparameters or model type changed (<= 2 config knobs).
        // Case B: Same Seeds & Same Model/Hyperparams, ONLY Dataset changed (data-centric comparison).
        let configChanges = changed.filter { $0 != "Dataset" && $0 != "Random Seed" }
        let isValidHyperparamControlled = sameDataset && sameSeeds && (1...2).contains(configChanges.count)
        let isValidDataControlled = !sameDataset && sameSeeds && configChanges.isEmpty

        let valid = isValidHyperparamControlled || isValidDataControlled
        let summary: String
        if isValidHyperparamControlled {
            summary = "控制變因成立（固定資料集與 Seed，僅變更：\(configChanges.joined(separator: "、"))）。"
        } else if isValidDataControlled {
            summary = "控制變因成立（固定模型與 Seed，僅改善 Dataset 品質／數量）。"
        } else {
            summary = "同時更動了過多變因（\(changed.joined(separator: "、"))），較難歸因因果影響。"
        }

        return ControlledComparisonReport(
            changedDimensions: changed,
            sameSeeds: sameSeeds,
            sameDataset: sameDataset,
            isControlledSingleOrDataExperiment: valid,
            summary: summary
        )
    }
}
