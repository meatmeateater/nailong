import SwiftUI

/// Metric display card formatting `Double?` percentages or raw decimals,
/// explicitly showing "N/A" and explanatory tooltip when denominator is 0 (Section 8.3).
public struct MetricCardView: View {
    public let title: String
    public let valueText: String
    public var naReason: String? = nil
    public var tint: Color = .primary

    @State private var showReason = false

    public init(title: String, valueText: String, naReason: String? = nil, tint: Color = .primary) {
        self.title = title
        self.valueText = valueText
        self.naReason = naReason
        self.tint = tint
    }

    public static func percentage(title: String, value: Double?, naReason: String? = nil, tint: Color = .teal) -> MetricCardView {
        if let value {
            return MetricCardView(title: title, valueText: String(format: "%.1f%%", value * 100.0), naReason: nil, tint: tint)
        } else {
            return MetricCardView(title: title, valueText: "N/A", naReason: naReason ?? "指標分母為 0，無法計算。", tint: .secondary)
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if naReason != nil {
                    Button {
                        showReason.toggle()
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(valueText)
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        .popover(isPresented: $showReason) {
            Text(naReason ?? "")
                .font(.caption)
                .padding()
                .frame(maxWidth: 240)
                .presentationCompactAdaptation(.popover)
        }
    }
}
