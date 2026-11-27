import XCTest
@testable import AIAwakening

final class DatasetEngineTests: XCTestCase {

    func testDeterministicGenerationWithSameSeed() {
        let mission = MissionEngine.fallbackMissions.first { $0.id == "ch1" }!
        let ds1 = DatasetEngine.generateDataset(mission: mission, seed: 424242)
        let ds2 = DatasetEngine.generateDataset(mission: mission, seed: 424242)

        XCTAssertEqual(ds1.samples.count, ds2.samples.count)
        XCTAssertEqual(ds1.samples.map(\.featureX), ds2.samples.map(\.featureX))
        XCTAssertEqual(ds1.samples.map(\.observedLabel), ds2.samples.map(\.observedLabel))
    }

    func testImbalancedDatasetApproximately90Negative10Positive() {
        let ds = DatasetEngine.generateCustomDataset(
            type: .imbalanced,
            baseRule: .linear,
            count: 300,
            noiseRatio: 0.0,
            duplicateRatio: 0.0,
            missingRatio: 0.0,
            splitRatio: .r60_20_20,
            preSplit: true,
            seed: 999
        )
        let posCount = ds.samples.filter { $0.trueLabel == 1 }.count
        let posRatio = Double(posCount) / Double(ds.samples.count)
        XCTAssertEqual(posRatio, 0.10, accuracy: 0.03)
    }

    func testDuplicateCrossPartitionTriggersLeakageAndGroupAwarePreventsIt() {
        let raw = DatasetEngine.generateCustomDataset(
            type: .noisy,
            baseRule: .linear,
            count: 200,
            noiseRatio: 0.1,
            duplicateRatio: 0.15,
            missingRatio: 0.0,
            splitRatio: .r60_20_20,
            preSplit: false,
            seed: 1234
        )

        // Splitting without group awareness can scatter duplicates across partitions
        var foundLeakageOnNonGroupSplit = false
        for s in 1...10 {
            let ungrouped = DatasetEngine.splitDataset(raw, ratio: .r60_20_20, stratified: false, groupAware: false, seed: UInt64(s))
            if DatasetEngine.detectLeakage(ungrouped).hasLeakageRisk {
                foundLeakageOnNonGroupSplit = true
                break
            }
        }
        XCTAssertTrue(foundLeakageOnNonGroupSplit)

        // Group-aware split keeps duplicates in the same partition
        let grouped = DatasetEngine.splitDataset(raw, ratio: .r60_20_20, stratified: true, groupAware: true, seed: 555)
        XCTAssertFalse(DatasetEngine.detectLeakage(grouped).hasLeakageRisk)

        // Remove duplicates eliminates duplicates completely
        let cleaned = DatasetEngine.removeDuplicates(dataset: raw)
        XCTAssertGreaterThan(cleaned.removedCount, 0)
        XCTAssertEqual(DatasetEngine.evaluateHealth(cleaned.dataset).duplicateCount, 0)
    }

    func testTrainingOnlyImputationAndClassBalancing() {
        let ds = DatasetEngine.generateCustomDataset(
            type: .imbalanced,
            baseRule: .linear,
            count: 200,
            noiseRatio: 0.0,
            duplicateRatio: 0.0,
            missingRatio: 0.10,
            splitRatio: .r60_20_20,
            preSplit: true,
            seed: 777
        )
        let initialValCount = ds.validationSamples.count
        let initialTestCount = ds.testSamples.count
        let initialTrainCount = ds.trainingSamples.count

        let imputed = DatasetEngine.handleMissingValues(dataset: ds, strategy: .imputeTrainingMean)
        XCTAssertGreaterThan(imputed.handledCount, 0)
        XCTAssertEqual(DatasetEngine.evaluateHealth(imputed.dataset).missingValueCount, 0)

        let balanced = DatasetEngine.balanceClasses(dataset: imputed.dataset, supplementCount: 20, seed: 777)
        XCTAssertEqual(balanced.trainingSamples.count, initialTrainCount + 20)
        XCTAssertEqual(balanced.validationSamples.count, initialValCount)
        XCTAssertEqual(balanced.testSamples.count, initialTestCount)
    }

    func testInsufficientDataWarnings() {
        let unsplit = DatasetEngine.generateCustomDataset(
            type: .linear,
            baseRule: .linear,
            count: 30,
            noiseRatio: 0,
            duplicateRatio: 0,
            missingRatio: 0,
            preSplit: false,
            seed: 10
        )
        let health = DatasetEngine.evaluateHealth(unsplit)
        XCTAssertFalse(health.isValidForTraining)
        XCTAssertFalse(health.warnings.isEmpty)
    }
}
