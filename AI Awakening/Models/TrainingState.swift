import Foundation

/// Reason training concluded (Section 3.2 & Section 9).
public enum TrainingStopReason: String, Codable, Equatable, Sendable {
    case completedAllEpochs
    case earlyStopped
    case stoppedByUser
    case cancelledByUser
    case unstableDiverged
    case computeExhausted

    public var displayText: String {
        switch self {
        case .completedAllEpochs: return "已完成全部指定 Epochs"
        case .earlyStopped: return "觸發 Early Stopping（已還原最佳 Checkpoint）"
        case .stoppedByUser: return "玩家提前停止並保留當前模型"
        case .cancelledByUser: return "實驗已取消"
        case .unstableDiverged: return "偵測到訓練震盪／發散而中止"
        case .computeExhausted: return "Compute Units 耗盡而中止"
        }
    }
}

/// Internal simulation state variables (Section 6.1).
/// `q`, `m`, and `u` are engine-internal simulation variables, not real ML weights.
public struct TrainingState: Codable, Equatable, Sendable {
    public var q: Double
    public var m: Double
    public var referenceLearningRate: Double
    public var relativeLearningRate: Double
    public var instability: Double
    public var currentEpoch: Int
    public var patienceCounter: Int
    public var bestValidationLoss: Double
    public var isUnstable: Bool
    public var isDiverged: Bool
    public var consecutiveOscillations: Int
    public var stopReason: TrainingStopReason?
    public var initialPhase: Double

    public init(
        q: Double = 0.0,
        m: Double = 0.0,
        referenceLearningRate: Double,
        relativeLearningRate: Double,
        instability: Double,
        currentEpoch: Int = 0,
        patienceCounter: Int = 0,
        bestValidationLoss: Double = 999_999.0,
        isUnstable: Bool = false,
        isDiverged: Bool = false,
        consecutiveOscillations: Int = 0,
        stopReason: TrainingStopReason? = nil,
        initialPhase: Double
    ) {
        self.q = q
        self.m = m
        self.referenceLearningRate = referenceLearningRate
        self.relativeLearningRate = relativeLearningRate
        self.instability = instability
        self.currentEpoch = currentEpoch
        self.patienceCounter = patienceCounter
        self.bestValidationLoss = bestValidationLoss
        self.isUnstable = isUnstable
        self.isDiverged = isDiverged
        self.consecutiveOscillations = consecutiveOscillations
        self.stopReason = stopReason
        self.initialPhase = initialPhase
    }
}
