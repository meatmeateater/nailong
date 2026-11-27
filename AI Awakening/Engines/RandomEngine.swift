import Foundation

/// Deterministic SplitMix64 pseudo-random number generator (Section 11.1).
public struct SeededRandomGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    public mutating func nextDouble(in range: ClosedRange<Double> = 0.0...1.0) -> Double {
        let unit = Double(next() >> 11) / Double(1 << 53)
        return range.lowerBound + unit * (range.upperBound - range.lowerBound)
    }

    public mutating func nextInt(in range: Range<Int>) -> Int {
        guard !range.isEmpty else { return range.lowerBound }
        return Int.random(in: range, using: &self)
    }

    public mutating func nextBool(probability: Double) -> Bool {
        nextDouble() < probability
    }
}

/// Hierarchical seed bundle guaranteeing identical replay across dataset, model init, noise, and events.
public struct SeedBundle: Codable, Equatable, Sendable {
    public let sessionSeed: UInt64
    public let datasetSeed: UInt64
    public let modelInitSeed: UInt64
    public let trainingNoiseSeed: UInt64
    public let eventSeed: UInt64

    public init(
        sessionSeed: UInt64,
        datasetSeed: UInt64,
        modelInitSeed: UInt64,
        trainingNoiseSeed: UInt64,
        eventSeed: UInt64
    ) {
        self.sessionSeed = sessionSeed
        self.datasetSeed = datasetSeed
        self.modelInitSeed = modelInitSeed
        self.trainingNoiseSeed = trainingNoiseSeed
        self.eventSeed = eventSeed
    }
}

/// Deterministic randomness coordinator and Challenge Mode event sampler (Section 11).
public enum RandomEngine {
    public static func deriveSeed(base: UInt64, salt: UInt64) -> UInt64 {
        var rng = SeededRandomGenerator(seed: base ^ salt)
        return rng.next()
    }

    public static func makeSeedBundle(sessionSeed: UInt64, scenarioSeed: UInt64? = nil) -> SeedBundle {
        let effectiveBase = scenarioSeed ?? sessionSeed
        return SeedBundle(
            sessionSeed: sessionSeed,
            datasetSeed: deriveSeed(base: effectiveBase, salt: 0xD15E_A5E7),
            modelInitSeed: deriveSeed(base: effectiveBase, salt: 0x010D_E117),
            trainingNoiseSeed: deriveSeed(base: effectiveBase, salt: 0x72A1_4015),
            eventSeed: deriveSeed(base: effectiveBase, salt: 0xE7E4_7500)
        )
    }

    public static func deterministicUUID(using rng: inout SeededRandomGenerator) -> UUID {
        var bytes = [UInt8](repeating: 0, count: 16)
        let hi = rng.next()
        let lo = rng.next()
        for i in 0..<8 {
            bytes[i] = UInt8((hi >> (i * 8)) & 0xFF)
            bytes[i + 8] = UInt8((lo >> (i * 8)) & 0xFF)
        }
        // RFC 4122 version 4 bits
        bytes[6] = (bytes[6] & 0x0F) | 0x40
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    /// Standard normal sample using Box-Muller transform.
    public static func nextGaussian(using rng: inout SeededRandomGenerator) -> Double {
        let u1 = max(1e-12, rng.nextDouble())
        let u2 = rng.nextDouble()
        return sqrt(-2.0 * log(u1)) * cos(2.0 * .pi * u2)
    }

    /// Samples a Challenge Mode random event at checkpoints 60s, 120s, and 180s (Section 11.3).
    /// Trigger probability defaults to 35%; each major event type triggers at most once per match.
    public static func sampleChallengeEvent(
        elapsedSeconds: Int,
        eventSeed: UInt64,
        alreadyTriggeredTypes: Set<RandomEventType>,
        triggerProbability: Double = 0.35
    ) -> GameEvent? {
        let checkpoints = [60, 120, 180]
        guard let index = checkpoints.firstIndex(of: elapsedSeconds) else { return nil }

        let stepSeed = deriveSeed(base: eventSeed, salt: UInt64(index + 1) &* 0x9E37_79B9)
        var rng = SeededRandomGenerator(seed: stepSeed)

        guard rng.nextBool(probability: triggerProbability) else { return nil }

        let candidates = RandomEventType.allCases.filter { !alreadyTriggeredTypes.contains($0) }
        guard !candidates.isEmpty else { return nil }

        let chosen = candidates[rng.nextInt(in: 0..<candidates.count)]
        switch chosen {
        case .gpuBudgetCut:
            let cutFraction = rng.nextDouble(in: 0.10...0.20)
            let pct = Int((cutFraction * 100).rounded())
            return GameEvent(
                id: deterministicUUID(using: &rng),
                type: .gpuBudgetCut,
                title: chosen.displayTitle,
                description: "研究叢集配額緊縮，剩餘 Compute Units 減少 \(pct)%。若已有合格 Checkpoint，仍可評估提交。",
                triggeredAtSecond: elapsedSeconds,
                isApplied: false,
                numericParameter: cutFraction
            )
        case .labelError:
            return GameEvent(
                id: deterministicUUID(using: &rng),
                type: .labelError,
                title: chosen.displayTitle,
                description: "新匯入的感測器資料含部分錯誤標註，將於目前訓練結束後進入 Training Dataset。",
                triggeredAtSecond: elapsedSeconds,
                isApplied: false,
                numericParameter: 0.25
            )
        case .newDataset:
            return GameEvent(
                id: deterministicUUID(using: &rng),
                type: .newDataset,
                title: chosen.displayTitle,
                description: "研究聯盟釋出一批 40 筆新樣本至訓練集，將於本輪訓練完成後生效。",
                triggeredAtSecond: elapsedSeconds,
                isApplied: false,
                numericParameter: 40
            )
        case .classImbalance:
            return GameEvent(
                id: deterministicUUID(using: &rng),
                type: .classImbalance,
                title: chosen.displayTitle,
                description: "近期收集的資料呈現負類偏多（90% Class 0），將於本輪訓練結束後加入 Training Set。",
                triggeredAtSecond: elapsedSeconds,
                isApplied: false,
                numericParameter: 0.10
            )
        case .requirementChange:
            return GameEvent(
                id: deterministicUUID(using: &rng),
                type: .requirementChange,
                title: chosen.displayTitle,
                description: "部署端提高對少數類敏感度的要求，請特別留意 Recall 與 F1-score 表現。",
                triggeredAtSecond: elapsedSeconds,
                isApplied: false,
                numericParameter: 0.78
            )
        case .distributionShift:
            return GameEvent(
                id: deterministicUUID(using: &rng),
                type: .distributionShift,
                title: chosen.displayTitle,
                description: "部署環境出現資料分布偏移（Distribution Shift）跡象，請於部署後檢視監測指標。",
                triggeredAtSecond: elapsedSeconds,
                isApplied: false,
                numericParameter: 1.0
            )
        case .dataQualityWarning:
            return GameEvent(
                id: deterministicUUID(using: &rng),
                type: .dataQualityWarning,
                title: chosen.displayTitle,
                description: "品管系統提醒：目前資料可能仍有未檢出的標註雜訊或重複來源，建議重新檢查資料品質。",
                triggeredAtSecond: elapsedSeconds,
                isApplied: false,
                numericParameter: 0.0
            )
        }
    }
}
