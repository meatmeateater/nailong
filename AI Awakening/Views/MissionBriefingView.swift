import SwiftUI

/// Mission story, learning objectives, and resource/dataset briefing (Section 12).
public struct MissionBriefingView: View {
    @Environment(GameState.self) private var gameState

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 10) {
                    NailongStatusView(mood: .untrained, compact: false)
                    Text(gameState.currentMission.displayBadge)
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.teal.opacity(0.18), in: Capsule())
                        .foregroundStyle(.teal)
                    Text(gameState.currentMission.title)
                        .font(.title2.bold())
                    Text(gameState.currentMission.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))

                VStack(alignment: .leading, spacing: 8) {
                    Label("任務簡報", systemImage: "doc.text.fill")
                        .font(.headline)
                    Text(gameState.currentMission.briefingStory)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                VStack(alignment: .leading, spacing: 8) {
                    Label("學習目標", systemImage: "target")
                        .font(.headline)
                    ForEach(gameState.currentMission.learningObjectives, id: \.self) { obj in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "checkmark.circle")
                                .foregroundStyle(.teal)
                            Text(obj)
                                .font(.subheadline)
                        }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                VStack(alignment: .leading, spacing: 8) {
                    Label("初始配置與資源", systemImage: "cpu")
                        .font(.headline)
                    infoRow("資料集類型", gameState.currentMission.datasetType.displayName)
                    infoRow("初始樣本數", "\(gameState.currentMission.initialSampleCount) 筆")
                    infoRow("研究預算", gameState.currentMission.isUnlimitedResources ? "無限制" : "\(gameState.currentMission.initialCredits) Credits")
                    infoRow("算力資源", gameState.currentMission.isUnlimitedResources ? "無限制" : "\(gameState.currentMission.initialComputeUnits) Compute Units")
                    infoRow("時間限制", gameState.currentMission.timeLimitSeconds.map { "\($0) 秒" } ?? "不限時間（可充分思考）")
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                Button {
                    gameState.beginMissionFromBriefing()
                } label: {
                    Text(gameState.currentMission.id == "ch0" ? "前往觀察未訓練 nailong" : "進入資料處理室 (Data Lab)")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.caption.bold())
        }
    }
}
