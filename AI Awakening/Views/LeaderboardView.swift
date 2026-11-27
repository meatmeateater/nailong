import SwiftUI

/// Local Leaderboard strictly filtering records by matching Mission, Difficulty,
/// and Engine Version to preserve fair comparisons (Section 13.6).
public struct LeaderboardView: View {
    @Environment(GameState.self) private var gameState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedMissionID: String = "challenge"
    @State private var selectedDifficulty: Difficulty = .standard

    public init() {}

    private var eligibleMissions: [Mission] {
        gameState.missions.filter { $0.mode != .sandbox }
    }

    private var filteredRecords: [ScoreRecord] {
        ScoringEngine.filterLeaderboard(
            gameState.leaderboardRecords,
            missionID: selectedMissionID,
            difficulty: selectedDifficulty
        )
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                VStack(spacing: 8) {
                    Picker("關卡", selection: $selectedMissionID) {
                        ForEach(eligibleMissions) { m in
                            Text("\(m.displayBadge): \(m.title)").tag(m.id)
                        }
                    }
                    .pickerStyle(.menu)

                    Picker("難度", selection: $selectedDifficulty) {
                        ForEach(Difficulty.allCases, id: \.self) { diff in
                            Text(diff.displayName).tag(diff)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.horizontal)
                .padding(.top, 8)

                List {
                    Section("僅比較相同關卡、難度與引擎版本 (v\(EngineConstants.engineVersion)) 之有效成績") {
                        if filteredRecords.isEmpty {
                            ContentUnavailableView("尚無符合條件的排行紀錄", systemImage: "trophy")
                        } else {
                            ForEach(Array(filteredRecords.enumerated()), id: \.element.id) { idx, record in
                                HStack(spacing: 12) {
                                    Text("#\(idx + 1)")
                                        .font(.headline.bold().monospacedDigit())
                                        .foregroundStyle(idx == 0 ? .orange : .teal)
                                        .frame(width: 34)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(record.playerName)
                                            .font(.subheadline.bold())
                                        let accText = record.testMetrics.accuracy.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
                                        Text("Test Acc \(accText) • Compute \(record.computeUnitsUsed) CU")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()
                                    Text(String(format: "%.1f", record.finalScore))
                                        .font(.title3.bold().monospacedDigit())
                                        .foregroundStyle(.teal)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("本地排行榜")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("關閉") { dismiss() }
                }
            }
        }
    }
}
