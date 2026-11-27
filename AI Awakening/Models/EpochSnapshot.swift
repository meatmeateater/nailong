import Foundation

/// Per-epoch telemetry record (Section 9.2).
public struct EpochSnapshot: Identifiable, Codable, Equatable, Sendable {
    public var id: Int { epoch }
    public let epoch: Int
    public let trainingLoss: Double
    public let validationLoss: Double
    public let trainingAccuracy: Double
    public let validationAccuracy: Double
    public let precision: Double?
    public let recall: Double?
    public let f1Score: Double?
    public let learningProgress: Double
    public let memorizationStrength: Double
    public let computeUnitsUsed: Int
    public let checkpointID: UUID
    public let isUnstable: Bool

    public init(
        epoch: Int,
        trainingLoss: Double,
        validationLoss: Double,
        trainingAccuracy: Double,
        validationAccuracy: Double,
        precision: Double?,
        recall: Double?,
        f1Score: Double?,
        learningProgress: Double,
        memorizationStrength: Double,
        computeUnitsUsed: Int,
        checkpointID: UUID,
        isUnstable: Bool = false
    ) {
        self.epoch = epoch
        self.trainingLoss = trainingLoss
        self.validationLoss = validationLoss
        self.trainingAccuracy = trainingAccuracy
        self.validationAccuracy = validationAccuracy
        self.precision = precision
        self.recall = recall
        self.f1Score = f1Score
        self.learningProgress = learningProgress
        self.memorizationStrength = memorizationStrength
        self.computeUnitsUsed = computeUnitsUsed
        self.checkpointID = checkpointID
        self.isUnstable = isUnstable
    }
}
