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
        XCTAssertEqual(run1.actualComputeUnitsUsed, run2.actualComputeUnitsUsed)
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

    // MARK: - P0-2: Linear Classifier Strict Linearity

    func testLinearClassifierStrictlyAffineLinearWithZeroNonlinearPerturbation() {
        let seeds = RandomEngine.makeSeedBundle(sessionSeed: 314159)
        let xorDataset = DatasetEngine.generateCustomDataset(
            type: .nonLinear,
            baseRule: .nonLinear,
            count: 300,
            noiseRatio: 0.0,
            duplicateRatio: 0.0,
            missingRatio: 0.0,
            preSplit: true,
            seed: seeds.datasetSeed
        )
        let linearConfig = ModelConfiguration(modelType: .linearClassifier, learningRate: 0.03, epochs: 20, batchSize: 8)
        let run = TrainingSimulationEngine.runFullSimulationSync(dataset: xorDataset, configuration: linearConfig, seeds: seeds)

        for cp in [run.bestCheckpoint, run.lastExecutedCheckpoint, run.restoredCheckpoint] {
            let pred = cp.predictionState
            XCTAssertEqual(pred.m, 0.0, accuracy: 1e-12)
            XCTAssertTrue(pred.memoryPoints.isEmpty)

            // Verify exact affine linearity: z(a*p1 + (1-a)*p2) == a*z(p1) + (1-a)*z(p2)
            let p1 = (-0.73, 0.41)
            let p2 = (0.62, -0.55)
            let alpha = 0.37
            let pm = (alpha * p1.0 + (1.0 - alpha) * p2.0, alpha * p1.1 + (1.0 - alpha) * p2.1)

            let z1 = PredictionEngine.predictRawLogit(x: p1.0, y: p1.1, state: pred)
            let z2 = PredictionEngine.predictRawLogit(x: p2.0, y: p2.1, state: pred)
            let zm = PredictionEngine.predictRawLogit(x: pm.0, y: pm.1, state: pred)
            XCTAssertEqual(zm, alpha * z1 + (1.0 - alpha) * z2, accuracy: 1e-9)
        }
    }

    // MARK: - P0-3: Learning Ability Coupled to Actual Training Data

    func testFlippedRandomAndTinyTrainingDataPreventFakeGeneralization() {
        let seeds = RandomEngine.makeSeedBundle(sessionSeed: 778899)

        // 1. 100% wrong (flipped) training labels: model learns inverted rule, failing clean trueLabel Test Set
        var allFlipped = DatasetEngine.generateCustomDataset(
            type: .linear, baseRule: .linear, count: 300,
            noiseRatio: 0.0, duplicateRatio: 0.0, missingRatio: 0.0,
            preSplit: true, seed: seeds.datasetSeed
        )
        for i in allFlipped.samples.indices where allFlipped.samples[i].partition == .training {
            allFlipped.samples[i].observedLabel = 1 - allFlipped.samples[i].trueLabel
        }
        let nnCfg = ModelConfiguration(modelType: .smallNeuralNetwork, learningRate: 0.01, epochs: 40, batchSize: 16)
        let flippedRun = TrainingSimulationEngine.runFullSimulationSync(dataset: allFlipped, configuration: nnCfg, seeds: seeds)
        let flippedTestEval = EvaluationEngine.evaluate(
            samples: allFlipped.effectiveTestSamples,
            predictionState: flippedRun.restoredCheckpoint.predictionState,
            threshold: 0.5,
            useObservedLabel: false
        )
        XCTAssertLessThan(flippedTestEval.metrics.accuracy ?? 1.0, 0.20)

        // 2. Pure random training labels (50% coin flip) across 20 seeds:
        //    empirical structural signal stays near 0, validation accuracy stays near 50% chance,
        //    and Neural Network memorization only worsens validation BCE Loss without generalizing.
        let longNN = ModelConfiguration(modelType: .largeNeuralNetwork, learningRate: 0.005, epochs: 60, batchSize: 16)
        let longLinear = ModelConfiguration(modelType: .linearClassifier, learningRate: 0.03, epochs: 40, batchSize: 16)
        var totalSignalMagnitude = 0.0
        var nnValAccs: [Double] = []
        var nnValLosses: [Double] = []
        var linearValAccs: [Double] = []
        var linearTrainAccs: [Double] = []
        var linearValLosses: [Double] = []

        for s in UInt64(1)...UInt64(20) {
            let sb = RandomEngine.makeSeedBundle(sessionSeed: s &* 1337)
            var randomDS = DatasetEngine.generateCustomDataset(
                type: .linear, baseRule: .linear, count: 300,
                noiseRatio: 0.0, duplicateRatio: 0.0, missingRatio: 0.0,
                preSplit: true, seed: sb.datasetSeed
            )
            var rng = SeededRandomGenerator(seed: s &* 99991)
            for i in randomDS.samples.indices where randomDS.samples[i].partition == .training {
                randomDS.samples[i].observedLabel = rng.nextBool(probability: 0.5) ? 1 : 0
            }
            let signal = PredictionEngine.estimateTrainingSignal(from: randomDS.effectiveTrainingSamples)
            totalSignalMagnitude += abs(signal.linearStrength) + abs(signal.xorStrength)

            let nnRun = TrainingSimulationEngine.runFullSimulationSync(dataset: randomDS, configuration: longNN, seeds: sb)
            let linRun = TrainingSimulationEngine.runFullSimulationSync(dataset: randomDS, configuration: longLinear, seeds: sb)

            nnValAccs.append(nnRun.restoredCheckpoint.validationMetrics.accuracy ?? 0.0)
            nnValLosses.append(nnRun.restoredCheckpoint.validationMetrics.loss)
            linearValAccs.append(linRun.restoredCheckpoint.validationMetrics.accuracy ?? 0.0)
            linearTrainAccs.append(linRun.restoredCheckpoint.trainingMetrics.accuracy ?? 0.0)
            linearValLosses.append(linRun.restoredCheckpoint.validationMetrics.loss)
        }

        let mean: ([Double]) -> Double = { $0.reduce(0, +) / Double($0.count) }
        let meanSignal = totalSignalMagnitude / 20.0
        let meanNNValAcc = mean(nnValAccs)
        let meanNNValLoss = mean(nnValLosses)
        let meanLinValAcc = mean(linearValAccs)
        let meanLinTrainAcc = mean(linearTrainAccs)
        let meanLinValLoss = mean(linearValLosses)
        print("[STATS_RANDOM_LABELS_20] meanSignal=\(String(format: "%.4f", meanSignal)) nnValAcc=\(String(format: "%.3f", meanNNValAcc)) nnValLoss=\(String(format: "%.3f", meanNNValLoss)) linValAcc=\(String(format: "%.3f", meanLinValAcc)) linTrainAcc=\(String(format: "%.3f", meanLinTrainAcc)) linValLoss=\(String(format: "%.3f", meanLinValLoss))")

        XCTAssertLessThan(meanSignal, 0.05)
        XCTAssertTrue((0.40...0.60).contains(meanLinValAcc))
        XCTAssertLessThan(meanLinTrainAcc, 0.65)
        XCTAssertGreaterThanOrEqual(meanLinValLoss, 0.67)
        XCTAssertTrue((0.40...0.60).contains(meanNNValAcc))
        XCTAssertGreaterThanOrEqual(meanNNValLoss, 0.75)

        // 3. Extremely tiny training set (N = 4): amplitude & generalization remain strictly bounded
        let tinySamples: [DataSample] = [
            DataSample(sourceID: "T1", featureX: 0.8, featureY: 0.8, trueLabel: 1, observedLabel: 1, partition: .training),
            DataSample(sourceID: "T2", featureX: 0.6, featureY: 0.4, trueLabel: 1, observedLabel: 1, partition: .training),
            DataSample(sourceID: "T3", featureX: -0.8, featureY: -0.8, trueLabel: 0, observedLabel: 0, partition: .training),
            DataSample(sourceID: "T4", featureX: -0.5, featureY: -0.6, trueLabel: 0, observedLabel: 0, partition: .training)
        ] + allFlipped.validationSamples + allFlipped.testSamples
        let tinyDS = Dataset(type: .linear, baseRule: .linear, samples: tinySamples, datasetSeed: seeds.datasetSeed, hasPerformedSplit: true)
        let tinyRun = TrainingSimulationEngine.runFullSimulationSync(dataset: tinyDS, configuration: nnCfg, seeds: seeds)
        XCTAssertLessThan(tinyRun.restoredCheckpoint.predictionState.A, 1.0)
        XCTAssertGreaterThan(tinyRun.restoredCheckpoint.validationMetrics.loss, 0.50)
    }

    // MARK: - 100-Seed Statistical Verification

    func testLinearVsNeuralNetworkOnXORAcross100Seeds() {
        var nnBetterCount = 0
        var linearBelow72Count = 0
        var nnAbove85Count = 0
        var linearAccs: [Double] = []
        var nnAccs: [Double] = []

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
            linearAccs.append(linearAcc)
            nnAccs.append(nnAcc)
            if linearAcc < 0.72 { linearBelow72Count += 1 }
            if nnAcc > 0.85 { nnAbove85Count += 1 }
            if nnAcc > linearAcc && linearAcc < 0.72 && nnAcc > 0.85 {
                nnBetterCount += 1
            }
        }

        let avgLin = linearAccs.reduce(0, +) / Double(linearAccs.count)
        let maxLin = linearAccs.max() ?? 0
        let avgNN = nnAccs.reduce(0, +) / Double(nnAccs.count)
        let minNN = nnAccs.min() ?? 0
        print("[STATS_XOR_100] nnBetterCount=\(nnBetterCount)/100 linearBelow72=\(linearBelow72Count)/100 nnAbove85=\(nnAbove85Count)/100 avgLinearAcc=\(String(format: "%.4f", avgLin)) maxLinearAcc=\(String(format: "%.4f", maxLin)) avgNNAcc=\(String(format: "%.4f", avgNN)) minNNAcc=\(String(format: "%.4f", minNN))")

        XCTAssertGreaterThanOrEqual(nnBetterCount, 95)
    }

    func testChapter4OverfittingAndRegularizationAcross100Seeds() {
        let ch4 = MissionEngine.fallbackMissions.first { $0.id == "ch4" }!
        var overfitObservedCount = 0
        var regImprovedCount = 0
        var minValLosses: [Double] = []
        var overfitFinalValLosses: [Double] = []
        var regFinalValLosses: [Double] = []
        var overfitTrainLosses: [Double] = []

        for seed in UInt64(1)...UInt64(100) {
            let seeds = RandomEngine.makeSeedBundle(sessionSeed: seed &* 104729)
            let dataset = DatasetEngine.generateDataset(mission: ch4, seed: seeds.datasetSeed)

            let overfitCfg = ch4.defaultConfiguration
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
            let regFinalValLoss = regRun.snapshots.last?.validationLoss ?? 0

            minValLosses.append(minValLoss)
            overfitFinalValLosses.append(finalValLoss)
            overfitTrainLosses.append(finalTrainLoss)
            regFinalValLosses.append(regFinalValLoss)

            if finalValLoss > minValLoss + 0.03 && finalTrainLoss < finalValLoss {
                overfitObservedCount += 1
            }

            if regFinalValLoss < finalValLoss {
                regImprovedCount += 1
            }
        }

        let avgMin = minValLosses.reduce(0, +) / Double(minValLosses.count)
        let avgOverfitVal = overfitFinalValLosses.reduce(0, +) / Double(overfitFinalValLosses.count)
        let avgOverfitTrain = overfitTrainLosses.reduce(0, +) / Double(overfitTrainLosses.count)
        let avgRegVal = regFinalValLosses.reduce(0, +) / Double(regFinalValLosses.count)
        print("[STATS_CH4_100] overfitObserved=\(overfitObservedCount)/100 regImproved=\(regImprovedCount)/100 avgMinValLoss=\(String(format: "%.4f", avgMin)) avgOverfitFinalValLoss=\(String(format: "%.4f", avgOverfitVal)) avgOverfitTrainLoss=\(String(format: "%.4f", avgOverfitTrain)) avgRegFinalValLoss=\(String(format: "%.4f", avgRegVal))")

        XCTAssertGreaterThanOrEqual(overfitObservedCount, 75)
        XCTAssertGreaterThanOrEqual(regImprovedCount, 75)
    }

    // MARK: - P1-7 & P1-8: Early Stopping Checkpoint Distinction & Boundary Consistency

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
        XCTAssertLessThan(run.bestCheckpoint.epoch, run.lastExecutedCheckpoint.epoch)
        XCTAssertEqual(run.restoredCheckpoint.id, run.bestCheckpoint.id)
        XCTAssertNotEqual(run.restoredCheckpoint.id, run.lastExecutedCheckpoint.id)
        XCTAssertLessThanOrEqual(run.bestCheckpoint.validationMetrics.loss, run.lastExecutedCheckpoint.validationMetrics.loss + 1e-9)

        let perEpoch = TrainingSimulationEngine.epochComputeCost(
            modelType: config.modelType,
            trainingCount: dataset.effectiveTrainingSamples.count,
            batchSize: config.batchSize
        )
        XCTAssertEqual(run.actualComputeUnitsUsed, run.lastExecutedCheckpoint.epoch * perEpoch)
    }

    func testDecisionBoundaryMatchesPredictionStateAcrossStopConditions() {
        let ch4 = MissionEngine.fallbackMissions.first { $0.id == "ch4" }!
        let seeds = RandomEngine.makeSeedBundle(sessionSeed: 654321)
        let dataset = DatasetEngine.generateDataset(mission: ch4, seed: seeds.datasetSeed)

        let configs: [(ModelConfiguration, Int?)] = [
            (ModelConfiguration(modelType: .smallNeuralNetwork, learningRate: 0.01, epochs: 15, batchSize: 16), nil),
            (ModelConfiguration(modelType: .largeNeuralNetwork, learningRate: 0.01, epochs: 80, batchSize: 16, earlyStoppingEnabled: true, patience: 5), nil),
            (ModelConfiguration(modelType: .smallNeuralNetwork, learningRate: 1.0, epochs: 20, batchSize: 16), nil),
            (ModelConfiguration(modelType: .largeNeuralNetwork, learningRate: 0.005, epochs: 40, batchSize: 8), 25)
        ]

        for (cfg, budget) in configs {
            let run = TrainingSimulationEngine.runFullSimulationSync(dataset: dataset, configuration: cfg, seeds: seeds, availableComputeUnits: budget)
            for cp in [run.bestCheckpoint, run.lastExecutedCheckpoint, run.restoredCheckpoint] {
                XCTAssertTrue(cp.hasFreshDecisionBoundary)
                let step = 2.0 / Double(cp.decisionBoundary.resolution)
                let col = 17
                let row = 9
                let x = -1.0 + (Double(col) + 0.5) * step
                let y = 1.0 - (Double(row) + 0.5) * step
                let expectedP = PredictionEngine.predictProbability(x: x, y: y, state: cp.predictionState)
                XCTAssertEqual(cp.decisionBoundary.probabilities[row * cp.decisionBoundary.resolution + col], expectedP, accuracy: 1e-12)
            }
        }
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
