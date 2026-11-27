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
        self.isValidResult = isValidResult
        self.invalidReasons = invalidReasons
        self.isEligibleForLeaderboard = isEligibleForLeaderboard
    }
}

/// Persisted leaderboard record (Section 13.6).
public struct ScoreRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let playerName: String
    public let missionID: String
    public let missionTitle: String
    public let difficulty: Difficulty
    public let scenarioSeed: UInt64
    public let engineVersion: String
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
        self.finalScore = finalScore
        self.scoreBreakdown = scoreBreakdown
        self.testMetrics = testMetrics
        self.computeUnitsUsed = computeUnitsUsed
        self.completionDate = completionDate
        self.isValid = isValid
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
