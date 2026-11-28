import Foundation

/// Detailed score breakdown following Section 13.1:
/// `Final Score = 0.35P + 0.25G + 0.15R + 0.15Q + 0.10D`
public struct ScoreBreakdown: Codable, Equatable, Sendable {
    public let performanceP: Double
    public let generalizationG: Double
    public let resourceEfficiencyR: Double
    public let experimentQualityQ: Double
    public let defenseD: Double
    public let finalScore: Double
    public let isPassed: Bool
    public let defensePassed: Bool
    public let isValidResult: Bool
    public let invalidReasons: [String]
    public let isEligibleForLeaderboard: Bool

    public init(
        performanceP: Double,
        generalizationG: Double,
        resourceEfficiencyR: Double,
        experimentQualityQ: Double,
        defenseD: Double,
        finalScore: Double,
        isPassed: Bool,
        defensePassed: Bool = true,
        isValidResult: Bool,
        invalidReasons: [String],
        isEligibleForLeaderboard: Bool
    ) {
        self.performanceP = performanceP
        self.generalizationG = generalizationG
        self.resourceEfficiencyR = resourceEfficiencyR
        self.experimentQualityQ = experimentQualityQ
        self.defenseD = defenseD
        self.finalScore = finalScore
        self.isPassed = isPassed
        self.defensePassed = defensePassed
        self.isValidResult = isValidResult
        self.invalidReasons = invalidReasons
        self.isEligibleForLeaderboard = isEligibleForLeaderboard
    }

    private enum CodingKeys: String, CodingKey {
        case performanceP, generalizationG, resourceEfficiencyR, experimentQualityQ, defenseD
        case finalScore, isPassed, defensePassed, isValidResult, invalidReasons, isEligibleForLeaderboard
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.performanceP = try c.decode(Double.self, forKey: .performanceP)
        self.generalizationG = try c.decode(Double.self, forKey: .generalizationG)
        self.resourceEfficiencyR = try c.decode(Double.self, forKey: .resourceEfficiencyR)
        self.experimentQualityQ = try c.decode(Double.self, forKey: .experimentQualityQ)
        self.defenseD = try c.decode(Double.self, forKey: .defenseD)
        self.finalScore = try c.decode(Double.self, forKey: .finalScore)
        self.isPassed = try c.decode(Bool.self, forKey: .isPassed)
        self.defensePassed = try c.decodeIfPresent(Bool.self, forKey: .defensePassed) ?? true
        self.isValidResult = try c.decode(Bool.self, forKey: .isValidResult)
        self.invalidReasons = try c.decode([String].self, forKey: .invalidReasons)
        self.isEligibleForLeaderboard = try c.decode(Bool.self, forKey: .isEligibleForLeaderboard)
    }
}

/// Persisted leaderboard record (Section 13.6) including initial resource conditions for strict comparability.
public struct ScoreRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let playerName: String
    public let missionID: String
    public let missionTitle: String
    public let difficulty: Difficulty
    public let scenarioSeed: UInt64
    public let engineVersion: String
    public let initialCredits: Int
    public let initialComputeUnits: Int
    public let timeLimitSeconds: Int?
    public let finalScore: Double
    public let scoreBreakdown: ScoreBreakdown
    public let testMetrics: EvaluationMetrics
    public let computeUnitsUsed: Int
    public let completionDate: Date
    public let isValid: Bool

    public init(
        id: UUID = UUID(),
        playerName: String,
        missionID: String,
        missionTitle: String,
        difficulty: Difficulty,
        scenarioSeed: UInt64,
        engineVersion: String = EngineConstants.engineVersion,
        initialCredits: Int = 1000,
        initialComputeUnits: Int = 1000,
        timeLimitSeconds: Int? = nil,
        finalScore: Double,
        scoreBreakdown: ScoreBreakdown,
        testMetrics: EvaluationMetrics,
        computeUnitsUsed: Int,
        completionDate: Date = Date(),
        isValid: Bool
    ) {
        self.id = id
        self.playerName = playerName
        self.missionID = missionID
        self.missionTitle = missionTitle
        self.difficulty = difficulty
        self.scenarioSeed = scenarioSeed
        self.engineVersion = engineVersion
        self.initialCredits = initialCredits
        self.initialComputeUnits = initialComputeUnits
        self.timeLimitSeconds = timeLimitSeconds
        self.finalScore = finalScore
        self.scoreBreakdown = scoreBreakdown
        self.testMetrics = testMetrics
        self.computeUnitsUsed = computeUnitsUsed
        self.completionDate = completionDate
        self.isValid = isValid
    }

    private enum CodingKeys: String, CodingKey {
        case id, playerName, missionID, missionTitle, difficulty, scenarioSeed, engineVersion
        case initialCredits, initialComputeUnits, timeLimitSeconds
        case finalScore, scoreBreakdown, testMetrics, computeUnitsUsed, completionDate, isValid
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.playerName = try c.decode(String.self, forKey: .playerName)
        self.missionID = try c.decode(String.self, forKey: .missionID)
        self.missionTitle = try c.decode(String.self, forKey: .missionTitle)
        self.difficulty = try c.decode(Difficulty.self, forKey: .difficulty)
        self.scenarioSeed = try c.decode(UInt64.self, forKey: .scenarioSeed)
        self.engineVersion = try c.decode(String.self, forKey: .engineVersion)
        self.initialCredits = try c.decodeIfPresent(Int.self, forKey: .initialCredits) ?? 1000
        self.initialComputeUnits = try c.decodeIfPresent(Int.self, forKey: .initialComputeUnits) ?? 1000
        self.timeLimitSeconds = try c.decodeIfPresent(Int.self, forKey: .timeLimitSeconds)
        self.finalScore = try c.decode(Double.self, forKey: .finalScore)
        self.scoreBreakdown = try c.decode(ScoreBreakdown.self, forKey: .scoreBreakdown)
        self.testMetrics = try c.decode(EvaluationMetrics.self, forKey: .testMetrics)
        self.computeUnitsUsed = try c.decode(Int.self, forKey: .computeUnitsUsed)
        self.completionDate = try c.decode(Date.self, forKey: .completionDate)
        self.isValid = try c.decode(Bool.self, forKey: .isValid)
    }
}

/// Persisted chapter completion record.
public struct MissionProgress: Identifiable, Codable, Equatable, Sendable {
    public var id: String { missionID }
    public let missionID: String
    public var isCompleted: Bool
    public var bestScore: Double
    public var attemptsCount: Int
    public var lastCompletedAt: Date?

    public init(
        missionID: String,
        isCompleted: Bool = false,
        bestScore: Double = 0,
        attemptsCount: Int = 0,
        lastCompletedAt: Date? = nil
    ) {
        self.missionID = missionID
        self.isCompleted = isCompleted
        self.bestScore = bestScore
        self.attemptsCount = attemptsCount
        self.lastCompletedAt = lastCompletedAt
    }
}

/// Unlockable educational achievement.
public struct Achievement: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let description: String
    public let iconName: String
    public var isUnlocked: Bool
    public var unlockedAt: Date?

    public init(
        id: String,
        title: String,
        description: String,
        iconName: String,
        isUnlocked: Bool = false,
        unlockedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.iconName = iconName
        self.isUnlocked = isUnlocked
        self.unlockedAt = unlockedAt
    }
}

/// User preferences backed by `@AppStorage` (Section 15.4).
public struct GameSettings: Codable, Equatable, Sendable {
    public var bgmVolume: Double
    public var sfxEnabled: Bool
    public var hapticsEnabled: Bool
    public var defaultTrainingSpeed: TrainingSpeed
    public var difficulty: Difficulty

    public init(
        bgmVolume: Double = 0.45,
        sfxEnabled: Bool = true,
        hapticsEnabled: Bool = true,
        defaultTrainingSpeed: TrainingSpeed = .x1,
        difficulty: Difficulty = .standard
    ) {
        self.bgmVolume = bgmVolume
        self.sfxEnabled = sfxEnabled
        self.hapticsEnabled = hapticsEnabled
        self.defaultTrainingSpeed = defaultTrainingSpeed
        self.difficulty = difficulty
    }
}
