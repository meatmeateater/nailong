import SwiftUI

/// Interactive concept guide explaining ML lifecycle, Leakage, Overfitting,
/// Class Imbalance, and explicitly distinguishing standard ML formulas vs simulator formulas (P2-16).
public struct TutorialView: View {
    @Environment(\.dismiss) private var dismiss

    public init() {}

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    tutorialCard(
                        icon: "arrow.triangle.branch",
                        color: .teal,
                        title: "1. AI 模型的完整生命週期",
                        body: "從資料收集與清洗、分割 Train / Validation / Test、選擇模型與超參數、觀察學習曲線訓練，到調整 Threshold、診斷異常與獨立測試部署，每一步決策都會產生真實的因果連鎖反應。"
                    )

                    tutorialCard(
                        icon: "shield.lefthalf.filled",
                        color: .red,
                        title: "2. Test Dataset 隔離與 Data Leakage",
                        body: "Test Dataset 是模型真正的最終考卷。正式測試後系統會鎖定提交模型、Threshold 與資料集版本；補值統計量與少數類擴增也嚴格限定在 Training Set 內，且必須移除重複樣本或開啟 Group-aware Split 避免洩漏。"
                    )

                    tutorialCard(
                        icon: "chart.line.uptrend.xyaxis",
                        color: .purple,
                        title: "3. 模型容量、Underfitting 與 Overfitting",
                        body: "Linear Classifier 只能表示嚴格線性邊界（z = wₓx + wᵧy + b），無法解決 XOR 分布；而高容量 Neural Network 在小樣本或雜訊資料上訓練過久可能死記雜訊（Overfitting），使 Training Loss 下降但 Validation Loss 反彈。"
                    )

                    tutorialCard(
                        icon: "slider.horizontal.3",
                        color: .orange,
                        title: "4. 不平衡資料與 Threshold 權衡",
                        body: "當負類佔 90% 時，全部猜負類也能拿 90% Accuracy，卻完全漏掉正類（Recall = 0%）。調整 Validation Threshold 會同步更新 Training 與 Validation 的 Confusion Matrix、Precision、Recall 與 F1-score，但不影響 BCE Loss。"
                    )

                    tutorialCard(
                        icon: "function",
                        color: .indigo,
                        title: "5. 真實 ML 公式 vs 模擬器自訂公式（重要區分）",
                        body: """
                        • 真實機器學習公式：Sigmoid 機率轉換、Binary Cross-Entropy Loss、Confusion Matrix、Precision、Recall、F1-score = 2TP / (2TP + FP + FN)。
                        • 本遊戲自訂模擬公式：學習進度 q、記憶強度 m、不穩定度 u、從 Training 樣本估計之結構訊號，以及 Neural Network 使用的高斯核記憶場 M(x)。
                        • 本版本不執行真實神經網路的 Backpropagation 或梯度權重最佳化，請勿將遊戲經驗公式視為真實深度學習通用定律。
                        """
                    )
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("新手教學與 ML 概念")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func tutorialCard(icon: String, color: Color, title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.headline)
                .foregroundStyle(color)
            Text(body)
                .font(.subheadline)
                .foregroundStyle(.primary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}
