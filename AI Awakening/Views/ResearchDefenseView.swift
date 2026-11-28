import SwiftUI

/// Evidence-based Research Defense validation quiz (Section 14).
/// Dynamically grounded in the player's actual experiment history without generative AI grading.
public struct ResearchDefenseView: View {
    @Environment(GameState.self) private var gameState

    public init() {}

    public var body: some View {
        let allAnswered = !gameState.defenseQuestions.isEmpty &&
            gameState.defenseQuestions.allSatisfy { gameState.defenseAnswers[$0.id] != nil }

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                NailongStatusView(
                    mood: .deployed,
                    subtitleOverride: "請依據你本次實驗觀察到的證據回答研究答辯題目（需達 \(Int((EngineConstants.minimumDefensePassRatio * 100).rounded()))% 以上才算通過）。",
                    compact: true
                )

                ForEach(Array(gameState.defenseQuestions.enumerated()), id: \.element.id) { idx, question in
                    questionCard(index: idx + 1, question: question)
                }

                Button {
                    gameState.finalizeMissionResult()
                } label: {
                    Label("完成研究成果驗證・前往結算", systemImage: "flag.checkered")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!allAnswered)
            }
            .padding()
        }
    }

    private func questionCard(index: Int, question: DefenseQuestion) -> some View {
        let selected = gameState.defenseAnswers[question.id]

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Q\(index) • \(question.category.displayName)")
                    .font(.caption.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.teal.opacity(0.16), in: Capsule())
                    .foregroundStyle(.teal)
                Spacer()
                if let selected {
                    let isRight = selected == question.correctIndex
                    Label(isRight ? "正確" : "可再思考", systemImage: isRight ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(.caption.bold())
                        .foregroundStyle(isRight ? .green : .orange)
                }
            }

            Text(question.prompt)
                .font(.subheadline.bold())

            Text(question.evidenceContext)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))

            ForEach(Array(question.options.enumerated()), id: \.offset) { optIndex, optText in
                let isSelected = selected == optIndex
                let isCorrect = optIndex == question.correctIndex
                let highlight: Color = {
                    guard selected != nil else { return .clear }
                    if isCorrect { return .green }
                    if isSelected { return .red }
                    return .clear
                }()

                Button {
                    if selected == nil {
                        gameState.selectDefenseAnswer(questionID: question.id, optionIndex: optIndex)
                    }
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(highlight == .clear ? .teal : highlight)
                        Text(optText)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                        Spacer()
                    }
                    .padding(10)
                    .background(highlight.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(highlight == .clear ? Color.primary.opacity(0.12) : highlight, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }

            if selected != nil {
                Text("解析：\(question.explanation)")
                    .font(.caption)
                    .foregroundStyle(.teal)
                    .padding(.top, 2)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}
