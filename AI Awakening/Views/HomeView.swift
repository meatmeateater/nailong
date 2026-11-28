import SwiftUI

/// Main hub screen with Story chapters (0–6), Challenge Mode, Sandbox Mode,
/// `.sheet` utilities, and `.fullScreenCover` active game flow (Sections 15.1 & 17).
public struct HomeView: View {
    @Environment(GameState.self) private var gameState
    @State private var activeSheet: HomeSheet?

    private enum HomeSheet: String, Identifiable {
        case settings
        case tutorial
        case history
        case leaderboard
        var id: String { rawValue }
    }

    public init() {}

    public var body: some View {
        @Bindable var bindableState = gameState

        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    heroHeader
                    quickUtilityBar
                    storyChaptersSection
                    specialModesSection
                    achievementsSection
                    simulatorDisclaimerFooter
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("AI Awakening")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        activeSheet = .settings
                    } label: {
                        Image(systemName: "gearshape.fill")
                    }
                    .accessibilityLabel("設定")
                }
            }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .settings:
                    SettingsView()
                        .environment(gameState)
                case .tutorial:
                    TutorialView()
                case .history:
                    ExperimentHistoryView()
                        .environment(gameState)
                case .leaderboard:
                    LeaderboardView()
                        .environment(gameState)
                }
            }
            .fullScreenCover(isPresented: $bindableState.isInGameFlow) {
                GameFlowContainerView()
                    .environment(gameState)
                    .onDisappear {
                        gameState.exitGameFlow()
                    }
            }
        }
    }

    private var heroHeader: some View {
        VStack(spacing: 10) {
            NailongStatusView(
                mood: .ready,
                subtitleOverride: "From Data to Intelligence • v\(EngineConstants.engineVersion)",
                compact: false
            )
            Text("培養你的 AI 夥伴 nailong：親手走過資料清理、模型訓練、診斷調校與部署的完整工程生命週期。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(
            LinearGradient(
                colors: [Color.teal.opacity(0.14), Color.yellow.opacity(0.12)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 20)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(Color.teal.opacity(0.25), lineWidth: 1)
        )
    }

    private var quickUtilityBar: some View {
        HStack(spacing: 10) {
            utilityButton(title: "新手教學", icon: "book.fill", color: .teal) {
                activeSheet = .tutorial
            }
            utilityButton(title: "實驗紀錄", icon: "clock.arrow.circlepath", color: .blue) {
                activeSheet = .history
            }
            utilityButton(title: "排行榜", icon: "trophy.fill", color: .orange) {
                activeSheet = .leaderboard
            }
            utilityButton(title: "設定", icon: "slider.horizontal.3", color: .purple) {
                activeSheet = .settings
            }
        }
    }

    private func utilityButton(title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(color)
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private var storyChaptersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("主線劇情關卡 (Story Mode)")
                .font(.headline)

            ForEach(gameState.missions.filter { $0.mode == .story }) { mission in
                missionCard(mission)
            }
        }
    }

    private var specialModesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("進階挑戰與自由實驗")
                .font(.headline)

            ForEach(gameState.missions.filter { $0.mode != .story }) { mission in
                missionCard(mission)
            }
        }
    }

    private func missionCard(_ mission: Mission) -> some View {
        let unlocked = gameState.isMissionUnlocked(mission)
        let progress = gameState.missionProgress[mission.id]
        let isCompleted = progress?.isCompleted ?? false
        let badgeColor: Color = !unlocked ? .gray : (mission.mode == .challenge ? .orange : (mission.mode == .sandbox ? .purple : .teal))

        return Button {
            gameState.startNewGame(mission: mission)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(mission.displayBadge)
                            .font(.caption2.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(badgeColor.opacity(0.18), in: Capsule())
                            .foregroundStyle(badgeColor)

                        if !unlocked {
                            Label("需先通關 Chapter \(mission.chapterNumber - 1)", systemImage: "lock.fill")
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                        } else if isCompleted {
                            Label("已通關", systemImage: "checkmark.circle.fill")
                                .font(.caption2.bold())
                                .foregroundStyle(.green)
                        }

                        if let limit = mission.timeLimitSeconds {
                            Label("\(limit)s", systemImage: "timer")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }

                    Text(mission.title)
                        .font(.subheadline.bold())
                        .foregroundStyle(.primary)

                    Text(mission.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)

                    if let best = progress?.bestScore, best > 0 {
                        Text(String(format: "最佳成績：%.1f 分", best))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.teal)
                    }
                }

                Spacer()
                Image(systemName: unlocked ? "chevron.right.circle.fill" : "lock.circle.fill")
                    .font(.title2)
                    .foregroundStyle(badgeColor)
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            .opacity(unlocked ? 1.0 : 0.58)
        }
        .buttonStyle(.plain)
        .disabled(!unlocked)
    }

    private var achievementsSection: some View {
        let unlocked = gameState.unlockedAchievements.filter(\.isUnlocked).count
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("成就徽章")
                    .font(.headline)
                Spacer()
                Text("\(unlocked) / \(gameState.unlockedAchievements.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(gameState.unlockedAchievements) { ach in
                        VStack(spacing: 6) {
                            Image(systemName: ach.iconName)
                                .font(.title2)
                                .foregroundStyle(ach.isUnlocked ? .yellow : .gray.opacity(0.4))
                            Text(ach.title)
                                .font(.caption2.bold())
                                .lineLimit(1)
                            Text(ach.description)
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                        }
                        .frame(width: 125, height: 92)
                        .padding(8)
                        .background(
                            Color(.secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                        .opacity(ach.isUnlocked ? 1.0 : 0.55)
                    }
                }
            }
        }
    }

    private var simulatorDisclaimerFooter: some View {
        Text(EngineConstants.simulatorNotice)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Active `.fullScreenCover` lifecycle router handling all `GamePhase` transitions (Section 3.1).
public struct GameFlowContainerView: View {
    @Environment(GameState.self) private var gameState
    @State private var showExitConfirmation = false
    @State private var showInGameHistory = false

    public init() {}

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if gameState.currentPhase != .briefing && gameState.currentPhase != .result {
                    ResourceBarView()
                        .padding(.horizontal)
                        .padding(.top, 6)
                }

                if let banner = gameState.latestEventBanner {
                    eventBanner(banner)
                }

                Group {
                    switch gameState.currentPhase {
                    case .home, .briefing:
                        MissionBriefingView()
                    case .dataPreparation:
                        DatasetView()
                    case .modelSelection:
                        ModelSelectionView()
                    case .configuration:
                        TrainingConfigurationView()
                    case .training, .paused:
                        TrainingView()
                    case .validation, .diagnosis, .finalTesting, .deployment:
                        EvaluationView()
                    case .researchDefense:
                        ResearchDefenseView()
                    case .result:
                        ResultView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(gameState.currentPhase.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showExitConfirmation = true
                    } label: {
                        Label("離開", systemImage: "xmark.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showInGameHistory = true
                    } label: {
                        Image(systemName: "list.bullet.rectangle")
                    }
                    .accessibilityLabel("實驗紀錄")
                }
            }
            .alert("確定要結束目前任務並返回主畫面？", isPresented: $showExitConfirmation) {
                Button("取消", role: .cancel) {}
                Button("離開任務", role: .destructive) {
                    gameState.exitGameFlow()
                }
            } message: {
                Text("進行中的背景訓練與挑戰計時將會立即安全停止。")
            }
            .sheet(isPresented: $showInGameHistory) {
                ExperimentHistoryView()
                    .environment(gameState)
            }
        }
    }

    private func eventBanner(_ event: GameEvent) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "bolt.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.caption.bold())
                Text(event.description)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                gameState.latestEventBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption)
            }
        }
        .padding(10)
        .background(.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
        .padding(.top, 6)
    }
}
