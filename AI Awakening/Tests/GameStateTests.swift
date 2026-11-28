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

    private func waitForTrainingToFinish(_ gs: GameState, timeoutSeconds: Double = 10.0) async throws {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while gs.isTrainingActive && Date() < deadline {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertFalse(gs.isTrainingActive, "Training did not finish within timeout")
    }

    private func answerDefense(_ gs: GameState, targetCorrectRatio: Double = 1.0) {
        gs.startResearchDefense()
        let total = gs.defenseQuestions.count
        let targetRight = Int((Double(total) * targetCorrectRatio).rounded(.down))
        for (idx, q) in gs.defenseQuestions.enumerated() {
            let ans = idx < targetRight ? q.correctIndex : ((q.correctIndex + 1) % q.options.count)
            gs.selectDefenseAnswer(questionID: q.id, optionIndex: ans)
        }
    }

    // MARK: - Existing Core Tests (Preserved)

    func testTestDatasetIsIsolatedUntilFinalTesting() {
        let gs = makeIsolatedGameState()
        defer { gs.exitGameFlow() }
        let ch0 = gs.missions.first { $0.id == "ch0" }!
        gs.startNewGame(mission: ch0, customSessionSeed: 111)

        XCTAssertNil(gs.testMetrics)
        XCTAssertFalse(gs.isThresholdLockedToValidationOnly)

        XCTAssertTrue(gs.submitForFinalTesting())
        XCTAssertNotNil(gs.testMetrics)
        XCTAssertTrue(gs.isThresholdLockedToValidationOnly)

        let beforeThreshold = gs.modelConfiguration.classificationThreshold
        gs.updateClassificationThreshold(0.25)
        XCTAssertTrue(gs.violatedTestIsolation)
        XCTAssertEqual(gs.modelConfiguration.classificationThreshold, beforeThreshold, accuracy: 1e-9)
    }

    func testPauseStopsEpochAndComputeDeductionAndExitLeavesNoTasks() async throws {
        let gs = makeIsolatedGameState()
        defer { gs.exitGameFlow() }
        let ch2 = gs.missions.first { $0.id == "ch2" }!
        gs.startNewGame(mission: ch2, customSessionSeed: 222, bypassStoryLock: true)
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

    func testBackgroundTransitionPausesActiveTrainingCleanly() async throws {
        let gs = makeIsolatedGameState()
        defer { gs.exitGameFlow() }
        let ch2 = gs.missions.first { $0.id == "ch2" }!
        XCTAssertTrue(gs.startNewGame(mission: ch2, customSessionSeed: 2220, bypassStoryLock: true))
        gs.setTrainingSpeed(.x4)
        gs.modelConfiguration.epochs = 40

        gs.startTraining()
        try await Task.sleep(nanoseconds: 250_000_000)

        gs.handleAppEnteredBackground()
        XCTAssertEqual(gs.currentPhase, .paused)
        XCTAssertTrue(gs.isTrainingPaused)
        let pausedEpoch = gs.trainingSnapshots.last?.epoch ?? 0
        let pausedCompute = gs.computeUnits

        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertEqual(gs.trainingSnapshots.last?.epoch ?? 0, pausedEpoch)
        XCTAssertEqual(gs.computeUnits, pausedCompute)

        gs.handleAppBecameActive()
        XCTAssertEqual(gs.currentPhase, .paused)
        gs.exitGameFlow()
        XCTAssertFalse(gs.hasActiveBackgroundTasks)
    }

    func testReplayPreservesDatasetAndSeedsWhileNewGameResetsResourcesAndKeepsHistory() {
        let gs = makeIsolatedGameState()
        defer { gs.exitGameFlow() }
        let ch1 = gs.missions.first { $0.id == "ch1" }!
        gs.startNewGame(mission: ch1, customSessionSeed: 333, bypassStoryLock: true)
        let originalSeed = gs.seedBundle.datasetSeed

        _ = gs.removeDuplicates()
        gs.splitDataset(ratio: .r60_20_20, stratified: true, groupAware: true)
        let cleanedSampleCount = gs.currentDataset.samples.count
        XCTAssertLessThan(gs.researchCredits, ch1.initialCredits)

        gs.replaySameExperiment(goTo: .configuration)
        XCTAssertEqual(gs.seedBundle.datasetSeed, originalSeed)
        XCTAssertEqual(gs.currentDataset.samples.count, cleanedSampleCount)
        XCTAssertEqual(gs.currentPhase, .configuration)
        XCTAssertNotNil(gs.bestCheckpoint)

        let exp = ExperimentRecord(
            experimentNumber: 1,
            missionID: ch1.id,
            datasetSeed: originalSeed,
            modelInitSeed: gs.seedBundle.modelInitSeed,
            trainingNoiseSeed: gs.seedBundle.trainingNoiseSeed,
            datasetSnapshot: gs.currentDataset,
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

        gs.startNewGame(mission: ch1, customSessionSeed: 999, bypassStoryLock: true)
        XCTAssertEqual(gs.researchCredits, ch1.initialCredits)
        XCTAssertEqual(gs.computeUnits, ch1.initialComputeUnits)
        XCTAssertNotEqual(gs.seedBundle.datasetSeed, originalSeed)
        XCTAssertEqual(gs.experimentRecords.count, 1)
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

    // MARK: - P0-1: Test Isolation Across Phases & Practice Mode

    func testOfficialSubmissionLocksAcrossPhaseChangesAndReTestRequiresFreshTestSet() async throws {
        let gs = makeIsolatedGameState()
        defer { gs.exitGameFlow() }
        let ch0 = gs.missions.first { $0.id == "ch0" }!
        gs.startNewGame(mission: ch0, customSessionSeed: 1001)
        gs.setTrainingSpeed(.x4)
        gs.modelConfiguration.epochs = 10
        gs.startTraining()
        try await waitForTrainingToFinish(gs)

        XCTAssertTrue(gs.submitForFinalTesting())
        XCTAssertTrue(gs.officialTestSubmission?.isOfficialEvaluation == true)
        XCTAssertFalse(gs.isPracticeEvaluation)

        // Even after navigating back to `.validation` or `.configuration`, model & threshold remain locked!
        gs.navigate(to: .validation)
        XCTAssertTrue(gs.isModelLockedAfterOfficialSubmission)
        XCTAssertTrue(gs.isThresholdLockedToValidationOnly)
        let lockedThreshold = gs.modelConfiguration.classificationThreshold
        gs.updateClassificationThreshold(0.20)
        XCTAssertEqual(gs.modelConfiguration.classificationThreshold, lockedThreshold, accuracy: 1e-9)
        XCTAssertFalse(gs.startTraining())

        // Replaying with the already-exposed Test Set marks next submission as Non-Official Practice
        gs.replaySameExperiment(goTo: .configuration)
        XCTAssertTrue(gs.isPracticeEvaluation)
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.submitForFinalTesting())
        XCTAssertTrue(gs.isPracticeEvaluation)
        XCTAssertFalse(gs.officialTestSubmission?.isOfficialEvaluation ?? true)

        // Generating a fresh independent Test Set restores official eligibility once retrained
        gs.prepareFreshIndependentTestSetForNewOfficialAttempt()
        XCTAssertFalse(gs.isPracticeEvaluation)
        XCTAssertNil(gs.officialTestSubmission)
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.submitForFinalTesting())
        XCTAssertTrue(gs.officialTestSubmission?.isOfficialEvaluation == true)
        XCTAssertFalse(gs.isPracticeEvaluation)
    }

    // MARK: - P0-4: Full History Replay & Legacy Record Compatibility

    func testHistoryReplayRestoresFullDatasetSnapshotAndWarnsOnLegacyRecord() async throws {
        let gs = makeIsolatedGameState()
        defer { gs.exitGameFlow() }
        let ch1 = gs.missions.first { $0.id == "ch1" }!
        gs.startNewGame(mission: ch1, customSessionSeed: 4040, bypassStoryLock: true)
        _ = gs.removeDuplicates()
        _ = gs.handleMissingValues(strategy: .imputeTrainingMean)
        gs.splitDataset(ratio: .r70_15_15, stratified: true, groupAware: true)
        let expectedDataset = gs.currentDataset

        gs.setTrainingSpeed(.x4)
        gs.modelConfiguration.epochs = 10
        gs.startTraining()
        try await waitForTrainingToFinish(gs)

        let savedRecord = gs.sessionExperiments.last!
        XCTAssertEqual(savedRecord.engineVersion, EngineConstants.engineVersion)
        XCTAssertTrue(savedRecord.isFullReplaySupported)
        XCTAssertEqual(savedRecord.datasetSnapshot, expectedDataset)

        // Start a completely different game, then Replay from history record
        let sandbox = gs.missions.first { $0.id == "sandbox" }!
        gs.startNewGame(mission: sandbox, customSessionSeed: 9999)
        gs.replayFromHistory(savedRecord)
        XCTAssertEqual(gs.currentDataset, expectedDataset)
        XCTAssertEqual(gs.modelConfiguration, savedRecord.configuration)
        XCTAssertNil(gs.legacyReplayWarning)

        // Legacy record decoding (missing `datasetSnapshot`, `engineVersion`, `restoredCheckpoint`, `actualComputeUnitsUsed`)
        let rawData = try JSONEncoder().encode(savedRecord)
        var jsonObj = try JSONSerialization.jsonObject(with: rawData) as! [String: Any]
        jsonObj.removeValue(forKey: "datasetSnapshot")
        jsonObj.removeValue(forKey: "engineVersion")
        jsonObj.removeValue(forKey: "restoredCheckpoint")
        jsonObj.removeValue(forKey: "actualComputeUnitsUsed")
        let legacyData = try JSONSerialization.data(withJSONObject: jsonObj)
        let decodedLegacy = try JSONDecoder().decode(ExperimentRecord.self, from: legacyData)

        XCTAssertFalse(decodedLegacy.isFullReplaySupported)
        XCTAssertNotNil(decodedLegacy.replayCompatibilityWarning)
        gs.replayFromHistory(decodedLegacy)
        XCTAssertNotNil(gs.legacyReplayWarning)
    }

    // MARK: - P1-6: Sync Threshold Update on Training & Validation Metrics

    func testThresholdSyncsTrainingAndValidationWithoutChangingLossOrCompute() async throws {
        let gs = makeIsolatedGameState()
        defer { gs.exitGameFlow() }
        let ch5 = gs.missions.first { $0.id == "ch5" }!
        gs.startNewGame(mission: ch5, customSessionSeed: 5005, bypassStoryLock: true)
        gs.setTrainingSpeed(.x4)
        gs.modelConfiguration.epochs = 20
        gs.startTraining()
        try await waitForTrainingToFinish(gs)

        let cpBefore = gs.activeEvaluationCheckpoint!
        let trainLossBefore = cpBefore.trainingMetrics.loss
        let valLossBefore = cpBefore.validationMetrics.loss
        let trainRecallBefore = cpBefore.trainingMetrics.recall ?? 0
        let valRecallBefore = cpBefore.validationMetrics.recall ?? 0
        let computeBefore = gs.computeUnits

        gs.updateClassificationThreshold(0.15)
        let cpAfter = gs.activeEvaluationCheckpoint!

        XCTAssertEqual(cpAfter.trainingMetrics.loss, trainLossBefore, accuracy: 1e-12)
        XCTAssertEqual(cpAfter.validationMetrics.loss, valLossBefore, accuracy: 1e-12)
        XCTAssertEqual(gs.computeUnits, computeBefore)
        XCTAssertGreaterThanOrEqual(cpAfter.trainingMetrics.recall ?? 0, trainRecallBefore)
        XCTAssertGreaterThanOrEqual(cpAfter.validationMetrics.recall ?? 0, valRecallBefore)
    }

    // MARK: - P1-9: Challenge Timer Expiration

    func testChallengeTimerExpirationStopsTrainingBlocksMutationsAndAllowsSubmittingValidCheckpoint() async throws {
        let gs = makeIsolatedGameState()
        defer { gs.exitGameFlow() }
        let challenge = gs.missions.first { $0.id == "challenge" }!
        gs.startNewGame(mission: challenge, customSessionSeed: 6006)
        _ = gs.removeDuplicates()
        _ = gs.handleMissingValues(strategy: .imputeTrainingMean)
        gs.splitDataset(ratio: .r60_20_20, stratified: true, groupAware: true)
        gs.setTrainingSpeed(.x4)
        gs.modelConfiguration.epochs = 40

        gs.startTraining()
        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertTrue(gs.isTrainingActive)

        gs.handleChallengeTimeExpired()
        XCTAssertTrue(gs.isTimeExpired)
        XCTAssertFalse(gs.isTrainingActive)
        XCTAssertNotNil(gs.activeEvaluationCheckpoint)

        // New mutations and training are blocked after expiration
        XCTAssertFalse(gs.collectData(highQuality: false))
        XCTAssertFalse(gs.startTraining())

        // Existing valid checkpoint CAN still be submitted!
        XCTAssertTrue(gs.submitForFinalTesting())
        XCTAssertNotNil(gs.testMetrics)
    }

    // MARK: - P1-10: Dataset Version Mismatch Blocks Stale Checkpoint Submission

    func testDatasetMutationFlagsStaleCheckpointAndBlocksSubmission() async throws {
        let gs = makeIsolatedGameState()
        defer { gs.exitGameFlow() }
        let ch1 = gs.missions.first { $0.id == "ch1" }!
        gs.startNewGame(mission: ch1, customSessionSeed: 7007, bypassStoryLock: true)
        _ = gs.removeDuplicates()
        _ = gs.handleMissingValues(strategy: .imputeTrainingMean)
        gs.splitDataset(ratio: .r60_20_20, stratified: true, groupAware: true)
        gs.setTrainingSpeed(.x4)
        gs.modelConfiguration.epochs = 10

        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertFalse(gs.isActiveCheckpointStaleForCurrentDataset)

        // Mutate dataset after training -> version increases and checkpoint becomes stale
        XCTAssertTrue(gs.collectData(highQuality: true))
        XCTAssertTrue(gs.isActiveCheckpointStaleForCurrentDataset)
        XCTAssertFalse(gs.submitForFinalTesting())
        XCTAssertNil(gs.testMetrics)
    }

    // MARK: - P2-12: Chapter 4 Requires Observed Overfitting + Controlled Mitigation

    func testChapter4RejectsPassWithoutObservedOverfittingOrControlledMitigation() async throws {
        let gs = makeIsolatedGameState()
        defer { gs.exitGameFlow() }
        let ch4 = gs.missions.first { $0.id == "ch4" }!

        // Skipping default overfitting baseline and jumping directly to clean regularized runs must fail Chapter 4
        XCTAssertTrue(gs.startNewGame(mission: ch4, customSessionSeed: 4004, bypassStoryLock: true))
        gs.setTrainingSpeed(.x4)
        gs.selectModel(.smallNeuralNetwork)
        gs.modelConfiguration.epochs = 10
        gs.modelConfiguration.regularization = 1.0
        gs.startTraining()
        try await waitForTrainingToFinish(gs)

        gs.replaySameExperiment(goTo: .configuration)
        gs.modelConfiguration.epochs = 20
        gs.startTraining()
        try await waitForTrainingToFinish(gs)

        XCTAssertTrue(gs.submitForFinalTesting())
        answerDefense(gs, targetCorrectRatio: 1.0)
        gs.finalizeMissionResult()
        XCTAssertFalse(gs.finalScore!.isPassed)
        XCTAssertFalse(gs.requirementChecks.first(where: { $0.id == "req_overfit_observed" })?.isMet ?? true)

        // Observing default overfitting first, then mitigating via Regularization + Early Stopping passes Chapter 4
        XCTAssertTrue(gs.startNewGame(mission: ch4, customSessionSeed: 4005, bypassStoryLock: true))
        gs.setTrainingSpeed(.x4)
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.sessionExperiments.last!.diagnosisFindings.contains { $0.category == .overfitting })

        gs.replaySameExperiment(goTo: .configuration)
        gs.modelConfiguration.regularization = 1.0
        gs.modelConfiguration.earlyStoppingEnabled = true
        gs.startTraining()
        try await waitForTrainingToFinish(gs)

        XCTAssertTrue(gs.submitForFinalTesting())
        answerDefense(gs, targetCorrectRatio: 1.0)
        gs.finalizeMissionResult()
        XCTAssertTrue(gs.requirementChecks.first(where: { $0.id == "req_overfit_observed" })?.isMet == true)
        XCTAssertTrue(gs.requirementChecks.first(where: { $0.id == "req_overfit_improve" })?.isMet == true)
        XCTAssertTrue(gs.finalScore!.isPassed)
    }

    // MARK: - P2-13: Random Events Real Effects

    func testRequirementChangeAndDistributionShiftAffectTargetsAndDeployment() async throws {
        let gs = makeIsolatedGameState()
        defer { gs.exitGameFlow() }
        let challenge = gs.missions.first { $0.id == "challenge" }!
        gs.startNewGame(mission: challenge, customSessionSeed: 8008)
        _ = gs.removeDuplicates()
        _ = gs.handleMissingValues(strategy: .imputeTrainingMean)
        gs.splitDataset(ratio: .r60_20_20, stratified: true, groupAware: true)

        // Sample & apply Requirement Change and Distribution Shift events deterministically
        gs.activeEvents.append(GameEvent(type: .requirementChange, title: "Req", description: "Req", triggeredAtSecond: 60, isApplied: true, numericParameter: 0.78))
        gs.activeEvents.append(GameEvent(type: .distributionShift, title: "Shift", description: "Shift", triggeredAtSecond: 120, isApplied: true, numericParameter: 1.0))

        XCTAssertEqual(gs.effectiveMission.targetTestRecall ?? 0, 0.78, accuracy: 1e-9)
        XCTAssertEqual(gs.effectiveMission.targetTestF1 ?? 0, 0.76, accuracy: 1e-9)
        XCTAssertTrue(gs.hasTriggeredDistributionShiftEvent)

        gs.setTrainingSpeed(.x4)
        gs.modelConfiguration.epochs = 10
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.submitForFinalTesting())

        // Proceeding to deployment automatically runs shifted environment monitoring
        gs.proceedToDeployment()
        XCTAssertNotNil(gs.deploymentMetrics)
    }

    // MARK: - P2-15: Sequential Story Progression & Defense Bar

    func testStoryModeProgressionLocksChaptersAndRequiresDefensePass() async throws {
        let gs = makeIsolatedGameState()
        defer { gs.exitGameFlow() }
        let ch0 = gs.missions.first { $0.id == "ch0" }!
        let ch1 = gs.missions.first { $0.id == "ch1" }!

        XCTAssertTrue(gs.isMissionUnlocked(ch0))
        XCTAssertFalse(gs.isMissionUnlocked(ch1))
        XCTAssertFalse(gs.startNewGame(mission: ch1))

        // Play Chapter 0 completely (2 contrast runs) and fail Research Defense (< 60%) -> Chapter 1 stays locked
        gs.startNewGame(mission: ch0, customSessionSeed: 100)
        gs.setTrainingSpeed(.x4)
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        gs.replaySameExperiment(goTo: .configuration)
        gs.modelConfiguration.learningRate = 0.03
        gs.modelConfiguration.epochs = 20
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.submitForFinalTesting())
        answerDefense(gs, targetCorrectRatio: 0.2)
        gs.finalizeMissionResult()
        XCTAssertFalse(gs.finalScore!.defensePassed)
        XCTAssertFalse(gs.finalScore!.isPassed)
        XCTAssertFalse(gs.isMissionUnlocked(ch1))

        // Replay fresh Chapter 0 (2 contrast runs) and pass Research Defense (>= 60%) -> Chapter 1 unlocks!
        gs.startNewGame(mission: ch0, customSessionSeed: 101)
        gs.setTrainingSpeed(.x4)
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        gs.replaySameExperiment(goTo: .configuration)
        gs.modelConfiguration.learningRate = 0.03
        gs.modelConfiguration.epochs = 20
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.submitForFinalTesting())
        answerDefense(gs, targetCorrectRatio: 1.0)
        gs.finalizeMissionResult()
        XCTAssertTrue(gs.finalScore!.isPassed)
        XCTAssertTrue(gs.isMissionUnlocked(ch1))
    }

    func testChapter0GuidedOnboardingRequiresTwoParameterContrastRunsAndUsesBeginnerDefenseQuestions() async throws {
        let gs = makeIsolatedGameState()
        defer { gs.exitGameFlow() }
        let ch0 = gs.missions.first { $0.id == "ch0" }!

        XCTAssertEqual(ch0.unlockedHyperparams, [.learningRate, .epochs, .batchSize])
        XCTAssertEqual(ch0.defaultConfiguration.learningRate, 0.001, accuracy: 1e-9)
        XCTAssertEqual(ch0.defaultConfiguration.epochs, 5)
        XCTAssertEqual(ch0.minExperimentsRequired, 2)

        // Two identical runs fail Ch0 contrast requirement even if tuned directly
        XCTAssertTrue(gs.startNewGame(mission: ch0, customSessionSeed: 10001))
        gs.beginMissionFromBriefing()
        XCTAssertEqual(gs.currentPhase, .dataPreparation)
        gs.setTrainingSpeed(.x4)
        gs.modelConfiguration.learningRate = 0.03
        gs.modelConfiguration.epochs = 20
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        gs.replaySameExperiment(goTo: .configuration)
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.submitForFinalTesting())
        answerDefense(gs, targetCorrectRatio: 1.0)
        gs.finalizeMissionResult()
        XCTAssertFalse(gs.finalScore!.isPassed)
        XCTAssertFalse(gs.requirementChecks.first(where: { $0.id == "req_ch0_param_contrast" })?.isMet ?? true)

        // Authentic Ch0 progressive flow: slow default -> Replay with tuned params -> passes cleanly
        XCTAssertTrue(gs.startNewGame(mission: ch0, customSessionSeed: 10001))
        gs.beginMissionFromBriefing()
        XCTAssertEqual(gs.currentPhase, .dataPreparation)
        gs.setTrainingSpeed(.x4)
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertLessThan(gs.activeEvaluationCheckpoint?.validationMetrics.accuracy ?? 1.0, 0.80)

        gs.replaySameExperiment(goTo: .configuration)
        gs.modelConfiguration.learningRate = 0.03
        gs.modelConfiguration.epochs = 20
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.submitForFinalTesting())

        gs.startResearchDefense()
        XCTAssertEqual(gs.defenseQuestions.count, 5)
        XCTAssertTrue(gs.defenseQuestions.allSatisfy { $0.id.hasPrefix("def_ch0_") })
        let ch0DefenseBlob = gs.defenseQuestions
            .map { ([$0.prompt, $0.explanation] + $0.options).joined(separator: " ") }
            .joined(separator: " ")
        XCTAssertFalse(ch0DefenseBlob.contains("Distribution Shift"))
        XCTAssertFalse(ch0DefenseBlob.contains("Data Leakage"))
        XCTAssertFalse(ch0DefenseBlob.contains("Threshold"))
        XCTAssertFalse(ch0DefenseBlob.contains("Overfitting"))

        // Deterministic shuffling across chapters 0..6 places correct answers across multiple option slots
        var collectedCorrectIndices: [Int] = []
        for id in ["ch0", "ch1", "ch2", "ch3", "ch4", "ch5", "ch6"] {
            let m = gs.missions.first { $0.id == id }!
            let qA = MissionEngine.generateDefenseQuestions(mission: m, experiments: [], dataset: gs.currentDataset, healthReport: gs.datasetHealth, testMetrics: gs.testMetrics)
            let qB = MissionEngine.generateDefenseQuestions(mission: m, experiments: [], dataset: gs.currentDataset, healthReport: gs.datasetHealth, testMetrics: gs.testMetrics)
            XCTAssertEqual(qA, qB)
            collectedCorrectIndices.append(contentsOf: qA.map(\.correctIndex))
        }
        XCTAssertGreaterThanOrEqual(Set(collectedCorrectIndices).count, 3)

        for q in gs.defenseQuestions {
            gs.selectDefenseAnswer(questionID: q.id, optionIndex: q.correctIndex)
        }
        gs.finalizeMissionResult()
        XCTAssertTrue(gs.requirementChecks.first(where: { $0.id == "req_ch0_param_contrast" })?.isMet == true)
        XCTAssertTrue(gs.finalScore!.isPassed)
    }

    // MARK: - Full Campaign (Chapters 0–6) + Challenge & Sandbox Solvability Verification

    func testAllChapters0Through6AndChallengeSandboxAreSolvable() async throws {
        let gs = makeIsolatedGameState()
        defer { gs.exitGameFlow() }
        gs.setTrainingSpeed(.x4)

        func logCampaignResult(tag: String) {
            let tm = gs.testMetrics
            let vm = gs.activeEvaluationCheckpoint?.validationMetrics
            let score = gs.finalScore
            let acc = (tm?.accuracy).map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
            let valAcc = (vm?.accuracy).map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
            let rec = (tm?.recall).map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
            let prec = (tm?.precision).map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
            let f1 = (tm?.f1Score).map { String(format: "%.3f", $0) } ?? "N/A"
            let pts = score.map { String(format: "%.1f", $0.finalScore) } ?? "N/A"
            let computeSpent = (gs.currentMission.initialComputeUnits - gs.computeUnits)
            print("[CAMPAIGN_SOLVABILITY] \(tag) passed=\(score?.isPassed ?? false) score=\(pts) valAcc=\(valAcc) testAcc=\(acc) recall=\(rec) precision=\(prec) f1=\(f1) exps=\(gs.sessionExperiments.count) computeSpent=\(computeSpent)")
        }

        // Chapter 0: Hello, nailong (complete 2-run parameter contrast guided onboarding)
        let ch0 = gs.missions.first { $0.id == "ch0" }!
        XCTAssertTrue(gs.startNewGame(mission: ch0, customSessionSeed: 10001))
        gs.beginMissionFromBriefing()
        XCTAssertEqual(gs.currentPhase, .dataPreparation)
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        gs.replaySameExperiment(goTo: .configuration)
        gs.modelConfiguration.learningRate = 0.03
        gs.modelConfiguration.epochs = 20
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.submitForFinalTesting())
        answerDefense(gs)
        gs.finalizeMissionResult()
        logCampaignResult(tag: "ch0")
        XCTAssertTrue(gs.finalScore!.isPassed, "Chapter 0 failed: \(gs.requirementChecks.filter { !$0.isMet })")

        // Chapter 1: The Data Lab (clean duplicates + missing + group-aware split)
        let ch1 = gs.missions.first { $0.id == "ch1" }!
        XCTAssertTrue(gs.startNewGame(mission: ch1, customSessionSeed: 10002))
        XCTAssertTrue(gs.removeDuplicates())
        XCTAssertTrue(gs.handleMissingValues(strategy: .imputeTrainingMean))
        XCTAssertTrue(gs.splitDataset(ratio: .r60_20_20, stratified: true, groupAware: true))
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.submitForFinalTesting())
        answerDefense(gs)
        gs.finalizeMissionResult()
        logCampaignResult(tag: "ch1")
        XCTAssertTrue(gs.finalScore!.isPassed, "Chapter 1 failed: \(gs.requirementChecks.filter { !$0.isMet })")

        // Chapter 2: Building the Brain (compare Linear vs Small NN)
        let ch2 = gs.missions.first { $0.id == "ch2" }!
        XCTAssertTrue(gs.startNewGame(mission: ch2, customSessionSeed: 10003))
        gs.selectModel(.linearClassifier)
        gs.modelConfiguration.epochs = 10
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        gs.replaySameExperiment(goTo: .modelSelection)
        gs.selectModel(.smallNeuralNetwork)
        gs.modelConfiguration.epochs = 20
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.submitForFinalTesting())
        answerDefense(gs)
        gs.finalizeMissionResult()
        logCampaignResult(tag: "ch2")
        XCTAssertTrue(gs.finalScore!.isPassed, "Chapter 2 failed: \(gs.requirementChecks.filter { !$0.isMet })")

        // Chapter 3: The Training Chamber (controlled LR experiment: too small -> tuned)
        let ch3 = gs.missions.first { $0.id == "ch3" }!
        XCTAssertTrue(gs.startNewGame(mission: ch3, customSessionSeed: 10004))
        gs.modelConfiguration.learningRate = 0.0001
        gs.modelConfiguration.epochs = 10
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        gs.replaySameExperiment(goTo: .configuration)
        gs.modelConfiguration.learningRate = 0.01
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.submitForFinalTesting())
        answerDefense(gs)
        gs.finalizeMissionResult()
        logCampaignResult(tag: "ch3")
        XCTAssertTrue(gs.finalScore!.isPassed, "Chapter 3 failed: \(gs.requirementChecks.filter { !$0.isMet })")

        // Chapter 4: The Illusion of Intelligence (observe Overfitting -> mitigate with Regularization + Early Stopping)
        let ch4 = gs.missions.first { $0.id == "ch4" }!
        XCTAssertTrue(gs.startNewGame(mission: ch4, customSessionSeed: 10005))
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.sessionExperiments.last!.diagnosisFindings.contains { $0.category == .overfitting })
        gs.replaySameExperiment(goTo: .configuration)
        gs.modelConfiguration.regularization = 1.0
        gs.modelConfiguration.earlyStoppingEnabled = true
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.submitForFinalTesting())
        answerDefense(gs)
        gs.finalizeMissionResult()
        logCampaignResult(tag: "ch4")
        XCTAssertTrue(gs.finalScore!.isPassed, "Chapter 4 failed: \(gs.requirementChecks.filter { !$0.isMet })")

        // Chapter 5: The Reality Check (Baseline inspection + Threshold tuning on Validation)
        let ch5 = gs.missions.first { $0.id == "ch5" }!
        XCTAssertTrue(gs.startNewGame(mission: ch5, customSessionSeed: 10006))
        gs.inspectAllNegativeBaseline()
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        var bestValThreshold = 0.25
        var bestValF1 = -1.0
        for t in stride(from: 0.05, through: 0.50, by: 0.05) {
            gs.updateClassificationThreshold(t)
            let m = gs.activeEvaluationCheckpoint!.validationMetrics
            if (m.recall ?? 0) >= 0.85 && (m.precision ?? 0) >= 0.65, let f1 = m.f1Score, f1 > bestValF1 {
                bestValF1 = f1
                bestValThreshold = t
            }
        }
        gs.updateClassificationThreshold(bestValThreshold)
        XCTAssertTrue(gs.submitForFinalTesting())
        answerDefense(gs)
        gs.finalizeMissionResult()
        logCampaignResult(tag: "ch5")
        XCTAssertTrue(gs.finalScore!.isPassed, "Chapter 5 failed: \(gs.requirementChecks.filter { !$0.isMet })")

        // Chapter 6: The Awakening of nailong (full pipeline + Distribution Shift monitoring)
        let ch6 = gs.missions.first { $0.id == "ch6" }!
        XCTAssertTrue(gs.startNewGame(mission: ch6, customSessionSeed: 10007))
        XCTAssertTrue(gs.removeDuplicates())
        XCTAssertTrue(gs.handleMissingValues(strategy: .imputeTrainingMean))
        XCTAssertTrue(gs.splitDataset(ratio: .r60_20_20, stratified: true, groupAware: true))
        gs.modelConfiguration.epochs = 20
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.submitForFinalTesting())
        gs.proceedToDeployment()
        gs.simulateDeploymentDistributionShift()
        answerDefense(gs)
        gs.finalizeMissionResult()
        logCampaignResult(tag: "ch6")
        XCTAssertTrue(gs.finalScore!.isPassed, "Chapter 6 failed: \(gs.requirementChecks.filter { !$0.isMet })")
        XCTAssertTrue(gs.saveScoreToLeaderboard(playerName: "Tester"))

        // Challenge Mode
        let challenge = gs.missions.first { $0.id == "challenge" }!
        XCTAssertTrue(gs.startNewGame(mission: challenge, customSessionSeed: 20260401))
        XCTAssertTrue(gs.removeDuplicates())
        XCTAssertTrue(gs.handleMissingValues(strategy: .imputeTrainingMean))
        XCTAssertTrue(gs.splitDataset(ratio: .r60_20_20, stratified: true, groupAware: true))
        gs.modelConfiguration.epochs = 20
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.submitForFinalTesting())
        answerDefense(gs)
        gs.finalizeMissionResult()
        logCampaignResult(tag: "challenge")
        XCTAssertTrue(gs.finalScore!.isPassed, "Challenge Mode failed: \(gs.requirementChecks.filter { !$0.isMet })")

        // Sandbox Mode (allows custom dataset generation & unlimited compute)
        let sandbox = gs.missions.first { $0.id == "sandbox" }!
        XCTAssertTrue(gs.startNewGame(mission: sandbox, customSessionSeed: 42))
        gs.regenerateSandboxDataset(type: .linear, baseRule: .linear, count: 200, noiseRatio: 0.0, duplicateRatio: 0.0, missingRatio: 0.0)
        XCTAssertTrue(gs.splitDataset(ratio: .r70_15_15, stratified: true, groupAware: true))
        gs.modelConfiguration.epochs = 10
        gs.startTraining()
        try await waitForTrainingToFinish(gs)
        XCTAssertTrue(gs.submitForFinalTesting())
        answerDefense(gs)
        gs.finalizeMissionResult()
        logCampaignResult(tag: "sandbox")
        XCTAssertTrue(gs.finalScore!.isPassed)
        XCTAssertFalse(gs.finalScore!.isEligibleForLeaderboard) // Sandbox never joins leaderboard
    }
}
