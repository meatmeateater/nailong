import XCTest
@testable import AIAwakening

final class ScoringEngineTests: XCTestCase {

    private func makeMetrics(tp: Int, tn: Int, fp: Int, fn: Int, loss: Double = 0.25) -> EvaluationMetrics {
        EvaluationEngine.computeMetrics(from: ConfusionMatrix(tp: tp, tn: tn, fp: fp, fn: fn), loss: loss)
    }

    func testStandardScoreFormulaAndLeaderboardEligibility() {
        let mission = MissionEngine.fallbackMissions.first { $0.id == "ch2" }!
        let dataset = DatasetEngine.generateDataset(mission: mission, seed: 101)
        let health = DatasetEngine.evaluateHealth(dataset)
        let testMetrics = makeMetrics(tp: 27, tn: 27, fp: 3, fn: 3)
        let trainMetrics = makeMetrics(tp: 85, tn: 85, fp: 5, fn: 5)
        let checks = [MissionRequirementCheck(id: "ok", description: "pass", isMet: true, detail: "ok")]

        let seeds = RandomEngine.makeSeedBundle(sessionSeed: 101)
        let cfg1 = mission.defaultConfiguration
        var cfg2 = mission.defaultConfiguration
        cfg2.modelType = .smallNeuralNetwork
        let sim1 = TrainingSimulationEngine.runFullSimulationSync(dataset: dataset, configuration: cfg1, seeds: seeds)
        let sim2 = TrainingSimulationEngine.runFullSimulationSync(dataset: dataset, configuration: cfg2, seeds: seeds)

        let exp1 = ExperimentRecord(
            experimentNumber: 1,
            missionID: mission.id,
            datasetSeed: seeds.datasetSeed,
            modelInitSeed: seeds.modelInitSeed,
            trainingNoiseSeed: seeds.trainingNoiseSeed,
            datasetSnapshot: dataset,
            configuration: cfg1,
            datasetSummary: DatasetSummarySnapshot(from: dataset, health: health),
            snapshots: sim1.snapshots,
            bestCheckpoint: sim1.bestCheckpoint,
            finalCheckpoint: sim1.finalCheckpoint,
            stopReason: .completedAllEpochs,
            computeUnitsUsed: 100,
            diagnosisFindings: []
        )
        let exp2 = ExperimentRecord(
            experimentNumber: 2,
            missionID: mission.id,
            datasetSeed: seeds.datasetSeed,
            modelInitSeed: seeds.modelInitSeed,
            trainingNoiseSeed: seeds.trainingNoiseSeed,
            datasetSnapshot: dataset,
            configuration: cfg2,
            datasetSummary: DatasetSummarySnapshot(from: dataset, health: health),
            snapshots: sim2.snapshots,
            bestCheckpoint: sim2.bestCheckpoint,
            finalCheckpoint: sim2.finalCheckpoint,
            stopReason: .completedAllEpochs,
            computeUnitsUsed: 200,
            diagnosisFindings: []
        )

        let score = ScoringEngine.computeScore(
            mission: mission,
            testMetrics: testMetrics,
            trainingMetrics: trainMetrics,
            dataset: dataset,
            healthReport: health,
            experiments: [exp1, exp2],
            remainingComputeUnits: 800,
            remainingCredits: 900,
            remainingTimeSeconds: nil,
            defenseCorrectCount: 5,
            defenseTotalCount: 5,
            violatedTestIsolation: false,
            isOfficialEvaluation: true,
            requirementChecks: checks
        )

        XCTAssertTrue(score.isPassed)
        XCTAssertTrue(score.defensePassed)
        XCTAssertTrue(score.isValidResult)
        XCTAssertTrue(score.isEligibleForLeaderboard)

        let expectedP = 90.0
        let expectedG = 100.0 * 0.9 * (1.0 - ((170.0 / 180.0) - 0.9))
        let expectedR = 100.0 * (0.5 * 0.8 + 0.3 * 0.9 + 0.2 * 1.0)
        let expectedQ = 100.0
        let expectedD = 100.0
        let expectedFinal = 0.35 * expectedP + 0.25 * expectedG + 0.15 * expectedR + 0.15 * expectedQ + 0.10 * expectedD
        XCTAssertEqual(score.finalScore, expectedFinal, accuracy: 1e-6)
    }

    func testFailedRequirementsExcludeResourceEfficiencyAndSevereLeakageInvalidatesScore() {
        let mission = MissionEngine.fallbackMissions.first { $0.id == "ch6" }!
        let dataset = DatasetEngine.generateDataset(mission: mission, seed: 202)
        let health = DatasetEngine.evaluateHealth(dataset)
        let testMetrics = makeMetrics(tp: 20, tn: 20, fp: 10, fn: 10)
        let failedChecks = [MissionRequirementCheck(id: "fail", description: "failed", isMet: false, detail: "no")]

        let failedScore = ScoringEngine.computeScore(
            mission: mission,
            testMetrics: testMetrics,
            trainingMetrics: testMetrics,
            dataset: dataset,
            healthReport: health,
            experiments: [],
            remainingComputeUnits: 900,
            remainingCredits: 900,
            remainingTimeSeconds: nil,
            defenseCorrectCount: 5,
            defenseTotalCount: 5,
            violatedTestIsolation: false,
            requirementChecks: failedChecks
        )
        XCTAssertFalse(failedScore.isPassed)
        XCTAssertEqual(failedScore.resourceEfficiencyR, 0.0)
        XCTAssertFalse(failedScore.isEligibleForLeaderboard)

        let invalidScore = ScoringEngine.computeScore(
            mission: mission,
            testMetrics: testMetrics,
            trainingMetrics: testMetrics,
            dataset: dataset,
            healthReport: health,
            experiments: [],
            remainingComputeUnits: 900,
            remainingCredits: 900,
            remainingTimeSeconds: nil,
            defenseCorrectCount: 5,
            defenseTotalCount: 5,
            violatedTestIsolation: true,
            requirementChecks: [MissionRequirementCheck(id: "ok", description: "ok", isMet: true, detail: "ok")]
        )
        XCTAssertFalse(invalidScore.isValidResult)
        XCTAssertFalse(invalidScore.isEligibleForLeaderboard)
    }

    func testLeaderboardFiltersStrictlyByMissionDifficultySeedVersionAndResources() {
        let challenge = MissionEngine.fallbackMissions.first { $0.id == "challenge" }!
        let testMetrics = makeMetrics(tp: 25, tn: 25, fp: 5, fn: 5)
        let validBreakdown = ScoreBreakdown(
            performanceP: 83.3, generalizationG: 80, resourceEfficiencyR: 90,
            experimentQualityQ: 100, defenseD: 100, finalScore: 87.5,
            isPassed: true, isValidResult: true, invalidReasons: [], isEligibleForLeaderboard: true
        )

        let seed = challenge.fixedScenarioSeed!
        let rMatch1 = ScoreRecord(playerName: "Alice", missionID: "challenge", missionTitle: "Challenge", difficulty: .standard, scenarioSeed: seed, engineVersion: EngineConstants.engineVersion, initialCredits: 1000, initialComputeUnits: 1000, timeLimitSeconds: 360, finalScore: 90, scoreBreakdown: validBreakdown, testMetrics: testMetrics, computeUnitsUsed: 120, isValid: true)
        let rMatch2 = ScoreRecord(playerName: "Dave", missionID: "challenge", missionTitle: "Challenge", difficulty: .standard, scenarioSeed: seed, engineVersion: EngineConstants.engineVersion, initialCredits: 1000, initialComputeUnits: 1000, timeLimitSeconds: 360, finalScore: 85, scoreBreakdown: validBreakdown, testMetrics: testMetrics, computeUnitsUsed: 110, isValid: true)
        let rDiffDifficulty = ScoreRecord(playerName: "Bob", missionID: "challenge", missionTitle: "Challenge", difficulty: .advanced, scenarioSeed: seed, engineVersion: EngineConstants.engineVersion, initialCredits: 1000, initialComputeUnits: 1000, timeLimitSeconds: 360, finalScore: 95, scoreBreakdown: validBreakdown, testMetrics: testMetrics, computeUnitsUsed: 100, isValid: true)
        let rOldEngine = ScoreRecord(playerName: "Charlie", missionID: "challenge", missionTitle: "Challenge", difficulty: .standard, scenarioSeed: seed, engineVersion: "0.2.0", initialCredits: 1000, initialComputeUnits: 1000, timeLimitSeconds: 360, finalScore: 99, scoreBreakdown: validBreakdown, testMetrics: testMetrics, computeUnitsUsed: 90, isValid: true)
        let rDiffSeed = ScoreRecord(playerName: "Eve", missionID: "challenge", missionTitle: "Challenge", difficulty: .standard, scenarioSeed: 99999, engineVersion: EngineConstants.engineVersion, initialCredits: 1000, initialComputeUnits: 1000, timeLimitSeconds: 360, finalScore: 97, scoreBreakdown: validBreakdown, testMetrics: testMetrics, computeUnitsUsed: 90, isValid: true)
        let rDiffCompute = ScoreRecord(playerName: "Frank", missionID: "challenge", missionTitle: "Challenge", difficulty: .standard, scenarioSeed: seed, engineVersion: EngineConstants.engineVersion, initialCredits: 1000, initialComputeUnits: 5000, timeLimitSeconds: 360, finalScore: 98, scoreBreakdown: validBreakdown, testMetrics: testMetrics, computeUnitsUsed: 90, isValid: true)

        let filtered = ScoringEngine.filterLeaderboard([rMatch1, rMatch2, rDiffDifficulty, rOldEngine, rDiffSeed, rDiffCompute], for: challenge, difficulty: .standard)
        XCTAssertEqual(filtered.map(\.playerName), ["Alice", "Dave"])
    }

    func testResearchDefenseMinimumThresholdEnforced() {
        let mission = MissionEngine.fallbackMissions.first { $0.id == "ch0" }!
        let dataset = DatasetEngine.generateDataset(mission: mission, seed: 101)
        let health = DatasetEngine.evaluateHealth(dataset)
        let testMetrics = makeMetrics(tp: 28, tn: 28, fp: 2, fn: 2)
        let checks = [MissionRequirementCheck(id: "ok", description: "pass", isMet: true, detail: "ok")]

        let failDefense = ScoringEngine.computeScore(
            mission: mission, testMetrics: testMetrics, trainingMetrics: testMetrics,
            dataset: dataset, healthReport: health, experiments: [],
            remainingComputeUnits: 9999, remainingCredits: 9999, remainingTimeSeconds: nil,
            defenseCorrectCount: 2, defenseTotalCount: 5,
            requirementChecks: checks
        )
        XCTAssertFalse(failDefense.defensePassed)
        XCTAssertFalse(failDefense.isPassed)
        XCTAssertFalse(failDefense.isEligibleForLeaderboard)

        let passDefense = ScoringEngine.computeScore(
            mission: mission, testMetrics: testMetrics, trainingMetrics: testMetrics,
            dataset: dataset, healthReport: health, experiments: [],
            remainingComputeUnits: 9999, remainingCredits: 9999, remainingTimeSeconds: nil,
            defenseCorrectCount: 3, defenseTotalCount: 5,
            requirementChecks: checks
        )
        XCTAssertTrue(passDefense.defensePassed)
        XCTAssertTrue(passDefense.isPassed)
    }

    // MARK: - P2-11: Controlled-Variable Experiment Enforcement

    func testControlledVariableExperimentsRejectDuplicateOrMultiFactorChanges() {
        let ch3 = MissionEngine.fallbackMissions.first { $0.id == "ch3" }!
        let seeds = RandomEngine.makeSeedBundle(sessionSeed: 3030)
        let dataset = DatasetEngine.generateDataset(mission: ch3, seed: seeds.datasetSeed)
        let health = DatasetEngine.evaluateHealth(dataset)

        func makeExp(number: Int, ds: Dataset, cfg: ModelConfiguration) -> ExperimentRecord {
            let sim = TrainingSimulationEngine.runFullSimulationSync(dataset: ds, configuration: cfg, seeds: seeds)
            return ExperimentRecord(
                experimentNumber: number,
                missionID: ch3.id,
                datasetSeed: seeds.datasetSeed,
                modelInitSeed: seeds.modelInitSeed,
                trainingNoiseSeed: seeds.trainingNoiseSeed,
                datasetSnapshot: ds,
                configuration: cfg,
                datasetSummary: DatasetSummarySnapshot(from: ds, health: health),
                snapshots: sim.snapshots,
                bestCheckpoint: sim.bestCheckpoint,
                finalCheckpoint: sim.finalCheckpoint,
                stopReason: sim.finalState.stopReason ?? .completedAllEpochs,
                computeUnitsUsed: sim.actualComputeUnitsUsed,
                diagnosisFindings: []
            )
        }

        let cfgBase = ModelConfiguration(modelType: .smallNeuralNetwork, learningRate: 0.0001, epochs: 15, batchSize: 32)
        let exp1 = makeExp(number: 1, ds: dataset, cfg: cfgBase)
        let expDuplicate = makeExp(number: 2, ds: dataset, cfg: cfgBase)
        XCTAssertFalse(DiagnosisEngine.hasValidControlledExperimentPair(in: [exp1, expDuplicate]))
        XCTAssertFalse(ExperimentRecord.compareControlledVariables(base: exp1, candidate: expDuplicate).isControlledSingleOrDataExperiment)

        // Mutating dataset version AND hyperparameter simultaneously violates single-factor control
        let collectedDS = DatasetEngine.collectMoreData(dataset: dataset, count: 10, highQuality: true, seed: seeds.datasetSeed &+ 9)
        var cfgMulti = cfgBase
        cfgMulti.learningRate = 0.01
        let expMulti = makeExp(number: 3, ds: collectedDS, cfg: cfgMulti)
        XCTAssertFalse(ExperimentRecord.compareControlledVariables(base: exp1, candidate: expMulti).isControlledSingleOrDataExperiment)
        XCTAssertFalse(DiagnosisEngine.hasValidControlledExperimentPair(in: [exp1, expDuplicate, expMulti]))

        // Changing ONLY Learning Rate on identical dataset & seeds forms a valid controlled comparison
        var cfgLR = cfgBase
        cfgLR.learningRate = 0.01
        let expControlled = makeExp(number: 4, ds: dataset, cfg: cfgLR)
        XCTAssertTrue(ExperimentRecord.compareControlledVariables(base: exp1, candidate: expControlled).isControlledSingleOrDataExperiment)
        XCTAssertTrue(DiagnosisEngine.hasValidControlledExperimentPair(in: [exp1, expControlled]))
    }
}
