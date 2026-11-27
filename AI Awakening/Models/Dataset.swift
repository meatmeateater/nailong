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
public struct Dataset: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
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
