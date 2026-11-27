import SwiftUI

/// Visual 2x2 Confusion Matrix displaying TP, TN, FP, FN (Section 8.2).
public struct ConfusionMatrixView: View {
    public let matrix: ConfusionMatrix
    public var title: String = "Confusion Matrix"

    public init(matrix: ConfusionMatrix, title: String = "Confusion Matrix") {
        self.matrix = matrix
        self.title = title
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.subheadline.bold())
                Spacer()
                Text("樣本總數：\(matrix.total)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Spacer().frame(width: 68)
                    Text("預測 Class 1").font(.caption2.bold()).frame(maxWidth: .infinity)
                    Text("預測 Class 0").font(.caption2.bold()).frame(maxWidth: .infinity)
                }

                HStack(spacing: 6) {
                    Text("實際 Class 1")
                        .font(.caption2.bold())
                        .frame(width: 68, alignment: .trailing)
                    cell(label: "TP", count: matrix.tp, color: .green)
                    cell(label: "FN", count: matrix.fn, color: .orange)
                }

                HStack(spacing: 6) {
                    Text("實際 Class 0")
                        .font(.caption2.bold())
                        .frame(width: 68, alignment: .trailing)
                    cell(label: "FP", count: matrix.fp, color: .red)
                    cell(label: "TN", count: matrix.tn, color: .teal)
                }
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func cell(label: String, count: Int, color: Color) -> some View {
        let ratio = matrix.total > 0 ? Double(count) / Double(matrix.total) : 0.0
        return VStack(spacing: 2) {
            Text(label)
                .font(.caption2.bold())
                .foregroundStyle(color)
            Text("\(count)")
                .font(.title3.bold().monospacedDigit())
            Text(String(format: "%.1f%%", ratio * 100))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(color.opacity(0.10 + 0.22 * ratio), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(color.opacity(0.35), lineWidth: 1)
        )
    }
}
