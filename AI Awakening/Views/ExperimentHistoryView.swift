import SwiftUI

/// Displays recorded experiments with side-by-side controlled-variable analysis,
/// engine version & full snapshot indicators, and one-tap Replay (Sections 3.3, 15.1, 15.4, P0-4, P2-11).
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
        let valAcc = record.restoredCheckpoint.validationMetrics.accuracy.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
        let valLoss = String(format: "%.3f", record.restoredCheckpoint.validationMetrics.loss)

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
                Text("v\(record.engineVersion)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(record.missionID.uppercased())
                    .font(.caption2.bold())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.teal.opacity(0.15), in: Capsule())
            }

            Text("LR=\(record.configuration.learningRate) | Ep=\(record.configuration.epochs) | BS=\(record.configuration.batchSize) | Reg=\(record.configuration.regularization) | DS v\(record.datasetVersion)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)

            Text("Restored E\(record.restoredCheckpoint.epoch) (Best E\(record.bestCheckpoint.epoch) / Last E\(record.finalCheckpoint.epoch)) • Val Loss: \(valLoss) • Val Acc: \(valAcc) • Actual CU: \(record.actualComputeUnitsUsed)")
                .font(.caption2.bold().monospacedDigit())

            if let warn = record.replayCompatibilityWarning {
                Text(warn)
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }

            HStack {
                Text(record.isFullReplaySupported ? "含完整 Dataset Snapshot" : "部分／舊版紀錄")
                    .font(.caption2)
                    .foregroundStyle(record.isFullReplaySupported ? .teal : .orange)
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
        let report = ExperimentRecord.compareControlledVariables(base: expA, candidate: expB)

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: report.isControlledSingleOrDataExperiment ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(report.isControlledSingleOrDataExperiment ? .green : .orange)
                Text(report.summary)
                    .font(.caption2.bold())
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((report.isControlledSingleOrDataExperiment ? Color.green : Color.orange).opacity(0.12), in: RoundedRectangle(cornerRadius: 8))

            HStack {
                Text("實驗 #\(expA.experimentNumber)").bold().frame(maxWidth: .infinity)
                Text("項目").foregroundStyle(.secondary).frame(width: 82)
                Text("實驗 #\(expB.experimentNumber)").bold().frame(maxWidth: .infinity)
            }
            .font(.caption)

            compareRow("模型", expA.configuration.modelType.shortName, expB.configuration.modelType.shortName)
            compareRow("Dataset", "v\(expA.datasetVersion) (\(expA.datasetSummary.trainingCount)T)", "v\(expB.datasetVersion) (\(expB.datasetSummary.trainingCount)T)")
            compareRow("LR", "\(expA.configuration.learningRate)", "\(expB.configuration.learningRate)")
            compareRow("Reg λ", "\(expA.configuration.regularization)", "\(expB.configuration.regularization)")
            compareRow(
                "Val Loss",
                String(format: "%.3f", expA.restoredCheckpoint.validationMetrics.loss),
                String(format: "%.3f", expB.restoredCheckpoint.validationMetrics.loss)
            )
            compareRow(
                "Val Acc",
                expA.restoredCheckpoint.validationMetrics.accuracy.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A",
                expB.restoredCheckpoint.validationMetrics.accuracy.map { String(format: "%.1f%%", $0 * 100) } ?? "N/A"
            )
            compareRow("Gen Gap", String(format: "%+.1f%%", expA.generalizationGapAccuracy * 100), String(format: "%+.1f%%", expB.generalizationGapAccuracy * 100))
            compareRow("Actual CU", "\(expA.actualComputeUnitsUsed)", "\(expB.actualComputeUnitsUsed)")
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
