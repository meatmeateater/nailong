import Foundation

/// Selectable model architectures with Section 5.1 & 6.5 balance coefficients.
public enum ModelType: String, Codable, CaseIterable, Sendable {
    case linearClassifier
    case smallNeuralNetwork
    case largeNeuralNetwork

    public var displayName: String {
        switch self {
        case .linearClassifier: return "Linear Classifier"
        case .smallNeuralNetwork: return "Small Neural Network"
        case .largeNeuralNetwork: return "Large Neural Network"
        }
    }

    public var shortName: String {
        switch self {
        case .linearClassifier: return "Linear"
        case .smallNeuralNetwork: return "Small NN"
        case .largeNeuralNetwork: return "Large NN"
        }
    }

    public var summaryDescription: String {
        switch self {
        case .linearClassifier:
            return "僅能表示線性決策邊界，參數極少、訓練成本最低，不易過擬合，但在非線性任務上容量明顯受限。"
        case .smallNeuralNetwork:
            return "具備適中非線性表達能力與平衡的運算成本，在多數中小型資料集上表現穩健。"
        case .largeNeuralNetwork:
            return "擁有最高記憶容量與複雜邊界表達力，但算力消耗為線性模型的 4 倍，在資料少或雜訊高時極易發生過擬合。"
        }
    }

    /// Memory capacity coefficient `C` (Section 5.1).
    public var memoryCapacity: Double {
        switch self {
        case .linearClassifier: return 0.15
        case .smallNeuralNetwork: return 0.65
        case .largeNeuralNetwork: return 1.00
        }
    }

    /// Base reference learning rate `ηref` (Section 5.1).
    public var baseLearningRate: Double {
        switch self {
        case .linearClassifier: return 0.03
        case .smallNeuralNetwork: return 0.01
        case .largeNeuralNetwork: return 0.005
        }
    }

    /// Compute cost multiplier (Section 5.1).
    public var computeCostFactor: Double {
        switch self {
        case .linearClassifier: return 1.0
        case .smallNeuralNetwork: return 2.0
        case .largeNeuralNetwork: return 4.0
        }
    }

    /// Model structural fit factor `F` (Section 6.5).
    public func fitFactor(isLinearTask: Bool) -> Double {
        if isLinearTask {
            return 1.0
        }
        switch self {
        case .linearClassifier: return 0.35
        case .smallNeuralNetwork: return 0.85
        case .largeNeuralNetwork: return 1.0
        }
    }
}

/// Configurable hyperparameters for a training experiment (Section 5.2).
public enum HyperparameterKey: String, Codable, CaseIterable, Sendable {
    case learningRate
    case epochs
    case batchSize
    case regularization
    case earlyStopping
    case threshold
}

public struct ModelConfiguration: Codable, Equatable, Sendable {
    public static let allowedLearningRates: [Double] = [0.0001, 0.001, 0.003, 0.01, 0.03, 0.1, 0.3, 1.0]
    public static let allowedEpochs: [Int] = [5, 10, 20, 40, 60, 80]
    public static let allowedBatchSizes: [Int] = [8, 16, 32, 64]
    public static let allowedRegularizations: [Double] = [0.0, 0.1, 0.5, 1.0]
    public static let allowedPatiences: [Int] = [5, 10]
    public static let thresholdRange: ClosedRange<Double> = 0.05...0.95

    public var modelType: ModelType
    public var learningRate: Double
    public var epochs: Int
    public var batchSize: Int
    public var regularization: Double
    public var earlyStoppingEnabled: Bool
    public var patience: Int
    public var classificationThreshold: Double

    public init(
        modelType: ModelType = .linearClassifier,
        learningRate: Double = 0.03,
        epochs: Int = 20,
        batchSize: Int = 16,
        regularization: Double = 0.0,
        earlyStoppingEnabled: Bool = false,
        patience: Int = 5,
        classificationThreshold: Double = 0.5
    ) {
        self.modelType = modelType
        self.learningRate = learningRate
        self.epochs = epochs
        self.batchSize = batchSize
        self.regularization = regularization
        self.earlyStoppingEnabled = earlyStoppingEnabled
        self.patience = patience
        self.classificationThreshold = min(0.95, max(0.05, classificationThreshold))
    }

    public mutating func clampThreshold(_ value: Double) {
        classificationThreshold = min(0.95, max(0.05, value))
    }
}
