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
        let testMetrics = makeMetrics(tp: 27, tn: 27, fp: 3, fn: 3) // 90% acc
        let trainMetrics = makeMetrics(tp: 85, tn: 85, fp: 5, fn: 5) // 94.4% acc
        let checks = [MissionRequirementCheck(id: "ok", description: "pass", isMet: true, detail: "ok")]

        let seeds = RandomEngine.makeSeedBundle(sessionSeed: 101)
        let sim = TrainingSimulationEngine.runFullSimulationSync(dataset: dataset, configuration: mission.defaultConfiguration, seeds: seeds)
        let exp = ExperimentRecord(
            experimentNumber: 1,
            missionID: mission.id,
            datasetSeed: seeds.datasetSeed,
            modelInitSeed: seeds.modelInitSeed,
            trainingNoiseSeed: seeds.trainingNoiseSeed,
            configuration: mission.defaultConfiguration,
            datasetSummary: DatasetSummarySnapshot(from: dataset, health: health),
            snapshots: sim.snapshots,
            bestCheckpoint: sim.bestCheckpoint,
            finalCheckpoint: sim.finalCheckpoint,
            stopReason: .completedAllEpochs,
            computeUnitsUsed: 100,
            diagnosisFindings: []
        )

        let score = ScoringEngine.computeScore(
            mission: mission,
            testMetrics: testMetrics,
            trainingMetrics: trainMetrics,
            dataset: dataset,
            healthReport: health,
            experiments: [exp, exp],
            remainingComputeUnits: 800,
            remainingCredits: 900,
            remainingTimeSeconds: nil,
            defenseCorrectCount: 5,
            defenseTotalCount: 5,
            violatedTestIsolation: false,
            requirementChecks: checks
        )

        XCTAssertTrue(score.isPassed)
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

        // Test isolation violation invalidates result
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

    func testLeaderboardFiltersStrictlyByMissionDifficultyAndEngineVersion() {
        let testMetrics = makeMetrics(tp: 25, tn: 25, fp: 5, fn: 5)
        let validBreakdown = ScoreBreakdown(
            performanceP: 83.3, generalizationG: 80, resourceEfficiencyR: 90,
            experimentQualityQ: 100, defenseD: 100, finalScore: 87.5,
            isPassed: true, isValidResult: true, invalidReasons: [], isEligibleForLeaderboard: true
        )

        let r1 = ScoreRecord(playerName: "Alice", missionID: "challenge", missionTitle: "Challenge", difficulty: .standard, scenarioSeed: 1, engineVersion: EngineConstants.engineVersion, finalScore: 90, scoreBreakdown: validBreakdown, testMetrics: testMetrics, computeUnitsUsed: 120, isValid: true)
        let r2 = ScoreRecord(playerName: "Bob", missionID: "challenge", missionTitle: "Challenge", difficulty: .advanced, scenarioSeed: 1, engineVersion: EngineConstants.engineVersion, finalScore: 95, scoreBreakdown: validBreakdown, testMetrics: testMetrics, computeUnitsUsed: 100, isValid: true)
        let r3 = ScoreRecord(playerName: "Charlie", missionID: "challenge", missionTitle: "Challenge", difficulty: .standard, scenarioSeed: 1, engineVersion: "0.1.0", finalScore: 99, scoreBreakdown: validBreakdown, testMetrics: testMetrics, computeUnitsUsed: 90, isValid: true)
        let r4 = ScoreRecord(playerName: "Dave", missionID: "challenge", missionTitle: "Challenge", difficulty: .standard, scenarioSeed: 1, engineVersion: EngineConstants.engineVersion, finalScore: 85, scoreBreakdown: validBreakdown, testMetrics: testMetrics, computeUnitsUsed: 110, isValid: true)

        let filtered = ScoringEngine.filterLeaderboard([r1, r2, r3, r4], missionID: "challenge", difficulty: .standard)
        XCTAssertEqual(filtered.map(\.playerName), ["Alice", "Dave"])
    }
}
