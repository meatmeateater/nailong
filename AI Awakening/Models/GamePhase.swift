import Foundation

/// Global engine metadata and shared simulation constants.
public enum EngineConstants {
    public static let engineVersion = "0.2.1"
    public static let defaultGridResolution = 40
    public static let defaultKernelSigma = 0.12
    public static let defaultEpochDelayNanoseconds: UInt64 = 150_000_000
    public static let earlyStoppingMinDelta: Double = 0.001
    public static let minimumDefensePassRatio: Double = 0.60
    public static let simulatorNotice = "注意：AI Awakening 為教學導向的模型訓練行為模擬器，不執行真實神經網路的反向傳播（Backpropagation）。系統中 Sigmoid、Binary Cross-Entropy Loss、Confusion Matrix、Precision、Recall 與 F1-score 採用真實機器學習定義；而學習進度 q、記憶強度 m、不穩定度 u 與高斯核記憶場 M(x) 屬於本遊戲為呈現因果行為所設計的經驗模擬公式。"
}

/// Complete game lifecycle state machine phases (Section 3.1).
public enum GamePhase: String, Codable, CaseIterable, Sendable {
    case home
    case briefing
    case dataPreparation
    case modelSelection
    case configuration
    case training
    case paused
    case validation
    case diagnosis
    case finalTesting
    case deployment
    case researchDefense
    case result

    public var displayTitle: String {
        switch self {
        case .home: return "主畫面"
        case .briefing: return "任務簡報"
        case .dataPreparation: return "資料處理室"
        case .modelSelection: return "模型選擇"
        case .configuration: return "超參數設定"
        case .training: return "模型訓練中"
        case .paused: return "訓練已暫停"
        case .validation: return "模型驗證"
        case .diagnosis: return "模型診斷"
        case .finalTesting: return "最終測試"
        case .deployment: return "模型部署"
        case .researchDefense: return "研究成果驗證"
        case .result: return "任務結算"
        }
    }

    public var stepIndex: Int {
        switch self {
        case .home: return 0
        case .briefing: return 1
        case .dataPreparation: return 2
        case .modelSelection: return 3
        case .configuration: return 4
        case .training, .paused: return 5
        case .validation: return 6
        case .diagnosis: return 7
        case .finalTesting: return 8
        case .deployment: return 9
        case .researchDefense: return 10
        case .result: return 11
        }
    }
}

/// Emotional and cognitive visual states of nailong (Section 16).
/// Purely visual feedback; never mutates simulation metrics.
public enum NailongMood: String, Codable, CaseIterable, Sendable {
    case untrained
    case learning
    case converging
    case unstable
    case overfittingSuspected
    case ready
    case deployed

    public var displayLabel: String {
        switch self {
        case .untrained: return "對資料感到困惑"
        case .learning: return "正在思考學習中"
        case .converging: return "穩定收斂理解中"
        case .unstable: return "訓練震盪頭暈中"
        case .overfittingSuspected: return "疑似死記硬背訓練資料"
        case .ready: return "狀態良好・準備完成"
        case .deployed: return "任務完成・上線運作中"
        }
    }

    public var systemImage: String {
        switch self {
        case .untrained: return "questionmark.circle.fill"
        case .learning: return "brain.head.profile"
        case .converging: return "sparkles"
        case .unstable: return "exclamationmark.triangle.fill"
        case .overfittingSuspected: return "doc.text.magnifyingglass"
        case .ready: return "checkmark.seal.fill"
        case .deployed: return "rocket.fill"
        }
    }
}

/// Supported play modes.
public enum GameMode: String, Codable, CaseIterable, Sendable {
    case story
    case challenge
    case sandbox

    public var displayName: String {
        switch self {
        case .story: return "故事模式"
        case .challenge: return "限時挑戰"
        case .sandbox: return "自由實驗室"
        }
    }
}

/// Difficulty tiers for leaderboard partitioning (Section 13.6).
public enum Difficulty: String, Codable, CaseIterable, Sendable {
    case standard
    case advanced

    public var displayName: String {
        switch self {
        case .standard: return "標準難度"
        case .advanced: return "進階難度"
        }
    }
}

/// Training playback speed multipliers (Section 10.4).
public enum TrainingSpeed: Int, Codable, CaseIterable, Sendable {
    case x1 = 1
    case x2 = 2
    case x4 = 4

    public var label: String { "\(rawValue)×" }

    public var epochDelayNanoseconds: UInt64 {
        EngineConstants.defaultEpochDelayNanoseconds / UInt64(rawValue)
    }
}
