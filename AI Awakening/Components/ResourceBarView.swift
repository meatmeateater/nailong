import SwiftUI

/// Persistent resource & timer HUD bar shown across gameplay views (Section 10).
public struct ResourceBarView: View {
    @Environment(GameState.self) private var gameState

    public init() {}

    public var body: some View {
        HStack(spacing: 10) {
            if gameState.currentMission.isUnlimitedResources {
                pill(
                    icon: "infinity",
                    label: "Credits",
                    value: "無限制",
                    subtext: gameState.currentMission.mode == .sandbox ? "模擬花費 \(gameState.simulatedCreditsSpent)" : nil,
                    color: .teal
                )
                pill(
                    icon: "cpu",
                    label: "Compute",
                    value: "無限制",
                    subtext: gameState.currentMission.mode == .sandbox ? "模擬花費 \(gameState.simulatedComputeSpent)" : nil,
                    color: .blue
                )
            } else {
                pill(
                    icon: "creditcard.fill",
                    label: "Credits",
                    value: "\(gameState.researchCredits)",
                    subtext: nil,
                    color: gameState.researchCredits < 100 ? .orange : .teal
                )
                pill(
                    icon: "cpu.fill",
                    label: "Compute",
                    value: "\(gameState.computeUnits)",
                    subtext: nil,
                    color: gameState.computeUnits < 100 ? .red : .blue
                )
            }

            if let rem = gameState.remainingTime {
                pill(
                    icon: "timer",
                    label: "時間",
                    value: formatTime(rem),
                    subtext: nil,
                    color: rem <= 45 ? .red : .purple
                )
            }

            if !gameState.pendingEvents.isEmpty {
                Label("\(gameState.pendingEvents.count) 待套用事件", systemImage: "bolt.badge.clock.fill")
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(.orange.opacity(0.18), in: Capsule())
                    .foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func pill(icon: String, label: String, value: String, subtext: String?, color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.bold())
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.caption.bold().monospacedDigit())
                if let subtext {
                    Text(subtext)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func formatTime(_ seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}
