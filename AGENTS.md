# LabelPrinter 專案經驗

本檔案是給未來 agent 工作階段的專案記憶。改程式碼前先讀這裡。

## 架構速查

- `P1Label/Sources/LabelCanvas.swift` — 互動畫布。檔頭註解解釋了拖曳機制，**改拖曳相關程式碼前必讀**。
  v2（2026-11）起新增：多選框選、畫布內嵌文字編輯、滾輪/⌘滾輪/空白鍵平移縮放（§5.7），
  全部收進同一個靜態手勢面。整體文件寫入經 `doc` binding（ContentView 端接
  `PrintModel.applyCanvasWrite` 進復原堆疊）；選取狀態走 `selection`/`primaryID` 兩個 binding。
- `P1Label/Sources/CanvasResize.swift` — 右下角縮放控制點的純幾何映射（不依賴 SwiftUI，
  可單獨和 `LabelRenderer.swift` 一起編譯成探針/harness 驗證）。控制點跟手相關的改動先讀
  檔頭註解與坑 4。
- `P1Label/Sources/DesignSystem.swift` — 設計 token v2（docs/design-spec-v2.md §3.2）與
  共用控制項（StepperField/PickerField/PositionField/PillButton/IconButton/ZoomStepper）。
  取色一律走 `Design.*`，新程式碼禁止直接寫 `Color(red:green:blue:)`。
  顏色 token 都是亮/暗成對的動態色，主題（`ThemeSetting`）經 `NSApp.appearance` 切換；
  標籤紙與紙上的內容用固定色，不隨主題變化。
- `P1Label/Sources/Inspector.swift` — 右欄屬性檢查器（無選取=文件概要+份數/濃度，
  單選=元素屬性，多選=對齊/分布/刪除，底部=圖層清單+列印按鈕）。
- `P1Label/Sources/History.swift` — 快照式復原/重做堆疊（v2 §5.3）。文件寫入必須收斂到
  `PrintModel.mutate`（離散修改）或 `editText`（連續按鍵/滑桿合併為一筆復原）；
  畫布手勢經 `applyCanvasWrite`。繞過這些入口的寫入不會進復原堆疊。
- `P1Label/Sources/LabelBoards.swift` — 多畫版（`BoardSet`）、`.p1label` 檔案格式（`BoardFile`）與
  自動儲存（`BoardSession`，存於 `~/Library/Application Support/P1Label/session.json`，不再用
  UserDefaults；舊 key `P1Label.document` 唯讀，作為升級來源與備份）。`PrintModel.doc` 是目前畫版的
  計算屬性，每個畫版各有一份復原堆疊；切換目前畫版必須經 `changeBoards`（先提交未完成的文字編輯）。
  替元素/文件加欄位時用 `decodeIfPresent` + 預設值，舊檔案即可繼續開啟；只有舊版 app 會誤讀時才升
  `BoardFile.currentVersion`；數值欄位要在 `sanitized` 裡限制範圍（壞檔會讓 app 每次啟動都當掉）。
- `P1Label/Sources/LabelShapes.swift` — 內建幾何圖形（`ShapeKind`）。畫布與列印填滿同一條路徑；空心線條
  完全畫在框內，線寬不會讓圖形超出選取框。寬 = `size`，高 = `size × imageAspect`（與圖片共用縮放邏輯）。
  含圖形或旋轉的檔案寫成 version 2，其餘仍寫 version 1，舊版 app 可繼續開啟。
- `P1Label/Sources/ElementRotation.swift` — 旋轉。`rotation` 為順時針角度，繞內容中心；元素的
  x/y/`dotsWidth`/`dotsHeight` 是旋轉後內容的**直立外框**，所以吸附、對齊、框選、紙邊限制不用管角度。
  旋轉前的尺寸用 `contentSize`。90° 倍數逐點對應；圖片在 `imageBitmap` 裡先轉灰階再轉黑白點。
  未旋轉的元素必須保持列印位元組不變。
- `P1Label/Sources/BoardBar.swift` — 畫布上方的畫版標籤列，純介面。
- `P1Label/Sources/MainWindow.swift` — 主視窗骨架：48pt 頂部列 + 44pt 工具列 + 畫布區 +
  280(240–340)pt 檢查器 + 32pt 狀態列；裝置/紙張設定在 308pt popover 卡片。
  系統紅綠燈 + `WindowDragStrip`（僅頂部列轉送 performDrag，勿開
  `isMovableByWindowBackground`——會劫持畫布拖曳）。
- `P1Label/Sources/Strings.swift` + `L10n.swift` — 三語介面文案。新增介面文字一律在
  `Strings.swift` 加一條（簡體、繁體、英文缺一不可編譯），視圖裡只寫 `L.xxx`。
  不要把 `L.xxx` 快取進儲存屬性，也不要拿顯示文字做邏輯判斷（狀態用 `DeviceStatus`）。
  切換語言時不要寫 `AppleLanguages`：它會改變 CoreText 的中文備援字型，列印字形隨之變化。
- `P1Label/Sources/LPAPI.swift` — 列印協定編碼（逆向自 Detong lpapi-ble-uni SDK）。
- `P1Label/Sources/P1USB.swift` — libusb 傳輸。`sendPage` 的盲送節奏是經硬體驗證的設計，勿改。
- `P1Label/Sources/P1BLE.swift` — CoreBluetooth 藍牙傳輸（2026-11 實機驗證通過），與 P1USB
  共同遵循檔案內宣告的 `P1Transport` 協定（同步阻塞介面，PrintModel 從 detached task 驅動）。
  要點：GATT 拓撲按 DothanTech 參考（service FF00/FF02/FF01，備援 FFE0，UUID 不中再按
  特徵屬性兜底）；`sendPage` 保持 USB 驗證過的 512B/15ms 包絡（GATT 寫入按 MTU 拆分湊滿
  視窗再睡），寫入確認逾時單次重試（頁不能截斷，否則標籤機卡死到斷電）；調校常數集中在
  檔案頂部。裝置選擇：記住上次裝置 UUID 自動直連，唯一候選自動連線，多台彈出選單手選。
- `P1Label/Sources/PaperSizes.swift` — 紙張尺寸預設目錄：每種尺寸一條預設（寬/高/紙型/
  間隙/`leftPadDots` 校準值/`hardwareVerified`）。適配新紙張 = 在此加一條預設 → 實機校準
  `leftPadDots` → 回填該條並設 `hardwareVerified: true`，UI/算繪/拖曳上限自動跟隨。
  紙型（`isDieCut`）與間隙（`gapLenMM`）的事實來源在 `LabelDocument`、隨文件持久化
  （2026-11 稽核修復：原先只在 PrintModel，重新啟動後遺失，會按錯誤紙型實際列印）。
  使用者命名儲存的紙張是 `SavedPaper`（同檔案，存於 UserDefaults `P1Label.savedPapers`，app 級）；
  文件只複製數值並在 `presetID` 記下 id，數值被改過就不再視為該紙張，刪除不影響標籤。
- `tools/*.py` — 標籤機硬體工具：`print_test.py` 是 LPAPI 協定的 Python 參考實作
  （`calib_test.py`/`offset_test.py` import 它的 `Printer` 類別）；`calib_test.py` +
  `offset_test.py` = `leftPadDots` 實機校準（PaperSizes 適配新紙張流程用）；
  `probe.py` = 協定探測（真 CRC，逆向新指令用）。寫死路徑可接受。
  （2026-11 刪除了 drag_capture/drag_test2/drag_test3——UI 拖曳的早期人工測量指令稿，
  已被 `tools/drag_harness/` 取代，git 歷史 e307820 可找回。）
- `tools/drag_harness/` — 拖曳跟手率客觀測量環境（2026-11 由外部 AI 建構，結論已驗證）。
  原理：合成滑鼠事件拖曳 + 逐影格截圖 + 影像分析求「元素位移/游標位移」比率。
  實測基準：舊程式碼（手勢宿主每影格移動）ratio 平均 0.530、逐影格兩位置振盪；
  新程式碼（靜態手勢面）ratio 恆 1.000、落點零誤差。詳見該目錄 README 與
  `results/`（analysis_*.txt、drag_log.json）。重跑方法：整個目錄拷回
  `/tmp/p1harness` 後執行 `./run.sh <srcdir> <outdir>`；analyze.py 需帶 numpy 的
  python3（homebrew，非 /usr/bin/python3），PNG 備援模式下結果印到 stdout。
  注意：2026-11 起畫布新增吸附對齊（`LabelCanvas.snapped`），拖曳軌跡靠近對齊線時
  元素位移會被吸附修正——重跑 harness 與歷史基準對比前先考慮這一影響。
  另：v2 UI 重構後 `LabelCanvas` 簽名變為
  `LabelCanvas(model:doc:selection:primaryID:scale:spacePanning:snapEnabled:)`；
  harness 目錄內的凍結原始碼副本（baseline_src/multi_src/src_instr）不受影響，
  但要對最新程式碼重跑需先適配 HarnessMain 的呼叫與 PrintModel。

## 已踩過的坑（勿重蹈）

### 1. SwiftUI 拖曳不跟手：先查輸入端，再查算繪端

排查順序（按此順序，不要跳步）：

1. **手勢宿主視圖在拖曳中是否每影格移動**（如 `.offset()` 跟隨預覽）。是 → translation
   在移動的參考系裡測量，形成定點遞推：
   `dx_i = round(cursorΔ/s − dx_{i−1})`，不動點 `dx = cursorΔ/2`。可觀測症狀（全部實測）：
   - 跟手率恆為 ~0.5（舊程式碼插樁平均 0.530），算繪最佳化治不了
   - 次像素步長下元素在「原位/指標處」兩個位置間逐影格交替，視覺融合成「殘影」
     ——不是同一影格畫兩份；鬆手因步數奇偶不同而「彈回」
   - 插樁實例：手僅移動 1pt，元素相鄰兩影格相差 60pt
   - 只把「doc 寫入移到鬆手時」無效：振盪發生在 preview 計算本身，與寫入時機無關
   修復 = 單一靜態手勢面 + 紙面座標手動 hitTest（現狀實作見 `LabelCanvas.swift` 檔頭註解）。
   驗證方法學：插樁記錄 translation 序列求跟手率；給修復版**前置預測合格標準**
   （20 步拖曳落點 x=152, y=0）再實測比對——預測命中才是因果確認。
2. **@Published 屬性在拖曳影格被反覆賦值**——@Published 賦相同值也觸發 objectWillChange，
   整棵視圖樹每影格重算。賦值前加相等性守衛。
3. **算繪成本**：靜態/動態層分離（`ElementsCanvas` + `.equatable()`），每影格只畫被拖曳的元素。

教訓（2026-11 P1 畫布實際案例）：前兩次修復（2、3）方向對但都沒治好不跟手，
直到換到輸入端（1）才解決。**同一症狀第二次修復無效時，必須換子系統排查，
不要在原假設上加碼。**

### 2. Binding 不要捕獲陣列索引

`doc.elements[idx]` 閉包捕獲 idx，元素刪除的同一 SwiftUI 交易裡控制項回寫 → 越界當機
（EXC_BREAKPOINT，當機框在 binding getter/setter 閉包）。按元素 id 查找，查不到安全跳過。

### 3. 預覽與列印用不同排版引擎

畫布預覽 = SwiftUI `Text`，列印 = CoreText（`measureText`）。換行點極端情況（CJK 長文）
可能有差異。若使用者回報「印出來的和預覽不一樣」，先查這裡。

### 4. 角控制點縮放不跟手：查限制量 + 算繪尺寸非線性（2026-11 使用者三次報修）

症狀：拖曳右下角縮放控制點，滑鼠與控制點不緊貼。修復過程見 `CanvasResize.swift` 檔頭註解，
要點按排查順序：

1. **限制上限必須按「已算繪框」（`displayWidth/Height`）到紙邊的餘量算，不能用換行寬。**
   自動寬度文字的換行寬 ≈ 紙寬（如 288/298 dots），按它限制 = 只能放大 3.5%，
   控制點一拖動就凍在框角——使用者看到的主因。真實上限只有：紙右/下邊、字級 12–72、
   尺寸 24–160、換行寬下限 32。
2. **映射用「按下點 → 目前游標的位移」，不要用游標絕對位置/到錨點距離。**
   位移映射在按下瞬間 ratio=1（無跳變），領先軸 1:1 跟手；絕對位置會吃掉抓取偏移
   （按下控制點時框跳一下），距離映射則斜向只沿對角線走（舊版實測：橫拖時控制點
   每 120pt 飄 30pt）。
3. **文字算繪尺寸對字級不是嚴格線性**：SF Pro 光學字級，30→72 dots 實測墨跡寬比
   線性小約 2.3%；QR/條碼還有整數 dot 量化。只按 ratio 縮字級，長文字拖到框寬
   200+ dots 時控制點落後游標可達 10pt 以上。正確做法是「測量空間」求解：量出候選框，
   按 目標/實測 修正 2–4 次並取誤差最小的候選（見 `CanvasResize.preview`）。
4. **等比縮放的語意邊界**：只有一個角控制點且等比縮放時，控制點只能在一個軸（領先軸）
   與游標重合，另一軸必然按比例跟隨；領先軸按 max(Δx/框寬, Δy/框高) 選（相對位移
   更大的軸）。用絕對位移選會在拖曳方向跨 45° 時跳變。別試圖讓兩軸都精確貼游標——
   那需要非等比縮放，文字會變形、QR Code 會壞。
5. **換行文字要保斷行**：字級與換行寬同比縮放；換行寬上限卡紙寬（否則提交時被限制 →
   斷行變化、框高跳），下限 32（低於下限會重排）。墨跡受限（不換行）的文字允許
   換行寬超過紙寬，但提交時限制到紙寬，並讓墨跡 ≤ 紙寬−2，避開「墨跡=換行寬」的臨界重排。
6. **提交帶容差**（`abs(fs - base) > 0.01`）：否則「點一下控制點」就寫入 ε 字級，污染復原堆疊。

驗證方法（不必重跑截圖 harness）：`CanvasResize.swift` 不依賴 SwiftUI，和
`LabelRenderer.swift` 一起用 swiftc 編成探針，給定按下點/位移逐影格算「控制點中心 − 游標」；
再把 harness 裡包一層 NSHostingView + `NSApp.postEvent` 合成拖曳即可實測真實手勢鏈路。
2026-11 實測（預設 "HELLO P1" 文字，s=2）：修復前放大 3.5% 後控制點完全不動；修復後
橫拖領先軸誤差 0.0pt、斜拖 ≤2pt（1 dot 量化），紙邊處停住。注意：本機 GUI harness
執行時若使用者同時動滑鼠，真實事件會混入合成拖曳（表現為 fractional cursor 座標），
以整數座標的乾淨 run 為準。

## 修改紀律

- 列印路徑（`LPAPI`/`P1USB`/`P1BLE`/`LabelRenderer.pagePayload`）的位元組串流行為經過實機驗證，
  重構時保持位元組等價，改動需實機複驗。
- **硬體驗證範圍：僅 40×30mm 模切紙（預設文件尺寸）**。其他紙張尺寸（UI 允許
  20–48mm 寬）從未實測；`leftPadDots=68` 是按該紙張校準的水平偏移，勿假設
  全尺寸通用。使用者回報「其他紙印偏/印不全」時先查這裡。
- `build.sh` 建置並簽署 app；改完 Swift 程式碼後用它驗證編譯，再讓使用者實機確認。
  swiftc 指令**明確列出全部 .swift 原始檔**，新增原始檔必須同步加入，否則不會被編譯。
- 本專案以 GPL-3.0-or-later 開源：新增原始檔照抄現有檔案的 GPL 授權標頭；
  第三方元件/致謝記錄在 `THIRD-PARTY-NOTICES.md`，勿靜態連結 libusb。

---

## Git 工作流程規則

本儲存庫的 Git 工作流程規則。所有 agent 必須遵守，除非使用者在當次對話中明確覆寫。

### 0. 動手前自檢

在執行任何 `git commit` / `git push` 之前，確認：

- [ ] 目前分支不是 `main`
- [ ] 分支名稱符合 `<type>/<short-desc>` 規範
- [ ] 已從最新 `main` 切出
- [ ] 提交訊息符合 Conventional Commits
- [ ] 沒有未追蹤的敏感檔案（.env、金鑰、本地設定）

任何一項不滿足，先修正再繼續。

### 1. 絕對禁止

- 禁止直接 `git push origin main`
- 禁止在本地 `main` 上 commit 後 push
- 禁止為了推小改動暫時關閉或繞過 main 分支保護
- 禁止 `git push --force` / `--force-with-lease` 到 `main`
- 禁止合併後保留來源分支（本地和遠端都要刪）
- 禁止把不相關改動混進同一個 PR
- 禁止在未跑通 CI/測試的情況下合併

遇到「推不上去」，正確反應是**轉到新分支走 PR**，不是關保護。

### 2. 開始任何改動

```bash
git switch main
git pull --ff-only
git switch -c <type>/<short-desc>
```

分支類型：

| type | 用途 |
|------|------|
| `feat` | 新功能 |
| `fix` | 修 bug |
| `docs` | 文件 |
| `refactor` | 重構，不改行為 |
| `test` | 測試 |
| `chore` | 建置、相依套件、雜項 |
| `perf` | 效能 |

命名範例：`fix/auth-timeout`、`docs/readme-typo`、`feat/export-csv`。

分支名稱只描述範圍，不預測大小。事後發現是小修復，不需要改名。

### 3. 提交訊息（中英文）

格式：

```
<type>(<scope>): <english subject>

<中文正文，可選>
```

規則：

- `type` / `scope` 必須英文，符合 Conventional Commits
- `subject` 用英文祈使句、小寫開頭、不加句號，不超過 72 字元
- `body` 用中文，說明**為什麼改、影響範圍、注意事項**，不要重複 subject
- `body` 與 `subject` 之間空一行
- 一個 commit 只做一件事
- 合併時預設 Squash，**PR 標題同樣遵守本規則**，因為 Squash 後它就是 main 上的 commit message
- 不寫「update」「fix bug」這類無資訊 subject

範例：

```
fix(auth): handle expired refresh token

重新整理權杖過期時原邏輯直接拋 500，改為回傳 401 並觸發前端重新登入。
補充了對應單元測試，涵蓋 token 過期和網路逾時兩種情況。
```

```
feat(export): add CSV export for orders

訂單清單新增匯出按鈕，後端提供 /orders/export 介面。
大訂單走串流回應，避免記憶體尖峰。
```

小改動可以只寫 subject：

```
docs: fix broken link in README
```

禁止：

```
update code
fix bug
修改
```

### 4. 推送與合併

```bash
git push -u origin <branch>
```

然後在 GitHub/GitLab 開 PR：

1. 標題清晰，關聯 issue（如有）
2. 等 CI 通過
3. **Squash merge**
4. 合併後刪除遠端分支（平台設定自動刪）
5. 本地清理：

```bash
git switch main
git pull --ff-only
git branch -D <branch>   # squash 後 -d 會報 not fully merged，確認 PR 已合併後用 -D
```

### 5. 已經在本地 main 上改了怎麼辦

**未 commit：**

```bash
git switch -c <type>/<short-desc>
# 改動會跟著帶到新分支
```

**已 commit：**

```bash
git branch <type>/<short-desc>
git reset --hard origin/main
git push -u origin <type>/<short-desc>
```

**已經本地 merge 了一堆：**

```bash
git branch <type>/<short-desc>
git reset --hard origin/main
git push -u origin <type>/<short-desc>
```

然後開 PR。混了不相關改動就拆分支；個人專案可接受一個批次 PR，但標題寫清楚。

執行 `reset --hard` 前必須確認沒有未提交改動，先 `git status`。

### 6. 分支清理

已合併分支立即刪。定期執行：

```bash
git fetch --prune
git branch --merged main
git branch -d <branch>          # 普通 merge 用 -d
git branch -D <branch>          # squash merge 後用 -D
git push origin --delete <branch>
```

判斷可刪：

- 已合併進 main
- PR 已關閉且不繼續
- 超過 30 天無活動
- 實驗分支，結論已轉 issue/PR

長期保留只允許：`main`、`release/*`、`gh-pages` 等明確用途分支。

### 7. 分支太多

- 同主題小修合併到一個分支/PR，不要一個 typo 一個分支
- 文件/格式類改動攢成 `docs/cleanup` 批次
- 不做的分支：先在 issue 裡留結論，再刪
- 遠端只保留「有開啟中 PR」的分支
- 每月清理一次

不要為了整理歷史去 rebase 一堆舊分支，個人專案效益低。

### 8. 合併策略

- 預設 **Squash merge**
- main 歷史保持線性，一個 PR 一個 commit
- 大功能要保留提交粒度時，可在 PR 中說明改用 Rebase merge，但需使用者確認
- 不使用 Merge commit，除非使用者明確要求

### 9. 緊急例外

唯一允許繞過 PR 的情況：線上事故且無法等待 CI。

流程：

1. 先告知使用者，說明為什麼不能走 PR
2. 建 `hotfix/<desc>` 分支
3. 最小改動 + 最快驗證
4. 推分支，開 PR，標記 urgent
5. 合併後補 issue 記錄
6. 不允許直接推 main，不允許關保護

### 10. 給 agent 的行為約束

- 不要自作主張改分支策略
- 不要為了「省事」直接操作 main
- 執行破壞性指令（`reset --hard`、`branch -D`、`push --delete`）前先 `git status` 並說明影響
- 不確定時先問使用者，不要猜
- 每次完成任務後回報：分支名稱、commit、PR 連結、是否已清理
