import SwiftUI

/// Model Architecture selection view showing capacity, base LR, and compute cost factors (Section 5.1).
public struct ModelSelectionView: View {
    @Environment(GameState.self) private var gameState

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                NailongStatusView(
                    mood: .learning,
                    subtitleOverride: "模型容量越高並不保證越準確——需同時考量資料量、雜訊與算力成本。",
                    compact: true
                )

                ForEach(ModelType.allCases, id: \.self) { model in
                    let isAllowed = gameState.currentMission.allowedModels.contains(model) || gameState.currentMission.mode == .sandbox
                    let isSelected = gameState.modelConfiguration.modelType == model

                    Button {
                        if isAllowed {
                            gameState.selectModel(model)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(model.displayName)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if !isAllowed {
                                    Label("尚未解鎖", systemImage: "lock.fill")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.secondary)
                                } else if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.teal)
                                        .font(.title3)
                                }
                            }

                            Text(model.summaryDescription)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)

                            HStack(spacing: 12) {
                                specTag("容量係數 C", String(format: "%.2f", model.memoryCapacity))
                                specTag("基準 LR", String(format: "%.3f", model.baseLearningRate))
                                specTag("算力倍率", String(format: "%.1fx", model.computeCostFactor))
                            }
                        }
                        .padding(14)
                        .background(
                            Color(.secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 16)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(isSelected ? Color.teal : Color.clear, lineWidth: 2)
                        )
                        .opacity(isAllowed ? 1.0 : 0.5)
                    }
                    .buttonStyle(.plain)
                    .disabled(!isAllowed)
                }

                HStack(spacing: 10) {
                    Button("返回資料室") {
                        gameState.navigate(to: .dataPreparation)
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)

                    Button("下一步：設定超參數") {
                        gameState.navigate(to: .configuration)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding()
        }
    }

    private func specTag(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 10)).foregroundStyle(.secondary)
            Text(value).font(.caption.bold().monospacedDigit()).foregroundStyle(.teal)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
    }
}
