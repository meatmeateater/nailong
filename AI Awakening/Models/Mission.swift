import Foundation

/// Random research event categories in Challenge Mode (Section 11.3).
public enum RandomEventType: String, Codable, CaseIterable, Sendable {
    case gpuBudgetCut
    case labelError
    case newDataset
    case classImbalance
    case requirementChange
    case distributionShift
    case dataQualityWarning

    public var displayTitle: String {
        switch self {
        case .gpuBudgetCut: return "GPU Budget Cut（算力預算削減）"
        case .labelError: return "Label Error（新批次含錯誤標註）"
        case .newDataset: return "New Dataset（外部資料增購機會）"
        case .classImbalance: return "Class Imbalance（新資料類別不平衡）"
        case .requirementChange: return "Requirement Change（部署指標需求變更）"
        case .distributionShift: return "Distribution Shift（部署環境資料分布偏移）"
        case .dataQualityWarning: return "Data Quality Warning（資料品質警報）"
        }
    }
}

public struct GameEvent: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let type: RandomEventType
    public let title: String
    public let description: String
    public let triggeredAtSecond: Int
    public var isApplied: Bool
    public let numericParameter: Double

    public init(
        id: UUID = UUID(),
        type: RandomEventType,
        title: String,
        description: String,
        triggeredAtSecond: Int,
        isApplied: Bool = false,
        numericParameter: Double = 0.0
    ) {
        self.id = id
        self.type = type
        self.title = title
        self.description = description
        self.triggeredAtSecond = triggeredAtSecond
        self.isApplied = isApplied
        self.numericParameter = numericParameter
    }

    public var modifiesDatasetOrTraining: Bool {
        switch type {
        case .labelError, .classImbalance, .newDataset:
            return true
        case .gpuBudgetCut, .requirementChange, .distributionShift, .dataQualityWarning:
            return false
        }
    }
}

/// Complete mission / chapter specification (Section 12).
public struct Mission: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let chapterNumber: Int
    public let title: String
    public let subtitle: String
    public let mode: GameMode
    public let briefingStory: String
    public let learningObjectives: [String]
    public let datasetType: DatasetType
    public let baseRule: DatasetType
    public let initialSampleCount: Int
    public let labelNoiseRatio: Double
    public let duplicateRatio: Double
    public let missingRatio: Double
    public let initialSplitRatio: SplitRatio
    public let preSplit: Bool
    public let allowedModels: [ModelType]
    public let defaultConfiguration: ModelConfiguration
    public let isModelLocked: Bool
    public let isHyperparamLocked: Bool
    public let unlockedHyperparams: [HyperparameterKey]
    public let initialCredits: Int
    public let initialComputeUnits: Int
    public let isUnlimitedResources: Bool
    public let timeLimitSeconds: Int?
    public let minExperimentsRequired: Int
    public let minDistinctModelsRequired: Int
    public let targetValidationAccuracy: Double?
    public let targetTestAccuracy: Double?
    public let targetTestRecall: Double?
    public let targetTestPrecision: Double?
    public let targetTestF1: Double?
    public let requiresOverfittingImprovement: Bool
    public let requiresLeakageFree: Bool
    public let requiresBaselineInspection: Bool
    public let supportsDistributionShift: Bool
    public let isImbalancedScoring: Bool
    public let fixedScenarioSeed: UInt64?

    public var isUntimed: Bool { timeLimitSeconds == nil }

    public var displayBadge: String {
        switch mode {
        case .story: return "Chapter \(chapterNumber)"
        case .challenge: return "Challenge"
        case .sandbox: return "Sandbox"
        }
    }
}

/// Live checklist item evaluating whether a mission condition has been met.
public struct MissionRequirementCheck: Identifiable, Equatable, Sendable {
    public let id: String
    public let description: String
    public let isMet: Bool
    public let detail: String

    public init(id: String, description: String, isMet: Bool, detail: String) {
        self.id = id
        self.description = description
        self.isMet = isMet
        self.detail = detail
    }
}

/// Five Research Defense question categories (Section 14).
public enum DefenseQuestionCategory: String, Codable, CaseIterable, Sendable {
    case workflowOrdering
    case curveReading
    case causalReasoning
    case metricSelection
    case improvementStrategy

    public var displayName: String {
        switch self {
        case .workflowOrdering: return "流程排序"
        case .curveReading: return "曲線判讀"
        case .causalReasoning: return "原因推論"
        case .metricSelection: return "指標選擇"
        case .improvementStrategy: return "改善策略"
        }
    }
}

/// Evidence-bound multiple-choice Research Defense question.
public struct DefenseQuestion: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let category: DefenseQuestionCategory
    public let prompt: String
    public let evidenceContext: String
    public let options: [String]
    public let correctIndex: Int
    public let explanation: String

    public init(
        id: String,
        category: DefenseQuestionCategory,
        prompt: String,
        evidenceContext: String,
        options: [String],
        correctIndex: Int,
        explanation: String
    ) {
        self.id = id
        self.category = category
        self.prompt = prompt
        self.evidenceContext = evidenceContext
        self.options = options
        self.correctIndex = correctIndex
        self.explanation = explanation
    }
}

/// Structured post-completion report generated by `MissionEngine` (Section 14).
public struct NailongTrainingReport: Codable, Equatable, Sendable {
    public let missionTitle: String
    public let generatedAt: Date
    public let taskRequirements: String
    public let datasetProcessingSummary: String
    public let modelSelectionRationale: String
    public let hyperparameterSummary: String
    public let keyExperimentResults: String
    public let diagnosisAndStrategy: String
    public let finalTestMetricsSummary: String
    public let monitoringRecommendations: String
    public let oralDefenseOutline: [String]
}
