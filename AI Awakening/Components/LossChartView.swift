import SwiftUI
import Charts

/// Learning Curve chart built with Swift Charts showing Training vs Validation Loss or Accuracy,
/// plus Best Checkpoint marker.
public struct LossChartView: View {
    public enum MetricMode: String, CaseIterable, Identifiable {
        case loss = "Loss"
        case accuracy = "Accuracy"
        public var id: String { rawValue }
    }

    public let snapshots: [EpochSnapshot]
    public var bestEpoch: Int?
    @State private var mode: MetricMode = .loss

    public init(snapshots: [EpochSnapshot], bestEpoch: Int? = nil) {
        self.snapshots = snapshots
        self.bestEpoch = bestEpoch
    }

    private struct ChartPoint: Identifiable {
        let id: String
        let epoch: Int
        let series: String
        let value: Double
    }

    private var points: [ChartPoint] {
        var res: [ChartPoint] = []
        res.reserveCapacity(snapshots.count * 2)
        for snap in snapshots {
            let trainVal = mode == .loss ? snap.trainingLoss : snap.trainingAccuracy * 100.0
            let valVal = mode == .loss ? snap.validationLoss : snap.validationAccuracy * 100.0
            res.append(ChartPoint(id: "T-\(snap.epoch)", epoch: snap.epoch, series: "Training", value: trainVal))
            res.append(ChartPoint(id: "V-\(snap.epoch)", epoch: snap.epoch, series: "Validation", value: valVal))
        }
        return res
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("學習曲線 (Learning Curve)")
                    .font(.subheadline.bold())
                Spacer()
                Picker("指標", selection: $mode) {
                    ForEach(MetricMode.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 165)
            }

            if snapshots.isEmpty {
                ContentUnavailableView("尚無訓練曲線", systemImage: "chart.xyaxis.line")
                    .frame(height: 190)
            } else {
                Chart {
                    ForEach(points) { pt in
                        LineMark(
                            x: .value("Epoch", pt.epoch),
                            y: .value(mode.rawValue, pt.value)
                        )
                        .foregroundStyle(by: .value("Dataset", pt.series))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: pt.series == "Validation" ? 2.5 : 2.0))
                    }

                    if let bestEpoch {
                        RuleMark(x: .value("Best Checkpoint", bestEpoch))
                            .foregroundStyle(.green.opacity(0.75))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                            .annotation(position: .top, alignment: .leading) {
                                Text("Best E\(bestEpoch)")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.green)
                                    .padding(.horizontal, 4)
                                    .background(.ultraThinMaterial, in: Capsule())
                            }
                    }
                }
                .chartForegroundStyleScale([
                    "Training": Color.blue,
                    "Validation": Color.orange
                ])
                .chartYAxisLabel(mode == .loss ? "BCE Loss" : "Accuracy (%)")
                .chartXAxisLabel("Epoch")
                .frame(height: 200)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}
