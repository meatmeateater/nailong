import SwiftUI

/// Renders the live 40x40 Decision Boundary generated directly by `PredictionEngine` (Section 7.6)
/// overlaid with 2D dataset points. Strictly hides `test` points before `finalTesting`.
public struct DecisionBoundaryView: View {
    public let grid: DecisionBoundaryGrid?
    public let threshold: Double
    public let samples: [DataSample]
    public var showTestSamples: Bool = false
    public var showTrainingSamples: Bool = true
    public var showValidationSamples: Bool = true
    public var title: String = "Decision Boundary ([-1, 1]²)"

    public init(
        grid: DecisionBoundaryGrid?,
        threshold: Double,
        samples: [DataSample],
        showTestSamples: Bool = false,
        showTrainingSamples: Bool = true,
        showValidationSamples: Bool = true,
        title: String = "Decision Boundary ([-1, 1]²)"
    ) {
        self.grid = grid
        self.threshold = threshold
        self.samples = samples
        self.showTestSamples = showTestSamples
        self.showTrainingSamples = showTrainingSamples
        self.showValidationSamples = showValidationSamples
        self.title = title
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.subheadline.bold())
                Spacer()
                Text(String(format: "Threshold: %.2f", threshold))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            GeometryReader { _ in
                Canvas { context, size in
                    let w = size.width
                    let h = size.height

                    // 1. Decision boundary 40x40 heatmap
                    if let grid, grid.probabilities.count == grid.resolution * grid.resolution {
                        let res = grid.resolution
                        let cellW = w / CGFloat(res)
                        let cellH = h / CGFloat(res)

                        for row in 0..<res {
                            for col in 0..<res {
                                let p = grid.probabilities[row * res + col]
                                let isPos = p >= threshold
                                let confidence: Double
                                if isPos {
                                    confidence = min(1.0, max(0.12, (p - threshold) / max(0.05, 1.0 - threshold)))
                                } else {
                                    confidence = min(1.0, max(0.12, (threshold - p) / max(0.05, threshold)))
                                }
                                let color = isPos
                                    ? Color.teal.opacity(0.14 + 0.32 * confidence)
                                    : Color.orange.opacity(0.14 + 0.32 * confidence)
                                let rect = CGRect(
                                    x: CGFloat(col) * cellW,
                                    y: CGFloat(row) * cellH,
                                    width: cellW + 0.6,
                                    height: cellH + 0.6
                                )
                                context.fill(Path(rect), with: .color(color))
                            }
                        }
                    } else {
                        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(.secondarySystemBackground)))
                    }

                    // 2. Coordinate axes
                    var axes = Path()
                    axes.move(to: CGPoint(x: w / 2, y: 0))
                    axes.addLine(to: CGPoint(x: w / 2, y: h))
                    axes.move(to: CGPoint(x: 0, y: h / 2))
                    axes.addLine(to: CGPoint(x: w, y: h / 2))
                    context.stroke(axes, with: .color(.primary.opacity(0.15)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                    // 3. Scatter points (`trueLabel` strictly hidden unless post-submission Test scatter is shown)
                    for sample in visibleSamples {
                        let px = CGFloat((sample.featureX + 1.0) * 0.5) * w
                        let py = CGFloat((1.0 - (sample.featureY + 1.0) * 0.5)) * h
                        let radius: CGFloat = sample.partition == .validation || sample.partition == .test ? 4.2 : 3.4
                        let rect = CGRect(x: px - radius, y: py - radius, width: radius * 2, height: radius * 2)

                        let displayLabel = (showTestSamples && sample.partition == .test) ? sample.trueLabel : sample.observedLabel
                        let labelColor: Color = displayLabel == 1 ? .teal : .orange
                        if sample.hasMissingValue {
                            context.stroke(Path(ellipseIn: rect), with: .color(.gray), lineWidth: 1.5)
                        } else if sample.partition == .validation || sample.partition == .test {
                            // Validation/Test points rendered as diamonds/squares with white border
                            let diamond = diamondPath(center: CGPoint(x: px, y: py), radius: radius + 0.8)
                            context.fill(diamond, with: .color(labelColor))
                            context.stroke(diamond, with: .color(.white), lineWidth: 1.2)
                        } else {
                            context.fill(Path(ellipseIn: rect), with: .color(labelColor))
                            if sample.qualityHint == .suspiciousLabel {
                                context.stroke(Path(ellipseIn: rect.insetBy(dx: -2, dy: -2)), with: .color(.red), lineWidth: 1.4)
                            } else {
                                context.stroke(Path(ellipseIn: rect), with: .color(.black.opacity(0.25)), lineWidth: 0.6)
                            }
                        }
                    }
                }
            }
            .aspectRatio(1.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.primary.opacity(0.12), lineWidth: 1)
            )

            // Compact legend
            HStack(spacing: 12) {
                legendDot(color: .teal, text: "Class 1 (+)")
                legendDot(color: .orange, text: "Class 0 (-)")
                if showValidationSamples {
                    Label("驗證為菱形", systemImage: "diamond.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if showTestSamples {
                    Label("含測試資料", systemImage: "checkmark.shield")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var visibleSamples: [DataSample] {
        samples.filter { sample in
            switch sample.partition {
            case .training, .unassigned: return showTrainingSamples
            case .validation: return showValidationSamples
            case .test: return showTestSamples
            }
        }
    }

    private func diamondPath(center: CGPoint, radius: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: center.x, y: center.y - radius))
        p.addLine(to: CGPoint(x: center.x + radius, y: center.y))
        p.addLine(to: CGPoint(x: center.x, y: center.y + radius))
        p.addLine(to: CGPoint(x: center.x - radius, y: center.y))
        p.closeSubpath()
        return p
    }

    private func legendDot(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.caption2).foregroundStyle(.secondary)
        }
    }
}
