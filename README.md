# P1Label

macOS 標籤列印應用程式，搭配德佟（Detong/DothanTech）P1 熱感標籤機，支援
**USB** 與**藍牙 LE** 雙通道列印。

P1Label is a macOS label editor & printer for the Detong P1 thermal label
printer, over USB (libusb) and Bluetooth LE (CoreBluetooth).

> 本專案 fork 自 [cydysm/P1Label](https://github.com/cydysm/P1Label)

## 功能

- **主視窗**：頂部列（紙張、裝置、外觀、語言）與工具列（檔案、新增元素、復原/重做）在上，
  左側畫布區，右側屬性檢查器（元素屬性、份數/濃度、圖層、列印按鈕），底部狀態列
- **自由畫布**：文字 / QR Code / 條碼 / 圖片 / 幾何圖形元素（圖片自動轉為黑白點陣），拖曳、角點縮放、對齊線吸附；
  選取元素後可編輯內容與屬性，右上角 **×** 直接刪除；元素拖曳自動限制在
  紙張範圍內
- **高解析預覽**：QR Code / 條碼以 4× 解析度算繪、背景透明，元素重疊時
  互不遮擋
- **雙通道列印**：USB（libusb）與藍牙 LE（CoreBluetooth）一鍵切換，
  藍牙端自動掃描 / 記住上次的裝置
- **列印設定**：份數、濃度（1–16）、模切/連續紙、間隙長度、水平偏移、
  右側留白、上下邊距
- **列印流程**：CoreText/CoreGraphics 排版 → 384 點陣 1-bit 點陣化 →
  RLE 行編碼 → LPAPI 協定（經硬體實測校準的位元組串流）
- **多畫版與檔案**：一個檔案可放多個畫版，每個畫版是一張標籤、各有自己的紙張設定；
  ⌘S / ⌘O 儲存與開啟 `.p1label` 檔案，未儲存的內容也會自動保留到下次啟動；
  可只列印目前的畫版，或一次列印全部畫版
- **跨標籤圖片**：加入圖片時放大或直接指定橫、直張數（各 1–8 張），一張圖會切到多張標籤，
  每張各成一個畫版，可用 ⌘Z 一次復原；
  可一次列印整組，拼接對照圖會標出每張的位置與列印順序，隨檔案保存
- **三語介面**：English / 简体中文 / 正體中文，頂部列地球圖示或選單列「語言」
  即時切換，預設跟隨系統（系統內建選單項目一律跟隨 macOS 語言）
- **亮色/暗色外觀**：由頂部列的外觀圖示或選單列切換，也可跟隨系統；
  標籤紙與紙上的內容固定顏色，不隨外觀變化

## 建置

需求：macOS 13+、Xcode Command Line Tools、[Homebrew](https://brew.sh)。

```bash
brew install libusb
cd P1Label
./build.sh          # 產物 P1Label.app，libusb 已打包為獨立完整的應用程式
```

無 Xcode 專案 / SPM —— 純 `swiftc` 指令稿建置，新增原始檔需同步加入
`build.sh` 的編譯清單。

### 找不到 `SwiftUIMacros` 外掛

只安裝 Command Line Tools 並使用 macOS 27.3 SDK 時，建置可能出現
`plugin for module 'SwiftUIMacros' not found`。可改用較舊的 SDK，已用 26.5 實測建置成功：

```bash
ls /Library/Developer/CommandLineTools/SDKs     # 查看已安裝的 SDK
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ./build.sh
```

## 使用

1. 啟動 app，按頂部列最右側的「標籤機與連線」圖示，選擇 **USB** 或 **藍牙**：
   - USB：插入標籤機即連線；連線失敗時按 **重新連線** 重試
   - 藍牙：自動掃描標籤機，只有一台候選時自動連線，有多台時跳出清單供手動選擇；
     注意多數機型只允許單一連線，請先中斷手機列印 App 的連線
2. 從工具列新增元素，在左側畫布拖放排版（拖近其他元素時出現粉色對齊線）；
   選取元素後可在右側檢查器修改內容、字型、字級、字距（字級的百分比）、文字高（百分比）、位置，按選取框右上角的 **×** 刪除
3. 按右下角 **列印**，進度顯示在底部狀態列。藍牙權限
   （NSBluetoothAlwaysUsageDescription）於首次使用時由系統請求授權

## 紙張尺寸說明（重要）

**目前僅在一種紙張上實測通過：40 × 30 mm 模切標籤（間隙 3 mm）**——即預設
文件尺寸。列印路徑的所有硬體校準參數（水平校準偏移 `leftPadDots = 68`、盲送
節奏、濃度曲線）都以它校準。

- App 內可設定的尺寸範圍是寬 20–48 mm、高 10–100 mm，**其他尺寸只是理論可用，
  未經實測**
- 換用其他寬度的紙張時，內容可能整體水平偏移——先調整頂部列紙張設定裡的「水平偏移」
  補償；偏移明顯異常時需要重新校準 `leftPadDots`（見 `tools/offset_test.py`）
- 連續紙（無間隙）模式與更高/更窄紙張的頁結束行為未經驗證
- 歡迎實測其他紙張後回報結果或提交校準參數

## 專案結構

```
P1Label/
  build.sh             建置 + 獨立打包 + ad-hoc 簽章
  Sources/
    Strings.swift      全部介面文案（簡體 / 繁體 / 英文三欄對照）
    L10n.swift         介面語言的選擇、儲存與系統語言比對
    LPAPI.swift        LPAPI 協定編碼（線路格式 [0x1F cmd EBV(len) data crc]）
    P1USB.swift        libusb USB 傳輸 + P1Transport 協定
    P1BLE.swift        CoreBluetooth 藍牙傳輸（GATT FF00/FF02/FF01，備援 FFE0）
    LabelRenderer.swift  文件模型 + CoreText/CoreGraphics 算繪 + 點陣化
    LabelBoards.swift  多畫版模型 + .p1label 檔案格式 + 自動儲存
    BoardBar.swift     畫布上方的畫版標籤列
    LabelCanvas.swift  SwiftUI 互動畫布（靜態手勢面拖曳機制，見檔頭註解）
    LabelShapes.swift  內建幾何圖形
    ElementRotation.swift  元素旋轉
    CanvasResize.swift 縮放控制點的幾何映射
    PaperSizes.swift   紙張尺寸預設與使用者儲存的紙張
    ImageEditing.swift、ImageEditor.swift  圖片編輯（裁切、去背）
    ImageSpan.swift    一張圖片跨多張標籤的尺寸計算與切割
    History.swift      復原/重做堆疊
    DesignSystem.swift 設計 token、亮/暗主題與共用控制項
    Inspector.swift    右側屬性檢查器
    MainWindow.swift   主視窗介面（頂部列 / 工具列 / 畫布區 / 狀態列）
    P1LabelApp.swift   App 進入點 + PrintModel
tools/                 硬體校準/探測指令稿與拖曳測量環境（歷史產物）
```

## 協定與硬體

- 列印協定逆向自 Detong 官方 BLE SDK（lpapi-ble-uni）的線路格式，協定為
  與傳輸方式無關的純位元組串流，USB 與藍牙走同一套編碼
- `tools/print_test.py` 檔頭註解記錄了完整的頁資料流；`tools/probe.py`
  記錄了指令表。**修改列印路徑（LPAPI/P1USB/P1BLE/LabelRenderer.pagePayload）
  前請閱讀 `AGENTS.md`** —— 其中的位元組串流節奏是經硬體驗證的設計

## 授權

原始程式碼來自 [cydysm/P1Label](https://github.com/cydysm/P1Label)，著作權屬原作者及各貢獻者所有；
本專案的修改版同樣以 [GPL-3.0-or-later](LICENSE) 釋出。
第三方元件聲明見 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)
（libusb — LGPL-2.1 動態連結；lpapi-ble-uni — ISC，僅作協定來源致謝）。

## 免責聲明

本專案與標籤機製造商無任何關聯。協定為獨立逆向實作，僅用於對自己擁有的
裝置實現互通；使用本軟體造成的任何後果由使用者自行承擔。
