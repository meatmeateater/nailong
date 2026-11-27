import XCTest
@testable import AIAwakening

final class SimulationEngineTests: XCTestCase {

    func testSameDatasetConfigAndSeedsProduceIdenticalSimulation() {
        let seeds = RandomEngine.makeSeedBundle(sessionSeed: 123456)
        let dataset = DatasetEngine.generateCustomDataset(
            type: .nonLinear,
            baseRule: .nonLinear,
            count: 300,
            noiseRatio: 0.05,
            duplicateRatio: 0.0,
            missingRatio: 0.0,
            preSplit: true,
            seed: seeds.datasetSeed
        )
        let config = ModelConfiguration(modelType: .smallNeuralNetwork, learningRate: 0.01, epochs: 20, batchSize: 16)

        let run1 = TrainingSimulationEngine.runFullSimulationSync(dataset: dataset, configuration: config, seeds: seeds)
        let run2 = TrainingSimulationEngine.runFullSimulationSync(dataset: dataset, configuration: config, seeds: seeds)

        XCTAssertEqual(run1.snapshots, run2.snapshots)
        XCTAssertEqual(run1.totalComputeUnitsUsed, run2.totalComputeUnitsUsed)
        XCTAssertEqual(run1.bestCheckpoint.validationMetrics.loss, run2.bestCheckpoint.validationMetrics.loss, accuracy: 1e-9)
    }

    func testTinyLearningRateImprovesSlowlyWhileNormalLRLearnsFaster() {
        let seeds = RandomEngine.makeSeedBundle(sessionSeed: 2026)
        let dataset = DatasetEngine.generateCustomDataset(
            type: .linear,
            baseRule: .linear,
            count: 300,
            noiseRatio: 0.0,
            duplicateRatio: 0.0,
            missingRatio: 0.0,
            preSplit: true,
            seed: seeds.datasetSeed
        )

        let tinyLR = ModelConfiguration(modelType: .linearClassifier, learningRate: 0.0001, epochs: 10, batchSize: 16)
        let normalLR = ModelConfiguration(modelType: .linearClassifier, learningRate: 0.03, epochs: 10, batchSize: 16)

        let tinyRun = TrainingSimulationEngine.runFullSimulationSync(dataset: dataset, configuration: tinyLR, seeds: seeds)
        let normalRun = TrainingSimulationEngine.runFullSimulationSync(dataset: dataset, configuration: normalLR, seeds: seeds)

        XCTAssertLessThan(tinyRun.finalState.q, 0.15)
        XCTAssertGreaterThan(normalRun.finalState.q, 0.75)
        XCTAssertLessThan(normalRun.bestCheckpoint.validationMetrics.loss, tinyRun.bestCheckpoint.validationMetrics.loss)
    }

    func testExcessiveLearningRateCausesOscillationOrInstability() {
        let seeds = RandomEngine.makeSeedBundle(sessionSeed: 5050)
        let dataset = DatasetEngine.generateCustomDataset(
            type: .nonLinear,
            baseRule: .nonLinear,
            count: 300,
            noiseRatio: 0.0,
            duplicateRatio: 0.0,
            missingRatio: 0.0,
            preSplit: true,
            seed: seeds.datasetSeed
        )

        let hugeLR = ModelConfiguration(modelType: .smallNeuralNetwork, learningRate: 1.0, epochs: 20, batchSize: 16)
        let run = TrainingSimulationEngine.runFullSimulationSync(dataset: dataset, configuration: hugeLR, seeds: seeds)

        XCTAssertGreaterThan(run.finalState.instability, 0.9)
        XCTAssertTrue(run.finalState.isUnstable || run.finalState.isDiverged)
    }

    func testLinearVsNeuralNetworkOnXORAcross100Seeds() {
        var nnBetterCount = 0

        for seed in UInt64(1)...UInt64(100) {
            let seeds = RandomEngine.makeSeedBundle(sessionSeed: seed &* 7919)
            let dataset = DatasetEngine.generateCustomDataset(
                type: .nonLinear,
                baseRule: .nonLinear,
                count: 300,
                noiseRatio: 0.0,
                duplicateRatio: 0.0,
                missingRatio: 0.0,
                preSplit: true,
                seed: seeds.datasetSeed
            )
            let linearCfg = ModelConfiguration(modelType: .linearClassifier, learningRate: 0.03, epochs: 20, batchSize: 16)
            let nnCfg = ModelConfiguration(modelType: .smallNeuralNetwork, learningRate: 0.01, epochs: 40, batchSize: 16)

            let linearRun = TrainingSimulationEngine.runFullSimulationSync(dataset: dataset, configuration: linearCfg, seeds: seeds)
            let nnRun = TrainingSimulationEngine.runFullSimulationSync(dataset: dataset, configuration: nnCfg, seeds: seeds)

            let linearAcc = linearRun.bestCheckpoint.validationMetrics.accuracy ?? 0
            let nnAcc = nnRun.bestCheckpoint.validationMetrics.accuracy ?? 0
            if nnAcc > linearAcc && linearAcc < 0.78 && nnAcc > 0.82 {
                nnBetterCount += 1
            }
        }

        // Statistical verification across 100 seeds
        XCTAssertGreaterThanOrEqual(nnBetterCount, 90)
    }

    func testChapter4OverfittingAndRegularizationAcross100Seeds() {
        let ch4 = MissionEngine.fallbackMissions.first { $0.id == "ch4" }!
        var overfitObservedCount = 0
        var regImprovedCount = 0

        for seed in UInt64(1)...UInt64(100) {
            let seeds = RandomEngine.makeSeedBundle(sessionSeed: seed &* 104729)
            let dataset = DatasetEngine.generateDataset(mission: ch4, seed: seeds.datasetSeed)

            let overfitCfg = ch4.defaultConfiguration // Large NN, 80 epochs, reg=0
            let regCfg = ModelConfiguration(
                modelType: .largeNeuralNetwork,
                learningRate: 0.01,
                epochs: 80,
                batchSize: 16,
                regularization: 1.0,
                earlyStoppingEnabled: false
            )

            let overfitRun = TrainingSimulationEngine.runFullSimulationSync(dataset: dataset, configuration: overfitCfg, seeds: seeds)
            let regRun = TrainingSimulationEngine.runFullSimulationSync(dataset: dataset, configuration: regCfg, seeds: seeds)

            let minValLoss = overfitRun.snapshots.map(\.validationLoss).min() ?? 0
            let finalValLoss = overfitRun.snapshots.last?.validationLoss ?? 0
            let finalTrainLoss = overfitRun.snapshots.last?.trainingLoss ?? 0

            if finalValLoss > minValLoss + 0.03 && finalTrainLoss < finalValLoss {
                overfitObservedCount += 1
            }

            let regFinalValLoss = regRun.snapshots.last?.validationLoss ?? 0
            if regFinalValLoss < finalValLoss {
                regImprovedCount += 1
            }
        }

        // Statistical verification: overfitting occurs and moderate/strong regularization improves in most seeds
        XCTAssertGreaterThanOrEqual(overfitObservedCount, 75)
        XCTAssertGreaterThanOrEqual(regImprovedCount, 75)
    }

    func testEarlyStoppingRestoresBestCheckpointWithoutComputeRefund() {
        let ch4 = MissionEngine.fallbackMissions.first { $0.id == "ch4" }!
        let seeds = RandomEngine.makeSeedBundle(sessionSeed: 44444)
        let dataset = DatasetEngine.generateDataset(mission: ch4, seed: seeds.datasetSeed)
        let config = ModelConfiguration(
            modelType: .largeNeuralNetwork,
            learningRate: 0.01,
            epochs: 80,
            batchSize: 16,
            regularization: 0.0,
            earlyStoppingEnabled: true,
            patience: 5
        )

        let run = TrainingSimulationEngine.runFullSimulationSync(dataset: dataset, configuration: config, seeds: seeds)

        XCTAssertEqual(run.finalState.stopReason, .earlyStopped)
        XCTAssertLessThan(run.finalState.currentEpoch, 80)
        XCTAssertLessThanOrEqual(run.bestCheckpoint.epoch, run.finalCheckpoint.epoch)
        XCTAssertLessThanOrEqual(run.bestCheckpoint.validationMetrics.loss, run.finalCheckpoint.validationMetrics.loss + 1e-9)

        // Compute units reflect all epochs actually run (not refunded to best epoch's cost)
        let perEpoch = TrainingSimulationEngine.epochComputeCost(
            modelType: config.modelType,
            trainingCount: dataset.effectiveTrainingSamples.count,
            batchSize: config.batchSize
        )
        XCTAssertEqual(run.totalComputeUnitsUsed, run.finalState.currentEpoch * perEpoch)
    }

    func testChapter5ImbalancedThresholdAchievesRecallAndPrecisionTargets() {
        let ch5 = MissionEngine.fallbackMissions.first { $0.id == "ch5" }!
        let seeds = RandomEngine.makeSeedBundle(sessionSeed: 55555)
        let dataset = DatasetEngine.generateDataset(mission: ch5, seed: seeds.datasetSeed)

        let baseline = EvaluationEngine.allNegativeBaseline(samples: dataset.effectiveValidationSamples, useObservedLabel: false)
        XCTAssertGreaterThanOrEqual(baseline.accuracy ?? 0.0, 0.85)
        XCTAssertEqual(baseline.recall ?? -1.0, 0.0, accuracy: 1e-9)
        XCTAssertNil(baseline.precision)

        let run = TrainingSimulationEngine.runFullSimulationSync(dataset: dataset, configuration: ch5.defaultConfiguration, seeds: seeds)
        let cp = run.bestCheckpoint
        let originalValLoss = cp.validationMetrics.loss

        var chosenThreshold: Double?
        for step in stride(from: 0.05, through: 0.50, by: 0.05) {
            let valMetrics = EvaluationEngine.recomputeWithThreshold(
                probabilities: cp.validationProbabilities,
                referenceLabels: cp.validationReferenceLabels,
                preservedLoss: originalValLoss,
                threshold: step
            )
            XCTAssertEqual(valMetrics.loss, originalValLoss, accuracy: 1e-12)
            if (valMetrics.recall ?? 0.0) >= 0.80 && (valMetrics.precision ?? 0.0) >= 0.60 {
                chosenThreshold = step
                break
            }
        }

        XCTAssertNotNil(chosenThreshold)
        if let threshold = chosenThreshold {
            let testEval = EvaluationEngine.evaluate(
                samples: dataset.effectiveTestSamples,
                predictionState: cp.predictionState,
                threshold: threshold,
                useObservedLabel: false
            )
            XCTAssertGreaterThanOrEqual(testEval.metrics.recall ?? 0.0, 0.80)
            XCTAssertGreaterThanOrEqual(testEval.metrics.precision ?? 0.0, 0.60)
        }
    }
}
