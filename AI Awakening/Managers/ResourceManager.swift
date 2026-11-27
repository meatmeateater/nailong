import Foundation

/// Data operation & compute resource cost table and safe deduction helper (Section 10).
public enum DataOperationKind: String, CaseIterable, Sendable {
    case collectStandard50
    case collectHighQuality50
    case reviewLabels20
    case relabelOne
    case removeDuplicates
    case handleMissing
    case balanceClasses20

    public var creditCost: Int {
        switch self {
        case .collectStandard50: return 60
        case .collectHighQuality50: return 120
        case .reviewLabels20: return 20
        case .relabelOne: return 2
        case .removeDuplicates: return 5
        case .handleMissing: return 5
        case .balanceClasses20: return 50
        }
    }

    public var title: String {
        switch self {
        case .collectStandard50: return "蒐集 50 筆一般資料"
        case .collectHighQuality50: return "蒐集 50 筆高品質資料"
        case .reviewLabels20: return "檢查 20 筆資料標註"
        case .relabelOne: return "修正一筆標註"
        case .removeDuplicates: return "移除重複資料"
        case .handleMissing: return "處理缺失資料"
        case .balanceClasses20: return "補充 20 筆少數類別資料"
        }
    }
}

/// Manages Research Credits & Compute Units strictly preventing negative balances.
public struct ResourceManager: Sendable {
    public private(set) var researchCredits: Int
    public private(set) var computeUnits: Int
    public private(set) var simulatedCreditsSpent: Int
    public private(set) var simulatedComputeSpent: Int
    public let isUnlimitedMode: Bool

    public init(credits: Int, computeUnits: Int, isUnlimitedMode: Bool) {
        self.researchCredits = max(0, credits)
        self.computeUnits = max(0, computeUnits)
        self.simulatedCreditsSpent = 0
        self.simulatedComputeSpent = 0
        self.isUnlimitedMode = isUnlimitedMode
    }

    public func canAffordCredits(_ cost: Int) -> Bool {
        isUnlimitedMode || researchCredits >= max(0, cost)
    }

    public func canAffordCompute(_ cost: Int) -> Bool {
        isUnlimitedMode || computeUnits >= max(0, cost)
    }

    @discardableResult
    public mutating func spendCredits(_ cost: Int) -> Bool {
        let amount = max(0, cost)
        if isUnlimitedMode {
            simulatedCreditsSpent += amount
            return true
        }
        guard researchCredits >= amount else { return false }
        researchCredits = max(0, researchCredits - amount)
        simulatedCreditsSpent += amount
        return true
    }

    @discardableResult
    public mutating func spendCompute(_ cost: Int) -> Bool {
        let amount = max(0, cost)
        if isUnlimitedMode {
            simulatedComputeSpent += amount
            return true
        }
        guard computeUnits >= amount else { return false }
        computeUnits = max(0, computeUnits - amount)
        simulatedComputeSpent += amount
        return true
    }

    /// Applies GPU Budget Cut random event (10–20% cut of remaining compute), never dropping below 0.
    public mutating func applyBudgetCut(fraction: Double) -> Int {
        let clamped = min(0.5, max(0.0, fraction))
        if isUnlimitedMode { return 0 }
        let cut = max(0, Int((Double(computeUnits) * clamped).rounded()))
        computeUnits = max(0, computeUnits - cut)
        return cut
    }
}
