import Foundation

/// Dataset generation, manipulation, splitting, and leakage auditing engine (Section 4).
public enum DatasetEngine {

    // MARK: - Ground Truth Rules (Section 4.2)

    /// Computes true class in the simulated world (strictly hidden from UI).
    public static func groundTruthLabel(x: Double, y: Double, baseRule: DatasetType) -> Int {
        switch baseRule {
        case .linear, .imbalanced:
            return (x + 0.65 * y) >= 0.0 ? 1 : 0
        case .nonLinear, .noisy, .distributionShift:
            return (x * y) >= 0.0 ? 1 : 0
        }
    }

    // MARK: - Generation

    public static func generateDataset(mission: Mission, seed: UInt64) -> Dataset {
        generateCustomDataset(
            type: mission.datasetType,
            baseRule: mission.baseRule,
            count: mission.initialSampleCount,
            noiseRatio: mission.labelNoiseRatio,
            duplicateRatio: mission.duplicateRatio,
            missingRatio: mission.missingRatio,
            splitRatio: mission.initialSplitRatio,
            preSplit: mission.preSplit,
            seed: seed
        )
    }

    public static func generateCustomDataset(
        type: DatasetType,
        baseRule: DatasetType,
        count: Int,
        noiseRatio: Double,
        duplicateRatio: Double,
        missingRatio: Double,
        splitRatio: SplitRatio = .r60_20_20,
        preSplit: Bool = false,
        seed: UInt64
    ) -> Dataset {
        var rng = SeededRandomGenerator(seed: seed)
        let resolvedRule: DatasetType = (type == .linear || type == .imbalanced)
            ? .linear
            : ((type == .nonLinear) ? .nonLinear : baseRule)

        let dupCount = max(0, min(count / 2, Int((Double(count) * duplicateRatio).rounded())))
        let uniqueCount = max(1, count - dupCount)

        var samples: [DataSample] = []
        samples.reserveCapacity(count)

        if type == .imbalanced {
            // Section 4.2 Dataset D: ~90% Class 0 and ~10% Class 1
            let targetPositives = max(1, Int((Double(uniqueCount) * 0.10).rounded()))
            let targetNegatives = max(1, uniqueCount - targetPositives)

            var posBuilt = 0
            var negBuilt = 0
            var attempts = 0
            while (posBuilt < targetPositives || negBuilt < targetNegatives) && attempts < uniqueCount * 40 {
                attempts += 1
                let x = rng.nextDouble(in: -0.95...0.95)
                let y = rng.nextDouble(in: -0.95...0.95)
                let label = groundTruthLabel(x: x, y: y, baseRule: .linear)
                if label == 1 && posBuilt < targetPositives {
                    samples.append(makeUniqueSample(index: samples.count, x: x, y: y, trueLabel: 1, rng: &rng))
                    posBuilt += 1
                } else if label == 0 && negBuilt < targetNegatives {
                    samples.append(makeUniqueSample(index: samples.count, x: x, y: y, trueLabel: 0, rng: &rng))
                    negBuilt += 1
                }
            }
        } else {
            for i in 0..<uniqueCount {
                let x = rng.nextDouble(in: -0.95...0.95)
                let y = rng.nextDouble(in: -0.95...0.95)
                let trueLabel = groundTruthLabel(x: x, y: y, baseRule: resolvedRule)
                samples.append(makeUniqueSample(index: i, x: x, y: y, trueLabel: trueLabel, rng: &rng))
            }
        }

        // Inject duplicate samples sharing `duplicateGroupID` (Section 4.1 & 4.5)
        for _ in 0..<dupCount where !samples.isEmpty {
            let originIndex = rng.nextInt(in: 0..<samples.count)
            let origin = samples[originIndex]
            let groupID = origin.duplicateGroupID ?? "DUP-\(origin.sourceID)"
            samples[originIndex].duplicateGroupID = groupID
            samples[originIndex].qualityHint = .duplicateCandidate

            let jitterX = min(0.98, max(-0.98, origin.featureX + rng.nextDouble(in: -0.02...0.02)))
            let jitterY = min(0.98, max(-0.98, origin.featureY + rng.nextDouble(in: -0.02...0.02)))
            let duplicate = DataSample(
                id: RandomEngine.deterministicUUID(using: &rng),
                sourceID: origin.sourceID,
                featureX: jitterX,
                featureY: jitterY,
                trueLabel: origin.trueLabel,
                observedLabel: origin.observedLabel,
                hasMissingValue: false,
                duplicateGroupID: groupID,
                qualityHint: .duplicateCandidate,
                partition: .unassigned
            )
            samples.append(duplicate)
        }

        // Inject label noise deterministically (allow up to 100% for testing edge cases)
        let clampedNoise = min(1.0, max(0.0, noiseRatio))
        let flipCount = Int((Double(samples.count) * clampedNoise).rounded())
        if flipCount > 0 {
            var indices = Array(samples.indices)
            indices.shuffle(using: &rng)
            for idx in indices.prefix(flipCount) {
                samples[idx].observedLabel = 1 - samples[idx].trueLabel
            }
        }

        // Inject missing values deterministically
        let clampedMissing = min(0.30, max(0.0, missingRatio))
        let missCount = Int((Double(samples.count) * clampedMissing).rounded())
        if missCount > 0 {
            var indices = Array(samples.indices)
            indices.shuffle(using: &rng)
            for idx in indices.prefix(missCount) {
                samples[idx].hasMissingValue = true
                let missX = rng.nextBool(probability: 0.5)
                samples[idx].isMissingX = missX
                samples[idx].isMissingY = !missX
                samples[idx].qualityHint = .missingField
            }
        }

        var dataset = Dataset(
            id: RandomEngine.deterministicUUID(using: &rng),
            version: 1,
            type: type,
            baseRule: resolvedRule,
            samples: samples,
            splitRatio: splitRatio,
            isStratified: true,
            isGroupAware: true,
            datasetSeed: seed
        )

        if preSplit {
            dataset = splitDataset(dataset, ratio: splitRatio, stratified: true, groupAware: true, seed: seed &+ 17)
            // Keep initial preSplit dataset starting at version 1 cleanly
            dataset.version = 1
        }

        return dataset
    }

    private static func makeUniqueSample(
        index: Int,
        x: Double,
        y: Double,
        trueLabel: Int,
        rng: inout SeededRandomGenerator
    ) -> DataSample {
        DataSample(
            id: RandomEngine.deterministicUUID(using: &rng),
            sourceID: String(format: "SRC-%04d", index + 1),
            featureX: x,
            featureY: y,
            trueLabel: trueLabel,
            observedLabel: trueLabel,
            partition: .unassigned
        )
    }

    /// Generates Dataset E (Distribution Shift) evaluation samples for post-deployment testing (Section 4.2 & 12).
    public static func generateShiftedDeploymentSamples(
        baseRule: DatasetType,
        count: Int = 80,
        seed: UInt64
    ) -> [DataSample] {
        var rng = SeededRandomGenerator(seed: seed ^ 0x541F_7001)
        var result: [DataSample] = []
        result.reserveCapacity(count)

        for i in 0..<count {
            let x = min(1.0, max(-1.0, rng.nextDouble(in: -0.6...1.0)))
            let y = min(1.0, max(-1.0, rng.nextDouble(in: -1.0...0.6)))
            let shiftedLabel: Int
            if baseRule == .linear {
                shiftedLabel = (0.35 * x - 0.85 * y - 0.15) >= 0.0 ? 1 : 0
            } else {
                shiftedLabel = ((x - 0.35) * (y + 0.35)) >= 0.0 ? 1 : 0
            }
            result.append(
                DataSample(
                    id: RandomEngine.deterministicUUID(using: &rng),
                    sourceID: String(format: "DEPLOY-%04d", i + 1),
                    featureX: x,
                    featureY: y,
                    trueLabel: shiftedLabel,
                    observedLabel: shiftedLabel,
                    partition: .test
                )
            )
        }
        return result
    }

    /// Generates brand-new unseen Test Set samples (preserving Training and Validation sets)
    /// so subsequent official evaluations test on truly fresh independent data (P0-1).
    public static func generateFreshIndependentTestSplit(
        for dataset: Dataset,
        seed: UInt64
    ) -> Dataset {
        var updated = dataset
        let existingTestCount = max(20, updated.testSamples.count)
        let currentPosRatio: Double = {
            if updated.type == .imbalanced { return 0.10 }
            let val = updated.validationSamples
            guard !val.isEmpty else { return 0.50 }
            return Double(val.filter { $0.trueLabel == 1 }.count) / Double(val.count)
        }()

        updated.samples.removeAll { $0.partition == .test }
        var rng = SeededRandomGenerator(seed: seed ^ UInt64(updated.version &+ 901))

        if updated.type == .imbalanced || currentPosRatio < 0.25 {
            let targetPos = max(2, Int((Double(existingTestCount) * 0.10).rounded()))
            let targetNeg = max(2, existingTestCount - targetPos)
            var pos = 0
            var neg = 0
            var attempts = 0
            while (pos < targetPos || neg < targetNeg) && attempts < existingTestCount * 50 {
                attempts += 1
                let x = rng.nextDouble(in: -0.95...0.95)
                let y = rng.nextDouble(in: -0.95...0.95)
                let t = groundTruthLabel(x: x, y: y, baseRule: updated.baseRule)
                if t == 1 && pos < targetPos {
                    updated.samples.append(DataSample(
                        id: RandomEngine.deterministicUUID(using: &rng),
                        sourceID: "TEST-NEW-\(updated.version)-\(updated.samples.count + 1)",
                        featureX: x, featureY: y, trueLabel: 1, observedLabel: 1, partition: .test
                    ))
                    pos += 1
                } else if t == 0 && neg < targetNeg {
                    updated.samples.append(DataSample(
                        id: RandomEngine.deterministicUUID(using: &rng),
                        sourceID: "TEST-NEW-\(updated.version)-\(updated.samples.count + 1)",
                        featureX: x, featureY: y, trueLabel: 0, observedLabel: 0, partition: .test
                    ))
                    neg += 1
                }
            }
        } else {
            for i in 0..<existingTestCount {
                let x = rng.nextDouble(in: -0.95...0.95)
                let y = rng.nextDouble(in: -0.95...0.95)
                let t = groundTruthLabel(x: x, y: y, baseRule: updated.baseRule)
                updated.samples.append(DataSample(
                    id: RandomEngine.deterministicUUID(using: &rng),
                    sourceID: "TEST-NEW-\(updated.version)-\(i + 1)",
                    featureX: x, featureY: y, trueLabel: t, observedLabel: t, partition: .test
                ))
            }
        }

        updated.version += 1
        updated.operationsLog.append("Generated fresh independent Test Set (\(existingTestCount) samples, v\(updated.version))")
        return updated
    }

    // MARK: - Splitting (Section 4.3)

    public static func splitDataset(
        _ dataset: Dataset,
        ratio: SplitRatio,
        stratified: Bool,
        groupAware: Bool,
        seed: UInt64
    ) -> Dataset {
        var updated = dataset
        updated.splitRatio = ratio
        updated.isStratified = stratified
        updated.isGroupAware = groupAware
        updated.hasPerformedSplit = true
        updated.version += 1

        guard !updated.samples.isEmpty else { return updated }

        var rng = SeededRandomGenerator(seed: seed)
        let fracs = ratio.fractions

        if groupAware {
            var groupMap: [String: [Int]] = [:]
            for idx in updated.samples.indices {
                let s = updated.samples[idx]
                let key = s.duplicateGroupID ?? s.sourceID
                groupMap[key, default: []].append(idx)
            }
            let groups = groupMap.keys.sorted().map { groupMap[$0]! }
            assignUnits(groups, into: &updated.samples, fractions: fracs, stratified: stratified, rng: &rng)
        } else {
            let units = updated.samples.indices.map { [$0] }
            assignUnits(units, into: &updated.samples, fractions: fracs, stratified: stratified, rng: &rng)
        }

        updated.operationsLog.append(
            "Split \(ratio.displayName) (Stratified: \(stratified ? "On" : "Off"), Group-aware: \(groupAware ? "On" : "Off"))"
        )
        return updated
    }

    private static func assignUnits(
        _ units: [[Int]],
        into samples: inout [DataSample],
        fractions: (train: Double, validation: Double, test: Double),
        stratified: Bool,
        rng: inout SeededRandomGenerator
    ) {
        if stratified {
            var posUnits: [[Int]] = []
            var negUnits: [[Int]] = []
            for unit in units {
                let first = samples[unit[0]]
                if first.observedLabel == 1 {
                    posUnits.append(unit)
                } else {
                    negUnits.append(unit)
                }
            }
            assignSlice(posUnits, into: &samples, fractions: fractions, rng: &rng)
            assignSlice(negUnits, into: &samples, fractions: fractions, rng: &rng)
        } else {
            assignSlice(units, into: &samples, fractions: fractions, rng: &rng)
        }
    }

    private static func assignSlice(
        _ units: [[Int]],
        into samples: inout [DataSample],
        fractions: (train: Double, validation: Double, test: Double),
        rng: inout SeededRandomGenerator
    ) {
        guard !units.isEmpty else { return }
        var shuffled = units
        shuffled.shuffle(using: &rng)

        let total = shuffled.count
        var trainCount = max(1, Int((Double(total) * fractions.train).rounded()))
        var valCount = max(total >= 3 ? 1 : 0, Int((Double(total) * fractions.validation).rounded()))
        if trainCount + valCount >= total && total >= 3 {
            trainCount = max(1, total - 2)
            valCount = 1
        }
        let valEnd = min(total, trainCount + valCount)

        for (pos, unit) in shuffled.enumerated() {
            let partition: DatasetPartition
            if pos < trainCount {
                partition = .training
            } else if pos < valEnd {
                partition = .validation
            } else {
                partition = .test
            }
            for idx in unit {
                samples[idx].partition = partition
            }
        }
    }

    // MARK: - Data Preparation Operations (Section 4.4)

    public static func collectMoreData(
        dataset: Dataset,
        count: Int = 50,
        highQuality: Bool,
        seed: UInt64
    ) -> Dataset {
        var updated = dataset
        var rng = SeededRandomGenerator(seed: seed ^ UInt64(updated.samples.count &+ 1))
        let targetPartition: DatasetPartition = updated.hasPerformedSplit ? .training : .unassigned
        let noiseRate = highQuality ? 0.01 : max(0.06, updated.type == .noisy ? 0.12 : 0.04)
        let startIndex = updated.samples.count

        for i in 0..<count {
            let x = rng.nextDouble(in: -0.95...0.95)
            let y = rng.nextDouble(in: -0.95...0.95)
            let trueLabel = groundTruthLabel(x: x, y: y, baseRule: updated.baseRule)
            let flipped = rng.nextBool(probability: noiseRate)
            let obs = flipped ? (1 - trueLabel) : trueLabel
            let sample = DataSample(
                id: RandomEngine.deterministicUUID(using: &rng),
                sourceID: String(format: "COL-%04d", startIndex + i + 1),
                featureX: x,
                featureY: y,
                trueLabel: trueLabel,
                observedLabel: obs,
                qualityHint: highQuality ? .verified : .normal,
                partition: targetPartition
            )
            updated.samples.append(sample)
        }
        updated.collectedExtraCount += count
        updated.version += 1
        updated.operationsLog.append("Collect \(count) \(highQuality ? "High-Quality" : "Standard") samples")
        return updated
    }

    /// Inspects up to `batchSize` unreviewed samples and flags suspicious labels using realistic heuristic clues.
    public static func reviewLabels(
        dataset: Dataset,
        batchSize: Int = 20,
        seed: UInt64
    ) -> (dataset: Dataset, flaggedCount: Int) {
        var updated = dataset
        var rng = SeededRandomGenerator(seed: seed ^ UInt64(updated.reviewedCount &+ 97))

        let candidateIndices = updated.samples.indices.filter { idx in
            let s = updated.samples[idx]
            return !s.isReviewed && s.partition != .test && !s.hasMissingValue
        }

        let ordered = candidateIndices.sorted { a, b in
            let pa = updated.samples[a].partition == .training ? 0 : 1
            let pb = updated.samples[b].partition == .training ? 0 : 1
            if pa != pb { return pa < pb }
            return a < b
        }

        var reviewedNow = 0
        var flaggedNow = 0
        for idx in ordered.prefix(batchSize) {
            updated.samples[idx].isReviewed = true
            reviewedNow += 1
            let isActuallyWrong = updated.samples[idx].observedLabel != updated.samples[idx].trueLabel
            let flag = isActuallyWrong ? rng.nextBool(probability: 0.85) : rng.nextBool(probability: 0.08)
            if flag {
                updated.samples[idx].qualityHint = .suspiciousLabel
                flaggedNow += 1
            } else if updated.samples[idx].qualityHint == .normal {
                updated.samples[idx].qualityHint = .verified
            }
        }
        updated.reviewedCount += reviewedNow
        updated.operationsLog.append("Reviewed \(reviewedNow) labels (\(flaggedNow) suspicious flagged)")
        return (updated, flaggedNow)
    }

    public static func relabelSample(
        dataset: Dataset,
        sampleID: UUID,
        newLabel: Int
    ) -> Dataset {
        var updated = dataset
        guard let idx = updated.samples.firstIndex(where: { $0.id == sampleID }) else { return updated }
        updated.samples[idx].observedLabel = (newLabel == 1) ? 1 : 0
        updated.samples[idx].wasRelabeled = true
        updated.samples[idx].isReviewed = true
        updated.samples[idx].qualityHint = .verified
        updated.relabeledCount += 1
        updated.version += 1
        updated.operationsLog.append("Relabeled sample \(updated.samples[idx].sourceID) to Class \(updated.samples[idx].observedLabel)")
        return updated
    }

    public static func removeDuplicates(dataset: Dataset) -> (dataset: Dataset, removedCount: Int) {
        var updated = dataset
        var seenKeys = Set<String>()
        var kept: [DataSample] = []
        kept.reserveCapacity(updated.samples.count)
        var removed = 0

        for var sample in updated.samples {
            let key = sample.duplicateGroupID ?? sample.sourceID
            if seenKeys.contains(key) {
                removed += 1
            } else {
                seenKeys.insert(key)
                if sample.qualityHint == .duplicateCandidate {
                    sample.qualityHint = .normal
                }
                kept.append(sample)
            }
        }

        updated.samples = kept
        updated.removedDuplicateCount += removed
        if removed > 0 {
            updated.version += 1
        }
        updated.operationsLog.append("Removed \(removed) duplicate samples")
        return (updated, removed)
    }

    /// Handles missing values.
    /// Strict leakage rule (P1-10): when `hasPerformedSplit == true`, imputation statistics
    /// are estimated EXCLUSIVELY from non-missing `.training` samples — NEVER from Validation or Test!
    public static func handleMissingValues(
        dataset: Dataset,
        strategy: MissingValueStrategy
    ) -> (dataset: Dataset, handledCount: Int) {
        var updated = dataset
        var handled = 0

        switch strategy {
        case .removeRows:
            let before = updated.samples.count
            updated.samples.removeAll { $0.hasMissingValue }
            handled = before - updated.samples.count
        case .imputeTrainingMean:
            let referencePool: [DataSample]
            if updated.hasPerformedSplit {
                referencePool = updated.samples.filter { $0.partition == .training && !$0.hasMissingValue }
                // Never fall back to Validation or Test statistics when split!
                guard !referencePool.isEmpty else {
                    updated.operationsLog.append("Imputation skipped: no non-missing Training samples available")
                    return (updated, 0)
                }
            } else {
                referencePool = updated.samples.filter { !$0.hasMissingValue }
            }

            let meanX = referencePool.isEmpty ? 0.0 : referencePool.map(\.featureX).reduce(0, +) / Double(referencePool.count)
            let meanY = referencePool.isEmpty ? 0.0 : referencePool.map(\.featureY).reduce(0, +) / Double(referencePool.count)

            for idx in updated.samples.indices where updated.samples[idx].hasMissingValue {
                if updated.samples[idx].isMissingX {
                    updated.samples[idx].featureX = meanX
                }
                if updated.samples[idx].isMissingY {
                    updated.samples[idx].featureY = meanY
                }
                updated.samples[idx].hasMissingValue = false
                updated.samples[idx].isMissingX = false
                updated.samples[idx].isMissingY = false
                if updated.samples[idx].qualityHint == .missingField {
                    updated.samples[idx].qualityHint = .normal
                }
                handled += 1
            }
        }

        updated.handledMissingCount += handled
        if handled > 0 {
            updated.version += 1
        }
        updated.operationsLog.append("Handled \(handled) missing values via \(strategy.displayName)")
        return (updated, handled)
    }

    /// Supplements minority class samples strictly inside `.training` (or `.unassigned` before split)
    /// to avoid Data Leakage into Validation or Test (Section 4.4).
    public static func balanceClasses(
        dataset: Dataset,
        supplementCount: Int = 20,
        seed: UInt64
    ) -> Dataset {
        var updated = dataset
        var rng = SeededRandomGenerator(seed: seed ^ UInt64(updated.balancedClassCount &+ 31))

        let pool = updated.hasPerformedSplit ? updated.trainingSamples : updated.samples
        let posCount = pool.filter { $0.observedLabel == 1 }.count
        let negCount = pool.filter { $0.observedLabel == 0 }.count
        let minorityLabel = posCount <= negCount ? 1 : 0
        let targetPartition: DatasetPartition = updated.hasPerformedSplit ? .training : .unassigned

        var added = 0
        var attempts = 0
        while added < supplementCount && attempts < supplementCount * 40 {
            attempts += 1
            let x = rng.nextDouble(in: -0.95...0.95)
            let y = rng.nextDouble(in: -0.95...0.95)
            let label = groundTruthLabel(x: x, y: y, baseRule: updated.baseRule)
            if label == minorityLabel {
                let sample = DataSample(
                    id: RandomEngine.deterministicUUID(using: &rng),
                    sourceID: String(format: "BAL-%04d", updated.samples.count + 1),
                    featureX: x,
                    featureY: y,
                    trueLabel: label,
                    observedLabel: label,
                    qualityHint: .verified,
                    partition: targetPartition
                )
                updated.samples.append(sample)
                added += 1
            }
        }

        updated.balancedClassCount += added
        if added > 0 {
            updated.version += 1
        }
        updated.operationsLog.append("Balanced minority Class \(minorityLabel) with +\(added) training samples")
        return updated
    }

    // MARK: - Event Injection (Pending Events from Section 11.3)

    public static func applyPendingEvent(_ event: GameEvent, to dataset: Dataset, seed: UInt64) -> Dataset {
        var updated = dataset
        var rng = SeededRandomGenerator(seed: seed ^ UInt64(event.triggeredAtSecond &+ 71))
        let targetPartition: DatasetPartition = updated.hasPerformedSplit ? .training : .unassigned

        switch event.type {
        case .labelError:
            let count = 20
            let noise = max(0.20, event.numericParameter)
            for i in 0..<count {
                let x = rng.nextDouble(in: -0.95...0.95)
                let y = rng.nextDouble(in: -0.95...0.95)
                let t = groundTruthLabel(x: x, y: y, baseRule: updated.baseRule)
                let obs = rng.nextBool(probability: noise) ? (1 - t) : t
                updated.samples.append(DataSample(
                    id: RandomEngine.deterministicUUID(using: &rng),
                    sourceID: "EVT-ERR-\(updated.samples.count + i + 1)",
                    featureX: x,
                    featureY: y,
                    trueLabel: t,
                    observedLabel: obs,
                    partition: targetPartition
                ))
            }
            updated.version += 1
            updated.operationsLog.append("Event applied: +\(count) samples with label noise")
        case .newDataset:
            let count = Int(max(20, event.numericParameter))
            updated = collectMoreData(dataset: updated, count: count, highQuality: false, seed: seed &+ 19)
        case .classImbalance:
            let count = 30
            var added = 0
            var attempts = 0
            while added < count && attempts < count * 30 {
                attempts += 1
                let x = rng.nextDouble(in: -0.95...0.95)
                let y = rng.nextDouble(in: -0.95...0.95)
                let t = groundTruthLabel(x: x, y: y, baseRule: updated.baseRule)
                if t == 0 || rng.nextBool(probability: 0.10) {
                    updated.samples.append(DataSample(
                        id: RandomEngine.deterministicUUID(using: &rng),
                        sourceID: "EVT-IMB-\(updated.samples.count + added + 1)",
                        featureX: x,
                        featureY: y,
                        trueLabel: t,
                        observedLabel: t,
                        partition: targetPartition
                    ))
                    added += 1
                }
            }
            updated.version += 1
            updated.operationsLog.append("Event applied: +\(added) imbalanced samples")
        default:
            break
        }
        return updated
    }

    // MARK: - Leakage & Health Inspection (Section 4.3 & 4.5)

    public static func detectLeakage(_ dataset: Dataset) -> LeakageReport {
        var sourcePartitions: [String: Set<DatasetPartition>] = [:]
        var dupPartitions: [String: Set<DatasetPartition>] = [:]

        for sample in dataset.samples where sample.partition != .unassigned {
            sourcePartitions[sample.sourceID, default: []].insert(sample.partition)
            if let dup = sample.duplicateGroupID {
                dupPartitions[dup, default: []].insert(sample.partition)
            }
        }

        let overlappingSources = sourcePartitions
            .filter { $0.value.count > 1 }
            .map(\.key)
            .sorted()

        let overlappingDups = dupPartitions
            .filter { $0.value.count > 1 }
            .map(\.key)
            .sorted()

        let allOverlappingParts = sourcePartitions.filter { $0.value.count > 1 }.map(\.value)
            + dupPartitions.filter { $0.value.count > 1 }.map(\.value)

        var trainVal = 0
        var testOverlap = 0
        for parts in allOverlappingParts {
            if parts.contains(.test) {
                testOverlap += 1
            } else if parts.contains(.training) && parts.contains(.validation) {
                trainVal += 1
            }
        }

        let uniqueCount = Set(overlappingSources + overlappingDups).count
        let hasRisk = !overlappingSources.isEmpty || !overlappingDups.isEmpty
        let hasSevere = testOverlap > 0 || uniqueCount >= 3

        let summary: String
        if !hasRisk {
            summary = "未偵測到跨集合重複來源或 Data Leakage 風險。"
        } else if hasSevere {
            summary = "嚴重 Data Leakage：發現 \(uniqueCount) 組重複來源跨集合（含 \(testOverlap) 組涉及 Test Set），將導致評估失真並使成績無效。"
        } else {
            summary = "輕微 Data Leakage 風險：發現 \(uniqueCount) 組重複來源跨 Training/Validation。"
        }

        return LeakageReport(
            overlappingSourceIDs: overlappingSources,
            overlappingDuplicateGroups: overlappingDups,
            leakageCount: uniqueCount,
            trainValLeakageCount: trainVal,
            testLeakageCount: testOverlap,
            hasLeakageRisk: hasRisk,
            hasSevereLeakage: hasSevere,
            summary: summary
        )
    }

    public static func evaluateHealth(_ dataset: Dataset) -> DatasetHealthReport {
        let train = dataset.trainingSamples
        let val = dataset.validationSamples
        let test = dataset.testSamples
        let unassigned = dataset.samples.filter { $0.partition == .unassigned }

        let trainPos = train.filter { $0.observedLabel == 1 }.count
        let trainNeg = train.count - trainPos
        let valPos = val.filter { $0.observedLabel == 1 }.count
        let valNeg = val.count - valPos
        let testPos = test.filter { $0.observedLabel == 1 }.count
        let testNeg = test.count - testPos

        let missingCount = dataset.samples.filter(\.hasMissingValue).count
        var dupGroupCounts: [String: Int] = [:]
        for s in dataset.samples {
            if let dup = s.duplicateGroupID {
                dupGroupCounts[dup, default: 0] += 1
            }
        }
        let dupCount = dupGroupCounts.values.filter { $0 > 1 }.map { $0 - 1 }.reduce(0, +)
        let suspiciousCount = dataset.samples.filter { $0.qualityHint == .suspiciousLabel }.count
        let leakage = detectLeakage(dataset)

        var warnings: [String] = []
        var isValid = true

        if train.isEmpty || val.isEmpty || test.isEmpty {
            warnings.append("請先執行資料分割，確保 Training、Validation 與 Test 集合皆有樣本。")
            isValid = false
        } else {
            if train.count < 15 {
                warnings.append("資料不足警告：Training Set 僅有 \(train.count) 筆，模型可能難以收斂。")
            }
            if val.count < 10 {
                warnings.append("資料不足警告：Validation Set 僅有 \(val.count) 筆，驗證指標波動將過大。")
            }
            if test.count < 10 {
                warnings.append("資料不足警告：Test Set 僅有 \(test.count) 筆，最終測試信度不足。")
            }
            if trainPos == 0 || trainNeg == 0 {
                warnings.append("類別缺失警告：Training Set 缺少某一類別（Pos=\(trainPos), Neg=\(trainNeg)）。")
                isValid = false
            }
            if valPos == 0 || valNeg == 0 {
                warnings.append("類別缺失警告：Validation Set 缺少某一類別（Pos=\(valPos), Neg=\(valNeg)）。")
            }
            if testPos == 0 || testNeg == 0 {
                warnings.append("類別缺失警告：Test Set 缺少某一類別（Pos=\(testPos), Neg=\(testNeg)）。")
            }
        }

        if missingCount > 0 {
            warnings.append("尚有 \(missingCount) 筆樣本含有缺失欄位，建議進行補值或移除。")
        }
        if dupCount > 0 {
            warnings.append("尚有 \(dupCount) 筆重複樣本，可能導致資料洩漏或模型過度記憶。")
        }
        if leakage.hasLeakageRisk {
            warnings.append(leakage.summary)
        }

        return DatasetHealthReport(
            totalCount: dataset.samples.count,
            trainingCount: train.count,
            validationCount: val.count,
            testCount: test.count,
            unassignedCount: unassigned.count,
            trainingPositiveCount: trainPos,
            trainingNegativeCount: trainNeg,
            validationPositiveCount: valPos,
            validationNegativeCount: valNeg,
            testPositiveCount: testPos,
            testNegativeCount: testNeg,
            missingValueCount: missingCount,
            duplicateCount: dupCount,
            suspiciousCount: suspiciousCount,
            warnings: warnings,
            isValidForTraining: isValid,
            leakage: leakage
        )
    }
}
