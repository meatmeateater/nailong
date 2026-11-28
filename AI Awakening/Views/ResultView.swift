import SwiftUI

/// Final mission scoring breakdown (`0.35P + 0.25G + 0.15R + 0.15Q + 0.10D`),
/// nailong Training Report, Leaderboard submission, and Replay / Next Chapter actions (Sections 13 & 14).
public struct ResultView: View {
    @Environment(GameState.self) private var gameState
    @State private var playerName: String = ""
    @State private var savedToLeaderboard = false

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let score = gameState.finalScore {
                    scoreHeaderCard(score)
                    scoreBreakdownCard(score)

                    if score.isEligibleForLeaderboard {
                        leaderboardSubmitCard
                    }
                }

                if let report = gameState.trainingReport {
                    trainingReportCard(report)
                }

                actionButtonsSection
            }
            .padding()
        }
    }

    private func scoreHeaderCard(_ score: ScoreBreakdown) -> some View {
        VStack(spacing: 8) {
            NailongStatusView(mood: score.isPassed ? .deployed : .unstable, compact: false)
            Text(score.isValidResult ? (score.isPassed ? "任務通關！" : "未達通關標準") : (gameState.isPracticeEvaluation ? "非正式練習評估" : "成績無效 (Invalid)"))
                .font(.title2.bold())
                .foregroundStyle(score.isPassed ? .green : .red)

            if !score.defensePassed {
                Text("Research Defense 未達最低及格門檻（需 ≥ \(Int((EngineConstants.minimumDefensePassRatio * 100).rounded()))%），本關尚未正式解鎖下一章。")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }

            Text(String(format: "%.1f", score.finalScore))
                .font(.system(size: 46, weight: .black, design: .rounded).monospacedDigit())
                .foregroundStyle(.teal)
            Text("Final Score = 0.35P + 0.25G + 0.15R + 0.15Q + 0.10D")
                .font(.caption2)
                .foregroundStyle(.secondary)

            if !score.invalidReasons.isEmpty {
                ForEach(score.invalidReasons, id: \.self) { reason in
                    Text("• \(reason)")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func scoreBreakdownCard(_ score: ScoreBreakdown) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("分項評分細目")
                .font(.headline)
            scoreRow("P — 最終任務表現 (35%)", score.performanceP, color: .teal)
            scoreRow("G — 泛化能力 (25%)", score.generalizationG, color: .blue)
            scoreRow("R — 資源使用效率 (15%)", score.resourceEfficiencyR, color: .purple)
            scoreRow("Q — 資料與實驗品質 (15%)", score.experimentQualityQ, color: .orange)
            scoreRow("D — Research Defense (10%)", score.defenseD, color: .green)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func scoreRow(_ title: String, _ value: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption.bold())
                Spacer()
                Text(String(format: "%.1f / 100", value))
                    .font(.caption.bold().monospacedDigit())
            }
            ProgressView(value: min(100, max(0, value)), total: 100)
                .tint(color)
        }
    }

    private var leaderboardSubmitCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("登錄本地排行榜", systemImage: "trophy.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            if savedToLeaderboard {
                Text("已成功儲存至「\(gameState.currentMission.title)」排行榜！")
                    .font(.caption)
                    .foregroundStyle(.green)
            } else {
                HStack {
                    TextField("輸入研究員名稱", text: $playerName)
                        .textFieldStyle(.roundedBorder)
                    Button("儲存成績") {
                        savedToLeaderboard = gameState.saveScoreToLeaderboard(playerName: playerName)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func trainingReportCard(_ report: NailongTrainingReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("nailong Training Report", systemImage: "doc.richtext.fill")
                .font(.headline)

            reportBlock("1. 任務需求", report.taskRequirements)
            reportBlock("2. Dataset 處理方式", report.datasetProcessingSummary)
            reportBlock("3. 模型選擇理由", report.modelSelectionRationale)
            reportBlock("4. 超參數設定", report.hyperparameterSummary)
            reportBlock("5. 重要實驗結果", report.keyExperimentResults)
            reportBlock("6. 問題診斷與改善策略", report.diagnosisAndStrategy)
            reportBlock("7. 最終 Test Metrics", report.finalTestMetricsSummary)
            reportBlock("8. 部署後監測建議", report.monitoringRecommendations)

            VStack(alignment: .leading, spacing: 4) {
                Text("口頭說明參考提綱（補充學習指引，選擇題無法完整替代口頭表達）")
                    .font(.caption.bold())
                    .foregroundStyle(.teal)
                ForEach(report.oralDefenseOutline, id: \.self) { item in
                    Text(item).font(.caption2).foregroundStyle(.secondary)
                }
            }

            Text(EngineConstants.simulatorNotice)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func reportBlock(_ title: String, _ content: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption.bold()).foregroundStyle(.primary)
            Text(content).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var actionButtonsSection: some View {
        VStack(spacing: 10) {
            if let nextMission = nextStoryMission {
                Button {
                    gameState.startNewGame(mission: nextMission)
                } label: {
                    Label("前往下一章：\(nextMission.title)", systemImage: "arrow.right.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
            }

            HStack(spacing: 10) {
                Button {
                    gameState.replaySameExperiment(goTo: .configuration)
                } label: {
                    Label("Replay 同實驗", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    gameState.startNewGame(mission: gameState.currentMission)
                } label: {
                    Label("New Game", systemImage: "sparkles")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            Button {
                gameState.exitGameFlow()
            } label: {
                Text("返回主畫面")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    private var nextStoryMission: Mission? {
        guard gameState.currentMission.mode == .story,
              let next = gameState.missions.first(where: {
                  $0.mode == .story && $0.chapterNumber == gameState.currentMission.chapterNumber + 1
              }),
              gameState.isMissionUnlocked(next) else {
            return nil
        }
        return next
    }
}
