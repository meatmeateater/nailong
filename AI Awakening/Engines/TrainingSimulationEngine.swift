import Foundation

/// Core causal training simulation engine (Section 6 & Section 9).
/// Pure value-type engine detached from SwiftUI Views and UI loops.
public enum TrainingSimulationEngine {

    public struct StepOutput: Sendable {
        public let state: TrainingState
        public let snapshot: EpochSnapshot
        public let currentCheckpoint: Checkpoint
        public let bestCheckpoint: Checkpoint
        public let epochCost: Int
        public let didUpdateBestCheckpoint: Bool
        public let shouldStop: Bool
    }

    public struct SimulationRunResult: Sendable {
        public let finalState: TrainingState
        public let snapshots: [EpochSnapshot]
        public let bestCheckpoint: Checkpoint
        public let lastExecutedCheckpoint: Checkpoint
        public let restoredCheckpoint: Checkpoint
        public let actualComputeUnitsUsed: Int

        public var finalCheckpoint: Checkpoint { lastExecutedCheckpoint }
        public var totalComputeUnitsUsed: Int { actualComputeUnitsUsed }
    }

    /// Computes task-and-model reference learning rate `ηref` with optional deterministic ±20% task variation (Section 6.2).
    public static func referenceLearningRate(
        modelType: ModelType,
        datasetSeed: UInt64,
        varyByTask: Bool = true
    ) -> Double {
        let base = modelType.baseLearningRate
        guard varyByTask else { return base }
        let modelSalt: UInt64
        switch modelType {
        case .linearClassifier: modelSalt = 0x1111_2222
        case .smallNeuralNetwork: modelSalt = 0x3333_4444
        case .largeNeuralNetwork: modelSalt = 0x5555_6666
        }
        var rng = SeededRandomGenerator(seed: datasetSeed ^ modelSalt)
        let factor = rng.nextDouble(in: 0.80...1.20)
        return base * factor
    }

    /// Per-epoch compute unit cost formula (Section 10.3).
    public static func epochComputeCost(
        modelType: ModelType,
        trainingCount: Int,
        batchSize: Int
    ) -> Int {
        guard trainingCount > 0 else { return 1 }
        let updatesPerEpoch = ceil(Double(trainingCount) / Double(max(1, batchSize)))
        let raw = modelType.computeCostFactor * (Double(trainingCount) / 100.0 + 0.04 * updatesPerEpoch)
        return max(1, Int(ceil(raw)))
    }

    /// Sample-size sufficiency factor `D` (P0-3).
    /// Replaces the old 0.65 floor so tiny datasets (`N = 4`) have strictly bounded generalization.
    public static func dataSufficiencyFactor(sampleCount: Int, minClassCount: Int) -> Double {
        guard sampleCount > 0, minClassCount > 0 else { return 0.0 }
        let nFactor = min(1.0, (Double(sampleCount) / (Double(sampleCount) + 18.0)) * 1.12)
        let classFactor = min(1.0, sqrt(Double(minClassCount) / 6.0))
        return nFactor * classFactor
    }

    /// Builds a consistent `PredictionState` for a given epoch and learning progress.
    private static func makePredictionState(
        dataset: Dataset,
        configuration: ModelConfiguration,
        seeds: SeedBundle,
        signal: PredictionEngine.EmpiricalTrainingSignal,
        q: Double,
        m: Double,
        A: Double,
        bias: Double,
        initialPhase: Double,
        oscillation: Double,
        batchNoise: Double,
        epoch: Int
    ) -> PredictionState {
        let trainSamples = dataset.effectiveTrainingSamples

        if configuration.modelType == .linearClassifier {
            // Strictly affine linear weights: w0 from initialPhase, learned hyperplane from empirical training centroids
            let w0x = 0.6 * cos(initialPhase)
            let w0y = 0.6 * sin(initialPhase)
            let b0 = 0.2 * sin(2.0 * initialPhase)

            var jitterX = 0.0
            var jitterY = 0.0
            var jitterB = 0.0
            if epoch > 0 && batchNoise > 0 {
                let mix = seeds.trainingNoiseSeed ^ (UInt64(epoch) &* 0x9E37_79B9_7F4A_7C15)
                var rng = SeededRandomGenerator(seed: mix)
                jitterX = batchNoise * 1.5 * rng.nextDouble(in: -1.0...1.0)
                jitterY = batchNoise * 1.5 * rng.nextDouble(in: -1.0...1.0)
                jitterB = batchNoise * 1.5 * rng.nextDouble(in: -1.0...1.0)
            }

            let wx = A * signal.linearDirX + (1.0 - q) * w0x + jitterX
            let wy = A * signal.linearDirY + (1.0 - q) * w0y + jitterY
            let wb = -A * (signal.linearDirX * signal.linearCenterX + signal.linearDirY * signal.linearCenterY)
                + bias + (1.0 - q) * b0 + oscillation + jitterB

            return PredictionState(
                isLinearTask: dataset.isLinearTask,
                modelType: .linearClassifier,
                q: q,
                m: 0.0,
                A: A,
                bias: bias,
                initialPhase: initialPhase,
                oscillation: oscillation,
                batchNoise: batchNoise,
                epoch: epoch,
                trainingNoiseSeed: seeds.trainingNoiseSeed,
                memoryPoints: [],
                linearWeightX: wx,
                linearWeightY: wy,
                linearBias: wb,
                empiricalLinearDirX: signal.linearDirX,
                empiricalLinearDirY: signal.linearDirY,
                empiricalLinearCenterX: signal.linearCenterX,
                empiricalLinearCenterY: signal.linearCenterY,
                empiricalLinearStrength: signal.linearStrength,
                empiricalXorStrength: 0.0
            )
        } else {
            let baseState = PredictionState(
                isLinearTask: dataset.isLinearTask,
                modelType: configuration.modelType,
                q: q,
                m: m,
                A: A,
                bias: bias,
                initialPhase: initialPhase,
                oscillation: oscillation,
                batchNoise: batchNoise,
                epoch: epoch,
                trainingNoiseSeed: seeds.trainingNoiseSeed,
                memoryPoints: [],
                empiricalLinearDirX: signal.linearDirX,
                empiricalLinearDirY: signal.linearDirY,
                empiricalLinearCenterX: signal.linearCenterX,
                empiricalLinearCenterY: signal.linearCenterY,
                empiricalLinearStrength: signal.linearStrength,
                empiricalXorStrength: signal.xorStrength
            )
            let memoryPoints = PredictionEngine.buildMemorySupportPoints(trainingSamples: trainSamples, state: baseState)
            return PredictionState(
                isLinearTask: dataset.isLinearTask,
                modelType: configuration.modelType,
                q: q,
                m: m,
                A: A,
                bias: bias,
                initialPhase: initialPhase,
                oscillation: oscillation,
                batchNoise: batchNoise,
                epoch: epoch,
                trainingNoiseSeed: seeds.trainingNoiseSeed,
                memoryPoints: memoryPoints,
                empiricalLinearDirX: signal.linearDirX,
                empiricalLinearDirY: signal.linearDirY,
                empiricalLinearCenterX: signal.linearCenterX,
                empiricalLinearCenterY: signal.linearCenterY,
                empiricalLinearStrength: signal.linearStrength,
                empiricalXorStrength: signal.xorStrength
            )
        }
    }

    /// Initializes Epoch 0 baseline state before any compute units are spent.
    public static func initializeTraining(
        dataset: Dataset,
        configuration: ModelConfiguration,
        seeds: SeedBundle,
        varyRefLR: Bool = true
    ) -> (state: TrainingState, epoch0Snapshot: EpochSnapshot, epoch0Checkpoint: Checkpoint) {
        let etaRef = referenceLearningRate(
            modelType: configuration.modelType,
            datasetSeed: dataset.datasetSeed,
            varyByTask: varyRefLR
        )
        let r = configuration.learningRate / max(1e-9, etaRef)
        let u = min(1.0, max(0.0, (r - 2.5) / 7.5))

        var initRng = SeededRandomGenerator(seed: seeds.modelInitSeed)
        let phi = initRng.nextDouble(in: 0.0...(2.0 * .pi))

        let trainSamples = dataset.effectiveTrainingSamples
        let valSamples = dataset.effectiveValidationSamples
        let posRatio = dataset.trainingPositiveObservedRatio
        let signal = PredictionEngine.estimateTrainingSignal(from: trainSamples)

        let predState0 = makePredictionState(
            dataset: dataset,
            configuration: configuration,
            seeds: seeds,
            signal: signal,
            q: 0.0,
            m: 0.0,
            A: 0.0,
            bias: PredictionEngine.classImbalanceBias(q: 0.0, positiveRatio: posRatio),
            initialPhase: phi,
            oscillation: 0.0,
            batchNoise: 0.0,
            epoch: 0
        )

        let trainEval = EvaluationEngine.evaluate(
            samples: trainSamples,
            predictionState: predState0,
            threshold: configuration.classificationThreshold,
            useObservedLabel: true
        )
        let valEval = EvaluationEngine.evaluate(
            samples: valSamples,
            predictionState: predState0,
            threshold: configuration.classificationThreshold,
            useObservedLabel: false
        )
        let boundary = PredictionEngine.computeDecisionBoundary(state: predState0)
        var cpRng = SeededRandomGenerator(seed: seeds.modelInitSeed ^ 0xA000_0000)

        let checkpoint0 = Checkpoint(
            id: RandomEngine.deterministicUUID(using: &cpRng),
            epoch: 0,
            predictionState: predState0,
            trainingMetrics: trainEval.metrics,
            validationMetrics: valEval.metrics,
            trainingProbabilities: trainEval.probabilities,
            trainingReferenceLabels: trainEval.referenceLabels,
            validationProbabilities: valEval.probabilities,
            validationReferenceLabels: valEval.referenceLabels,
            decisionBoundary: boundary,
            threshold: configuration.classificationThreshold,
            computeUnitsUsed: 0,
            datasetID: dataset.id,
            datasetVersion: dataset.version,
            hasFreshDecisionBoundary: true
        )

        let snapshot0 = EpochSnapshot(
            epoch: 0,
            trainingLoss: trainEval.metrics.loss,
            validationLoss: valEval.metrics.loss,
            trainingAccuracy: trainEval.metrics.accuracy ?? 0.0,
            validationAccuracy: valEval.metrics.accuracy ?? 0.0,
            precision: valEval.metrics.precision,
            recall: valEval.metrics.recall,
            f1Score: valEval.metrics.f1Score,
            learningProgress: 0.0,
            memorizationStrength: 0.0,
            computeUnitsUsed: 0,
            checkpointID: checkpoint0.id,
            isUnstable: false
        )

        let state = TrainingState(
            q: 0.0,
            m: 0.0,
            referenceLearningRate: etaRef,
            relativeLearningRate: r,
            instability: u,
            currentEpoch: 0,
            patienceCounter: 0,
            bestValidationLoss: valEval.metrics.loss,
            isUnstable: false,
            isDiverged: false,
            consecutiveOscillations: 0,
            stopReason: nil,
            initialPhase: phi
        )

        return (state, snapshot0, checkpoint0)
    }

    /// Executes a single training epoch following Section 9.1 order and Section 6 formulas.
    public static func stepEpoch(
        state: TrainingState,
        previousSnapshot: EpochSnapshot?,
        dataset: Dataset,
        configuration: ModelConfiguration,
        seeds: SeedBundle,
        bestCheckpoint: Checkpoint,
        computeUnitsUsedSoFar: Int,
        shouldUpdateBoundary: Bool = true
    ) -> StepOutput {
        var nextState = state
        let epoch = state.currentEpoch + 1
        nextState.currentEpoch = epoch

        let trainSamples = dataset.effectiveTrainingSamples
        let valSamples = dataset.effectiveValidationSamples
        let n = max(1, trainSamples.count)
        let rho = dataset.trainingNoiseRatio
        let lambda = configuration.regularization
        let c = configuration.modelType.memoryCapacity

        let epochCost = epochComputeCost(
            modelType: configuration.modelType,
            trainingCount: n,
            batchSize: configuration.batchSize
        )
        let totalComputeUsed = computeUnitsUsedSoFar + epochCost

        // Section 6.3 Batch Size factor & noise
        let bFactor = min(2.0, max(0.25, 16.0 / Double(configuration.batchSize)))
        let batchNoise = 0.04 * sqrt(16.0 / Double(configuration.batchSize))

        // Section 6.4 Learning progress q
        let r = state.relativeLearningRate
        let u = state.instability
        let step = 0.17 * min(r, 1.5) * bFactor / (1.0 + 2.0 * u)
        let qNext = min(1.0, max(0.0, state.q + step * (1.0 - state.q)))
        nextState.q = qNext

        // Data-driven empirical signal from Training observedLabels (P0-3)
        let signal = PredictionEngine.estimateTrainingSignal(from: trainSamples)
        let dFactor = dataSufficiencyFactor(sampleCount: signal.sampleCount, minClassCount: signal.minClassCount)

        let aCoeff: Double
        let mNext: Double
        if configuration.modelType == .linearClassifier {
            // Linear Classifier learns affine boundary scaled by linear empirical signal; zero Gaussian memory field (P0-2)
            aCoeff = 4.2 * qNext * dFactor * signal.linearStrength / (1.0 + 0.15 * lambda)
            mNext = 0.0
        } else {
            // Neural Network amplitude incorporates sample sufficiency and regularization;
            // noise dilution is captured both via empirical signal shrinkage and mild damping
            aCoeff = 4.6 * qNext * dFactor * (1.0 - 0.15 * rho) / (1.0 + 0.15 * lambda)

            // Section 6.7 Overfitting memorization field
            let risk = c * (0.4 + 0.6 * min(1.0, 100.0 / Double(n))) * (0.5 + 1.5 * rho) / (1.0 + 4.0 * lambda)
            let mGrowth = 0.09 * risk * max(0.0, (qNext - 0.6) / 0.4) * (1.0 - state.m / 1.6)
            mNext = min(1.6, max(0.0, state.m + mGrowth))
        }
        nextState.m = mNext

        // Section 6.8 Training stability oscillation
        let sign = (epoch % 2 == 0) ? 1.0 : -1.0
        let oscillation = 4.0 * u * sign

        // Section 7.2 Class imbalance bias
        let bias = PredictionEngine.classImbalanceBias(q: qNext, positiveRatio: dataset.trainingPositiveObservedRatio)

        let predState = makePredictionState(
            dataset: dataset,
            configuration: configuration,
            seeds: seeds,
            signal: signal,
            q: qNext,
            m: mNext,
            A: aCoeff,
            bias: bias,
            initialPhase: state.initialPhase,
            oscillation: oscillation,
            batchNoise: batchNoise,
            epoch: epoch
        )

        let trainEval = EvaluationEngine.evaluate(
            samples: trainSamples,
            predictionState: predState,
            threshold: configuration.classificationThreshold,
            useObservedLabel: true
        )
        let valEval = EvaluationEngine.evaluate(
            samples: valSamples,
            predictionState: predState,
            threshold: configuration.classificationThreshold,
            useObservedLabel: false
        )

        // Instability & divergence detection (Section 6.8)
        let prevValLoss = previousSnapshot?.validationLoss ?? valEval.metrics.loss
        let lossDelta = abs(valEval.metrics.loss - prevValLoss)
        let nonFinite = !valEval.metrics.loss.isFinite || !trainEval.metrics.loss.isFinite
        let epochUnstable = nonFinite || (u >= 0.40 && (lossDelta > 0.25 || valEval.metrics.loss > state.bestValidationLoss + 0.50))

        if epochUnstable {
            nextState.isUnstable = true
            nextState.consecutiveOscillations += 1
        } else {
            nextState.consecutiveOscillations = 0
        }

        let diverged = nonFinite || (u >= 0.75 && nextState.consecutiveOscillations >= 4 && epoch >= 6)
        if diverged {
            nextState.isDiverged = true
            nextState.stopReason = .unstableDiverged
        }

        let improved = valEval.metrics.loss <= (state.bestValidationLoss - EngineConstants.earlyStoppingMinDelta)
        var updatedPatience = state.patienceCounter
        if improved && !nonFinite {
            nextState.bestValidationLoss = valEval.metrics.loss
            updatedPatience = 0
        } else {
            updatedPatience += 1
        }
        nextState.patienceCounter = updatedPatience

        var shouldStop = false
        if diverged {
            shouldStop = true
        } else if configuration.earlyStoppingEnabled && updatedPatience >= configuration.patience {
            nextState.stopReason = .earlyStopped
            shouldStop = true
        } else if epoch >= configuration.epochs {
            nextState.stopReason = .completedAllEpochs
            shouldStop = true
        }

        // Compute decision boundary whenever updating periodically, improving, or stopping (P1-8)
        let computeGridNow = shouldUpdateBoundary || improved || shouldStop || diverged
        let grid = computeGridNow
            ? PredictionEngine.computeDecisionBoundary(state: predState)
            : bestCheckpoint.decisionBoundary

        var cpRng = SeededRandomGenerator(seed: seeds.modelInitSeed ^ (UInt64(epoch) &* 0x9E37_79B9_7F4A_7C15))
        let currentCheckpoint = Checkpoint(
            id: RandomEngine.deterministicUUID(using: &cpRng),
            epoch: epoch,
            predictionState: predState,
            trainingMetrics: trainEval.metrics,
            validationMetrics: valEval.metrics,
            trainingProbabilities: trainEval.probabilities,
            trainingReferenceLabels: trainEval.referenceLabels,
            validationProbabilities: valEval.probabilities,
            validationReferenceLabels: valEval.referenceLabels,
            decisionBoundary: grid,
            threshold: configuration.classificationThreshold,
            computeUnitsUsed: totalComputeUsed,
            datasetID: dataset.id,
            datasetVersion: dataset.version,
            hasFreshDecisionBoundary: computeGridNow
        )

        var updatedBestCheckpoint = bestCheckpoint
        var didUpdateBest = false
        if improved && !nonFinite {
            updatedBestCheckpoint = currentCheckpoint
            didUpdateBest = true
        }

        let snapshot = EpochSnapshot(
            epoch: epoch,
            trainingLoss: trainEval.metrics.loss,
            validationLoss: valEval.metrics.loss,
            trainingAccuracy: trainEval.metrics.accuracy ?? 0.0,
            validationAccuracy: valEval.metrics.accuracy ?? 0.0,
            precision: valEval.metrics.precision,
            recall: valEval.metrics.recall,
            f1Score: valEval.metrics.f1Score,
            learningProgress: qNext,
            memorizationStrength: mNext,
            computeUnitsUsed: totalComputeUsed,
            checkpointID: currentCheckpoint.id,
            isUnstable: epochUnstable
        )

        return StepOutput(
            state: nextState,
            snapshot: snapshot,
            currentCheckpoint: currentCheckpoint,
            bestCheckpoint: updatedBestCheckpoint,
            epochCost: epochCost,
            didUpdateBestCheckpoint: didUpdateBest,
            shouldStop: shouldStop
        )
    }

    /// Synchronous simulation helper used by unit tests and statistical multi-seed verification.
    public static func runFullSimulationSync(
        dataset: Dataset,
        configuration: ModelConfiguration,
        seeds: SeedBundle,
        availableComputeUnits: Int? = nil,
        varyRefLR: Bool = true
    ) -> SimulationRunResult {
        let initial = initializeTraining(
            dataset: dataset,
            configuration: configuration,
            seeds: seeds,
            varyRefLR: varyRefLR
        )
        var state = initial.state
        var snapshots: [EpochSnapshot] = [initial.epoch0Snapshot]
        var lastExecutedCP = initial.epoch0Checkpoint
        var bestCP = initial.epoch0Checkpoint
        var remainingCompute = availableComputeUnits ?? Int.max
        var computeUsed = 0

        for _ in 0..<configuration.epochs {
            let nextCost = epochComputeCost(
                modelType: configuration.modelType,
                trainingCount: max(1, dataset.effectiveTrainingSamples.count),
                batchSize: configuration.batchSize
            )
            if remainingCompute < nextCost {
                state.stopReason = .computeExhausted
                break
            }
            remainingCompute -= nextCost

            let out = stepEpoch(
                state: state,
                previousSnapshot: snapshots.last,
                dataset: dataset,
                configuration: configuration,
                seeds: seeds,
                bestCheckpoint: bestCP,
                computeUnitsUsedSoFar: computeUsed,
                shouldUpdateBoundary: false
            )
            state = out.state
            snapshots.append(out.snapshot)
            lastExecutedCP = out.currentCheckpoint
            bestCP = out.bestCheckpoint
            computeUsed += out.epochCost

            if out.shouldStop {
                break
            }
        }

        let ensuredBest = PredictionEngine.ensureFreshDecisionBoundary(for: bestCP)
        let ensuredLast = PredictionEngine.ensureFreshDecisionBoundary(for: lastExecutedCP)
        let restored = (state.stopReason == .earlyStopped) ? ensuredBest : ensuredLast

        return SimulationRunResult(
            finalState: state,
            snapshots: snapshots,
            bestCheckpoint: ensuredBest,
            lastExecutedCheckpoint: ensuredLast,
            restoredCheckpoint: restored,
            actualComputeUnitsUsed: computeUsed
        )
    }
}
