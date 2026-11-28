import Foundation
import Observation

/// Central @Observable game state coordinating lifecycle phases, simulation runs,
/// resource management, Test Dataset isolation, dataset versioning, Challenge Mode
/// timer/events, and persistence (Section 15.2).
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
    public var lastExecutedCheckpoint: Checkpoint?
    public var restoredCheckpoint: Checkpoint?
    public var lastRunActualComputeUnitsUsed: Int = 0
    public var selectedEvaluationCheckpointKind: EvaluationCheckpointChoice = .restored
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
    public var isTimeExpired: Bool = false
    public var sessionExperiments: [ExperimentRecord] = []
    public var activeDiagnosisFindings: [DiagnosisFinding] = []
    public var playerDiagnosisGuess: DiagnosisCategory?
    public var diagnosisGuessSubmitted: Bool = false
    public var legacyReplayWarning: String?

    // MARK: - Evaluation / Test Isolation / Deployment / Defense
    public private(set) var testMetrics: EvaluationMetrics?
    public private(set) var officialTestSubmission: OfficialTestSubmission?
    public private(set) var exposedTestFingerprints: Set<String> = []
    public private(set) var isPracticeEvaluation: Bool = false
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
    private var checkpointDatasetSnapshots: [UUID: Dataset] = [:]

    public enum EvaluationCheckpointChoice: String, CaseIterable, Sendable {
        case restored = "採用中 (Restored)"
        case best = "最佳驗證 (Best)"
        case lastExecuted = "最後執行 (Last)"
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

    /// Active mission adjusted dynamically for Challenge Mode events (`Requirement Change`, `Distribution Shift`) (P2-13).
    public var effectiveMission: Mission {
        let hasReqChange = activeEvents.contains { $0.type == .requirementChange }
        let hasShiftEvent = activeEvents.contains { $0.type == .distributionShift }
        guard hasReqChange || hasShiftEvent else { return currentMission }

        let reqEvt = activeEvents.first { $0.type == .requirementChange }
        let minRecallTarget = reqEvt?.numericParameter ?? 0.78
        let updatedRecall = hasReqChange ? max(currentMission.targetTestRecall ?? 0.0, minRecallTarget) : currentMission.targetTestRecall
        let updatedF1 = hasReqChange ? max(currentMission.targetTestF1 ?? 0.0, 0.76) : currentMission.targetTestF1

        return Mission(
            id: currentMission.id,
            chapterNumber: currentMission.chapterNumber,
            title: currentMission.title,
            subtitle: currentMission.subtitle,
            mode: currentMission.mode,
            briefingStory: currentMission.briefingStory,
            learningObjectives: currentMission.learningObjectives,
            datasetType: currentMission.datasetType,
            baseRule: currentMission.baseRule,
            initialSampleCount: currentMission.initialSampleCount,
            labelNoiseRatio: currentMission.labelNoiseRatio,
            duplicateRatio: currentMission.duplicateRatio,
            missingRatio: currentMission.missingRatio,
            initialSplitRatio: currentMission.initialSplitRatio,
            preSplit: currentMission.preSplit,
            allowedModels: currentMission.allowedModels,
            defaultConfiguration: currentMission.defaultConfiguration,
            isModelLocked: currentMission.isModelLocked,
            isHyperparamLocked: currentMission.isHyperparamLocked,
            unlockedHyperparams: currentMission.unlockedHyperparams,
            initialCredits: currentMission.initialCredits,
            initialComputeUnits: currentMission.initialComputeUnits,
            isUnlimitedResources: currentMission.isUnlimitedResources,
            timeLimitSeconds: currentMission.timeLimitSeconds,
            minExperimentsRequired: currentMission.minExperimentsRequired,
            minDistinctModelsRequired: currentMission.minDistinctModelsRequired,
            targetValidationAccuracy: currentMission.targetValidationAccuracy,
            targetTestAccuracy: currentMission.targetTestAccuracy,
            targetTestRecall: updatedRecall,
            targetTestPrecision: currentMission.targetTestPrecision,
            targetTestF1: updatedF1,
            requiresOverfittingImprovement: currentMission.requiresOverfittingImprovement,
            requiresLeakageFree: currentMission.requiresLeakageFree,
            requiresBaselineInspection: currentMission.requiresBaselineInspection,
            supportsDistributionShift: currentMission.supportsDistributionShift || hasShiftEvent,
            isImbalancedScoring: currentMission.isImbalancedScoring,
            fixedScenarioSeed: currentMission.fixedScenarioSeed
        )
    }

    public var hasTriggeredDistributionShiftEvent: Bool {
        activeEvents.contains { $0.type == .distributionShift }
    }

    public var hasTriggeredRequirementChangeEvent: Bool {
        activeEvents.contains { $0.type == .requirementChange }
    }

    public var activeEvaluationCheckpoint: Checkpoint? {
        switch selectedEvaluationCheckpointKind {
        case .restored:
            return restoredCheckpoint ?? bestCheckpoint ?? currentCheckpoint
        case .best:
            return bestCheckpoint ?? restoredCheckpoint ?? currentCheckpoint
        case .lastExecuted:
            return lastExecutedCheckpoint ?? currentCheckpoint ?? bestCheckpoint
        }
    }

    /// True if the active checkpoint was trained on an older/different dataset version than `currentDataset` (P1-10).
    public var isActiveCheckpointStaleForCurrentDataset: Bool {
        guard let cp = activeEvaluationCheckpoint else { return false }
        return cp.datasetID != currentDataset.id || cp.datasetVersion != currentDataset.version
    }

    /// Returns the exact dataset snapshot matching `checkpoint` so Decision Boundary & scatter points never mix versions (P1-10).
    public func datasetMatched(to checkpoint: Checkpoint?) -> Dataset {
        guard let checkpoint else { return currentDataset }
        if let snap = checkpointDatasetSnapshots[checkpoint.id],
           snap.id == checkpoint.datasetID,
           snap.version == checkpoint.datasetVersion {
            return snap
        }
        return currentDataset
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

    /// Strict Test Dataset Isolation lock (P0-1): locked once an official submission exists OR in post-test phases.
    public var isModelLockedAfterOfficialSubmission: Bool {
        officialTestSubmission != nil
    }

    public var isThresholdLockedToValidationOnly: Bool {
        isModelLockedAfterOfficialSubmission
            || currentPhase == .finalTesting
            || currentPhase == .deployment
            || currentPhase == .researchDefense
            || currentPhase == .result
    }

    public var canPerformDataOperations: Bool {
        !isTimeExpired && !isModelLockedAfterOfficialSubmission
    }

    public var canStartTraining: Bool {
        !isTimeExpired && !isModelLockedAfterOfficialSubmission && datasetHealth.isValidForTraining
    }

    public var requirementChecks: [MissionRequirementCheck] {
        let totalDefense = defenseQuestions.isEmpty ? nil : defenseQuestions.count
        let correctDefense = defenseQuestions.isEmpty ? nil : defenseQuestions.filter { defenseAnswers[$0.id] == $0.correctIndex }.count
        return MissionEngine.evaluateRequirements(
            mission: effectiveMission,
            experiments: sessionExperiments,
            dataset: currentDataset,
            healthReport: datasetHealth,
            bestCheckpoint: bestCheckpoint,
            testMetrics: testMetrics,
            hasInspectedBaseline: hasInspectedBaseline,
            hasEvaluatedShift: deploymentMetrics != nil,
            hasDistributionShiftEventTriggered: hasTriggeredDistributionShiftEvent,
            defenseCorrectCount: correctDefense,
            defenseTotalCount: totalDefense,
            isOfficialTestResult: !isPracticeEvaluation
        )
    }

    // MARK: - Story Mode Sequential Progression (P2-15)

    public func isMissionUnlocked(_ mission: Mission) -> Bool {
        guard mission.mode == .story, mission.chapterNumber > 0 else { return true }
        guard let previous = missions.first(where: { $0.mode == .story && $0.chapterNumber == mission.chapterNumber - 1 }) else {
            return true
        }
        return missionProgress[previous.id]?.isCompleted ?? false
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

    // MARK: - Session Lifecycle: New Game & Replay (Section 3.3, P0-1, P0-4, P2-15)

    @discardableResult
    public func startNewGame(
        mission: Mission,
        customSessionSeed: UInt64? = nil,
        bypassStoryLock: Bool = false
    ) -> Bool {
        if !bypassStoryLock && !isMissionUnlocked(mission) {
            SoundManager.shared.play(.warning)
            statusMessage = "此關卡尚未解鎖，請先通過 Chapter \(mission.chapterNumber - 1)。"
            return false
        }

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
        self.lastExecutedCheckpoint = nil
        self.restoredCheckpoint = nil
        self.lastRunActualComputeUnitsUsed = 0
        self.selectedEvaluationCheckpointKind = .restored
        self.trainingState = nil
        self.currentRunID = nil
        self.isTrainingPaused = false
        self.isTrainingActive = false
        self.isTimeExpired = false
        self.sessionExperiments = []
        self.activeDiagnosisFindings = []
        self.playerDiagnosisGuess = nil
        self.diagnosisGuessSubmitted = false
        self.legacyReplayWarning = nil

        self.testMetrics = nil
        self.officialTestSubmission = nil
        self.exposedTestFingerprints = []
        self.isPracticeEvaluation = false
        self.checkpointDatasetSnapshots = [:]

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
        return true
    }

    /// Replay Same Experiment (Section 3.3 & P0-1):
    /// Cancels active tasks, preserves Dataset & Random Seeds, resets training runtime state.
    /// If Test Set has already been exposed, further evaluations are marked as Non-Official Practice
    /// until the player generates a fresh independent Test Set.
    public func replaySameExperiment(goTo phase: GamePhase = .configuration) {
        trainingController.cancel()
        isTrainingActive = false
        isTrainingPaused = false
        currentRunID = nil

        trainingSnapshots = []
        currentCheckpoint = nil
        bestCheckpoint = nil
        lastExecutedCheckpoint = nil
        restoredCheckpoint = nil
        lastRunActualComputeUnitsUsed = 0
        trainingState = nil
        activeDiagnosisFindings = []
        playerDiagnosisGuess = nil
        diagnosisGuessSubmitted = false
        testMetrics = nil
        officialTestSubmission = nil
        deploymentSamples = []
        deploymentMetrics = nil
        finalScore = nil
        defenseQuestions = []
        defenseAnswers = [:]
        trainingReport = nil
        selectedEvaluationCheckpointKind = .restored

        if exposedTestFingerprints.contains(currentDataset.testPartitionFingerprint) {
            isPracticeEvaluation = true
            statusMessage = "已重設訓練狀態並保留相同資料與 Seed。因原測試集已於先前曝光，若要進行正式評分請於評估後使用「生成新獨立測試集」。"
        } else {
            statusMessage = "已重設訓練狀態並保留相同資料集與隨機種子，可進行控制變因對照實驗。"
        }

        prepareEpoch0Preview()
        currentPhase = phase
    }

    /// Generates a brand-new unseen Test Set (P0-1), resetting official lock and requiring retraining on the new version.
    public func prepareFreshIndependentTestSetForNewOfficialAttempt() {
        guard !isTimeExpired else {
            statusMessage = "挑戰時間已結束，無法再生成新測試資料集。"
            return
        }
        trainingController.cancel()
        isTrainingActive = false
        isTrainingPaused = false
        currentRunID = nil

        currentDataset = DatasetEngine.generateFreshIndependentTestSplit(
            for: currentDataset,
            seed: seedBundle.datasetSeed
        )
        officialTestSubmission = nil
        isPracticeEvaluation = false
        testMetrics = nil
        deploymentSamples = []
        deploymentMetrics = nil
        finalScore = nil
        trainingSnapshots = []
        currentCheckpoint = nil
        bestCheckpoint = nil
        lastExecutedCheckpoint = nil
        restoredCheckpoint = nil
        lastRunActualComputeUnitsUsed = 0
        trainingState = nil
        statusMessage = "已生成全新獨立 Test Dataset（資料集版本 v\(currentDataset.version)），請重新訓練後進行正式提交。"
        prepareEpoch0Preview()
        currentPhase = .configuration
    }

    /// Loads an archived experiment for Replay (P0-4).
    /// Restores full `datasetSnapshot` + seeds + configuration when available,
    /// or loads legacy compatibility mode with explicit warning when snapshot is missing.
    public func replayFromHistory(_ record: ExperimentRecord) {
        guard let mission = missions.first(where: { $0.id == record.missionID }) else { return }
        _ = startNewGame(mission: mission, customSessionSeed: record.sessionSeed, bypassStoryLock: true)
        self.seedBundle = SeedBundle(
            sessionSeed: record.sessionSeed,
            datasetSeed: record.datasetSeed,
            modelInitSeed: record.modelInitSeed,
            trainingNoiseSeed: record.trainingNoiseSeed,
            eventSeed: record.eventSeed == 0 ? self.seedBundle.eventSeed : record.eventSeed
        )

        if let snapshot = record.datasetSnapshot {
            self.currentDataset = snapshot
            self.legacyReplayWarning = record.replayCompatibilityWarning
            self.statusMessage = record.replayCompatibilityWarning ?? "已完整還原實驗 #\(record.experimentNumber) 之 Dataset Snapshot (v\(snapshot.version))、種子與設定。"
        } else {
            self.currentDataset = DatasetEngine.generateDataset(mission: mission, seed: record.datasetSeed)
            let warn = record.replayCompatibilityWarning ?? "舊版歷史紀錄缺少完整 Dataset Snapshot，無法完整重現原始資料處理狀態。"
            self.legacyReplayWarning = warn
            self.statusMessage = warn
        }

        self.modelConfiguration = record.configuration
        prepareEpoch0Preview()
        self.currentPhase = .configuration
    }

    public func handleAppEnteredBackground() {
        if isTrainingActive && !isTrainingPaused {
            pauseTraining()
        }
        SoundManager.shared.stopBGM()
    }

    public func handleAppBecameActive() {
        if isInGameFlow {
            SoundManager.shared.startBGM()
        }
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
        if (phase == .training || phase == .dataPreparation) && currentMission.timeLimitSeconds != nil && challengeTimerTask == nil && !isTimeExpired {
            startChallengeTimerIfNeeded()
        }
        currentPhase = phase
    }

    public func beginMissionFromBriefing() {
        if currentMission.timeLimitSeconds != nil && !isTimeExpired {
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
        guard currentMission.mode == .sandbox, canPerformDataOperations else { return }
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
        SoundManager.shared.play(.dataDone)
        statusMessage = "已重新生成 Sandbox 資料集（\(count) 筆，v\(currentDataset.version)）。"
    }

    // MARK: - Data Preparation Actions (Section 4.4, 10.2, P1-9, P1-10)

    private func ensureDataMutationAllowed() -> Bool {
        if isTimeExpired {
            SoundManager.shared.play(.warning)
            statusMessage = "挑戰時間已結束，禁止再修改資料集（可提交現有有效 Checkpoint）。"
            return false
        }
        if isModelLockedAfterOfficialSubmission {
            SoundManager.shared.play(.warning)
            statusMessage = "本次正式測試已鎖定提交狀態，請先生成新獨立測試集或開新局。"
            return false
        }
        return true
    }

    @discardableResult
    public func collectData(highQuality: Bool) -> Bool {
        guard ensureDataMutationAllowed() else { return false }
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
        statusMessage = "已成功蒐集 50 筆\(highQuality ? "高品質" : "一般")資料（資料集版本 v\(currentDataset.version)）。"
        return true
    }

    @discardableResult
    public func reviewLabelsBatch() -> Bool {
        guard ensureDataMutationAllowed() else { return false }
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
        guard ensureDataMutationAllowed() else { return false }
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
        guard ensureDataMutationAllowed() else { return false }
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
        statusMessage = "已移除 \(res.removedCount) 筆重複來源樣本（v\(currentDataset.version)）。"
        return true
    }

    @discardableResult
    public func handleMissingValues(strategy: MissingValueStrategy) -> Bool {
        guard ensureDataMutationAllowed() else { return false }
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
        statusMessage = "已處理 \(res.handledCount) 筆缺失資料（\(strategy.displayName)，v\(currentDataset.version)）。"
        return true
    }

    @discardableResult
    public func balanceTrainingClasses() -> Bool {
        guard ensureDataMutationAllowed() else { return false }
        let cost = DataOperationKind.balanceClasses20.creditCost
        guard resourceManager.spendCredits(cost) else {
            SoundManager.shared.play(.warning)
            statusMessage = "Research Credits 不足（需要 \(cost)）。"
            return false
        }
        researchCredits = resourceManager.researchCredits
        currentDataset = DatasetEngine.balanceClasses(dataset: currentDataset, supplementCount: 20, seed: seedBundle.datasetSeed)
        SoundManager.shared.play(.dataDone)
        statusMessage = "已於 Training Set 補充 20 筆少數類別樣本（避免洩漏，v\(currentDataset.version)）。"
        return true
    }

    @discardableResult
    public func splitDataset(ratio: SplitRatio, stratified: Bool, groupAware: Bool) -> Bool {
        guard ensureDataMutationAllowed() else { return false }
        currentDataset = DatasetEngine.splitDataset(
            currentDataset,
            ratio: ratio,
            stratified: stratified,
            groupAware: groupAware,
            seed: seedBundle.datasetSeed &+ 37
        )
        SoundManager.shared.play(.dataDone)
        statusMessage = "已完成 \(ratio.displayName) 資料分割（資料集版本 v\(currentDataset.version)）。"
        if bestCheckpoint == nil || bestCheckpoint?.epoch == 0 {
            prepareEpoch0Preview()
        }
        return true
    }

    public func inspectAllNegativeBaseline() {
        let valPool = currentDataset.effectiveValidationSamples
        allNegativeBaselineMetrics = EvaluationEngine.allNegativeBaseline(samples: valPool, useObservedLabel: false)
        hasInspectedBaseline = true
        SoundManager.shared.play(.dataDone)
    }

    // MARK: - Model & Hyperparameter Configuration

    public func selectModel(_ modelType: ModelType) {
        guard !isModelLockedAfterOfficialSubmission else {
            violatedTestIsolation = true
            statusMessage = "正式測試後已鎖定提交之模型。"
            return
        }
        guard currentMission.allowedModels.contains(modelType) || currentMission.mode == .sandbox else { return }
        modelConfiguration.modelType = modelType
        if currentMission.id == "ch2" || currentMission.id == "ch0" {
            modelConfiguration.learningRate = modelType.baseLearningRate
        }
        SoundManager.shared.triggerSelectionHaptic()
    }

    // MARK: - Training Lifecycle (Section 3.2, 15.3, P1-7, P1-8, P1-9)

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
        lastExecutedCheckpoint = initOut.epoch0Checkpoint
        restoredCheckpoint = initOut.epoch0Checkpoint
        checkpointDatasetSnapshots[initOut.epoch0Checkpoint.id] = currentDataset
    }

    @discardableResult
    public func startTraining() -> Bool {
        if isTimeExpired {
            SoundManager.shared.play(.warning)
            statusMessage = "挑戰時間已結束，禁止啟動新的訓練（可使用已有有效 Checkpoint 提交）。"
            return false
        }
        if isModelLockedAfterOfficialSubmission {
            SoundManager.shared.play(.warning)
            statusMessage = "正式測試後模型已鎖定，請生成新獨立測試集後再訓練。"
            return false
        }
        guard datasetHealth.isValidForTraining else {
            SoundManager.shared.play(.warning)
            statusMessage = "資料集尚未準備完成或缺少類別，無法開始訓練。"
            return false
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
        lastRunActualComputeUnitsUsed = 0
        selectedEvaluationCheckpointKind = .restored
        currentPhase = .training
        isTrainingActive = true
        isTrainingPaused = false
        statusMessage = nil

        let varyRefLR = currentMission.id != "ch0"
        let trainingDatasetSnapshot = currentDataset
        SoundManager.shared.play(.trainStart)

        trainingController.start(
            dataset: trainingDatasetSnapshot,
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
                self.lastExecutedCheckpoint = cp0
                self.restoredCheckpoint = cp0
                self.checkpointDatasetSnapshots[cp0.id] = trainingDatasetSnapshot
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
                self.lastExecutedCheckpoint = stepOutput.currentCheckpoint
                self.bestCheckpoint = stepOutput.bestCheckpoint
                self.lastRunActualComputeUnitsUsed = stepOutput.snapshot.computeUnitsUsed
                self.checkpointDatasetSnapshots[stepOutput.currentCheckpoint.id] = trainingDatasetSnapshot
                self.checkpointDatasetSnapshots[stepOutput.bestCheckpoint.id] = trainingDatasetSnapshot

                if stepOutput.didUpdateBestCheckpoint {
                    SoundManager.shared.play(.checkpoint)
                }
                if stepOutput.snapshot.isUnstable {
                    SoundManager.shared.play(.warning)
                }
                return true
            },
            onFinished: { [weak self] runID, reason, ensuredLast, ensuredBest, actualUsed in
                guard let self, self.currentRunID == runID else { return }
                self.handleTrainingFinished(
                    reason: reason,
                    ensuredLastCheckpoint: ensuredLast,
                    ensuredBestCheckpoint: ensuredBest,
                    actualComputeUsed: actualUsed,
                    trainedDataset: trainingDatasetSnapshot
                )
            }
        )
        return true
    }

    public func pauseTraining() {
        guard isTrainingActive, !isTrainingPaused else { return }
        trainingController.pause()
        isTrainingPaused = true
        currentPhase = .paused
        SoundManager.shared.play(.trainStop)
    }

    public func resumeTraining() {
        guard isTrainingActive, isTrainingPaused, !isTimeExpired else { return }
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

    private func handleTrainingFinished(
        reason: TrainingStopReason,
        ensuredLastCheckpoint: Checkpoint?,
        ensuredBestCheckpoint: Checkpoint?,
        actualComputeUsed: Int,
        trainedDataset: Dataset
    ) {
        isTrainingActive = false
        isTrainingPaused = false

        var finalState = trainingState ?? TrainingSimulationEngine.initializeTraining(
            dataset: trainedDataset,
            configuration: modelConfiguration,
            seeds: seedBundle,
            varyRefLR: currentMission.id != "ch0"
        ).state
        finalState.stopReason = reason
        trainingState = finalState

        let resolvedLast = (ensuredLastCheckpoint ?? lastExecutedCheckpoint ?? currentCheckpoint)
            .map { PredictionEngine.ensureFreshDecisionBoundary(for: $0) }
        let resolvedBest = (ensuredBestCheckpoint ?? bestCheckpoint ?? resolvedLast)
            .map { PredictionEngine.ensureFreshDecisionBoundary(for: $0) }
        let resolvedRestored = (reason == .earlyStopped) ? resolvedBest : resolvedLast

        lastExecutedCheckpoint = resolvedLast
        bestCheckpoint = resolvedBest
        restoredCheckpoint = resolvedRestored
        currentCheckpoint = resolvedRestored
        lastRunActualComputeUnitsUsed = actualComputeUsed

        if let resolvedLast { checkpointDatasetSnapshots[resolvedLast.id] = trainedDataset }
        if let resolvedBest { checkpointDatasetSnapshots[resolvedBest.id] = trainedDataset }
        if let resolvedRestored { checkpointDatasetSnapshots[resolvedRestored.id] = trainedDataset }
        selectedEvaluationCheckpointKind = .restored

        if let bestCP = resolvedBest, let lastCP = resolvedLast, let restoredCP = resolvedRestored {
            let trainedHealth = DatasetEngine.evaluateHealth(trainedDataset)
            let findings = DiagnosisEngine.analyze(
                snapshots: trainingSnapshots,
                finalState: finalState,
                bestCheckpoint: bestCP,
                finalCheckpoint: lastCP,
                dataset: trainedDataset,
                healthReport: trainedHealth,
                configuration: modelConfiguration
            )
            activeDiagnosisFindings = findings

            let record = ExperimentRecord(
                experimentNumber: sessionExperiments.count + 1,
                missionID: currentMission.id,
                engineVersion: EngineConstants.engineVersion,
                sessionSeed: seedBundle.sessionSeed,
                datasetSeed: seedBundle.datasetSeed,
                modelInitSeed: seedBundle.modelInitSeed,
                trainingNoiseSeed: seedBundle.trainingNoiseSeed,
                eventSeed: seedBundle.eventSeed,
                datasetVersion: trainedDataset.version,
                datasetSnapshot: trainedDataset,
                configuration: modelConfiguration,
                datasetSummary: DatasetSummarySnapshot(from: trainedDataset, health: trainedHealth),
                snapshots: trainingSnapshots,
                bestCheckpoint: bestCP,
                finalCheckpoint: lastCP,
                restoredCheckpoint: restoredCP,
                stopReason: reason,
                computeUnitsUsed: actualComputeUsed,
                actualComputeUnitsUsed: actualComputeUsed,
                diagnosisFindings: findings
            )
            sessionExperiments.append(record)
            experimentRecords.insert(record, at: 0)
            persistence.saveExperiments(Array(experimentRecords.prefix(100)))
        }

        // Apply any Pending Events queued while training was active (Section 11.3)
        applyPendingEventsAfterTraining()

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

    // MARK: - Threshold Tuning (Section 8.4, P0-1, P1-6 — Syncs Train & Val without changing Loss or Compute)

    public func updateClassificationThreshold(_ newThreshold: Double) {
        guard !isThresholdLockedToValidationOnly else {
            violatedTestIsolation = true
            statusMessage = "警告：正式測試後已鎖定模型與 Threshold，不可再回頭調校！"
            return
        }

        let clamped = min(0.95, max(0.05, newThreshold))
        modelConfiguration.classificationThreshold = clamped

        func recomputeCheckpoint(_ cp: Checkpoint) -> Checkpoint {
            var updated = cp
            updated.threshold = clamped
            updated.validationMetrics = EvaluationEngine.recomputeWithThreshold(
                probabilities: cp.validationProbabilities,
                referenceLabels: cp.validationReferenceLabels,
                preservedLoss: cp.validationMetrics.loss,
                threshold: clamped
            )
            if !cp.trainingProbabilities.isEmpty {
                updated.trainingMetrics = EvaluationEngine.recomputeWithThreshold(
                    probabilities: cp.trainingProbabilities,
                    referenceLabels: cp.trainingReferenceLabels,
                    preservedLoss: cp.trainingMetrics.loss,
                    threshold: clamped
                )
            }
            return updated
        }

        if let best = bestCheckpoint { bestCheckpoint = recomputeCheckpoint(best) }
        if let last = lastExecutedCheckpoint { lastExecutedCheckpoint = recomputeCheckpoint(last) }
        if let rest = restoredCheckpoint { restoredCheckpoint = recomputeCheckpoint(rest) }
        if let curr = currentCheckpoint { currentCheckpoint = recomputeCheckpoint(curr) }

        if let best = bestCheckpoint, let last = lastExecutedCheckpoint, let rest = restoredCheckpoint, let lastIdx = sessionExperiments.indices.last {
            let state = trainingState ?? TrainingState(
                referenceLearningRate: modelConfiguration.modelType.baseLearningRate,
                relativeLearningRate: 1.0,
                instability: 0.0,
                initialPhase: 0.0
            )
            let matchedDataset = datasetMatched(to: rest)
            let matchedHealth = DatasetEngine.evaluateHealth(matchedDataset)
            activeDiagnosisFindings = DiagnosisEngine.analyze(
                snapshots: trainingSnapshots,
                finalState: state,
                bestCheckpoint: best,
                finalCheckpoint: last,
                dataset: matchedDataset,
                healthReport: matchedHealth,
                configuration: modelConfiguration
            )
            let prev = sessionExperiments[lastIdx]
            sessionExperiments[lastIdx] = ExperimentRecord(
                id: prev.id,
                experimentNumber: prev.experimentNumber,
                timestamp: prev.timestamp,
                missionID: prev.missionID,
                engineVersion: prev.engineVersion,
                sessionSeed: prev.sessionSeed,
                datasetSeed: prev.datasetSeed,
                modelInitSeed: prev.modelInitSeed,
                trainingNoiseSeed: prev.trainingNoiseSeed,
                eventSeed: prev.eventSeed,
                datasetVersion: prev.datasetVersion,
                datasetSnapshot: prev.datasetSnapshot,
                configuration: modelConfiguration,
                datasetSummary: prev.datasetSummary,
                snapshots: prev.snapshots,
                bestCheckpoint: best,
                finalCheckpoint: last,
                restoredCheckpoint: rest,
                stopReason: prev.stopReason,
                computeUnitsUsed: prev.actualComputeUnitsUsed,
                actualComputeUnitsUsed: prev.actualComputeUnitsUsed,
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

    // MARK: - Final Testing & Deployment (P0-1, P1-8, P1-10, P2-13)

    @discardableResult
    public func submitForFinalTesting() -> Bool {
        guard let rawCheckpoint = activeEvaluationCheckpoint else {
            SoundManager.shared.play(.warning)
            return false
        }
        let checkpoint = PredictionEngine.ensureFreshDecisionBoundary(for: rawCheckpoint)

        // Strict Dataset Version binding (P1-10):
        // Block stale checkpoints unless Challenge Timer expired and we evaluate against that checkpoint's exact snapshot.
        let evaluationDataset: Dataset
        if checkpoint.datasetID == currentDataset.id && checkpoint.datasetVersion == currentDataset.version {
            evaluationDataset = currentDataset
        } else if isTimeExpired, let snap = checkpointDatasetSnapshots[checkpoint.id] {
            evaluationDataset = snap
        } else {
            SoundManager.shared.play(.warning)
            statusMessage = "目前 Checkpoint 訓練於舊版資料集（v\(checkpoint.datasetVersion)），而現行資料集為 v\(currentDataset.version)。請重新訓練後再提交！"
            return false
        }

        let health = DatasetEngine.evaluateHealth(evaluationDataset)
        guard health.isValidForTraining else {
            SoundManager.shared.play(.warning)
            return false
        }

        let evalOut = EvaluationEngine.evaluate(
            samples: evaluationDataset.effectiveTestSamples,
            predictionState: checkpoint.predictionState,
            threshold: checkpoint.threshold,
            useObservedLabel: false
        )

        let fingerprint = evaluationDataset.testPartitionFingerprint
        let alreadyExposed = exposedTestFingerprints.contains(fingerprint) || officialTestSubmission != nil
        let isOfficial = !alreadyExposed

        if isOfficial {
            exposedTestFingerprints.insert(fingerprint)
            isPracticeEvaluation = false
        } else {
            isPracticeEvaluation = true
            statusMessage = "非正式練習評估：此 Test Dataset 已於先前測試曝光，結果不計入正式通關與排行榜。"
        }

        officialTestSubmission = OfficialTestSubmission(
            checkpointID: checkpoint.id,
            predictionState: checkpoint.predictionState,
            lockedThreshold: checkpoint.threshold,
            datasetID: evaluationDataset.id,
            datasetVersion: evaluationDataset.version,
            testFingerprint: fingerprint,
            testMetrics: evalOut.metrics,
            isOfficialEvaluation: isOfficial
        )
        testMetrics = evalOut.metrics
        currentPhase = .finalTesting
        SoundManager.shared.play(.checkpoint)
        return true
    }

    public func proceedToDeployment() {
        currentPhase = .deployment
        if hasTriggeredDistributionShiftEvent && deploymentMetrics == nil {
            simulateDeploymentDistributionShift()
        } else {
            SoundManager.shared.play(.missionClear)
        }
    }

    public func simulateDeploymentDistributionShift() {
        guard let checkpoint = activeEvaluationCheckpoint else { return }
        let matched = datasetMatched(to: checkpoint)
        let shifted = DatasetEngine.generateShiftedDeploymentSamples(
            baseRule: matched.baseRule,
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
        let matched = datasetMatched(to: activeEvaluationCheckpoint)
        defenseQuestions = MissionEngine.generateDefenseQuestions(
            mission: effectiveMission,
            experiments: sessionExperiments,
            dataset: matched,
            healthReport: DatasetEngine.evaluateHealth(matched),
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

        let chosenCP = activeEvaluationCheckpoint.map { PredictionEngine.ensureFreshDecisionBoundary(for: $0) }
        let matchedDataset = datasetMatched(to: chosenCP)
        let matchedHealth = DatasetEngine.evaluateHealth(matchedDataset)

        let resolvedTestMetrics: EvaluationMetrics
        if let locked = officialTestSubmission {
            resolvedTestMetrics = locked.testMetrics
        } else if let existing = testMetrics {
            resolvedTestMetrics = existing
        } else {
            let fallbackPred = chosenCP?.predictionState ?? PredictionState(
                isLinearTask: matchedDataset.isLinearTask,
                modelType: modelConfiguration.modelType,
                q: 0, m: 0, A: 0, bias: 0, initialPhase: 0,
                oscillation: 0, batchNoise: 0, epoch: 0,
                trainingNoiseSeed: seedBundle.trainingNoiseSeed,
                memoryPoints: []
            )
            let fp = matchedDataset.testPartitionFingerprint
            let alreadyExposed = exposedTestFingerprints.contains(fp)
            if alreadyExposed { isPracticeEvaluation = true }
            exposedTestFingerprints.insert(fp)
            resolvedTestMetrics = EvaluationEngine.evaluate(
                samples: matchedDataset.effectiveTestSamples,
                predictionState: fallbackPred,
                threshold: modelConfiguration.classificationThreshold,
                useObservedLabel: false
            ).metrics
        }
        self.testMetrics = resolvedTestMetrics

        let trainMetrics = chosenCP?.trainingMetrics ?? resolvedTestMetrics
        let correctCount = defenseQuestions.filter { defenseAnswers[$0.id] == $0.correctIndex }.count
        let totalDefense = defenseQuestions.count

        let checks = MissionEngine.evaluateRequirements(
            mission: effectiveMission,
            experiments: sessionExperiments,
            dataset: matchedDataset,
            healthReport: matchedHealth,
            bestCheckpoint: bestCheckpoint,
            testMetrics: resolvedTestMetrics,
            hasInspectedBaseline: hasInspectedBaseline,
            hasEvaluatedShift: deploymentMetrics != nil,
            hasDistributionShiftEventTriggered: hasTriggeredDistributionShiftEvent,
            defenseCorrectCount: totalDefense > 0 ? correctCount : nil,
            defenseTotalCount: totalDefense > 0 ? totalDefense : nil,
            isOfficialTestResult: !isPracticeEvaluation
        )

        let score = ScoringEngine.computeScore(
            mission: effectiveMission,
            testMetrics: resolvedTestMetrics,
            trainingMetrics: trainMetrics,
            dataset: matchedDataset,
            healthReport: matchedHealth,
            experiments: sessionExperiments,
            remainingComputeUnits: computeUnits,
            remainingCredits: researchCredits,
            remainingTimeSeconds: remainingTime,
            defenseCorrectCount: correctCount,
            defenseTotalCount: totalDefense,
            violatedTestIsolation: violatedTestIsolation,
            isOfficialEvaluation: !isPracticeEvaluation,
            requirementChecks: checks
        )
        self.finalScore = score

        self.trainingReport = MissionEngine.generateTrainingReport(
            mission: effectiveMission,
            dataset: matchedDataset,
            healthReport: matchedHealth,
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
        let totalComputeUsed = sessionExperiments.map(\.actualComputeUnitsUsed).reduce(0, +)

        let record = ScoreRecord(
            playerName: resolvedName,
            missionID: currentMission.id,
            missionTitle: currentMission.title,
            difficulty: gameSettings.difficulty,
            scenarioSeed: currentMission.fixedScenarioSeed ?? seedBundle.sessionSeed,
            engineVersion: EngineConstants.engineVersion,
            initialCredits: currentMission.initialCredits,
            initialComputeUnits: currentMission.initialComputeUnits,
            timeLimitSeconds: currentMission.timeLimitSeconds,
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

    // MARK: - Independent Challenge Timer & Random Events (Sections 10.4, 11.3, P1-9, P2-13)

    /// Deterministic handler called when Challenge Timer reaches zero (P1-9).
    public func handleChallengeTimeExpired() {
        remainingTime = 0
        isTimeExpired = true
        challengeTimerTask?.cancel()
        challengeTimerTask = nil

        if isTrainingActive {
            trainingController.stopForTimeExpired()
        }
        SoundManager.shared.play(.warning)
        statusMessage = "挑戰計時結束！已停止訓練並禁止修改資料，你仍可提交已完成的 Checkpoint。"
    }

    private func startChallengeTimerIfNeeded() {
        guard let limit = currentMission.timeLimitSeconds, limit > 0, !isTimeExpired else { return }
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
                    self.handleChallengeTimeExpired()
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
            statusMessage = "事件已套用：\(applied.title)（資料集更新為 v\(currentDataset.version)）"
        case .requirementChange:
            statusMessage = "突發事件生效：部署目標提高為 Recall ≥ 78%、F1 ≥ 76%！"
        case .distributionShift:
            statusMessage = "突發事件生效：部署階段將強制進行 Distribution Shift 監測評估！"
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
