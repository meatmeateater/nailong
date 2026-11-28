import Foundation

/// Cross-partition duplicate/source overlap report (Section 4.5).
public struct LeakageReport: Codable, Equatable, Sendable {
    public let overlappingSourceIDs: [String]
    public let overlappingDuplicateGroups: [String]
    public let leakageCount: Int
    public let trainValLeakageCount: Int
    public let testLeakageCount: Int
    public let hasLeakageRisk: Bool
    public let hasSevereLeakage: Bool
    public let summary: String
}

/// Health & quality summary of a Dataset without exposing `trueLabel`s.
public struct DatasetHealthReport: Codable, Equatable, Sendable {
    public let totalCount: Int
    public let trainingCount: Int
    public let validationCount: Int
    public let testCount: Int
    public let unassignedCount: Int
    public let trainingPositiveCount: Int
    public let trainingNegativeCount: Int
    public let validationPositiveCount: Int
    public let validationNegativeCount: Int
    public let testPositiveCount: Int
    public let testNegativeCount: Int
    public let missingValueCount: Int
    public let duplicateCount: Int
    public let suspiciousCount: Int
    public let warnings: [String]
    public let isValidForTraining: Bool
    public let leakage: LeakageReport
}

/// Complete mutable dataset managed by `DatasetEngine`.
/// Tracks monotonic `version` so checkpoints & evaluations never mix across dataset mutations.
public struct Dataset: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var version: Int
    public var type: DatasetType
    public var baseRule: DatasetType
    public var samples: [DataSample]
    public var splitRatio: SplitRatio
    public var isStratified: Bool
    public var isGroupAware: Bool
    public var datasetSeed: UInt64
    public var operationsLog: [String]
    public var reviewedCount: Int
    public var relabeledCount: Int
    public var removedDuplicateCount: Int
    public var handledMissingCount: Int
    public var balancedClassCount: Int
    public var collectedExtraCount: Int
    public var hasPerformedSplit: Bool

    public init(
        id: UUID = UUID(),
        version: Int = 1,
        type: DatasetType,
        baseRule: DatasetType,
        samples: [DataSample],
        splitRatio: SplitRatio = .r60_20_20,
        isStratified: Bool = true,
        isGroupAware: Bool = true,
        datasetSeed: UInt64,
        operationsLog: [String] = [],
        reviewedCount: Int = 0,
        relabeledCount: Int = 0,
        removedDuplicateCount: Int = 0,
        handledMissingCount: Int = 0,
        balancedClassCount: Int = 0,
        collectedExtraCount: Int = 0,
        hasPerformedSplit: Bool = false
    ) {
        self.id = id
        self.version = version
        self.type = type
        self.baseRule = baseRule
        self.samples = samples
        self.splitRatio = splitRatio
        self.isStratified = isStratified
        self.isGroupAware = isGroupAware
        self.datasetSeed = datasetSeed
        self.operationsLog = operationsLog
        self.reviewedCount = reviewedCount
        self.relabeledCount = relabeledCount
        self.removedDuplicateCount = removedDuplicateCount
        self.handledMissingCount = handledMissingCount
        self.balancedClassCount = balancedClassCount
        self.collectedExtraCount = collectedExtraCount
        self.hasPerformedSplit = hasPerformedSplit
    }

    private enum CodingKeys: String, CodingKey {
        case id, version, type, baseRule, samples, splitRatio, isStratified, isGroupAware
        case datasetSeed, operationsLog, reviewedCount, relabeledCount
        case removedDuplicateCount, handledMissingCount, balancedClassCount
        case collectedExtraCount, hasPerformedSplit
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        self.type = try c.decode(DatasetType.self, forKey: .type)
        self.baseRule = try c.decode(DatasetType.self, forKey: .baseRule)
        self.samples = try c.decode([DataSample].self, forKey: .samples)
        self.splitRatio = try c.decode(SplitRatio.self, forKey: .splitRatio)
        self.isStratified = try c.decode(Bool.self, forKey: .isStratified)
        self.isGroupAware = try c.decode(Bool.self, forKey: .isGroupAware)
        self.datasetSeed = try c.decode(UInt64.self, forKey: .datasetSeed)
        self.operationsLog = try c.decodeIfPresent([String].self, forKey: .operationsLog) ?? []
        self.reviewedCount = try c.decodeIfPresent(Int.self, forKey: .reviewedCount) ?? 0
        self.relabeledCount = try c.decodeIfPresent(Int.self, forKey: .relabeledCount) ?? 0
        self.removedDuplicateCount = try c.decodeIfPresent(Int.self, forKey: .removedDuplicateCount) ?? 0
        self.handledMissingCount = try c.decodeIfPresent(Int.self, forKey: .handledMissingCount) ?? 0
        self.balancedClassCount = try c.decodeIfPresent(Int.self, forKey: .balancedClassCount) ?? 0
        self.collectedExtraCount = try c.decodeIfPresent(Int.self, forKey: .collectedExtraCount) ?? 0
        self.hasPerformedSplit = try c.decodeIfPresent(Bool.self, forKey: .hasPerformedSplit) ?? false
    }

    public var isLinearTask: Bool {
        baseRule == .linear
    }

    public var trainingSamples: [DataSample] {
        samples.filter { $0.partition == .training }
    }

    public var validationSamples: [DataSample] {
        samples.filter { $0.partition == .validation }
    }

    public var testSamples: [DataSample] {
        samples.filter { $0.partition == .test }
    }

    /// Non-missing training samples used as effective `N` during simulation.
    public var effectiveTrainingSamples: [DataSample] {
        samples.filter { $0.partition == .training && !$0.hasMissingValue }
    }

    /// Non-missing validation samples.
    public var effectiveValidationSamples: [DataSample] {
        let nonMissing = samples.filter { $0.partition == .validation && !$0.hasMissingValue }
        return nonMissing.isEmpty ? validationSamples : nonMissing
    }

    /// Non-missing test samples.
    public var effectiveTestSamples: [DataSample] {
        let nonMissing = samples.filter { $0.partition == .test && !$0.hasMissingValue }
        return nonMissing.isEmpty ? testSamples : nonMissing
    }

    /// Deterministic fingerprint of the current Test Set composition used for Test Isolation tracking.
    public var testPartitionFingerprint: String {
        let items = effectiveTestSamples
            .map { "\($0.id.uuidString):\($0.sourceID)" }
            .sorted()
            .joined(separator: "|")
        var hash: UInt64 = 14695981039346656037
        for byte in items.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return "\(effectiveTestSamples.count)-\(String(hash, radix: 16))"
    }

    /// Simulation-only label noise ratio `ρ` in training samples (`0...1`).
    /// Computed strictly inside simulation engines, never shown as ground-truth answer key.
    public var trainingNoiseRatio: Double {
        let effective = effectiveTrainingSamples
        guard !effective.isEmpty else { return 0 }
        let mismatches = effective.filter { $0.observedLabel != $0.trueLabel }.count
        return Double(mismatches) / Double(effective.count)
    }

    /// Observed positive ratio `π` in training samples.
    public var trainingPositiveObservedRatio: Double {
        let effective = effectiveTrainingSamples
        guard !effective.isEmpty else { return 0.5 }
        let positives = effective.filter { $0.observedLabel == 1 }.count
        return Double(positives) / Double(effective.count)
    }
}
