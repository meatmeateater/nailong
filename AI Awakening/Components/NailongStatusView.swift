import SwiftUI

/// Animated vector mascot for AI system **nailong** across all 7 moods (Section 16).
/// Purely visual feedback; never alters simulation metrics.
public struct NailongStatusView: View {
    public let mood: NailongMood
    public var subtitleOverride: String?
    public var compact: Bool = false

    @State private var pulse = false
    @State private var wobble = false

    public init(mood: NailongMood, subtitleOverride: String? = nil, compact: Bool = false) {
        self.mood = mood
        self.subtitleOverride = subtitleOverride
        self.compact = compact
    }

    private var accentColor: Color {
        switch mood {
        case .untrained: return .gray
        case .learning: return .cyan
        case .converging: return .teal
        case .unstable: return .orange
        case .overfittingSuspected: return .purple
        case .ready: return .green
        case .deployed: return .yellow
        }
    }

    public var body: some View {
        if compact {
            HStack(spacing: 12) {
                mascotGraphic(size: 54)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("nailong")
                            .font(.headline.bold())
                        Label(mood.displayLabel, systemImage: mood.systemImage)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(accentColor)
                    }
                    if let subtitleOverride {
                        Text(subtitleOverride)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(accentColor.opacity(0.35), lineWidth: 1)
            )
            .onAppear(perform: startAnimations)
        } else {
            VStack(spacing: 10) {
                mascotGraphic(size: 112)
                Text("AI System: nailong")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Label(mood.displayLabel, systemImage: mood.systemImage)
                    .font(.subheadline.bold())
                    .foregroundStyle(accentColor)
                if let subtitleOverride {
                    Text(subtitleOverride)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding()
            .onAppear(perform: startAnimations)
        }
    }

    private func startAnimations() {
        withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
            pulse = true
        }
        withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) {
            wobble = true
        }
    }

    @ViewBuilder
    private func mascotGraphic(size: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [accentColor.opacity(0.35), accentColor.opacity(0.05)],
                        center: .center,
                        startRadius: size * 0.1,
                        endRadius: size * 0.62
                    )
                )
                .frame(width: size * 1.15, height: size * 1.15)
                .scaleEffect(pulse ? 1.07 : 0.94)

            // Cute golden-cream nailong dragon/blob silhouette
            ZStack {
                // Antenna / tiny horn
                Capsule()
                    .fill(accentColor)
                    .frame(width: size * 0.08, height: size * 0.24)
                    .offset(y: -size * 0.44)
                Circle()
                    .fill(accentColor)
                    .frame(width: size * 0.16, height: size * 0.16)
                    .offset(y: -size * 0.56)

                // Body & head
                RoundedRectangle(cornerRadius: size * 0.36)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 1.0, green: 0.87, blue: 0.35), Color(red: 0.98, green: 0.72, blue: 0.18)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: size * 0.82, height: size * 0.78)
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.36)
                            .stroke(accentColor.opacity(0.75), lineWidth: 2)
                    )

                // Belly patch
                Ellipse()
                    .fill(Color.white.opacity(0.65))
                    .frame(width: size * 0.48, height: size * 0.30)
                    .offset(y: size * 0.20)

                // Expressive eyes
                eyesView(size: size)
                    .offset(y: -size * 0.06)

                // Mood accessory badge
                Image(systemName: mood.systemImage)
                    .font(.system(size: size * 0.22, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(size * 0.07)
                    .background(accentColor, in: Circle())
                    .offset(x: size * 0.36, y: -size * 0.34)
            }
            .offset(y: mood == .learning || mood == .converging ? (pulse ? -3 : 3) : 0)
            .rotationEffect(.degrees(mood == .unstable ? (wobble ? 7 : -7) : 0))
        }
    }

    @ViewBuilder
    private func eyesView(size: CGFloat) -> some View {
        switch mood {
        case .untrained:
            HStack(spacing: size * 0.18) {
                Circle().fill(.black.opacity(0.82)).frame(width: size * 0.10, height: size * 0.10)
                Circle().fill(.black.opacity(0.82)).frame(width: size * 0.14, height: size * 0.14)
            }
        case .unstable:
            HStack(spacing: size * 0.16) {
                Text("@").font(.system(size: size * 0.18, weight: .black)).foregroundStyle(.black)
                Text("@").font(.system(size: size * 0.18, weight: .black)).foregroundStyle(.black)
            }
        case .overfittingSuspected:
            HStack(spacing: size * 0.16) {
                RoundedRectangle(cornerRadius: 2).fill(.black).frame(width: size * 0.15, height: size * 0.05)
                RoundedRectangle(cornerRadius: 2).fill(.black).frame(width: size * 0.15, height: size * 0.05)
            }
        case .ready, .deployed:
            HStack(spacing: size * 0.16) {
                Image(systemName: "chevron.up").font(.system(size: size * 0.15, weight: .bold)).foregroundStyle(.black)
                Image(systemName: "chevron.up").font(.system(size: size * 0.15, weight: .bold)).foregroundStyle(.black)
            }
        case .learning, .converging:
            HStack(spacing: size * 0.20) {
                Circle().fill(.black.opacity(0.88)).frame(width: size * 0.12, height: size * 0.12)
                    .overlay(Circle().fill(.white).frame(width: size * 0.04).offset(x: -1, y: -1))
                Circle().fill(.black.opacity(0.88)).frame(width: size * 0.12, height: size * 0.12)
                    .overlay(Circle().fill(.white).frame(width: size * 0.04).offset(x: -1, y: -1))
            }
        }
    }
}

/// Progressive-learning guided card displayed prominently in Chapter 0 (and starter guidance)
/// to explain each ML workflow stage and parameter interaction in plain terms.
public struct GuidedCoachBanner: View {
    public let stepTag: String
    public let title: String
    public let bullets: [String]
    public var actionHint: String?
    public var tint: Color = .teal

    public init(
        stepTag: String,
        title: String,
        bullets: [String],
        actionHint: String? = nil,
        tint: Color = .teal
    ) {
        self.stepTag = stepTag
        self.title = title
        self.bullets = bullets
        self.actionHint = actionHint
        self.tint = tint
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(stepTag)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(tint, in: Capsule())
                    .foregroundStyle(.white)
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundStyle(.primary)
            }

            ForEach(bullets, id: \.self) { line in
                HStack(alignment: .top, spacing: 6) {
                    Text("•")
                        .font(.caption.bold())
                        .foregroundStyle(tint)
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(.primary)
                }
            }

            if let actionHint {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "hand.point.right.fill")
                        .font(.caption)
                        .foregroundStyle(tint)
                    Text(actionHint)
                        .font(.caption.bold())
                        .foregroundStyle(tint)
                }
                .padding(.top, 2)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(tint.opacity(0.30), lineWidth: 1)
        )
    }
}
