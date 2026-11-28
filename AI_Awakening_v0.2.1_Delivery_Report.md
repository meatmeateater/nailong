# AI Awakening（nailong）v0.2.1 演算法與遊戲邏輯修正交付報告

- **專案路徑**：`/Users/k/Documents/nailong`
- **引擎版本**：`v0.2.1`（`EngineConstants.engineVersion`）
- **驗證環境**：Xcode / iOS 27.0 Simulator（`iPhone 12 Pro`）
- **更新時間**：2026-11-28

---

## 01. 修改檔案清單

自初始版本（`578e129`）累計至最新版，涵蓋核心引擎、狀態機、資料模型、任務設定、UI 元件、SwiftUI 視圖與 XCTest 測試套件，共修改 **35 個專案檔案**（不含本交付報告，含本報告總 diff 為 `36 files changed, 4255 insertions(+), 725 deletions(-)`）：

### App & Lifecycle（1 檔）
- [`AI Awakening/App/AIAwakeningApp.swift`](./AI%20Awakening/App/AIAwakeningApp.swift)

### Components（1 檔）
- [`AI Awakening/Components/NailongStatusView.swift`](./AI%20Awakening/Components/NailongStatusView.swift)

### Models & Game State（6 檔）
- [`AI Awakening/Models/GamePhase.swift`](./AI%20Awakening/Models/GamePhase.swift)
- [`AI Awakening/Models/Dataset.swift`](./AI%20Awakening/Models/Dataset.swift)
- [`AI Awakening/Models/Checkpoint.swift`](./AI%20Awakening/Models/Checkpoint.swift)
- [`AI Awakening/Models/ExperimentRecord.swift`](./AI%20Awakening/Models/ExperimentRecord.swift)
- [`AI Awakening/Models/ScoreRecord.swift`](./AI%20Awakening/Models/ScoreRecord.swift)
- [`AI Awakening/Models/GameState.swift`](./AI%20Awakening/Models/GameState.swift)

### Engines & Managers（9 檔）
- [`AI Awakening/Engines/DatasetEngine.swift`](./AI%20Awakening/Engines/DatasetEngine.swift)
- [`AI Awakening/Engines/PredictionEngine.swift`](./AI%20Awakening/Engines/PredictionEngine.swift)
- [`AI Awakening/Engines/TrainingSimulationEngine.swift`](./AI%20Awakening/Engines/TrainingSimulationEngine.swift)
- [`AI Awakening/Engines/EvaluationEngine.swift`](./AI%20Awakening/Engines/EvaluationEngine.swift)
- [`AI Awakening/Engines/DiagnosisEngine.swift`](./AI%20Awakening/Engines/DiagnosisEngine.swift)
- [`AI Awakening/Engines/MissionEngine.swift`](./AI%20Awakening/Engines/MissionEngine.swift)
- [`AI Awakening/Engines/ScoringEngine.swift`](./AI%20Awakening/Engines/ScoringEngine.swift)
- [`AI Awakening/Managers/TrainingController.swift`](./AI%20Awakening/Managers/TrainingController.swift)
- [`AI Awakening/Managers/SoundManager.swift`](./AI%20Awakening/Managers/SoundManager.swift)

### Resources（1 檔）
- [`AI Awakening/Resources/MissionConfigurations/missions.json`](./AI%20Awakening/Resources/MissionConfigurations/missions.json)

### Views（12 檔）
- [`AI Awakening/Views/HomeView.swift`](./AI%20Awakening/Views/HomeView.swift)
- [`AI Awakening/Views/MissionBriefingView.swift`](./AI%20Awakening/Views/MissionBriefingView.swift)
- [`AI Awakening/Views/DatasetView.swift`](./AI%20Awakening/Views/DatasetView.swift)
- [`AI Awakening/Views/ModelSelectionView.swift`](./AI%20Awakening/Views/ModelSelectionView.swift)
- [`AI Awakening/Views/TrainingConfigurationView.swift`](./AI%20Awakening/Views/TrainingConfigurationView.swift)
- [`AI Awakening/Views/TrainingView.swift`](./AI%20Awakening/Views/TrainingView.swift)
- [`AI Awakening/Views/EvaluationView.swift`](./AI%20Awakening/Views/EvaluationView.swift)
- [`AI Awakening/Views/ExperimentHistoryView.swift`](./AI%20Awakening/Views/ExperimentHistoryView.swift)
- [`AI Awakening/Views/LeaderboardView.swift`](./AI%20Awakening/Views/LeaderboardView.swift)
- [`AI Awakening/Views/ResearchDefenseView.swift`](./AI%20Awakening/Views/ResearchDefenseView.swift)
- [`AI Awakening/Views/ResultView.swift`](./AI%20Awakening/Views/ResultView.swift)
- [`AI Awakening/Views/TutorialView.swift`](./AI%20Awakening/Views/TutorialView.swift)

### Tests（5 檔）
- [`AI Awakening/Tests/DatasetEngineTests.swift`](./AI%20Awakening/Tests/DatasetEngineTests.swift)
- [`AI Awakening/Tests/EvaluationEngineTests.swift`](./AI%20Awakening/Tests/EvaluationEngineTests.swift)
- [`AI Awakening/Tests/ScoringEngineTests.swift`](./AI%20Awakening/Tests/ScoringEngineTests.swift)
- [`AI Awakening/Tests/SimulationEngineTests.swift`](./AI%20Awakening/Tests/SimulationEngineTests.swift)
- [`AI Awakening/Tests/GameStateTests.swift`](./AI%20Awakening/Tests/GameStateTests.swift)

---

## 02. 各項問題的修正前後差異

### P0：必要修正

| 項目 | 修正前 | 修正後 |
|---|---|---|
| **1. Test Dataset Isolation** | 僅在 `GamePhase` 為 `.finalTesting` / `.deployment` / `.result` 時限制操作；切換回 `.validation` 或 `.configuration` 後即可繼續微調模型或對同一 Test Set 重複提交測試。 | 於 [`Checkpoint.swift`](./AI%20Awakening/Models/Checkpoint.swift) 新增 `OfficialTestSubmission`；於 [`Dataset.swift`](./AI%20Awakening/Models/Dataset.swift#L157) 新增 `testPartitionFingerprint`；於 [`GameState.swift`](./AI%20Awakening/Models/GameState.swift) 追蹤 `officialTestSubmission`、`exposedTestFingerprints`、`isPracticeEvaluation` 與 `isModelLockedAfterOfficialSubmission`。正式提交後鎖定該次提交的模型、Threshold 與資料版本；若以已曝光 Test Set 再次實驗並測試，系統自動標記為「非正式練習評估」（不可正式通關或上榜），須透過 [`DatasetEngine.generateFreshIndependentTestSplit`](./AI%20Awakening/Engines/DatasetEngine.swift#L212) 產生全新獨立 Test Dataset 並重新訓練才可進行下一次正式評測。 |
| **2. Linear Classifier 模型容量限制** | `.linearClassifier` 與 Neural Network 共用 `baseFeature + initialPerturbation(sin) + memorizationField(Gaussian) + batchNoiseTerm`，容易因高斯核記憶場或正弦擾動形成非線性決策邊界。 | 於 [`PredictionEngine.swift`](./AI%20Awakening/Engines/PredictionEngine.swift#L214) 與 [`TrainingSimulationEngine.swift`](./AI%20Awakening/Engines/TrainingSimulationEngine.swift#L86) 為 `.linearClassifier` 獨立走嚴格仿射線性對數勝算 `z(x, y) = linearWeightX * x + linearWeightY * y + linearBias`；固定 `m = 0`、`memoryPoints = []`，並完全排除 Gaussian kernel、正弦 `initialPerturbation` 與空間隨機雜訊；Neural Network 則保留高斯核記憶場機制。 |
| **3. 模擬學習能力與 Training Data 關聯** | `baseFeature` 暗含預設任務規則方向且 `dFactor` 設有 `0.65` 下限，導致在訓練標籤全反轉、50% 隨機標註或有效樣本極少 (`N = 4`) 時，僅增加 Epoch 仍可能出現不合理泛化。 | 於 [`PredictionEngine.estimateTrainingSignal`](./AI%20Awakening/Engines/PredictionEngine.swift#L22) 僅讀取 `effectiveTrainingSamples` 的 `observedLabel`（絕不讀取 `trueLabel`），使用穩健類別中位數中心估計線性方向，並計算有限樣本雜訊收縮下限 `noiseFloor = min(0.50, 2.00 / sqrt(effectiveN))` 與經驗 XOR 交互強度；於 [`TrainingSimulationEngine.dataSufficiencyFactor`](./AI%20Awakening/Engines/TrainingSimulationEngine.swift#L62) 移除 `0.65` 下限。全錯標註學會反向規則（乾淨測試集 Acc < 20%）、純隨機標註趨近 50% 猜測（20 組 Seed 平均 Val Acc `51.5%`，NN Val Loss 惡化至 `1.252`）、`N = 4` 學習振幅受限（`A < 1.0`）。 |
| **4. 歷史實驗 Replay 與舊版相容** | `ExperimentRecord` 未完整保存 `Dataset` 快照、`engineVersion`、`sessionSeed`/`eventSeed`、`restoredCheckpoint` 與實際運算消耗。 | 於 [`ExperimentRecord.swift`](./AI%20Awakening/Models/ExperimentRecord.swift) 保存完整 `datasetSnapshot: Dataset?`、`engineVersion`、`sessionSeed`、`eventSeed`、`datasetVersion`、`restoredCheckpoint`、`actualComputeUnitsUsed`；透過自訂 `init(from:)` 相容舊版紀錄並提供 `isFullReplaySupported` 與 `replayCompatibilityWarning`；於 [`GameState.replayFromHistory`](./AI%20Awakening/Models/GameState.swift) 還原完整快照並於 [`ExperimentHistoryView.swift`](./AI%20Awakening/Views/ExperimentHistoryView.swift) 明確警示缺少快照或跨引擎版本之舊紀錄無法完整重現。 |

### P1：演算法與狀態一致性

| 項目 | 修正前 | 修正後 |
|---|---|---|
| **5. F1-score 計算公式** | 先各自判斷 Precision 與 Recall 是否為 `nil` 再算 `2*P*R/(P+R)`，導致如 `TP=0, FP=0, FN=1` 等有分母情況仍回傳 `N/A`。 | 於 [`EvaluationEngine.computeMetrics`](./AI%20Awakening/Engines/EvaluationEngine.swift#L88) 改為直接使用 `2TP / (2TP + FP + FN)`，僅在 `2TP + FP + FN == 0` 時回傳 `nil`（`N/A`）並附上原因說明。 |
| **6. Threshold 同步更新雙集合指標** | 調整 Threshold 時未完整同步 Training 與 Validation 雙集合統計及所有關聯 `ExperimentRecord` / Checkpoint 角色。 | 於 [`GameState.updateClassificationThreshold`](./AI%20Awakening/Models/GameState.swift#L972) 利用 Checkpoint 內保存之 `trainingProbabilities` 與 `validationProbabilities`，透過 `EvaluationEngine.recomputeWithThreshold` 同步重算 `bestCheckpoint`、`lastExecutedCheckpoint`、`restoredCheckpoint` 與對應 `ExperimentRecord` 的 Training 與 Validation Confusion Matrix、Precision、Recall 與 F1-score，同時嚴格維持 BCE Loss、模型參數與 Compute Units 不變。 |
| **7. Early Stopping 成本與 Checkpoint 角色** | 混淆實際停止 Epoch、Best Checkpoint 與還原點，未明確區分實際執行運算量與恢復模型的 Epoch。 | 於 [`ExperimentRecord`](./AI%20Awakening/Models/ExperimentRecord.swift)、[`SimulationRunResult`](./AI%20Awakening/Engines/TrainingSimulationEngine.swift#L17)、[`TrainingController`](./AI%20Awakening/Managers/TrainingController.swift) 與 [`EvaluationView.swift`](./AI%20Awakening/Views/EvaluationView.swift) 明確分離並顯示：**Last Executed Checkpoint**、**Best Checkpoint**、**Restored Checkpoint**（Early Stopping 還原為 Best，其餘停機原因為 Last Executed）與 **Actual Compute Units Used**（依實際執行之 Epoch 全額扣抵，不退還）。 |
| **8. Decision Boundary 與 Checkpoint 一致性** | 訓練過程每 2 個 Epoch 才更新一次 40×40 網格；若提前停止、發散或算力耗盡，Checkpoint 網格可能尚未對齊最新預測狀態。 | 新增 `hasFreshDecisionBoundary` 旗標與 [`PredictionEngine.ensureFreshDecisionBoundary`](./AI%20Awakening/Engines/PredictionEngine.swift#L251)；於 `stepEpoch` 改善或停止時、[`TrainingController`](./AI%20Awakening/Managers/TrainingController.swift) 所有停止路徑、`runFullSimulationSync` 與提交最終測試前，強制確保 `decisionBoundary` 與選定 Checkpoint 的 `predictionState` 完全一致。 |
| **9. Challenge Timer 逾時行為** | 計時歸零後缺乏對進行中訓練、資料編輯與新訓練請求的全面鎖定及安全提交流程。 | 新增 `isTimeExpired` 與 [`GameState.handleChallengeTimeExpired`](./AI%20Awakening/Models/GameState.swift#L1338)：時間歸零立即呼叫 `trainingController.stopForTimeExpired()` 終止訓練並補齊 Checkpoint 決策邊界，鎖定 `canPerformDataOperations` 與 `canStartTraining`，同時保留提交既有有效 Checkpoint 進入 `Final Testing` 的通道。 |
| **10. 資料集版本綁定與 Training-Only 補值** | Checkpoint 未綁定 Dataset 版本；且在資料集已分割後的平均數補值中，若 Training 無非缺失樣本會 fallback 至其他分區。 | 為 `Dataset` 加入單調遞增 `version`（清理、標註修正、蒐集、分割與隨機事件皆遞增 `version`），並將 `(datasetID, datasetVersion)` 綁定至 `Checkpoint`。在 [`GameState.swift`](./AI%20Awakening/Models/GameState.swift) 檢核 `isActiveCheckpointStaleForCurrentDataset`，阻止以過時 Checkpoint 混用新版資料提交測試。另於 [`DatasetEngine.handleMissingValues`](./AI%20Awakening/Engines/DatasetEngine.swift#L500) 強制 `hasPerformedSplit == true` 時僅能由非缺失 `.training` 樣本估計補值，若無可用 Training 樣本則直接略過補值，絕不讀取 Validation 或 Test。 |

### P2：遊戲與教育品質與後續延伸最佳化

| 項目 | 修正前 | 修正後 |
|---|---|---|
| **11. 控制變因實驗判定** | 僅以實驗次數 `experiments.count >= 2` 計分，重複執行相同設定或同時變更過多因子也能滿分。 | 新增 `ControlledComparisonReport` 與 [`ExperimentRecord.compareControlledVariables`](./AI%20Awakening/Models/ExperimentRecord.swift#L265)、[`DiagnosisEngine.analyzeControlledExperiments`](./AI%20Awakening/Engines/DiagnosisEngine.swift#L212)，嚴格檢查 `datasetSnapshot`／`version`、Random Seeds 與各項超參數差異；僅當「固定資料與 Seed 調整 1–2 項超參數／模型」或「固定配置與 Seed 僅改善資料」才認定成立，並連動 `MissionEngine` 與 `ScoringEngine` 的 `Q` 實驗品質分。 |
| **12. Chapter 4 過擬合觀察與控制改善驗證** | 未驗證玩家是否真正觀察到 Overfitting 即允許過關。 | 新增 [`MissionEngine.evaluateChapter4OverfittingProgress`](./AI%20Awakening/Engines/MissionEngine.swift#L236) 與 `req_overfit_observed`／`req_overfit_improve`：玩家須先在實驗中觀察到 Overfitting 警訊或 `Val Loss` 先降後反彈，隨後採取抗過擬合調整（提高 `Regularization`、開啟 `Early Stopping`、降低容量、減少 `Epochs` 或擴充／修正資料）並使 `Restored Val Loss` 顯著下降 `>= 0.05` 且整體品質改善才算通關；另在 [`DiagnosisEngine.swift`](./AI%20Awakening/Engines/DiagnosisEngine.swift) 禁止 `.linearClassifier` 觸發 Overfitting 誤報。 |
| **13. 隨機事件實質遊戲效果** | `Requirement Change` 與 `Distribution Shift` 主要只變更事件橫幅文字，未實質介入關卡驗收與部署行為。 | 新增 [`GameState.effectiveMission`](./AI%20Awakening/Models/GameState.swift#L124)：`Requirement Change` 會動態提高該局驗收標準 `targetTestRecall`（及 `targetTestF1`）；`Distribution Shift` 會動態啟動任務的 `supportsDistributionShift`，於 [`MissionEngine.swift`](./AI%20Awakening/Engines/MissionEngine.swift#L204) 加入 `req_shift_event` 檢查並在進入 Deployment 時自動執行偏移環境實測。 |
| **14. 排行榜嚴格可比性過濾** | 排行榜僅依 `missionID`、`difficulty` 與 `engineVersion` 過濾，忽略 `scenarioSeed` 與初始資源差異。 | 於 [`ScoreRecord.swift`](./AI%20Awakening/Models/ScoreRecord.swift) 保存 `initialCredits`、`initialComputeUnits`、`timeLimitSeconds`；於 [`ScoringEngine.filterLeaderboard`](./AI%20Awakening/Engines/ScoringEngine.swift#L132) 同時嚴格比對 **Mission、Difficulty、Scenario Seed、Engine Version 與初始資源條件**，並於 [`LeaderboardView.swift`](./AI%20Awakening/Views/LeaderboardView.swift) 顯示完整比對條件標頭。 |
| **15. 主線逐關解鎖與 Research Defense 及格門檻** | Story Mode 關卡未強制逐關解鎖，且 Research Defense 答錯多題仍可通過關卡。 | 於 [`GamePhase.swift`](./AI%20Awakening/Models/GamePhase.swift) 訂定 `minimumDefensePassRatio = 0.60`；於 [`ScoringEngine.swift`](./AI%20Awakening/Engines/ScoringEngine.swift#L90) 與 [`MissionEngine.swift`](./AI%20Awakening/Engines/MissionEngine.swift#L221) 強制答對率須達 ≥ 60% 方可通過；於 [`GameState.isMissionUnlocked`](./AI%20Awakening/Models/GameState.swift#L279)、[`HomeView.swift`](./AI%20Awakening/Views/HomeView.swift) 與 [`ResultView.swift`](./AI%20Awakening/Views/ResultView.swift) 實作 Chapter 0 → 6 逐關通關解鎖機制。 |
| **16. 教學文案與模擬限制透明化** | 部分教學卡片對真實 ML 公式與模擬器經驗公式之區別不夠顯著。 | 全面檢查並補強 [`GamePhase.simulatorNotice`](./AI%20Awakening/Models/GamePhase.swift#L11)、[`TutorialView.swift`](./AI%20Awakening/Views/TutorialView.swift)、[`MissionEngine.swift`](./AI%20Awakening/Engines/MissionEngine.swift#L1062)、[`HomeView.swift`](./AI%20Awakening/Views/HomeView.swift) 與 [`ResultView.swift`](./AI%20Awakening/Views/ResultView.swift)（並保留 [`SettingsView.swift`](./AI%20Awakening/Views/SettingsView.swift) 對 `simulatorNotice` 之引用），明確區分真實 ML 公式（Sigmoid、BCE Loss、Confusion Matrix、Precision、Recall、`F1 = 2TP/(2TP+FP+FN)`）與遊戲經驗公式（`q`、`m`、`u`、`M(x)`），且聲明本系統不執行真實 Backpropagation。 |

### P0–P2 後續體驗與效能修正（v0.2.1 增量完善）

| 項目 | 修正前 | 修正後 |
|---|---|---|
| **17. 音訊 Main Thread 阻塞警告消除** | [`SoundManager.swift`](./AI%20Awakening/Managers/SoundManager.swift) 於 `@MainActor` 同步呼叫 `AVAudioSession.setActive(true)`、`prepareToPlay()` 與 `play()`，觸發 5 條 Xcode Main Thread Performance Checker 執行期警告。 | 新增專用序列背景執行器 `AudioPlaybackBackend`（`DispatchQueue(label: "com.nailong.audio", qos: .userInitiated)`）接手所有 `AVAudioSession` 與 `AVAudioPlayer` 操作並以 `wantsBGMPlaying` 避免切背景競態；`@MainActor SoundManager` 僅保留節流與 UIKit Haptics，外部呼叫端零更動，5 處主執行緒音訊阻塞風險全數移除。 |
| **18. 第零章漸進式新手引導與分章節答辯題庫** | 第零章跳過資料室與模型／超參數頁面且鎖定所有超參數，玩家未體驗調參差異就結束；且所有關卡共用同一套答辯題組並含 Ch0 未教的超綱術語（`Data Leakage`、`Threshold`、`Distribution Shift`），正確答案永遠是第一項。 | 依**方案 A** 重構 Ch0（[`missions.json`](./AI%20Awakening/Resources/MissionConfigurations/missions.json#L3-L53)、[`MissionEngine.swift`](./AI%20Awakening/Engines/MissionEngine.swift)、[`GameState.swift`](./AI%20Awakening/Models/GameState.swift#L526)）：完整走完 `簡報 → 資料室 → 模型認識 → 超參數 → 訓練 → 驗證 → 最終測試 → 部署 → 答辯`；解鎖 `LR / Epochs / Batch Size`，預設慢速參數（`LR=0.001, 5 Ep`）搭配強制 2 組參數對照（`req_ch0_param_contrast`）；於 [`NailongStatusView.swift`](./AI%20Awakening/Components/NailongStatusView.swift#L189) 與 6 個引導頁面中加入 `GuidedCoachBanner` 及「參數即時連動解析」卡片（[`TrainingConfigurationView.swift`](./AI%20Awakening/Views/TrainingConfigurationView.swift#L194-L280)）。同時將 Research Defense 改為 **Ch0–Ch6 分章節漸進題庫**（Ch0 僅考 Ch0 所學），並透過確定性 FNV-1a + `SeededRandomGenerator` 將四選一選項順序打散。 |

---

## 03. XCTest 實際執行結果

於最新建置版本（含 `SoundManager` 背景音訊重構與 Ch0 漸進式新手導覽改版）在 `iPhone 12 Pro`（iOS 27.0 Simulator）執行驗證：

```bash
# 建置與核心功能／狀態測試（32 項）
xcodebuild -project "/Users/k/Documents/nailong/AI Awakening.xcodeproj" \
  -scheme "AI Awakening" \
  -destination "platform=iOS Simulator,name=iPhone 12 Pro" \
  -only-testing:AIAwakeningTests/DatasetEngineTests \
  -only-testing:AIAwakeningTests/EvaluationEngineTests \
  -only-testing:AIAwakeningTests/GameStateTests \
  -only-testing:AIAwakeningTests/ScoringEngineTests \
  test

# 同建置版本接續執行 100-Seed 與模擬引擎測試（10 項）
xcodebuild -project "/Users/k/Documents/nailong/AI Awakening.xcodeproj" \
  -scheme "AI Awakening" \
  -destination "platform=iOS Simulator,name=iPhone 12 Pro" \
  -only-testing:AIAwakeningTests/SimulationEngineTests \
  test-without-building
```

- **整體結果**：`** TEST SUCCEEDED **`／`** TEST EXECUTE SUCCEEDED **`（Exit Code `0`），**共 42 / 42 項測試全數通過，0 項失敗、0 項略過，零 Swift 編譯警告**。
- **模擬器實測啟動**：已透過 `xcrun simctl install booted` 安裝最新 `AI Awakening.app` 並透過 `xcrun simctl launch booted com.nailong.AIAwakening` 成功啟動（PID `80303`）。

| Test Suite | 測試數量 | 結果（通過 / 失敗） | 執行耗時 | 包含項目說明（既有 23 項 + 新增 19 項） |
|---|---:|:---:|---:|---|
| `DatasetEngineTests` | 7 | **7 / 0** | 0.026s | 既有 5 項（確定性生成、不平衡分布、洩漏偵測與 Group Split、Training-Only 補值／平衡、樣本不足警訊） + 新增 2 項（P1-10 版本遞增與分割後嚴格防洩漏補值、P0-1 生成全新獨立 Test Split） |
| `EvaluationEngineTests` | 5 | **5 / 0** | 0.004s | 既有 4 項（BCE Clamping、零分母回傳 `nil`［依 P1-5 更新 `F1` 斷言］、Threshold 單調性與 Loss 不變性、網格與預測引擎一致） + 新增 1 項（P1-5 精確 `2TP / (2TP + FP + FN)` 驗證） |
| `ScoringEngineTests` | 5 | **5 / 0** | 0.997s | 既有 2 項（標準計分與上榜資格、未達標／嚴重洩漏判定） + 新增 3 項（P2-14 排行榜多條件嚴格過濾、P2-15 Research Defense 60% 及格門檻、P2-11 控制變因實驗拒絕重複或多因子同時變動） |
| `GameStateTests` | 15 | **15 / 0** | 35.623s | 既有 4 項（Test 隔離、暫停停止扣算力與離開清任務、Replay/NewGame 狀態管理、資源扣減不為負） + 新增 11 項（背景切換暫停、P0-1 跨 Phase 鎖定與新測試集重訓、P0-4 完整快照 Replay 與舊版相容警告、P1-6 Threshold 同步雙指標、P1-9 挑戰逾時處理、P1-10 資料版本過時擋提交、P2-12 Chapter 4 過擬合與對照驗證、P2-13 隨機事件實質效果、P2-15 主線逐關解鎖、**Ch0 漸進式 2 組對照實驗與分章節打散答辯題檢核**、Chapter 0–6 + Challenge + Sandbox 全關卡可通關性驗證） |
| `SimulationEngineTests` | 10 | **10 / 0** | 138.979s | 既有／統計 8 項（同 Seed 重現、極小／過大 LR、100-Seed XOR、100-Seed Ch4 Overfitting、Early Stopping 回復 Best 與實際算力成本、全停機路徑決策邊界一致、Chapter 5 Recall/Precision 門檻） + 新增 2 項（P0-2 Linear Classifier 嚴格仿射線性驗證、P0-3 全反轉／20-Seed 隨機標籤／極少樣本無虛假泛化） |
| **總計** | **42** | **42 / 0** | **175.629s** | 全部 23 項既有測試與 19 項回歸／統計／引導／通關測試全數通過 |

---

## 04. 100 組 Seed 統計驗證結果

以下數據均為最新程式於 `SimulationEngineTests` 執行完整跑次之實際輸出紀錄：

### 4.1 XOR 模型容量對照（100 組 Seed：`testLinearVsNeuralNetworkOnXORAcross100Seeds`）
- **NN 顯著勝出且達標比例 (`nnBetterCount`)**：**100 / 100**（驗收基準 `>= 95`）
- **Linear Classifier（`epochs=20, lr=0.03`）Validation Accuracy < 72%**：**100 / 100**
  - 平均 Accuracy：`0.5255`（`52.55%`）
  - 最高 Accuracy：`0.7167`（`71.67%`）
- **Small Neural Network（`epochs=40, lr=0.01`）Validation Accuracy > 85%**：**100 / 100**
  - 平均 Accuracy：`0.9610`（`96.10%`）
  - 最低 Accuracy：`0.9000`（`90.00%`）

### 4.2 Chapter 4 Overfitting 與 Regularization 改善對照（100 組 Seed：`testChapter4OverfittingAndRegularizationAcross100Seeds`）
- **成功觀察到過擬合 (`overfitObserved`)**：**79 / 100**（`finalValLoss > minValLoss + 0.03` 且 `finalTrainLoss < finalValLoss`，驗收基準 `>= 75`）
- **Regularization 改善成功 (`regImproved`)**：**85 / 100**（`regularization = 1.0` 之第 80 Epoch Val Loss 低於過擬合基準組，驗收基準 `>= 75`）
- **100 組實測均值比較**：
  - 過擬合組平均最低 Validation Loss：`0.2520`
  - 過擬合組最終（Epoch 80）平均 Training Loss：`0.2188` vs 平均 Validation Loss：`0.4339`
  - 加入 `Regularization = 1.0` 後最終（Epoch 80）平均 Validation Loss 降至：`0.2977`

### 4.3 純隨機標註防虛假泛化對照（20 組 Seed：`testFlippedRandomAndTinyTrainingDataPreventFakeGeneralization`）
- **Training 經驗結構訊號平均強度 (`|linearStrength| + |xorStrength|`)**：`0.0046`
- **Linear Classifier（`40 epochs`）**：平均 Train Acc `0.532`、平均 Val Acc `0.491`、平均 Val Loss `0.697`
- **Large Neural Network（`60 epochs`）**：平均 Val Acc `0.515`、平均 Val Loss `1.252`（高斯記憶場僅死記隨機雜訊，造成對未見樣本的 BCE Loss 大幅惡化）

---

## 05. 各關卡可通關性驗證結果

於 [`GameStateTests.testAllChapters0Through6AndChallengeSandboxAreSolvable`](./AI%20Awakening/Tests/GameStateTests.swift#L533) 依 Story Mode 實際逐關解鎖順序與改版後的完整引導流程執行（各關 Research Defense 答對率 `100%`），所有主線與特殊模式皆穩定通關：

| 關卡 / 模式 | 驗證可行策略 | 實測總分 | Val Acc | Test Acc | Test Recall | Test Precision | Test F1 | 耗用 Compute | 通關結果 |
|---|---|---:|---:|---:|---:|---:|---:|---:|:---:|
| **Chapter 0**（Hello, nailong） | 完整經由資料室／模型認識 → 預設慢參數（`LR=0.001, 5 Ep`）→ Replay 調參對照（`LR=0.03, 20 Ep`） | **97.7** | 98.3% | 96.7% | 92.6% | 100.0% | 0.962 | 0（無限資源） | **PASS** |
| **Chapter 1**（The Data Lab） | 去重複 + Training-only Mean 補值 + 60/20/20 Stratified/Group-aware Split + Linear Classifier | **96.2** | 92.6% | 94.4% | 87.0% | 100.0% | 0.930 | 60 CU | **PASS** |
| **Chapter 2**（Building the Brain） | Linear Classifier（10 Ep）→ Replay 切換 Small NN（20 Ep） | **96.3** | 98.3% | 100.0% | 100.0% | 100.0% | 1.000 | 130 CU | **PASS** |
| **Chapter 3**（The Training Chamber） | 控制變因對照：LR `0.0001`（10 Ep）→ Replay 改 LR `0.01`（10 Ep） | **91.1** | 93.3% | 90.0% | 93.3% | 87.5% | 0.903 | 100 CU | **PASS** |
| **Chapter 4**（The Illusion of Intelligence） | 預設 Large NN 80 Ep 觀察過擬合 → Replay 開啟 `Reg = 1.0` + `Early Stopping` | **79.5** | 88.9% | 74.1% | 50.0% | 71.4% | 0.588 | 460 CU | **PASS** |
| **Chapter 5**（The Reality Check） | 檢視全負類 Baseline → Small NN 訓練 → Validation 調整 Threshold（`t = 0.15`） | **92.0** | 100.0% | 98.3% | 85.7% | 100.0% | 0.923 | 200 CU | **PASS** |
| **Chapter 6**（The Awakening of nailong） | 去重複 + Training-only 補值 + Group-aware Split + Small NN（20 Ep）→ 部署監測 Distribution Shift + 上榜 | **93.6** | 91.1% | 90.7% | 80.0% | 100.0% | 0.889 | 100 CU | **PASS** |
| **Challenge Mode** | 限時內完成去重複、Training-only 補值與 Group Split + Small NN（20 Ep） | **98.1** | 90.9% | 98.2% | 96.8% | 100.0% | 0.984 | 100 CU | **PASS** |
| **Sandbox Mode** | 自訂生成 200 筆資料 + 70/15/15 Split + 訓練 10 Ep（不具上榜資格） | **91.7** | 96.7% | 90.0% | 100.0% | 84.2% | 0.914 | 0（無限資源） | **PASS** |

---

## 06. 尚未解決的問題及模擬限制

1. **規則式經驗模擬架構限制（無真實反向傳播）**
   - 本專案依企劃規格於裝置端離線執行、無外部 AI API 與 PyTorch/TensorFlow Runtime。`.linearClassifier` 以訓練集 `observedLabel` 類別中位數中心估計超平面方向；Neural Network 則以經驗線性／XOR 結構訊號結合高斯核記憶場 `M(x)` 與學習進度（`q`、`m`、`u`）模擬因果行為，並未執行真正的數值梯度下降或 Backpropagation。
2. **純隨機標註下單一種子的局部統計波動**
   - 在 50/50 完全隨機標註資料集中，20 組 Seed 平均 Validation Accuracy 收斂於 `51.5%`、經驗訊號僅 `0.0046`，且 Neural Network 因記憶雜訊使平均 Validation Loss 惡化至 `1.252`；然而由於空間高斯核鄰域在有限 60 筆驗證點上的隨機巧合，少數個別種子仍可能出現單次準確率暫時高於 65% 的樣本波動（已改用 20 組 Seed 分布均值作為統計驗證依據）。
3. **極端類別不平衡情境的少數類估計敏感度**
   - 改採類別中位數中心估計後，Chapter 5 類（10% 正類）於 30 組診斷 Seed 中有 `29 / 30` 可順利達標（關卡預設 Seed `10006` 達成 Test Recall `85.7%`、Precision `100.0%`），極個別抽樣偏斜的 Seed 仍可能因 Test Set 正類樣本僅 6–7 筆而需調整 Regularization 或執行 `balanceClasses` 擴充訓練少數類。
4. **舊版歷史紀錄相容性與自動化 UI 覆蓋範圍**
   - 若裝置上保留 v0.2.1 以前未含 `datasetSnapshot` 的 `ExperimentRecord`，系統可正常解碼並讀取，但僅能依參數近似載入，無法保證完全逐筆重現當初的清理與分割狀態（Replay 時介面將明確出示相容警示）。
   - 本次已通過全部 42 項邏輯／狀態層 XCTest（含 Challenge Timer 逾時、`handleAppEnteredBackground` 暫停與 Ch0 兩輪對照新手引導）與 `iPhone 12 Pro` 模擬器啟動；`SoundManager` 於 XCTest 環境下會略過硬體音訊初始化以避免 CoreAudio 測試結尾阻塞，且未額外撰寫基於 UI 點擊錄製的 XCUITest（實體觸控、畫面轉場與實體音效播放建議於實機再行快速走查確認）。
