import SwiftUI

/// Displays recorded experiments with side-by-side controlled-variable comparison
/// and one-tap Replay launch (Sections 3.3, 15.1, 15.4).
public struct ExperimentHistoryView: View {
    @Environment(GameState.self) private var gameState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedForCompare: [UUID] = []

    public init() {}

    private var displayedRecords: [ExperimentRecord] {
        gameState.isInGameFlow && !gameState.sessionExperiments.isEmpty
            ? gameState.sessionExperiments.reversed()
            : gameState.experimentRecords
    }

    public var body: some View {
        NavigationStack {
            List {
                if selectedForCompare.count == 2,
                   let expA = displayedRecords.first(where: { $0.id == selectedForCompare[0] }),
                   let expB = displayedRecords.first(where: { $0.id == selectedForCompare[1] }) {
                    Section("控制變因實驗比較") {
                        comparisonCard(expA: expA, expB: expB)
                    }
                }

                Section(displayedRecords.isEmpty ? "尚無實驗紀錄" : "歷史實驗清單（點選最多兩筆進行比較）") {
                    if displayedRecords.isEmpty {
                        ContentUnavailableView("尚無紀錄", systemImage: "flask")
                    } else {
                        ForEach(displayedRecords) { record in
                            experimentRow(record)
                        }
                    }
                }
            }
            .navigationTitle("實驗紀錄與比較")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("關閉") { dismiss() }
                }
            }
        }
    }

    private func experimentRow(_ record: ExperimentRecord) -> some View {
        let isSelected = selectedForCompare.contains(record.id)
        let valAcc = record.bestCheckpoint.validationMetrics.accuracy.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
        let valLoss = String(format: "%.3f", record.bestCheckpoint.validationMetrics.loss)

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button {
                    toggleCompare(record.id)
                } label: {
                    Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                        .foregroundStyle(isSelected ? .teal : .secondary)
                }
                .buttonStyle(.plain)

                Text("#\(record.experimentNumber) • \(record.configuration.modelType.shortName)")
                    .font(.subheadline.bold())
                Spacer()
                Text(record.missionID.uppercased())
                    .font(.caption2.bold())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.teal.opacity(0.15), in: Capsule())
            }

            Text("LR=\(record.configuration.learningRate) | Ep=\(record.configuration.epochs) | BS=\(record.configuration.batchSize) | Reg=\(record.configuration.regularization)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)

            HStack {
                Text("Best Val Loss: \(valLoss) | Val Acc: \(valAcc) | CU: \(record.computeUnitsUsed)")
                    .font(.caption2.bold().monospacedDigit())
                Spacer()
                Button("重播") {
                    gameState.replayFromHistory(record)
                    dismiss()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(.vertical, 4)
    }

    private func comparisonCard(expA: ExperimentRecord, expB: ExperimentRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("實驗 #\(expA.experimentNumber)").bold().frame(maxWidth: .infinity)
                Text("項目").foregroundStyle(.secondary).frame(width: 82)
                Text("實驗 #\(expB.experimentNumber)").bold().frame(maxWidth: .infinity)
            }
            .font(.caption)

            compareRow("模型", expA.configuration.modelType.shortName, expB.configuration.modelType.shortName)
            compareRow("LR", "\(expA.configuration.learningRate)", "\(expB.configuration.learningRate)")
            compareRow("Reg λ", "\(expA.configuration.regularization)", "\(expB.configuration.regularization)")
            compareRow(
                "Val Loss",
                String(format: "%.3f", expA.bestCheckpoint.validationMetrics.loss),
                String(format: "%.3f", expB.bestCheckpoint.validationMetrics.loss)
            )
            compareRow(
                "Val Acc",
                expA.bestCheckpoint.validationMetrics.accuracy.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A",
                expB.bestCheckpoint.validationMetrics.accuracy.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
            )
            compareRow("Gen Gap", String(format: "%+.1f%%", expA.generalizationGapAccuracy * 100), String(format: "%+.1f%%", expB.generalizationGapAccuracy * 100))
            compareRow("Compute", "\(expA.computeUnitsUsed)", "\(expB.computeUnitsUsed)")
        }
    }

    private func compareRow(_ label: String, _ a: String, _ b: String) -> some View {
        HStack {
            Text(a).frame(maxWidth: .infinity).monospacedDigit()
            Text(label).foregroundStyle(.secondary).frame(width: 82)
            Text(b).frame(maxWidth: .infinity).monospacedDigit()
        }
        .font(.caption2)
    }

    private func toggleCompare(_ id: UUID) {
        if let idx = selectedForCompare.firstIndex(of: id) {
            selectedForCompare.remove(at: idx)
        } else {
            if selectedForCompare.count >= 2 {
                selectedForCompare.removeFirst()
            }
            selectedForCompare.append(id)
        }
    }
}
