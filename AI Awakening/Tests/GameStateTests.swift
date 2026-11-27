import XCTest
@testable import AIAwakening

@MainActor
final class GameStateTests: XCTestCase {

    private func makeIsolatedGameState() -> GameState {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AIAwakeningTests-\(UUID().uuidString)", isDirectory: true)
        let persistence = PersistenceManager(directory: tempDir)
        return GameState(persistence: persistence)
    }

    func testTestDatasetIsIsolatedUntilFinalTesting() {
        let gs = makeIsolatedGameState()
        let ch0 = gs.missions.first { $0.id == "ch0" }!
        gs.startNewGame(mission: ch0, customSessionSeed: 111)

        XCTAssertNil(gs.testMetrics)
        XCTAssertFalse(gs.isThresholdLockedToValidationOnly)

        gs.submitForFinalTesting()
        XCTAssertNotNil(gs.testMetrics)
        XCTAssertTrue(gs.isThresholdLockedToValidationOnly)

        // Attempting threshold adjustment after finalTesting triggers isolation guard
        let beforeThreshold = gs.modelConfiguration.classificationThreshold
        gs.updateClassificationThreshold(0.25)
        XCTAssertTrue(gs.violatedTestIsolation)
        XCTAssertEqual(gs.modelConfiguration.classificationThreshold, beforeThreshold, accuracy: 1e-9)
        gs.exitGameFlow()
    }

    func testPauseStopsEpochAndComputeDeductionAndExitLeavesNoTasks() async throws {
        let gs = makeIsolatedGameState()
        let ch2 = gs.missions.first { $0.id == "ch2" }!
        gs.startNewGame(mission: ch2, customSessionSeed: 222)
        gs.setTrainingSpeed(.x4)
        gs.modelConfiguration.epochs = 40

        gs.startTraining()
        try await Task.sleep(nanoseconds: 250_000_000)

        gs.pauseTraining()
        XCTAssertEqual(gs.currentPhase, .paused)
        let pausedEpoch = gs.trainingSnapshots.last?.epoch ?? 0
        let pausedCompute = gs.computeUnits

        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertEqual(gs.trainingSnapshots.last?.epoch ?? 0, pausedEpoch)
        XCTAssertEqual(gs.computeUnits, pausedCompute)

        gs.exitGameFlow()
        XCTAssertFalse(gs.hasActiveBackgroundTasks)
        XCTAssertEqual(gs.currentPhase, .home)
    }

    func testReplayPreservesDatasetAndSeedsWhileNewGameResetsResourcesAndKeepsHistory() async throws {
        let gs = makeIsolatedGameState()
        let ch1 = gs.missions.first { $0.id == "ch1" }!
        gs.startNewGame(mission: ch1, customSessionSeed: 333)
        let originalSeed = gs.seedBundle.datasetSeed

        // Clean and split dataset, then record baseline count for Replay verification
        _ = gs.removeDuplicates()
        gs.splitDataset(ratio: .r60_20_20, stratified: true, groupAware: true)
        let cleanedSampleCount = gs.currentDataset.samples.count
        XCTAssertLessThan(gs.researchCredits, ch1.initialCredits)

        // Replay preserves cleaned dataset & seeds and resets runtime training state
        gs.replaySameExperiment(goTo: .configuration)
        XCTAssertEqual(gs.seedBundle.datasetSeed, originalSeed)
        XCTAssertEqual(gs.currentDataset.samples.count, cleanedSampleCount)
        XCTAssertEqual(gs.currentPhase, .configuration)
        XCTAssertNotNil(gs.bestCheckpoint)

        // Add an experiment record into persisted history
        let exp = ExperimentRecord(
            experimentNumber: 1,
            missionID: ch1.id,
            datasetSeed: originalSeed,
            modelInitSeed: gs.seedBundle.modelInitSeed,
            trainingNoiseSeed: gs.seedBundle.trainingNoiseSeed,
            configuration: gs.modelConfiguration,
            datasetSummary: DatasetSummarySnapshot(from: gs.currentDataset, health: gs.datasetHealth),
            snapshots: gs.trainingSnapshots,
            bestCheckpoint: gs.bestCheckpoint!,
            finalCheckpoint: gs.currentCheckpoint!,
            stopReason: .completedAllEpochs,
            computeUnitsUsed: 10,
            diagnosisFindings: []
        )
        gs.experimentRecords.append(exp)

        // New Game resets resources & uses new seed, keeping history
        gs.startNewGame(mission: ch1, customSessionSeed: 999)
        XCTAssertEqual(gs.researchCredits, ch1.initialCredits)
        XCTAssertEqual(gs.computeUnits, ch1.initialComputeUnits)
        XCTAssertNotEqual(gs.seedBundle.datasetSeed, originalSeed)
        XCTAssertEqual(gs.experimentRecords.count, 1)
        gs.exitGameFlow()
    }

    func testResourceExhaustionNeverBecomesNegative() {
        var rm = ResourceManager(credits: 10, computeUnits: 5, isUnlimitedMode: false)
        XCTAssertFalse(rm.spendCredits(50))
        XCTAssertEqual(rm.researchCredits, 10)
        XCTAssertFalse(rm.spendCompute(20))
        XCTAssertEqual(rm.computeUnits, 5)
        _ = rm.applyBudgetCut(fraction: 0.9)
        XCTAssertGreaterThanOrEqual(rm.computeUnits, 0)
    }
}
