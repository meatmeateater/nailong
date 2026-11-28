import Foundation

/// Asynchronous epoch-by-epoch training orchestrator (Section 15.3).
/// Guarantees unique `RunID`, non-blocking background computation, clean cancellation,
/// zero compute deduction while paused, and consistent Decision Boundary on every stop reason.
@MainActor
public final class TrainingController {
    public private(set) var activeRunID: UUID?
    public private(set) var isRunning: Bool = false
    public private(set) var isPaused: Bool = false

    private var trainingTask: Task<Void, Never>?

    public init() {}

    public var hasActiveTask: Bool {
        trainingTask != nil
    }

    public struct ContextSnapshot: Sendable {
        public let dataset: Dataset
        public let configuration: ModelConfiguration
        public let seeds: SeedBundle
        public let varyRefLR: Bool
        public let speed: TrainingSpeed
        public let canSpendCompute: @MainActor (Int) -> Bool
        public let onEpoch0: @MainActor (UUID, TrainingState, EpochSnapshot, Checkpoint) -> Void
        public let onEpochStep: @MainActor (UUID, TrainingSimulationEngine.StepOutput) -> Bool
        public let onFinished: @MainActor (UUID, TrainingStopReason, Checkpoint?, Checkpoint?, Int) -> Void
    }

    private var currentState: TrainingState?
    private var currentSnapshots: [EpochSnapshot] = []
    private var lastExecutedCheckpoint: Checkpoint?
    private var currentBestCheckpoint: Checkpoint?
    private var currentComputeUsed: Int = 0
    private var currentContext: ContextSnapshot?

    /// Starts a brand-new training run, cancelling any previous training task first.
    public func start(
        dataset: Dataset,
        configuration: ModelConfiguration,
        seeds: SeedBundle,
        varyRefLR: Bool,
        speed: TrainingSpeed,
        canSpendCompute: @escaping @MainActor (Int) -> Bool,
        onEpoch0: @escaping @MainActor (UUID, TrainingState, EpochSnapshot, Checkpoint) -> Void,
        onEpochStep: @escaping @MainActor (UUID, TrainingSimulationEngine.StepOutput) -> Bool,
        onFinished: @escaping @MainActor (UUID, TrainingStopReason, Checkpoint?, Checkpoint?, Int) -> Void
    ) {
        cancel()

        let runID = UUID()
        activeRunID = runID
        isRunning = true
        isPaused = false

        let initial = TrainingSimulationEngine.initializeTraining(
            dataset: dataset,
            configuration: configuration,
            seeds: seeds,
            varyRefLR: varyRefLR
        )
        currentState = initial.state
        currentSnapshots = [initial.epoch0Snapshot]
        lastExecutedCheckpoint = initial.epoch0Checkpoint
        currentBestCheckpoint = initial.epoch0Checkpoint
        currentComputeUsed = 0
        currentContext = ContextSnapshot(
            dataset: dataset,
            configuration: configuration,
            seeds: seeds,
            varyRefLR: varyRefLR,
            speed: speed,
            canSpendCompute: canSpendCompute,
            onEpoch0: onEpoch0,
            onEpochStep: onEpochStep,
            onFinished: onFinished
        )

        onEpoch0(runID, initial.state, initial.epoch0Snapshot, initial.epoch0Checkpoint)
        launchLoop(runID: runID)
    }

    /// Pauses training immediately by cancelling the sleep/step task while keeping `activeRunID` and state.
    /// Zero Compute Units are deducted while paused.
    public func pause() {
        guard isRunning, !isPaused else { return }
        isPaused = true
        trainingTask?.cancel()
        trainingTask = nil
    }

    /// Resumes a paused training run from its exact saved Epoch & `TrainingState`.
    public func resume(speed: TrainingSpeed? = nil) {
        guard isRunning, isPaused, let runID = activeRunID, let ctx = currentContext else { return }
        if let speed {
            currentContext = ContextSnapshot(
                dataset: ctx.dataset,
                configuration: ctx.configuration,
                seeds: ctx.seeds,
                varyRefLR: ctx.varyRefLR,
                speed: speed,
                canSpendCompute: ctx.canSpendCompute,
                onEpoch0: ctx.onEpoch0,
                onEpochStep: ctx.onEpochStep,
                onFinished: ctx.onFinished
            )
        }
        isPaused = false
        launchLoop(runID: runID)
    }

    /// Updates playback speed without affecting seeds, compute cost, or simulation formulas.
    public func updateSpeed(_ speed: TrainingSpeed) {
        guard let ctx = currentContext else { return }
        currentContext = ContextSnapshot(
            dataset: ctx.dataset,
            configuration: ctx.configuration,
            seeds: ctx.seeds,
            varyRefLR: ctx.varyRefLR,
            speed: speed,
            canSpendCompute: ctx.canSpendCompute,
            onEpoch0: ctx.onEpoch0,
            onEpochStep: ctx.onEpochStep,
            onFinished: ctx.onFinished
        )
    }

    /// Stops training early at the player's request and ensures fresh Decision Boundary consistency (P1-8).
    public func stopEarlyAndEvaluate() {
        finishExternally(reason: .stoppedByUser)
    }

    /// Stops active or paused training immediately when Challenge Timer reaches zero (P1-9).
    public func stopForTimeExpired() {
        finishExternally(reason: .stoppedByUser)
    }

    private func finishExternally(reason: TrainingStopReason) {
        guard let runID = activeRunID, let ctx = currentContext else { return }
        trainingTask?.cancel()
        trainingTask = nil
        isRunning = false
        isPaused = false
        activeRunID = nil

        let ensuredLast = lastExecutedCheckpoint.map { PredictionEngine.ensureFreshDecisionBoundary(for: $0) }
        let ensuredBest = currentBestCheckpoint.map { PredictionEngine.ensureFreshDecisionBoundary(for: $0) }
        let totalUsed = currentComputeUsed
        ctx.onFinished(runID, reason, ensuredLast, ensuredBest, totalUsed)
    }

    /// Cancels any active or paused training task without leaving background work.
    public func cancel() {
        trainingTask?.cancel()
        trainingTask = nil
        activeRunID = nil
        isRunning = false
        isPaused = false
        currentState = nil
        currentSnapshots = []
        lastExecutedCheckpoint = nil
        currentBestCheckpoint = nil
        currentComputeUsed = 0
        currentContext = nil
    }

    private func launchLoop(runID: UUID) {
        trainingTask?.cancel()
        trainingTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                guard self.activeRunID == runID,
                      !self.isPaused,
                      let ctx = self.currentContext,
                      let stateSnapshot = self.currentState,
                      let bestCP = self.currentBestCheckpoint else {
                    return
                }

                let delay = ctx.speed.epochDelayNanoseconds
                do {
                    try await Task.sleep(nanoseconds: delay)
                } catch {
                    return
                }

                guard self.activeRunID == runID, !Task.isCancelled, !self.isPaused else {
                    return
                }

                let nextCost = TrainingSimulationEngine.epochComputeCost(
                    modelType: ctx.configuration.modelType,
                    trainingCount: max(1, ctx.dataset.effectiveTrainingSamples.count),
                    batchSize: ctx.configuration.batchSize
                )
                guard ctx.canSpendCompute(nextCost) else {
                    self.isRunning = false
                    self.isPaused = false
                    self.trainingTask = nil
                    let ensuredLast = self.lastExecutedCheckpoint.map { PredictionEngine.ensureFreshDecisionBoundary(for: $0) }
                    let ensuredBest = self.currentBestCheckpoint.map { PredictionEngine.ensureFreshDecisionBoundary(for: $0) }
                    let used = self.currentComputeUsed
                    ctx.onFinished(runID, .computeExhausted, ensuredLast, ensuredBest, used)
                    return
                }

                let prevSnap = self.currentSnapshots.last
                let usedSoFar = self.currentComputeUsed
                let dataset = ctx.dataset
                let config = ctx.configuration
                let seeds = ctx.seeds
                let nextEpochIndex = stateSnapshot.currentEpoch + 1
                let updateGrid = (nextEpochIndex == 1 || nextEpochIndex % 2 == 0 || nextEpochIndex >= config.epochs)

                let output = await Task.detached(priority: .userInitiated) {
                    TrainingSimulationEngine.stepEpoch(
                        state: stateSnapshot,
                        previousSnapshot: prevSnap,
                        dataset: dataset,
                        configuration: config,
                        seeds: seeds,
                        bestCheckpoint: bestCP,
                        computeUnitsUsedSoFar: usedSoFar,
                        shouldUpdateBoundary: updateGrid
                    )
                }.value

                guard self.activeRunID == runID, !Task.isCancelled, !self.isPaused else {
                    return
                }

                let accepted = ctx.onEpochStep(runID, output)
                if !accepted {
                    self.isRunning = false
                    self.isPaused = false
                    self.trainingTask = nil
                    let ensuredLast = self.lastExecutedCheckpoint.map { PredictionEngine.ensureFreshDecisionBoundary(for: $0) }
                    let ensuredBest = self.currentBestCheckpoint.map { PredictionEngine.ensureFreshDecisionBoundary(for: $0) }
                    let used = self.currentComputeUsed
                    ctx.onFinished(runID, .computeExhausted, ensuredLast, ensuredBest, used)
                    return
                }

                self.currentState = output.state
                self.currentSnapshots.append(output.snapshot)
                self.lastExecutedCheckpoint = output.currentCheckpoint
                self.currentBestCheckpoint = output.bestCheckpoint
                self.currentComputeUsed += output.epochCost

                if output.shouldStop {
                    self.isRunning = false
                    self.isPaused = false
                    self.trainingTask = nil
                    let ensuredLast = PredictionEngine.ensureFreshDecisionBoundary(for: output.currentCheckpoint)
                    let ensuredBest = PredictionEngine.ensureFreshDecisionBoundary(for: output.bestCheckpoint)
                    let used = self.currentComputeUsed
                    ctx.onFinished(runID, output.state.stopReason ?? .completedAllEpochs, ensuredLast, ensuredBest, used)
                    return
                }
            }
        }
    }
}
