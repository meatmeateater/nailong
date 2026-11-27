import Foundation

/// Scoring and leaderboard eligibility engine following exact Section 13 formulas.
public enum ScoringEngine {

    public static func computeScore(
        mission: Mission,
        testMetrics: EvaluationMetrics,
        trainingMetrics: EvaluationMetrics,
        dataset: Dataset,
        healthReport: DatasetHealthReport,
        experiments: [ExperimentRecord],
        remainingComputeUnits: Int,
        remainingCredits: Int,
        remainingTimeSeconds: Int?,
        defenseCorrectCount: Int,
        defenseTotalCount: Int,
        violatedTestIsolation: Bool = false,
        requirementChecks: [MissionRequirementCheck]
    ) -> ScoreBreakdown {
        // 1. Performance P (Section 13.2)
        let p: Double
        if mission.isImbalancedScoring || mission.datasetType == .imbalanced {
            let rec = testMetrics.recall ?? 0.0
            let f1 = testMetrics.f1Score ?? 0.0
            let prec = testMetrics.precision ?? 0.0
            p = 100.0 * (0.5 * rec + 0.3 * f1 + 0.2 * prec)
        } else {
            p = 100.0 * (testMetrics.accuracy ?? 0.0)
        }

        // 2. Generalization G (Section 13.3): G = 100 * M_test * [1 - clamp(M_train - M_test, 0, 1)]
        let mTest: Double
        let mTrain: Double
        if mission.isImbalancedScoring || mission.datasetType == .imbalanced {
            mTest = testMetrics.f1Score ?? testMetrics.recall ?? 0.0
            mTrain = trainingMetrics.f1Score ?? trainingMetrics.recall ?? 0.0
        } else {
            mTest = testMetrics.accuracy ?? 0.0
            mTrain = trainingMetrics.accuracy ?? 0.0
        }
        let gapPenalty = min(1.0, max(0.0, mTrain - mTest))
        let g = 100.0 * mTest * (1.0 - gapPenalty)

        // 3. Resource Efficiency R (Section 13.4)
        let computeRatio = mission.initialComputeUnits > 0
            ? min(1.0, max(0.0, Double(remainingComputeUnits) / Double(mission.initialComputeUnits)))
            : 1.0
        let creditRatio = mission.initialCredits > 0
            ? min(1.0, max(0.0, Double(remainingCredits) / Double(mission.initialCredits)))
            : 1.0
        let timeRatio: Double
        if let limit = mission.timeLimitSeconds, limit > 0, let rem = remainingTimeSeconds {
            timeRatio = min(1.0, max(0.0, Double(rem) / Double(limit)))
        } else {
            timeRatio = 1.0
        }
        let rawR = 100.0 * (0.5 * computeRatio + 0.3 * creditRatio + 0.2 * timeRatio)

        // 4. Experiment Quality Q (Section 13.5): 40 Split + 30 Cleaning + 30 Controlled Experiments
        let splitScore: Double = (healthReport.isValidForTraining && !healthReport.leakage.hasSevereLeakage) ? 40.0 : (healthReport.isValidForTraining ? 15.0 : 0.0)

        let cleaningActions = dataset.relabeledCount + dataset.removedDuplicateCount + dataset.handledMissingCount + dataset.balancedClassCount
        let needsCleaning = mission.labelNoiseRatio > 0 || mission.duplicateRatio > 0 || mission.missingRatio > 0
        let cleaningScore: Double
        if !needsCleaning {
            cleaningScore = 30.0
        } else {
            let remainingPenalties = Double(healthReport.missingValueCount + healthReport.duplicateCount) * 2.0
            let creditBonus = min(30.0, Double(cleaningActions) * 3.0)
            cleaningScore = max(0.0, min(30.0, (healthReport.missingValueCount == 0 && healthReport.duplicateCount == 0 ? 20.0 : 8.0) + creditBonus * 0.4 - remainingPenalties))
        }

        let expScore: Double
        if experiments.count >= max(2, mission.minExperimentsRequired) {
            expScore = 30.0
        } else if experiments.count == 1 {
            expScore = mission.minExperimentsRequired <= 1 ? 30.0 : 15.0
        } else {
            expScore = 0.0
        }
        let q = min(100.0, splitScore + cleaningScore + expScore)

        // 5. Research Defense D (0–100)
        let d: Double = defenseTotalCount > 0
            ? 100.0 * (Double(defenseCorrectCount) / Double(defenseTotalCount))
            : 0.0

        // Validity & pass checks (Section 13.2, 13.4, 13.5)
        var invalidReasons: [String] = []
        if healthReport.leakage.hasSevereLeakage {
            invalidReasons.append("存在嚴重跨集合 Data Leakage（涉及 Test Set 或多組重複來源）")
        }
        if violatedTestIsolation {
            invalidReasons.append("違反 Test Dataset 隔離原則")
        }

        let isValidResult = invalidReasons.isEmpty
        let allRequirementsMet = requirementChecks.allSatisfy(\.isMet)
        let isPassed = isValidResult && allRequirementsMet

        // Exclude R from official score when minimum model targets aren't met (Section 13.4)
        let effectiveR = isPassed ? rawR : 0.0
        let finalScore = 0.35 * p + 0.25 * g + 0.15 * effectiveR + 0.15 * q + 0.10 * d
        let isEligibleForLeaderboard = isValidResult && isPassed && mission.mode != .sandbox

        return ScoreBreakdown(
            performanceP: p,
            generalizationG: g,
            resourceEfficiencyR: effectiveR,
            experimentQualityQ: q,
            defenseD: d,
            finalScore: finalScore,
            isPassed: isPassed,
            isValidResult: isValidResult,
            invalidReasons: invalidReasons,
            isEligibleForLeaderboard: isEligibleForLeaderboard
        )
    }

    /// Filters leaderboard entries strictly comparing equal Mission, Difficulty, and Engine Version (Section 13.6).
    public static func filterLeaderboard(
        _ records: [ScoreRecord],
        missionID: String,
        difficulty: Difficulty,
        engineVersion: String = EngineConstants.engineVersion
    ) -> [ScoreRecord] {
        records
            .filter {
                $0.isValid
                    && $0.missionID == missionID
                    && $0.difficulty == difficulty
                    && $0.engineVersion == engineVersion
            }
            .sorted {
                if $0.finalScore != $1.finalScore {
                    return $0.finalScore > $1.finalScore
                }
                return $0.computeUnitsUsed < $1.computeUnitsUsed
            }
    }
}
