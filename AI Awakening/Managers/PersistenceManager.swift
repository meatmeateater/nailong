import Foundation

/// Local JSON persistence manager for Experiment Records, Leaderboard Scores,
/// Mission Progress, and Achievements (Section 15.4).
public final class PersistenceManager: Sendable {
    private let baseDirectory: URL

    public static let shared = PersistenceManager()

    public init(directory: URL? = nil) {
        if let directory {
            self.baseDirectory = directory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.baseDirectory = appSupport.appendingPathComponent("AIAwakening", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
    }

    private var experimentsURL: URL { baseDirectory.appendingPathComponent("experiments.json") }
    private var scoresURL: URL { baseDirectory.appendingPathComponent("scores.json") }
    private var progressURL: URL { baseDirectory.appendingPathComponent("progress.json") }
    private var achievementsURL: URL { baseDirectory.appendingPathComponent("achievements.json") }

    // MARK: - Experiments

    public func loadExperiments() -> [ExperimentRecord] {
        load([ExperimentRecord].self, from: experimentsURL) ?? []
    }

    public func saveExperiments(_ records: [ExperimentRecord]) {
        save(records, to: experimentsURL)
    }

    // MARK: - Score / Leaderboard

    public func loadScores() -> [ScoreRecord] {
        load([ScoreRecord].self, from: scoresURL) ?? []
    }

    public func saveScores(_ records: [ScoreRecord]) {
        save(records, to: scoresURL)
    }

    // MARK: - Mission Progress

    public func loadMissionProgress() -> [String: MissionProgress] {
        load([String: MissionProgress].self, from: progressURL) ?? [:]
    }

    public func saveMissionProgress(_ progress: [String: MissionProgress]) {
        save(progress, to: progressURL)
    }

    // MARK: - Achievements

    public func loadAchievements() -> [Achievement] {
        let saved = load([Achievement].self, from: achievementsURL) ?? []
        if saved.isEmpty {
            return Self.defaultAchievements
        }
        // Merge with defaults in case new achievements were added
        var map = Dictionary(uniqueKeysWithValues: saved.map { ($0.id, $0) })
        return Self.defaultAchievements.map { def in
            map.removeValue(forKey: def.id) ?? def
        }
    }

    public func saveAchievements(_ achievements: [Achievement]) {
        save(achievements, to: achievementsURL)
    }

    public func resetAllProgress() {
        try? FileManager.default.removeItem(at: experimentsURL)
        try? FileManager.default.removeItem(at: scoresURL)
        try? FileManager.default.removeItem(at: progressURL)
        try? FileManager.default.removeItem(at: achievementsURL)
    }

    // MARK: - Generic JSON Helpers

    private func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(T.self, from: data)
    }

    private func save<T: Encodable>(_ value: T, to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(value) {
            try? data.write(to: url, options: .atomic)
        }
    }

    public static let defaultAchievements: [Achievement] = [
        Achievement(id: "ach_first_train", title: "第一次喚醒", description: "完成 nailong 的首次模型訓練（Chapter 0）", iconName: "sparkles"),
        Achievement(id: "ach_clean_data", title: "資料潔癖工程師", description: "無洩漏完成雜訊資料清洗並通過 Chapter 1", iconName: "wand.and.stars"),
        Achievement(id: "ach_xor_breaker", title: "破除線性迷思", description: "成功以神經網路突破 XOR 非線性任務（Chapter 2）", iconName: "brain.head.profile"),
        Achievement(id: "ach_overfit_tamer", title: "過擬合馴服者", description: "偵測並改善過擬合曲線（Chapter 4）", iconName: "chart.line.uptrend.xyaxis"),
        Achievement(id: "ach_recall_guardian", title: "少數類守護者", description: "在不平衡任務兼顧高 Recall 與 Precision（Chapter 5）", iconName: "slider.horizontal.3"),
        Achievement(id: "ach_awakened", title: "AI Awakening", description: "通過 Chapter 6 完整生命週期與 Research Defense", iconName: "rosette"),
        Achievement(id: "ach_challenger", title: "限時研究員", description: "在 Challenge Mode 提交一份有效高分成績", iconName: "timer")
    ]
}
