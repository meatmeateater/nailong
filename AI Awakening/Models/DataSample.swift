import Foundation

/// Dataset split partition assignment.
public enum DatasetPartition: String, Codable, CaseIterable, Sendable {
    case unassigned
    case training
    case validation
    case test

    public var displayName: String {
        switch self {
        case .unassigned: return "未分割"
        case .training: return "Training"
        case .validation: return "Validation"
        case .test: return "Test"
        }
    }
}

/// Player-observable quality clues for a single sample (Section 4.1).
/// Never reveals `trueLabel` directly.
public enum DataQualityHint: String, Codable, CaseIterable, Sendable {
    case normal
    case suspiciousLabel
    case duplicateCandidate
    case missingField
    case verified

    public var displayName: String {
        switch self {
        case .normal: return "正常"
        case .suspiciousLabel: return "可疑標註"
        case .duplicateCandidate: return "疑似重複來源"
        case .missingField: return "欄位缺失"
        case .verified: return "已人工確認"
        }
    }
}

/// Five canonical dataset archetypes defined in Section 4.2.
public enum DatasetType: String, Codable, CaseIterable, Sendable {
    case linear
    case nonLinear
    case noisy
    case imbalanced
    case distributionShift

    public var displayName: String {
        switch self {
        case .linear: return "Dataset A：Linear Separation"
        case .nonLinear: return "Dataset B：Non-linear (XOR)"
        case .noisy: return "Dataset C：Noisy Dataset"
        case .imbalanced: return "Dataset D：Imbalanced (10% Pos)"
        case .distributionShift: return "Dataset E：Distribution Shift"
        }
    }

    public var shortName: String {
        switch self {
        case .linear: return "Linear"
        case .nonLinear: return "Non-linear"
        case .noisy: return "Noisy"
        case .imbalanced: return "Imbalanced"
        case .distributionShift: return "Shift"
        }
    }
}

/// Supported train/validation/test split ratios (Section 4.3).
public enum SplitRatio: String, Codable, CaseIterable, Sendable {
    case r60_20_20
    case r70_15_15
    case r80_10_10

    public var displayName: String {
        switch self {
        case .r60_20_20: return "60 / 20 / 20"
        case .r70_15_15: return "70 / 15 / 15"
        case .r80_10_10: return "80 / 10 / 10"
        }
    }

    public var fractions: (train: Double, validation: Double, test: Double) {
        switch self {
        case .r60_20_20: return (0.60, 0.20, 0.20)
        case .r70_15_15: return (0.70, 0.15, 0.15)
        case .r80_10_10: return (0.80, 0.10, 0.10)
        }
    }
}

/// Missing-value remediation strategies in the Data Lab.
public enum MissingValueStrategy: String, Codable, CaseIterable, Sendable {
    case imputeTrainingMean
    case removeRows

    public var displayName: String {
        switch self {
        case .imputeTrainingMean: return "以 Training 平均數補值（無洩漏）"
        case .removeRows: return "移除含有缺失值的資料"
        }
    }
}

/// Single 2D binary classification sample (Section 4.1).
/// `trueLabel` is strictly engine-internal and must never be surfaced to the player UI
/// or leaked into model prediction / memory fields.
public struct DataSample: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var sourceID: String
    public var featureX: Double
    public var featureY: Double
    public let trueLabel: Int
    public var observedLabel: Int
    public var hasMissingValue: Bool
    public var isMissingX: Bool
    public var isMissingY: Bool
    public var duplicateGroupID: String?
    public var qualityHint: DataQualityHint
    public var partition: DatasetPartition
    public var isReviewed: Bool
    public var wasRelabeled: Bool

    public init(
        id: UUID = UUID(),
        sourceID: String,
        featureX: Double,
        featureY: Double,
        trueLabel: Int,
        observedLabel: Int,
        hasMissingValue: Bool = false,
        isMissingX: Bool = false,
        isMissingY: Bool = false,
        duplicateGroupID: String? = nil,
        qualityHint: DataQualityHint = .normal,
        partition: DatasetPartition = .unassigned,
        isReviewed: Bool = false,
        wasRelabeled: Bool = false
    ) {
        self.id = id
        self.sourceID = sourceID
        self.featureX = min(1.0, max(-1.0, featureX))
        self.featureY = min(1.0, max(-1.0, featureY))
        self.trueLabel = trueLabel
        self.observedLabel = observedLabel
        self.hasMissingValue = hasMissingValue
        self.isMissingX = isMissingX
        self.isMissingY = isMissingY
        self.duplicateGroupID = duplicateGroupID
        self.qualityHint = qualityHint
        self.partition = partition
        self.isReviewed = isReviewed
        self.wasRelabeled = wasRelabeled
    }
}
