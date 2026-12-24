# LabelPrinter 專案經驗

本檔案是給未來 agent 工作階段的專案記憶。改程式碼前先讀這裡。

## 架構速查

- `docs/design-spec-v2.md` — 介面與互動規格，屬歷史設計紀錄，與程式碼衝突時以程式碼為準。
  程式碼註解的 `§x.y` 都指向這裡，不要重新編號。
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
  右側留白不是預設值的檔案寫成 version 3，含圖形或旋轉的寫成 version 2，其餘仍寫 version 1，舊版 app 可繼續開啟。
- `P1Label/Sources/ElementRotation.swift` — 旋轉。`rotation` 為順時針角度，繞內容中心；元素的
  x/y/`dotsWidth`/`dotsHeight` 是旋轉後內容的**直立外框**，所以吸附、對齊、框選、紙邊限制不用管角度。
  旋轉前的尺寸用 `contentSize`。90° 倍數逐點對應；圖片在 `imageBitmap` 裡先轉灰階再轉黑白點。
  未旋轉的元素必須保持列印位元組不變。
- `P1Label/Sources/ImageSpan.swift` — 一張圖片跨多張標籤。先把整張圖轉成黑白點再依可列印範圍切開，
  不要改成各張分別轉網點，接縫會看得出來。每張標籤是一般圖片元素（`dither = false`、不存原圖）。
  新增多個畫版無法靠各畫版的復原堆疊還原，由 `PrintModel.SpanStep` 整組復原/重做。
  各張的位置記在 `LabelBoard.span`（`SpanPlace`），一次列印與對照圖都靠它，複製的畫版不帶。
- `P1Label/Sources/SpanMap.swift` — 拼接對照圖與「列印整組／全部畫版」按鈕。
  一次列印是逐張呼叫 `sendPage`，張與張之間等標籤機回報緩衝區有空間；停止只在兩張之間生效。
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
- `tools/drag_harness/` — 拖曳跟手率客觀測量環境。合格標準：ratio 恆 1.000、落點零誤差。
  重跑前必讀 [docs/drag-debugging.md](docs/drag-debugging.md)：吸附對齊會影響比率，且需先適配新版 `LabelCanvas` 簽名。

## 已踩過的坑（勿重蹈）

### 1. SwiftUI 拖曳不跟手：先查輸入端，再查算繪端

完整推導與實測數據見 [docs/drag-debugging.md](docs/drag-debugging.md)。按此順序排查，不要跳步：

1. **手勢宿主視圖不可在拖曳中移動**（如 `.offset()` 跟隨預覽），否則跟手率恆為 ~0.5 並出現殘影。
   必須用單一靜態手勢面 + 紙面座標手動 hitTest
2. **@Published 賦值前加相等性守衛**：賦相同值也會觸發整棵視圖樹重算
3. **靜態/動態層分離**（`ElementsCanvas` + `.equatable()`），每影格只畫被拖曳的元素

**同一症狀第二次修復無效時，必須換子系統排查，不要在原假設上加碼。**

### 2. Binding 不要捕獲陣列索引

`doc.elements[idx]` 閉包捕獲 idx，元素刪除的同一 SwiftUI 交易裡控制項回寫 → 越界當機
（EXC_BREAKPOINT，當機框在 binding getter/setter 閉包）。按元素 id 查找，查不到安全跳過。

### 3. 預覽與列印用不同排版引擎

畫布預覽 = SwiftUI `Text`，列印 = CoreText（`measureText`）。換行點極端情況（CJK 長文）
可能有差異。若使用者回報「印出來的和預覽不一樣」，先查這裡。

### 4. 角控制點縮放不跟手：查限制量 + 算繪尺寸非線性

原因、實測數據與驗證方法見 [docs/drag-debugging.md](docs/drag-debugging.md)。改動時必須守住：

1. 上限按「已算繪框」到紙邊的餘量算，不能用換行寬
2. 映射用「按下點 → 目前游標的位移」，不要用游標絕對位置或到錨點距離
3. 文字算繪尺寸對字級不是線性，要量測候選框再修正（見 `CanvasResize.preview`），不能只按 ratio 縮
4. 等比縮放只有領先軸能貼合游標，領先軸按相對位移 max(Δx/框寬, Δy/框高) 選
5. 換行文字的字級與換行寬同比縮放；換行寬上限為紙寬、下限 32。不換行的文字提交時換行寬限制到紙寬，墨跡 ≤ 紙寬−2
6. 提交帶容差（`abs(fs - base) > 0.01`），避免點一下就污染復原堆疊

## 修改紀律

- 列印路徑（`LPAPI`/`P1USB`/`P1BLE`/`LabelRenderer.pagePayload`）的位元組串流行為經過實機驗證，
  重構時保持位元組等價，改動需實機複驗。
- **硬體驗證範圍：僅 40×30mm 模切紙（預設文件尺寸）**。其他紙張尺寸（UI 允許
  20–48mm 寬）從未實測；`leftPadDots=68` 是按該紙張校準的水平偏移，勿假設
  全尺寸通用。使用者回報「其他紙印偏/印不全」時先查這裡。
- `rightInsetDots`（右側留白）預設 12 點。2026-12-24 實印照片顯示 40mm 紙右側留白約 2mm，
  等於這 12 點加上印字頭蓋不到的約 4 點；設為 0 是否印得出來尚待實機確認，確認前勿改預設值。
- 改完 Swift 程式碼後，先執行 `tools/run_tests.sh`（純邏輯單元測試，不需標籤機），
  再執行 `P1Label/build.sh`（建置並簽署 app）驗證編譯，最後讓使用者實機確認。
  測試涵蓋協定編碼、算繪、縮放、旋轉、畫版檔案等，不含 UI 與 USB/藍牙傳輸；
  測試用到的模組若新增相依原始檔，也要加入 `run_tests.sh` 的編譯清單。
  `build.sh` 的 swiftc 指令**明確列出全部 .swift 原始檔**，新增原始檔必須同步加入，否則不會被編譯。
- 本專案以 GPL-3.0-or-later 開源：新增原始檔照抄現有檔案的 GPL 授權標頭；
  第三方元件/致謝記錄在 `THIRD-PARTY-NOTICES.md`，勿靜態連結 libusb。
