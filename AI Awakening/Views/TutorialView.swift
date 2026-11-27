import SwiftUI

/// Interactive concept guide explaining ML lifecycle, Leakage, Overfitting,
/// Class Imbalance, and the educational simulator nature of AI Awakening (Section 17 & 19.1).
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
                        body: "Test Dataset 是模型真正的最終考卷。絕對不能在提交測試前窺看測試標籤或用它反覆調校參數；同時必須移除重複樣本或開啟 Group-aware Split，避免相同來源跨集合洩漏答案。"
                    )

                    tutorialCard(
                        icon: "chart.line.uptrend.xyaxis",
                        color: .purple,
                        title: "3. Underfitting vs Overfitting",
                        body: "模型太簡單（如 Linear Classifier 面對 XOR）、訓練不夠久或正規化太強會導致 Underfitting；高容量模型在小樣本或雜訊資料上訓練過久則會死記雜訊（Overfitting），使 Training Loss 下降但 Validation Loss 反彈。"
                    )

                    tutorialCard(
                        icon: "slider.horizontal.3",
                        color: .orange,
                        title: "4. 不平衡資料與 Threshold 權衡",
                        body: "當負類佔 90% 時，全部猜負類也能拿 90% Accuracy，卻完全漏掉正類（Recall = 0%）。利用 Precision、Recall 與 F1-score，並在 Validation 上調整 Threshold，可在不重新訓練下取得更符合任務的決策門檻。"
                    )

                    tutorialCard(
                        icon: "cpu",
                        color: .blue,
                        title: "5. 關於訓練行為模擬器（重要聲明）",
                        body: EngineConstants.simulatorNotice + " 大型模型不一定更準確，更多 Epochs 與更多資料也不保證必定改善表現；請像科學家一樣透過控制變因實驗與 Replay 驗證每個假設！"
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
