import Foundation
import Observation

/// Central @Observable game state coordinating lifecycle phases, simulation runs,
/// resource management, Challenge Mode timer/events, and persistence (Section 15.2).
@MainActor
@Observable
public final class GameState {
    // MARK: - Persisted Global State
    public var missions: [Mission] = []
    public var missionProgress: [String: MissionProgress] = [:]
    public var unlockedAchievements: [Achievement] = []
    public var experimentRecords: [ExperimentRecord] = []
    public var leaderboardRecords: [ScoreRecord] = []
    public var gameSettings: GameSettings = GameSettings()

    // MARK: - Active Session State (Section 15.2)
    public var currentPhase: GamePhase = .home
    public var isInGameFlow: Bool = false
    public var currentMission: Mission
    public var currentDataset: Dataset
    public var modelConfiguration: ModelConfiguration
    public var trainingSnapshots: [EpochSnapshot] = []
    public var currentCheckpoint: Checkpoint?
    public var bestCheckpoint: Checkpoint?
    public var selectedEvaluationCheckpointKind: EvaluationCheckpointChoice = .best
    public var researchCredits: Int = 1000
    public var computeUnits: Int = 1000
    public var remainingTime: Int?
    public var finalScore: ScoreBreakdown?

    // MARK: - Simulation & Session Telemetry
    public var seedBundle: SeedBundle
    public var trainingState: TrainingState?
    public var currentRunID: UUID?
    public var isTrainingPaused: Bool = false
    public var isTrainingActive: Bool = false
    public var sessionExperiments: [ExperimentRecord] = []
    public var activeDiagnosisFindings: [DiagnosisFinding] = []
    public var playerDiagnosisGuess: DiagnosisCategory?
    public var diagnosisGuessSubmitted: Bool = false

    // MARK: - Evaluation / Deployment / Defense (Test strictly isolated until finalTesting)
    public private(set) var testMetrics: EvaluationMetrics?
    public var deploymentSamples: [DataSample] = []
    public var deploymentMetrics: EvaluationMetrics?
    public var defenseQuestions: [DefenseQuestion] = []
    public var defenseAnswers: [String: Int] = [:]
    public var trainingReport: NailongTrainingReport?

    // MARK: - Baseline, Events & Notices
    public var hasInspectedBaseline: Bool = false
    public var allNegativeBaselineMetrics: EvaluationMetrics?
    public var activeEvents: [GameEvent] = []
    public var pendingEvents: [GameEvent] = []
    public var latestEventBanner: GameEvent?
    public var statusMessage: String?
    public var violatedTestIsolation: Bool = false
    public var trainingSpeed: TrainingSpeed = .x1

    // MARK: - Dependencies & Background Tasks
    public let trainingController: TrainingController
    private let persistence: PersistenceManager
    private var resourceManager: ResourceManager
    private var challengeTimerTask: Task<Void, Never>?
    private var triggeredEventTypes: Set<RandomEventType> = []
    private var elapsedChallengeSeconds: Int = 0

    public enum EvaluationCheckpointChoice: String, CaseIterable, Sendable {
        case best = "最佳 Checkpoint (Best Val Loss)"
        case final = "最後 Checkpoint (Final Epoch)"
    }

    public init(persistence: PersistenceManager = .shared) {
        self.persistence = persistence
        self.trainingController = TrainingController()

        let loadedMissions = MissionEngine.loadMissions()
        self.missions = loadedMissions
        let defaultMission = loadedMissions.first ?? MissionEngine.fallbackMissions[0]
        self.currentMission = defaultMission
        self.modelConfiguration = defaultMission.defaultConfiguration

        let initialSeeds = RandomEngine.makeSeedBundle(sessionSeed: 10001, scenarioSeed: defaultMission.fixedScenarioSeed)
        self.seedBundle = initialSeeds
        self.currentDataset = DatasetEngine.generateDataset(mission: defaultMission, seed: initialSeeds.datasetSeed)
        self.resourceManager = ResourceManager(
            credits: defaultMission.initialCredits,
            computeUnits: defaultMission.initialComputeUnits,
            isUnlimitedMode: defaultMission.isUnlimitedResources
        )
        self.researchCredits = resourceManager.researchCredits
        self.computeUnits = resourceManager.computeUnits
        self.remainingTime = defaultMission.timeLimitSeconds

        self.missionProgress = persistence.loadMissionProgress()
        self.unlockedAchievements = persistence.loadAchievements()
        self.experimentRecords = persistence.loadExperiments()
        self.leaderboardRecords = persistence.loadScores()
    }

    // MARK: - Computed Helpers

    public var hasActiveBackgroundTasks: Bool {
        trainingController.hasActiveTask || challengeTimerTask != nil
    }

    public var datasetHealth: DatasetHealthReport {
        DatasetEngine.evaluateHealth(currentDataset)
    }

    public var activeEvaluationCheckpoint: Checkpoint? {
        switch selectedEvaluationCheckpointKind {
        case .best: return bestCheckpoint ?? currentCheckpoint
        case .final: return currentCheckpoint ?? bestCheckpoint
        }
    }

    public var currentNailongMood: NailongMood {
        let maskDiagnosis = (currentPhase == .diagnosis && !diagnosisGuessSubmitted)
        return DiagnosisEngine.inferNailongMood(
            phase: currentPhase,
            snapshots: trainingSnapshots,
            trainingState: trainingState,
            findings: activeDiagnosisFindings,
            maskDiagnosis: maskDiagnosis
        )
    }

    public var estimatedEpochCost: Int {
        TrainingSimulationEngine.epochComputeCost(
            modelType: modelConfiguration.modelType,
            trainingCount: max(1, currentDataset.effectiveTrainingSamples.count),
            batchSize: modelConfiguration.batchSize
        )
    }

    public var estimatedTotalComputeCost: Int {
        estimatedEpochCost * modelConfiguration.epochs
    }

    public var simulatedCreditsSpent: Int { resourceManager.simulatedCreditsSpent }
    public var simulatedComputeSpent: Int { resourceManager.simulatedComputeSpent }

    public var requirementChecks: [MissionRequirementCheck] {
        MissionEngine.evaluateRequirements(
            mission: currentMission,
            experiments: sessionExperiments,
            dataset: currentDataset,
            healthReport: datasetHealth,
            bestCheckpoint: bestCheckpoint,
            testMetrics: testMetrics,
            hasInspectedBaseline: hasInspectedBaseline,
            hasEvaluatedShift: deploymentMetrics != nil
        )
    }

    public var isThresholdLockedToValidationOnly: Bool {
        currentPhase == .finalTesting || currentPhase == .deployment || currentPhase == .researchDefense || currentPhase == .result
    }

    // MARK: - Settings Sync

    public func applySettings(_ settings: GameSettings) {
        self.gameSettings = settings
        self.trainingSpeed = settings.defaultTrainingSpeed
        SoundManager.shared.bgmVolume = settings.bgmVolume
        SoundManager.shared.sfxEnabled = settings.sfxEnabled
        SoundManager.shared.hapticsEnabled = settings.hapticsEnabled
        trainingController.updateSpeed(settings.defaultTrainingSpeed)
    }

    public func setTrainingSpeed(_ speed: TrainingSpeed) {
        trainingSpeed = speed
        trainingController.updateSpeed(speed)
    }

    // MARK: - Session Lifecycle: New Game & Replay (Section 3.3)

    /// Launches a brand-new mission session with fresh seed, fresh dataset, reset resources,
    /// while preserving persisted history and unlocked achievements.
    public func startNewGame(mission: Mission, customSessionSeed: UInt64? = nil) {
        stopAllTasks()

        let sessionSeed = customSessionSeed ?? UInt64.random(in: 1...UInt64.max)
        let scenarioSeed = (mission.mode == .challenge) ? mission.fixedScenarioSeed : nil
        let bundle = RandomEngine.makeSeedBundle(sessionSeed: sessionSeed, scenarioSeed: scenarioSeed)

        self.currentMission = mission
        self.seedBundle = bundle
        self.currentDataset = DatasetEngine.generateDataset(mission: mission, seed: bundle.datasetSeed)
        self.modelConfiguration = mission.defaultConfiguration
        self.resourceManager = ResourceManager(
            credits: mission.initialCredits,
            computeUnits: mission.initialComputeUnits,
            isUnlimitedMode: mission.isUnlimitedResources
        )
        self.researchCredits = resourceManager.researchCredits
        self.computeUnits = resourceManager.computeUnits
        self.remainingTime = mission.timeLimitSeconds
        self.elapsedChallengeSeconds = 0

        self.trainingSnapshots = []
        self.currentCheckpoint = nil
        self.bestCheckpoint = nil
        self.trainingState = nil
        self.currentRunID = nil
        self.isTrainingPaused = false
        self.isTrainingActive = false
        self.sessionExperiments = []
        self.activeDiagnosisFindings = []
        self.playerDiagnosisGuess = nil
        self.diagnosisGuessSubmitted = false
        self.testMetrics = nil
        self.deploymentSamples = []
        self.deploymentMetrics = nil
        self.defenseQuestions = []
        self.defenseAnswers = [:]
        self.trainingReport = nil
        self.finalScore = nil
        self.hasInspectedBaseline = false
        self.allNegativeBaselineMetrics = nil
        self.activeEvents = []
        self.pendingEvents = []
        self.latestEventBanner = nil
        self.triggeredEventTypes = []
        self.violatedTestIsolation = false
        self.statusMessage = nil

        prepareEpoch0Preview()
        self.currentPhase = .briefing
        self.isInGameFlow = true

        SoundManager.shared.startBGM()
    }

    /// Replay Same Experiment (Section 3.3):
    /// Cancels old tasks, preserves Dataset & Random Seeds, resets training runtime & test state
    /// so players can run controlled-variable comparisons with identical or modified hyperparameters.
    public func replaySameExperiment(goTo phase: GamePhase = .configuration) {
        trainingController.cancel()
        isTrainingActive = false
        isTrainingPaused = false
        currentRunID = nil

        trainingSnapshots = []
        currentCheckpoint = nil
        bestCheckpoint = nil
        trainingState = nil
        activeDiagnosisFindings = []
        playerDiagnosisGuess = nil
        diagnosisGuessSubmitted = false
        testMetrics = nil
        deploymentSamples = []
        deploymentMetrics = nil
        finalScore = nil
        defenseQuestions = []
        defenseAnswers = [:]
        trainingReport = nil
        selectedEvaluationCheckpointKind = .best
        statusMessage = "已重設訓練狀態並保留相同資料集與隨機種子，可進行控制變因對照實驗。"

        prepareEpoch0Preview()
        currentPhase = phase
    }

    /// Loads an archived experiment's dataset seed / configuration to replay it.
    public func replayFromHistory(_ record: ExperimentRecord) {
        guard let mission = missions.first(where: { $0.id == record.missionID }) else { return }
        startNewGame(mission: mission, customSessionSeed: record.datasetSeed)
        self.seedBundle = SeedBundle(
            sessionSeed: record.datasetSeed,
            datasetSeed: record.datasetSeed,
            modelInitSeed: record.modelInitSeed,
            trainingNoiseSeed: record.trainingNoiseSeed,
            eventSeed: self.seedBundle.eventSeed
        )
        self.currentDataset = DatasetEngine.generateDataset(mission: mission, seed: record.datasetSeed)
        self.modelConfiguration = record.configuration
        prepareEpoch0Preview()
        self.currentPhase = .configuration
    }

    public func exitGameFlow() {
        stopAllTasks()
        SoundManager.shared.stopBGM()
        isInGameFlow = false
        currentPhase = .home
    }

    public func stopAllTasks() {
        trainingController.cancel()
        challengeTimerTask?.cancel()
        challengeTimerTask = nil
        isTrainingActive = false
        isTrainingPaused = false
        currentRunID = nil
    }

    // MARK: - Navigation

    public func navigate(to phase: GamePhase) {
        if phase == .training && currentPhase == .briefing && currentMission.timeLimitSeconds != nil && challengeTimerTask == nil {
            startChallengeTimerIfNeeded()
        }
        if phase == .dataPreparation && currentMission.timeLimitSeconds != nil && challengeTimerTask == nil {
            startChallengeTimerIfNeeded()
        }
        currentPhase = phase
    }

    public func beginMissionFromBriefing() {
        if currentMission.timeLimitSeconds != nil {
            startChallengeTimerIfNeeded()
        }
        if currentMission.id == "ch0" {
            prepareEpoch0Preview()
            currentPhase = .training
        } else {
            currentPhase = .dataPreparation
        }
    }

    // MARK: - Sandbox Custom Dataset Regeneration

    public func regenerateSandboxDataset(
        type: DatasetType,
        baseRule: DatasetType,
        count: Int,
        noiseRatio: Double,
        duplicateRatio: Double,
        missingRatio: Double
    ) {
        guard currentMission.mode == .sandbox else { return }
        let newSeed = seedBundle.datasetSeed &+ 1
        seedBundle = SeedBundle(
            sessionSeed: seedBundle.sessionSeed,
            datasetSeed: newSeed,
            modelInitSeed: seedBundle.modelInitSeed,
            trainingNoiseSeed: seedBundle.trainingNoiseSeed,
            eventSeed: seedBundle.eventSeed
        )
        currentDataset = DatasetEngine.generateCustomDataset(
            type: type,
            baseRule: baseRule,
            count: count,
            noiseRatio: noiseRatio,
            duplicateRatio: duplicateRatio,
            missingRatio: missingRatio,
            splitRatio: currentDataset.splitRatio,
            preSplit: false,
            seed: newSeed
        )
        prepareEpoch0Preview()
        SoundManager.shared.play(.dataDone)
        statusMessage = "已重新生成 Sandbox 資料集（\(count) 筆）。"
    }

    // MARK: - Data Preparation Actions (Section 4.4 & 10.2)

    @discardableResult
    public func collectData(highQuality: Bool) -> Bool {
        let op: DataOperationKind = highQuality ? .collectHighQuality50 : .collectStandard50
        guard resourceManager.spendCredits(op.creditCost) else {
            SoundManager.shared.play(.warning)
            statusMessage = "Research Credits 不足（需要 \(op.creditCost)）。"
            return false
        }
        researchCredits = resourceManager.researchCredits
        currentDataset = DatasetEngine.collectMoreData(
            dataset: currentDataset,
            count: 50,
            highQuality: highQuality,
            seed: seedBundle.datasetSeed
        )
        SoundManager.shared.play(.dataDone)
        statusMessage = "已成功蒐集 50 筆\(highQuality ? "高品質" : "一般")資料。"
        return true
    }

    @discardableResult
    public func reviewLabelsBatch() -> Bool {
        let cost = DataOperationKind.reviewLabels20.creditCost
        guard resourceManager.spendCredits(cost) else {
            SoundManager.shared.play(.warning)
            statusMessage = "Research Credits 不足（需要 \(cost)）。"
            return false
        }
        researchCredits = resourceManager.researchCredits
        let res = DatasetEngine.reviewLabels(dataset: currentDataset, batchSize: 20, seed: seedBundle.datasetSeed)
        currentDataset = res.dataset
        SoundManager.shared.play(.dataDone)
        statusMessage = "已檢查最多 20 筆樣本，發現 \(res.flaggedCount) 筆可疑標註線索。"
        return true
    }

    @discardableResult
    public func relabelSample(sampleID: UUID, newLabel: Int) -> Bool {
        let cost = DataOperationKind.relabelOne.creditCost
        guard resourceManager.spendCredits(cost) else {
            SoundManager.shared.play(.warning)
            statusMessage = "Research Credits 不足（需要 \(cost)）。"
            return false
        }
        researchCredits = resourceManager.researchCredits
        currentDataset = DatasetEngine.relabelSample(dataset: currentDataset, sampleID: sampleID, newLabel: newLabel)
        SoundManager.shared.play(.dataDone)
        return true
    }

    @discardableResult
    public func removeDuplicates() -> Bool {
        let cost = DataOperationKind.removeDuplicates.creditCost
        guard resourceManager.spendCredits(cost) else {
            SoundManager.shared.play(.warning)
            statusMessage = "Research Credits 不足（需要 \(cost)）。"
            return false
        }
        researchCredits = resourceManager.researchCredits
        let res = DatasetEngine.removeDuplicates(dataset: currentDataset)
        currentDataset = res.dataset
        SoundManager.shared.play(.dataDone)
        statusMessage = "已移除 \(res.removedCount) 筆重複來源樣本。"
        return true
    }

    @discardableResult
    public func handleMissingValues(strategy: MissingValueStrategy) -> Bool {
        let cost = DataOperationKind.handleMissing.creditCost
        guard resourceManager.spendCredits(cost) else {
            SoundManager.shared.play(.warning)
            statusMessage = "Research Credits 不足（需要 \(cost)）。"
            return false
        }
        researchCredits = resourceManager.researchCredits
        let res = DatasetEngine.handleMissingValues(dataset: currentDataset, strategy: strategy)
        currentDataset = res.dataset
        SoundManager.shared.play(.dataDone)
        statusMessage = "已處理 \(res.handledCount) 筆缺失資料（\(strategy.displayName)）。"
        return true
    }

    @discardableResult
    public func balanceTrainingClasses() -> Bool {
        let cost = DataOperationKind.balanceClasses20.creditCost
        guard resourceManager.spendCredits(cost) else {
            SoundManager.shared.play(.warning)
            statusMessage = "Research Credits 不足（需要 \(cost)）。"
            return false
        }
        researchCredits = resourceManager.researchCredits
        currentDataset = DatasetEngine.balanceClasses(dataset: currentDataset, supplementCount: 20, seed: seedBundle.datasetSeed)
        SoundManager.shared.play(.dataDone)
        statusMessage = "已於 Training Set 補充 20 筆少數類別樣本（避免洩漏至驗證與測試集）。"
        return true
    }

    public func splitDataset(ratio: SplitRatio, stratified: Bool, groupAware: Bool) {
        currentDataset = DatasetEngine.splitDataset(
            currentDataset,
            ratio: ratio,
            stratified: stratified,
            groupAware: groupAware,
            seed: seedBundle.datasetSeed &+ 37
        )
        SoundManager.shared.play(.dataDone)
        statusMessage = "已完成 \(ratio.displayName) 資料分割。"
        prepareEpoch0Preview()
    }

    public func inspectAllNegativeBaseline() {
        let valPool = currentDataset.effectiveValidationSamples
        allNegativeBaselineMetrics = EvaluationEngine.allNegativeBaseline(samples: valPool, useObservedLabel: false)
        hasInspectedBaseline = true
        SoundManager.shared.play(.dataDone)
    }

    // MARK: - Model & Hyperparameter Configuration

    public func selectModel(_ modelType: ModelType) {
        guard currentMission.allowedModels.contains(modelType) || currentMission.mode == .sandbox else { return }
        modelConfiguration.modelType = modelType
        // Suggest model's base LR if player hasn't diverged or is on default
        if currentMission.id == "ch2" || currentMission.id == "ch0" {
            modelConfiguration.learningRate = modelType.baseLearningRate
        }
        SoundManager.shared.triggerSelectionHaptic()
    }

    // MARK: - Training Lifecycle (Section 3.2 & 15.3)

    /// Computes Epoch 0 untrained preview state without deducting compute units.
    public func prepareEpoch0Preview() {
        guard datasetHealth.isValidForTraining else { return }
        let initOut = TrainingSimulationEngine.initializeTraining(
            dataset: currentDataset,
            configuration: modelConfiguration,
            seeds: seedBundle,
            varyRefLR: currentMission.id != "ch0"
        )
        trainingState = initOut.state
        trainingSnapshots = [initOut.epoch0Snapshot]
        currentCheckpoint = initOut.epoch0Checkpoint
        bestCheckpoint = initOut.epoch0Checkpoint
    }

    public func startTraining() {
        guard datasetHealth.isValidForTraining else {
            SoundManager.shared.play(.warning)
            statusMessage = "資料集尚未準備完成或缺少類別，無法開始訓練。"
            return
        }
        if currentMission.timeLimitSeconds != nil && challengeTimerTask == nil {
            startChallengeTimerIfNeeded()
        }

        trainingController.cancel()
        trainingSnapshots = []
        activeDiagnosisFindings = []
        playerDiagnosisGuess = nil
        diagnosisGuessSubmitted = false
        testMetrics = nil
        finalScore = nil
        selectedEvaluationCheckpointKind = .best
        currentPhase = .training
        isTrainingActive = true
        isTrainingPaused = false
        statusMessage = nil

        let varyRefLR = currentMission.id != "ch0"
        SoundManager.shared.play(.trainStart)

        trainingController.start(
            dataset: currentDataset,
            configuration: modelConfiguration,
            seeds: seedBundle,
            varyRefLR: varyRefLR,
            speed: trainingSpeed,
            canSpendCompute: { [weak self] cost in
                guard let self else { return false }
                return self.resourceManager.canAffordCompute(cost)
            },
            onEpoch0: { [weak self] runID, state0, snap0, cp0 in
                guard let self else { return }
                self.currentRunID = runID
                self.trainingState = state0
                self.trainingSnapshots = [snap0]
                self.currentCheckpoint = cp0
                self.bestCheckpoint = cp0
            },
            onEpochStep: { [weak self] runID, stepOutput in
                guard let self, self.currentRunID == runID else { return false }
                guard self.resourceManager.spendCompute(stepOutput.epochCost) else {
                    return false
                }
                self.computeUnits = self.resourceManager.computeUnits
                self.trainingState = stepOutput.state
                self.trainingSnapshots.append(stepOutput.snapshot)
                self.currentCheckpoint = stepOutput.currentCheckpoint
                self.bestCheckpoint = stepOutput.bestCheckpoint

                if stepOutput.didUpdateBestCheckpoint {
                    SoundManager.shared.play(.checkpoint)
                }
                if stepOutput.snapshot.isUnstable {
                    SoundManager.shared.play(.warning)
                }
                return true
            },
            onFinished: { [weak self] runID, reason in
                guard let self, self.currentRunID == runID else { return }
                self.handleTrainingFinished(reason: reason)
            }
        )
    }

    public func pauseTraining() {
        guard isTrainingActive, !isTrainingPaused else { return }
        trainingController.pause()
        isTrainingPaused = true
        currentPhase = .paused
        SoundManager.shared.play(.trainStop)
    }

    public func resumeTraining() {
        guard isTrainingActive, isTrainingPaused else { return }
        isTrainingPaused = false
        currentPhase = .training
        trainingController.resume(speed: trainingSpeed)
        SoundManager.shared.play(.trainStart)
    }

    public func stopTrainingEarly() {
        guard isTrainingActive else { return }
        trainingController.stopEarlyAndEvaluate()
    }

    public func cancelTraining() {
        trainingController.cancel()
        isTrainingActive = false
        isTrainingPaused = false
        currentRunID = nil
        SoundManager.shared.play(.trainStop)
        currentPhase = .configuration
    }

    private func handleTrainingFinished(reason: TrainingStopReason) {
        isTrainingActive = false
        isTrainingPaused = false

        var finalState = trainingState ?? TrainingSimulationEngine.initializeTraining(
            dataset: currentDataset,
            configuration: modelConfiguration,
            seeds: seedBundle,
            varyRefLR: currentMission.id != "ch0"
        ).state
        finalState.stopReason = reason
        trainingState = finalState

        // If Early Stopping triggered, keep bestCheckpoint as the active restored model (Section 9.3)
        if reason == .earlyStopped, let best = bestCheckpoint {
            currentCheckpoint = best
            selectedEvaluationCheckpointKind = .best
        }

        let bestCP = bestCheckpoint ?? currentCheckpoint
        let finalCP = currentCheckpoint ?? bestCheckpoint
        if let bestCP, let finalCP {
            let findings = DiagnosisEngine.analyze(
                snapshots: trainingSnapshots,
                finalState: finalState,
                bestCheckpoint: bestCP,
                finalCheckpoint: finalCP,
                dataset: currentDataset,
                healthReport: datasetHealth,
                configuration: modelConfiguration
            )
            activeDiagnosisFindings = findings

            let record = ExperimentRecord(
                experimentNumber: sessionExperiments.count + 1,
                missionID: currentMission.id,
                datasetSeed: seedBundle.datasetSeed,
                modelInitSeed: seedBundle.modelInitSeed,
                trainingNoiseSeed: seedBundle.trainingNoiseSeed,
                configuration: modelConfiguration,
                datasetSummary: DatasetSummarySnapshot(from: currentDataset, health: datasetHealth),
                snapshots: trainingSnapshots,
                bestCheckpoint: bestCP,
                finalCheckpoint: finalCP,
                stopReason: reason,
                computeUnitsUsed: finalCP.computeUnitsUsed,
                diagnosisFindings: findings
            )
            sessionExperiments.append(record)
            experimentRecords.insert(record, at: 0)
            persistence.saveExperiments(Array(experimentRecords.prefix(100)))
        }

        // Apply any Pending Events queued while training was active (Section 11.3)
        applyPendingEventsAfterTraining()

        // State transitions per Section 3.2:
        // Unstable/Diverged or ComputeExhausted -> Diagnosis; Normal/EarlyStop -> Validation
        switch reason {
        case .unstableDiverged, .computeExhausted:
            SoundManager.shared.play(.warning)
            currentPhase = .diagnosis
        case .completedAllEpochs, .earlyStopped, .stoppedByUser:
            SoundManager.shared.play(.trainStop)
            currentPhase = .validation
        case .cancelledByUser:
            currentPhase = .configuration
        }
    }

    // MARK: - Threshold Tuning (Section 8.4 — Validation Only, Zero Loss / Compute Impact)

    public func updateClassificationThreshold(_ newThreshold: Double) {
        // Enforce Test Isolation: cannot tune threshold using Test Set
        guard !isThresholdLockedToValidationOnly else {
            violatedTestIsolation = true
            statusMessage = "警告：不可在 Test 評估後反覆調整 Threshold！"
            return
        }

        let clamped = min(0.95, max(0.05, newThreshold))
        modelConfiguration.classificationThreshold = clamped

        if var best = bestCheckpoint {
            best.threshold = clamped
            best.validationMetrics = EvaluationEngine.recomputeWithThreshold(
                probabilities: best.validationProbabilities,
                referenceLabels: best.validationReferenceLabels,
                preservedLoss: best.validationMetrics.loss,
                threshold: clamped
            )
            bestCheckpoint = best
        }

        if var current = currentCheckpoint {
            current.threshold = clamped
            current.validationMetrics = EvaluationEngine.recomputeWithThreshold(
                probabilities: current.validationProbabilities,
                referenceLabels: current.validationReferenceLabels,
                preservedLoss: current.validationMetrics.loss,
                threshold: clamped
            )
            currentCheckpoint = current
        }

        if let best = bestCheckpoint, let final = currentCheckpoint, let lastIdx = sessionExperiments.indices.last {
            // Recompute diagnosis after threshold adjustment (e.g. Chapter 5 Recall improvement)
            let state = trainingState ?? TrainingState(
                referenceLearningRate: modelConfiguration.modelType.baseLearningRate,
                relativeLearningRate: 1.0,
                instability: 0.0,
                initialPhase: 0.0
            )
            activeDiagnosisFindings = DiagnosisEngine.analyze(
                snapshots: trainingSnapshots,
                finalState: state,
                bestCheckpoint: best,
                finalCheckpoint: final,
                dataset: currentDataset,
                healthReport: datasetHealth,
                configuration: modelConfiguration
            )
            // Keep latest experiment threshold synced
            let prev = sessionExperiments[lastIdx]
            sessionExperiments[lastIdx] = ExperimentRecord(
                id: prev.id,
                experimentNumber: prev.experimentNumber,
                timestamp: prev.timestamp,
                missionID: prev.missionID,
                datasetSeed: prev.datasetSeed,
                modelInitSeed: prev.modelInitSeed,
                trainingNoiseSeed: prev.trainingNoiseSeed,
                configuration: modelConfiguration,
                datasetSummary: prev.datasetSummary,
                snapshots: prev.snapshots,
                bestCheckpoint: best,
                finalCheckpoint: final,
                stopReason: prev.stopReason,
                computeUnitsUsed: prev.computeUnitsUsed,
                diagnosisFindings: activeDiagnosisFindings,
                notes: prev.notes
            )
        }
    }

    // MARK: - Diagnosis Guess (Section 16)

    public func submitDiagnosisGuess(_ category: DiagnosisCategory) {
        playerDiagnosisGuess = category
        diagnosisGuessSubmitted = true
        SoundManager.shared.play(.dataDone)
    }

    // MARK: - Final Testing & Deployment (Sections 4.5, 12, 13)

    public func submitForFinalTesting() {
        guard let checkpoint = activeEvaluationCheckpoint, datasetHealth.isValidForTraining else {
            SoundManager.shared.play(.warning)
            return
        }

        let evalOut = EvaluationEngine.evaluate(
            samples: currentDataset.effectiveTestSamples,
            predictionState: checkpoint.predictionState,
            threshold: checkpoint.threshold,
            useObservedLabel: false
        )
        testMetrics = evalOut.metrics
        currentPhase = .finalTesting
        SoundManager.shared.play(.checkpoint)
    }

    public func proceedToDeployment() {
        currentPhase = .deployment
        SoundManager.shared.play(.missionClear)
    }

    public func simulateDeploymentDistributionShift() {
        guard let checkpoint = activeEvaluationCheckpoint else { return }
        let shifted = DatasetEngine.generateShiftedDeploymentSamples(
            baseRule: currentDataset.baseRule,
            count: 80,
            seed: seedBundle.datasetSeed
        )
        let evalOut = EvaluationEngine.evaluate(
            samples: shifted,
            predictionState: checkpoint.predictionState,
            threshold: checkpoint.threshold,
            useObservedLabel: false
        )
        deploymentSamples = shifted
        deploymentMetrics = evalOut.metrics
        SoundManager.shared.play(.warning)
    }

    // MARK: - Research Defense & Result (Sections 13 & 14)

    public func startResearchDefense() {
        defenseQuestions = MissionEngine.generateDefenseQuestions(
            mission: currentMission,
            experiments: sessionExperiments,
            dataset: currentDataset,
            healthReport: datasetHealth,
            testMetrics: testMetrics
        )
        defenseAnswers = [:]
        currentPhase = .researchDefense
    }

    public func selectDefenseAnswer(questionID: String, optionIndex: Int) {
        defenseAnswers[questionID] = optionIndex
        SoundManager.shared.triggerSelectionHaptic()
    }

    public func finalizeMissionResult() {
        challengeTimerTask?.cancel()
        challengeTimerTask = nil

        let chosenCP = activeEvaluationCheckpoint
        let resolvedTestMetrics = testMetrics ?? EvaluationEngine.evaluate(
            samples: currentDataset.effectiveTestSamples,
            predictionState: chosenCP?.predictionState ?? PredictionState(
                isLinearTask: currentDataset.isLinearTask,
                modelType: modelConfiguration.modelType,
                q: 0, m: 0, A: 0, bias: 0, initialPhase: 0,
                oscillation: 0, batchNoise: 0, epoch: 0,
                trainingNoiseSeed: seedBundle.trainingNoiseSeed,
                memoryPoints: []
            ),
            threshold: modelConfiguration.classificationThreshold,
            useObservedLabel: false
        ).metrics
        self.testMetrics = resolvedTestMetrics

        let trainMetrics = chosenCP?.trainingMetrics ?? resolvedTestMetrics
        let correctCount = defenseQuestions.filter { defenseAnswers[$0.id] == $0.correctIndex }.count
        let totalDefense = defenseQuestions.count

        let score = ScoringEngine.computeScore(
            mission: currentMission,
            testMetrics: resolvedTestMetrics,
            trainingMetrics: trainMetrics,
            dataset: currentDataset,
            healthReport: datasetHealth,
            experiments: sessionExperiments,
            remainingComputeUnits: computeUnits,
            remainingCredits: researchCredits,
            remainingTimeSeconds: remainingTime,
            defenseCorrectCount: correctCount,
            defenseTotalCount: totalDefense,
            violatedTestIsolation: violatedTestIsolation,
            requirementChecks: requirementChecks
        )
        self.finalScore = score

        self.trainingReport = MissionEngine.generateTrainingReport(
            mission: currentMission,
            dataset: currentDataset,
            healthReport: datasetHealth,
            experiments: sessionExperiments,
            testMetrics: resolvedTestMetrics,
            deploymentMetrics: deploymentMetrics,
            score: score
        )

        if score.isPassed {
            updateMissionProgressAndAchievements(score: score)
            SoundManager.shared.play(.missionClear)
        } else {
            SoundManager.shared.play(.missionFail)
        }

        currentPhase = .result
    }

    @discardableResult
    public func saveScoreToLeaderboard(playerName: String) -> Bool {
        guard let score = finalScore,
              score.isEligibleForLeaderboard,
              let test = testMetrics else {
            return false
        }
        let cleanName = playerName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = cleanName.isEmpty ? "Researcher" : cleanName
        let totalComputeUsed = sessionExperiments.map(\.computeUnitsUsed).reduce(0, +)

        let record = ScoreRecord(
            playerName: resolvedName,
            missionID: currentMission.id,
            missionTitle: currentMission.title,
            difficulty: gameSettings.difficulty,
            scenarioSeed: currentMission.fixedScenarioSeed ?? seedBundle.sessionSeed,
            engineVersion: EngineConstants.engineVersion,
            finalScore: score.finalScore,
            scoreBreakdown: score,
            testMetrics: test,
            computeUnitsUsed: totalComputeUsed,
            isValid: score.isValidResult
        )
        leaderboardRecords.append(record)
        persistence.saveScores(leaderboardRecords)
        return true
    }

    // MARK: - Progress & Achievements

    private func updateMissionProgressAndAchievements(score: ScoreBreakdown) {
        var prog = missionProgress[currentMission.id] ?? MissionProgress(missionID: currentMission.id)
        prog.isCompleted = true
        prog.bestScore = max(prog.bestScore, score.finalScore)
        prog.attemptsCount += 1
        prog.lastCompletedAt = Date()
        missionProgress[currentMission.id] = prog
        persistence.saveMissionProgress(missionProgress)

        let unlockMap: [String: String] = [
            "ch0": "ach_first_train",
            "ch1": "ach_clean_data",
            "ch2": "ach_xor_breaker",
            "ch4": "ach_overfit_tamer",
            "ch5": "ach_recall_guardian",
            "ch6": "ach_awakened",
            "challenge": "ach_challenger"
        ]
        if let achID = unlockMap[currentMission.id],
           let idx = unlockedAchievements.firstIndex(where: { $0.id == achID }),
           !unlockedAchievements[idx].isUnlocked {
            unlockedAchievements[idx].isUnlocked = true
            unlockedAchievements[idx].unlockedAt = Date()
            persistence.saveAchievements(unlockedAchievements)
        }
    }

    public func resetAllSavedData() {
        persistence.resetAllProgress()
        missionProgress = [:]
        unlockedAchievements = PersistenceManager.defaultAchievements
        experimentRecords = []
        leaderboardRecords = []
    }

    // MARK: - Independent Challenge Timer & Random Events (Sections 10.4 & 11.3)

    private func startChallengeTimerIfNeeded() {
        guard let limit = currentMission.timeLimitSeconds, limit > 0 else { return }
        challengeTimerTask?.cancel()
        if remainingTime == nil {
            remainingTime = limit
        }

        challengeTimerTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 1_000_000_000)
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                guard let currentRem = self.remainingTime, currentRem > 0 else {
                    self.challengeTimerTask = nil
                    return
                }
                self.remainingTime = currentRem - 1
                self.elapsedChallengeSeconds += 1

                if let event = RandomEngine.sampleChallengeEvent(
                    elapsedSeconds: self.elapsedChallengeSeconds,
                    eventSeed: self.seedBundle.eventSeed,
                    alreadyTriggeredTypes: self.triggeredEventTypes
                ) {
                    self.handleTriggeredEvent(event)
                }

                if self.remainingTime == 0 {
                    SoundManager.shared.play(.warning)
                    self.statusMessage = "挑戰計時結束！若仍持有有效 Checkpoint，仍可立即評估並提交最終測試。"
                    self.challengeTimerTask = nil
                    return
                }
            }
        }
    }

    private func handleTriggeredEvent(_ event: GameEvent) {
        triggeredEventTypes.insert(event.type)
        latestEventBanner = event
        SoundManager.shared.play(.warning)

        if event.modifiesDatasetOrTraining && isTrainingActive {
            // Section 11.3: Dataset modifications during active training wait in Pending Events
            pendingEvents.append(event)
            activeEvents.append(event)
            return
        }

        applyImmediateOrDatasetEvent(event)
    }

    private func applyImmediateOrDatasetEvent(_ event: GameEvent) {
        var applied = event
        applied.isApplied = true

        switch event.type {
        case .gpuBudgetCut:
            let cut = resourceManager.applyBudgetCut(fraction: event.numericParameter)
            computeUnits = resourceManager.computeUnits
            statusMessage = "突發事件：GPU 預算削減 \(cut) Compute Units！"
        case .labelError, .newDataset, .classImbalance:
            currentDataset = DatasetEngine.applyPendingEvent(applied, to: currentDataset, seed: seedBundle.datasetSeed)
            statusMessage = "事件已套用：\(applied.title)"
        case .requirementChange:
            statusMessage = applied.description
        case .distributionShift:
            statusMessage = applied.description
        case .dataQualityWarning:
            statusMessage = applied.description
        }
        activeEvents.append(applied)
    }

    private func applyPendingEventsAfterTraining() {
        guard !pendingEvents.isEmpty else { return }
        let queued = pendingEvents
        pendingEvents.removeAll()
        for evt in queued {
            applyImmediateOrDatasetEvent(evt)
        }
    }
}
