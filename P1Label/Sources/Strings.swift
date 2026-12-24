// SPDX-License-Identifier: GPL-3.0-or-later
//
// This file is part of P1Label, a macOS label printing app for the
// Detong P1 thermal label printer.
// Copyright (C) 2026 P1Label authors
//
// P1Label is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free
// Software Foundation, either version 3 of the License, or (at your option)
// any later version.
//
// This program is distributed in the hope that it will be useful, but
// WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY
// or FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public License
// for more details.
//
// You should have received a copy of the GNU General Public License along
// with this program. If not, see <https://www.gnu.org/licenses/>.
//
// Every interface string, in all three languages side by side.
// Order of the arguments: Simplified Chinese, Traditional Chinese, English.
// A string cannot be added without all three, and nothing outside this file
// (and L10n.swift) should contain user-visible text.
// Values are looked up on each read, so views pick up a language change on
// their next render; do not cache them in stored properties.

enum L {
    private static func s(_ zhHans: String, _ zhHant: String, _ en: String) -> String {
        L10n.pick(zhHans, zhHant, en)
    }

    // MARK: Language

    static var language: String { s("语言", "語言", "Language") }
    static var followSystem: String { s("跟随系统", "跟隨系統", "Follow System") }

    // MARK: Theme

    static var theme: String { s("外观", "外觀", "Appearance") }
    static var themeLight: String { s("浅色", "亮色", "Light") }
    static var themeDark: String { s("深色", "暗色", "Dark") }

    // MARK: Menus and toolbar

    static var undo: String { s("撤销", "還原", "Undo") }
    static var redo: String { s("重做", "重做", "Redo") }
    static var copy: String { s("复制", "拷貝", "Copy") }
    static var paste: String { s("粘贴", "貼上", "Paste") }
    static var duplicate: String { s("复制一份", "製作複本", "Duplicate") }
    static var selectAll: String { s("全选", "全選", "Select All") }
    static var delete: String { s("删除", "刪除", "Delete") }
    static var zoomIn: String { s("放大", "放大", "Zoom In") }
    static var zoomOut: String { s("缩小", "縮小", "Zoom Out") }
    static var fitWindow: String { s("适应窗口", "符合視窗大小", "Fit to Window") }

    // MARK: Boards and files

    static var newFile: String { s("新建文件", "新增檔案", "New") }
    static var openFile: String { s("打开…", "開啟…", "Open…") }
    static var saveFile: String { s("保存", "儲存", "Save") }
    static var saveFileAs: String { s("另存为…", "另存新檔…", "Save As…") }
    static var boards: String { s("画板", "畫版", "Boards") }
    static var newBoard: String { s("新建画板", "新增畫版", "New Board") }
    static var duplicateBoard: String { s("复制画板", "製作畫版複本", "Duplicate Board") }
    static var renameBoard: String { s("重命名画板…", "重新命名畫版…", "Rename Board…") }
    static var deleteBoard: String { s("删除画板…", "刪除畫版…", "Delete Board…") }
    static var previousBoard: String { s("上一个画板", "上一個畫版", "Previous Board") }
    static var nextBoard: String { s("下一个画板", "下一個畫版", "Next Board") }
    static func boardName(_ n: Int) -> String { s("画板 \(n)", "畫版 \(n)", "Board \(n)") }
    static func boardSpanName(_ row: Int, _ column: Int, _ image: String) -> String {
        s("\(row)行\(column)列 \(image)",
          "\(row)列\(column)欄 \(image)",
          "R\(row) C\(column) \(image)")
    }
    static func boardCopyName(_ name: String) -> String {
        s("\(name) 副本",
          "\(name) 複本",
          "\(name) copy")
    }
    static var autosaveFailed: String {
        s("自动保存失败，请另存为文件",
          "自動儲存失敗，請另存檔案",
          "Autosave failed. Save to a file.")
    }
    static func changedOnDiskTitle(_ name: String) -> String {
        s("“\(name)”可能已被其他程序修改",
          "「\(name)」可能已被其他程式修改",
          "“\(name)” may have been changed by another app")
    }
    static var changedOnDiskDetail: String {
        s("覆盖会丢失那些修改。也可以另存为新文件。",
          "覆寫會失去那些修改。也可以另存成新檔案。",
          "Overwriting it discards those changes. You can also save to a new file.")
    }
    static var overwrite: String { s("覆盖", "覆寫", "Overwrite") }
    static var notSaved: String { s("未保存", "尚未儲存", "Not saved") }
    static var ok: String { s("好", "好", "OK") }
    static var cancel: String { s("取消", "取消", "Cancel") }
    static var dontSave: String { s("不保存", "不儲存", "Don’t Save") }
    static var renameBoardTitle: String { s("重命名画板", "重新命名畫版", "Rename Board") }
    static func deleteBoardTitle(_ name: String) -> String {
        s("要删除“\(name)”吗？",
          "要刪除「\(name)」嗎？",
          "Delete “\(name)”?")
    }
    static var deleteBoardDetail: String {
        s("这个画板的内容会一起删除，无法恢复",
          "這個畫版的內容會一起刪除，無法還原",
          "Its contents are deleted too. This cannot be undone.")
    }
    static func unsavedTitle(_ name: String) -> String {
        s("要先保存“\(name)”的更改吗？",
          "要先儲存「\(name)」的變更嗎？",
          "Save the changes to “\(name)” first?")
    }
    static var unsavedDetail: String {
        s("如果不保存，当前所有画板的更改都会丢失",
          "不儲存的話，目前所有畫版的變更都會消失",
          "If you don’t save, the changes to all current boards are lost.")
    }
    static var openFailed: String { s("无法打开文件", "無法開啟檔案", "Could Not Open File") }
    static var saveFailed: String { s("无法保存文件", "無法儲存檔案", "Could Not Save File") }
    static var notABoardFile: String {
        s("这不是 P1Label 的标签文件，或文件已损坏",
          "這不是 P1Label 的標籤檔，或檔案已損壞",
          "This is not a P1Label label file, or it is damaged.")
    }
    static var newerVersion: String {
        s("这个文件是用较新版本的 P1Label 保存的，请更新 app 后再打开",
          "這個檔案是用較新版本的 P1Label 儲存的，請更新 app 再開啟",
          "This file was saved by a newer version of P1Label. Update the app to open it.")
    }

    // MARK: Label elements

    static var text: String { s("文字", "文字", "Text") }
    static var qrCode: String { s("二维码", "QR Code", "QR Code") }
    static var barcode: String { s("条码", "條碼", "Barcode") }
    static var image: String { s("图片", "圖片", "Image") }
    static var shape: String { s("图形", "圖形", "Shape") }
    static var shapeFilled: String { s("实心", "實心", "Filled") }
    static var shapeHollow: String { s("空心", "空心", "Outline") }
    static var shapeLine: String { s("线宽", "線寬", "Line") }
    static var shapeRectangle: String { s("方形", "方形", "Rectangle") }
    static var shapeRoundedRectangle: String { s("圆角方形", "圓角方形", "Rounded Rectangle") }
    static var shapeEllipse: String { s("圆形", "圓形", "Circle") }
    static var shapeTriangle: String { s("三角形", "三角形", "Triangle") }
    static var shapeDiamond: String { s("菱形", "菱形", "Diamond") }
    static var shapeHexagon: String { s("六边形", "六邊形", "Hexagon") }
    static var shapeStar: String { s("星形", "星形", "Star") }
    static var newText: String { s("新文字", "新文字", "New text") }
    static var newQRContent: String { s("内容", "內容", "Content") }
    static func addElement(_ kind: String) -> String {
        s("添加\(kind)元素",
          "加入\(kind)元素",
          "Add \(kind)")
    }

    // MARK: Inspector

    static var document: String { s("文档", "文件", "Document") }
    static var paper: String { s("纸张", "紙張", "Paper") }
    static var elements: String { s("元素数", "元素數", "Elements") }
    static func elementCount(_ n: Int) -> String {
        s("\(n) 个元素",
          "\(n) 個元素",
          "\(n) \(n == 1 ? "element" : "elements")")
    }
    static var grid: String { s("网格", "格線", "Grid") }
    static var zoom: String { s("缩放", "縮放", "Zoom") }
    static var copies: String { s("份数", "份數", "Copies") }
    static var density: String { s("浓度", "濃度", "Density") }
    static func elementProperties(_ kind: String) -> String {
        s("元素属性 · \(kind)",
          "元素屬性 · \(kind)",
          "Properties · \(kind)")
    }
    static var content: String { s("内容", "內容", "Content") }
    static var fontFamily: String { s("字体", "字體", "Font") }
    static var systemFont: String { s("系统字体", "系統字體", "System Font") }
    static var chineseFonts: String { s("中文字体", "中文字體", "Chinese Fonts") }
    static var otherFonts: String { s("其他字体", "其他字體", "Other Fonts") }
    static func fontNotInstalled(_ name: String) -> String {
        s("\(name)（未安装）",
          "\(name)（未安裝）",
          "\(name) (not installed)")
    }
    static var tracking: String { s("字距", "字距", "Spacing") }
    static var textHeight: String { s("文字高", "文字高", "Height") }
    static var fontSize: String { s("字号", "字級", "Size") }
    static var bold: String { s("粗体", "粗體", "Bold") }
    static var wrapWidth: String { s("换行宽", "換行寬", "Wrap at") }
    static var size: String { s("尺寸", "尺寸", "Size") }
    static var errorCorrection: String { s("纠错", "容錯", "Level") }
    static var errorCorrectionDefault: String { s("M（默认）", "M（預設）", "M (default)") }
    static var qrPlaceholder: String { s("二维码内容", "QR Code 內容", "QR Code content") }
    static var barcodePlaceholder: String {
        s("条码内容(字母/数字)",
          "條碼內容（英文字母／數字）",
          "Barcode content (letters/digits)")
    }
    static var height: String { s("高度", "高度", "Height") }
    static var width: String { s("宽度", "寬度", "Width") }
    static var imageStyle: String { s("效果", "效果", "Style") }
    static var imageHalftone: String { s("照片（网点）", "照片（網點）", "Photo (halftone)") }
    static var imageLineArt: String { s("线条（纯黑白）", "線條（純黑白）", "Line art (solid)") }
    static var brightness: String { s("亮度", "亮度", "Light") }
    static var auto: String { s("自动", "自動", "Auto") }
    static var rotation: String { s("旋转", "旋轉", "Rotate") }
    static var rotateLeft: String { s("向左旋转 90°", "向左旋轉 90°", "Rotate 90° left") }
    static var rotateRight: String { s("向右旋转 90°", "向右旋轉 90°", "Rotate 90° right") }
    static var tiltedCodeHint: String {
        s("斜放可能扫不出来，建议转成 90° 的倍数，或打印后先试扫",
          "斜放可能掃不出來，建議轉成 90° 的倍數，或列印後先試掃",
          "A tilted code may not scan. Use a multiple of 90°, or test a print first.")
    }
    static var position: String { s("位置", "位置", "Position") }
    static var align: String { s("对齐", "對齊", "Align") }
    static var alignLeft: String { s("左对齐", "靠左對齊", "Align left") }
    static var alignCenterH: String { s("水平居中", "水平置中", "Center horizontally") }
    static var alignRight: String { s("右对齐", "靠右對齊", "Align right") }
    static var alignTop: String { s("顶对齐", "靠上對齊", "Align top") }
    static var alignCenterV: String { s("垂直居中", "垂直置中", "Center vertically") }
    static var alignBottom: String { s("底对齐", "靠下對齊", "Align bottom") }
    static func selectedCount(_ n: Int) -> String {
        s("已选中 \(n) 个元素",
          "已選取 \(n) 個元素",
          "\(n) elements selected")
    }
    static var distribute: String { s("分布", "分布", "Spacing") }
    static var distributeH: String { s("水平等距", "水平等距", "Distribute horizontally") }
    static var distributeV: String { s("垂直等距", "垂直等距", "Distribute vertically") }
    static var deleteSelected: String { s("删除所选", "刪除所選", "Delete Selected") }
    static var layers: String { s("图层", "圖層", "Layers") }
    static var untitled: String { s("未命名", "未命名", "Untitled") }
    static var hidden: String { s("已隐藏", "已隱藏", "Hidden") }
    static var show: String { s("显示", "顯示", "Show") }
    static var hide: String { s("隐藏", "隱藏", "Hide") }

    // MARK: Canvas

    static var emptyCanvasHint: String {
        s("点击上方按钮添加文字 / 二维码 / 条码 / 图片 / 图形",
          "點一下上方的按鈕加入文字 / QR Code / 條碼 / 圖片 / 圖形",
          "Use the buttons above to add text, a QR Code, a barcode, an image or a shape")
    }
    static var deleteSelectedElement: String { s("删除选中元素", "刪除選取的元素", "Delete selected element") }
    static var snapOff: String { s("关闭吸附对齐", "關閉吸附對齊", "Turn off snapping") }
    static var snapOn: String { s("开启吸附对齐", "開啟吸附對齊", "Turn on snapping") }

    // MARK: Image import

    static var chooseImageMessage: String {
        s("选择要放到标签上的图片",
          "選擇要放到標籤上的圖片",
          "Choose an image to place on the label")
    }
    static var add: String { s("添加", "加入", "Add") }
    static var choose: String { s("选择", "選擇", "Choose") }
    static var editImage: String { s("编辑图片", "編輯圖片", "Edit Image") }
    static var editImageButton: String { s("裁切与去背景…", "裁切與去背…", "Crop & Background…") }
    static var cropHint: String {
        s("拖动边框裁切图片",
          "拖曳邊框裁切圖片",
          "Drag the frame to crop")
    }
    static var resetCrop: String { s("还原裁切", "還原裁切", "Reset Crop") }
    static var printPreview: String { s("打印预览", "列印預覽", "Print preview") }
    static var apply: String { s("应用", "套用", "Apply") }
    static var removeBackground: String { s("去除背景", "去背", "Remove background") }
    static var removingBackground: String {
        s("正在去除背景…",
          "正在去背…",
          "Removing the background…")
    }
    static var noSubjectFound: String {
        s("找不到明显的主体，无法去除背景",
          "找不到明顯的主體，無法去背",
          "No clear subject was found, so the background was kept.")
    }
    static var removeBackgroundFailed: String {
        s("去除背景失败，请再试一次",
          "去背失敗，請再試一次",
          "The background could not be removed. Try again.")
    }
    static var cutoutKept: String {
        s("无法重新去除背景，已保留现有图片。关闭此开关后才能裁切",
          "無法重新去背，已保留目前的圖片。關閉去背後才能裁切",
          "The background can’t be removed again, so the current image is kept. Turn this off to crop.")
    }
    static var removeBackgroundNeedsMacOS14: String {
        s("去除背景需要 macOS 14 或更高版本",
          "去背需要 macOS 14 以上版本",
          "Removing the background needs macOS 14 or later.")
    }
    static func spanSummary(_ columns: Int, _ rows: Int) -> String {
        s("横 \(columns) × 竖 \(rows)，共 \(columns * rows) 张标签",
          "橫 \(columns) × 直 \(rows)，共 \(columns * rows) 張標籤",
          "\(columns) across × \(rows) down, \(columns * rows) \(columns * rows == 1 ? "label" : "labels")")
    }
    static var spanAcross: String { s("横", "橫", "Across") }
    static var spanDown: String { s("竖", "直", "Down") }
    static var spanHint: String {
        s("放大图片即可跨多张标签；直接指定张数时，会裁切图片来填满。加入后每张标签各占一个画板",
          "放大圖片就能跨多張標籤；直接指定張數時，會裁切圖片來填滿。加入後每張標籤各是一個畫版",
          "Enlarge the image to spread it over several labels. Setting the number of labels crops it to fill them. Each label becomes a board.")
    }
    static func addSpan(_ n: Int) -> String {
        s("添加 \(n) 张", "加入 \(n) 張", "Add \(n) Labels")
    }
    static var spanMap: String { s("拼接对照图", "拼接對照圖", "Assembly Map") }
    static var spanMapHint: String {
        s("编号就是打印顺序：从左到右、从上到下。点一张可切换到它的画板，单独重印",
          "編號就是列印順序：由左到右、由上到下。點一張可切到它的畫版，單獨重印",
          "Labels print in the order of their numbers, left to right, top to bottom. Click one to open its board and reprint it.")
    }
    static func spanOverlapHint(_ mm: String) -> String {
        s("橙色是重叠处：每张右侧有约 \(mm) mm 白边，从左往右贴，右边那张往左盖住这条白边，图案就会接上",
          "橘色是重疊處：每張右側有約 \(mm) mm 白邊，由左往右貼，右邊那張往左蓋住這條白邊，圖案就會接上",
          "Orange marks the overlap: each label has a white strip of about \(mm) mm on its right. Stick them left to right, each covering the strip of the one before, and the picture joins up.")
    }
    static var spanPaperChanged: String {
        s("切图后改过这组画板的纸张设置，图案可能接不上，请重新加入图片",
          "切圖後改過這組畫版的紙張設定，圖案可能接不上，請重新加入圖片",
          "The paper settings changed after the picture was cut, so it may not join up. Add the image again.")
    }
    static var spanMissing: String { s("已删除", "已刪除", "Deleted") }
    static func printSpan(_ n: Int) -> String {
        s("打印整组（\(n) 张）", "列印整組（\(n) 張）", "Print Whole Picture (\(n))")
    }
    static func printAllBoards(_ n: Int) -> String {
        s("打印全部画板（\(n) 张）", "列印全部畫版（\(n) 張）", "Print All Boards (\(n))")
    }
    static var stopPrinting: String { s("停止", "停止", "Stop") }
    static var stopping: String { s("发完这张就停止…", "送完這張就停止…", "Stopping after this label…") }
    static var mixedPapers: String {
        s("这些画板的纸张设置不同，无法一次打印",
          "這些畫版的紙張設定不同，無法一次列印",
          "These boards use different papers and can’t be printed together.")
    }
    static var close: String { s("关闭", "關閉", "Close") }
    static var imageUnreadable: String { s("无法读取这张图片", "無法讀取這張圖片", "This image can’t be read") }
    static var imageUnreadableHint: String {
        s("文件可能已损坏，请换一张图片再试",
          "檔案可能已損壞，請換一張圖片再試",
          "The file may be damaged. Try another image.")
    }

    // MARK: Paper

    static func paperButton(_ summary: String) -> String {
        s("纸张 · \(summary)",
          "紙張 · \(summary)",
          "Paper · \(summary)")
    }
    static func dieCutSize(_ size: String) -> String {
        s("\(size) 模切",
          "\(size) 模切",
          "\(size) die-cut")
    }
    static func continuousSize(_ size: String) -> String {
        s("\(size) 连续纸",
          "\(size) 連續紙",
          "\(size) continuous")
    }
    static func gapSummary(_ mm: String) -> String {
        s("间隙 \(mm) mm",
          "間隙 \(mm) mm",
          "Gap \(mm) mm")
    }
    static var paperAndCalibration: String { s("纸张与校准", "紙張與校正", "Paper & Calibration") }
    static var custom: String { s("自定义", "自訂", "Custom") }
    static var unverifiedPaper: String {
        s("该尺寸未经真机验证，打印前请用真机校准水平偏移",
          "此尺寸尚未實機驗證，列印前請先校正水平偏移",
          "This size has not been tested on a real printer. Calibrate the horizontal offset before printing.")
    }
    static var widthShort: String { s("宽", "寬", "W") }
    static var heightShort: String { s("高", "高", "H") }
    static var paperType: String { s("类型", "類型", "Type") }
    static var dieCutOption: String { s("模切标签（有间隙）", "模切標籤（有間隙）", "Die-cut labels (with gap)") }
    static var continuousOption: String { s("连续纸", "連續紙", "Continuous") }
    static var gap: String { s("间隙", "間隙", "Gap") }
    static var calibrationAndMargins: String {
        s("校准与边距（随纸张预设保存）",
          "校正與邊距（隨紙張預設集儲存）",
          "Calibration & margins (saved with the paper preset)")
    }
    static var horizontalOffset: String { s("水平偏移", "水平偏移", "Left offset") }
    static func dots(_ n: String) -> String { s("\(n) 点", "\(n) 點", "\(n) dots") }
    static var rightInset: String { s("右侧留白", "右側留白", "Right inset") }
    static var marginTop: String { s("上边距", "上邊距", "Top margin") }
    static var marginBottom: String { s("下边距", "下邊距", "Bottom margin") }

    static var savedPapers: String { s("已保存的纸张", "已儲存的紙張", "Saved papers") }
    /// Told apart from a built-in size of the same name.
    static func savedPaperOption(_ name: String) -> String {
        s("\(name)（已保存）",
          "\(name)（已儲存）",
          "\(name) (saved)")
    }
    static var saveCurrentPaper: String { s("保存目前设置…", "儲存目前設定…", "Save Current…") }
    static var noSavedPapers: String {
        s("把上面的设置取名保存，之后可以直接切换",
          "把上面的設定取名儲存，之後就能直接切換",
          "Name and save the settings above to switch back to them later.")
    }
    static var savePaperTitle: String { s("保存纸张设置", "儲存紙張設定", "Save Paper") }
    static func replacePaperTitle(_ name: String) -> String {
        s("已经有“\(name)”，要取代吗？",
          "已經有「\(name)」，要取代嗎？",
          "“\(name)” already exists. Replace it?")
    }
    static var replacePaperDetail: String {
        s("保存的设置会换成目前的设置，已经在使用它的标签不会改变",
          "儲存的設定會換成目前的設定，已經在使用它的標籤不會改變",
          "It is updated to the current settings. Labels that already use it do not change.")
    }
    static var replace: String { s("取代", "取代", "Replace") }
    static func deletePaper(_ name: String) -> String {
        s("删除“\(name)”",
          "刪除「\(name)」",
          "Delete “\(name)”")
    }
    static var deletePaperDetail: String {
        s("只会从清单移除，已经在使用它的标签不会改变",
          "只會從清單移除，已經在使用它的標籤不會改變",
          "It is only removed from the list. Labels that use it do not change.")
    }

    // MARK: Printer and connection

    static var printerAndConnection: String { s("打印机与连接", "標籤機與連線", "Printer & Connection") }
    static var connectionType: String { s("连接方式", "連線方式", "Connection") }
    static var bluetooth: String { s("蓝牙", "藍牙", "Bluetooth") }
    static var usbHint: String {
        s("USB 插入打印机即连；连接失败时点「重连」重试。",
          "插上 USB 後會自動連線；連線失敗時請按「重新連線」。",
          "The printer connects when the app starts with USB plugged in. If it fails, click Reconnect.")
    }
    static var bleSingleConnectionHint: String {
        s("多数机型仅允许单连接：请先断开手机打印 App 的占用。",
          "多數機型同時只能有一個連線，請先中斷手機列印 App 的連線。",
          "Most models accept only one connection at a time. Disconnect the phone app first.")
    }
    static var scan: String { s("扫描", "掃描", "Scan") }
    static var reconnect: String { s("重连", "重新連線", "Reconnect") }
    static var connect: String { s("连接", "連線", "Connect") }
    static var details: String { s("详细信息", "詳細資訊", "Details") }
    static var p1Printer: String { s("P1 打印机", "P1 標籤機", "P1 printer") }
    static var lastConnected: String { s("上次连接", "上次連線", "Last used") }
    static var nearbyDevices: String { s("附近设备", "附近裝置", "Nearby devices") }
    static var unnamedDevice: String { s("未命名设备", "未命名裝置", "Unnamed device") }
    static var printer: String { s("打印机", "標籤機", "Printer") }
    static func deviceInfo(_ dpi: Int, _ dots: Int) -> String {
        s("P1 · DPI \(dpi) · 宽 \(dots)点",
          "P1 · DPI \(dpi) · 寬 \(dots) 點",
          "P1 · \(dpi) DPI · \(dots) dots")
    }
    static func firmware(_ version: String) -> String {
        s("固件 \(version)",
          "韌體 \(version)",
          "Firmware \(version)")
    }

    // MARK: Connection status

    static var notConnected: String { s("未连接", "未連線", "Not connected") }
    static var connected: String { s("已连接", "已連線", "Connected") }
    static func connectedVia(_ transport: String) -> String {
        s("已连接 · \(transport)",
          "已連線 · \(transport)",
          "Connected · \(transport)")
    }
    static var connectFailed: String { s("连接失败", "連線失敗", "Connection failed") }
    static func connectFailedDetail(_ detail: String) -> String {
        s("连接失败：\(detail)",
          "連線失敗：\(detail)",
          "Connection failed: \(detail)")
    }
    static func deviceConnectedVia(_ transport: String) -> String {
        s("设备已连接 · \(transport)",
          "裝置已連線 · \(transport)",
          "Printer connected · \(transport)")
    }
    static var deviceConnectFailed: String { s("设备连接失败", "裝置連線失敗", "Printer connection failed") }
    static var deviceNotConnected: String { s("设备未连接", "裝置未連線", "Printer not connected") }
    static var connecting: String { s("连接中…", "連線中…", "Connecting…") }
    static var connectingBluetooth: String { s("蓝牙连接中…", "藍牙連線中…", "Connecting via Bluetooth…") }
    static var switching: String { s("切换中…", "切換中…", "Switching…") }
    static var scanningBluetooth: String {
        s("扫描蓝牙设备…",
          "正在掃描藍牙裝置…",
          "Scanning for Bluetooth devices…")
    }
    static var bluetoothDropped: String { s("蓝牙连接已断开", "藍牙連線已中斷", "Bluetooth connection lost") }
    static var multiplePrintersFound: String {
        s("发现多台打印机，请选择",
          "找到多台標籤機，請選擇",
          "Several printers found. Choose one.")
    }
    static var noBluetoothPrinter: String {
        s("未发现蓝牙打印机",
          "找不到藍牙標籤機",
          "No Bluetooth printer found")
    }
    static var noBluetoothDevice: String { s("未发现蓝牙设备", "找不到藍牙裝置", "No Bluetooth devices found") }
    static var chooseAPrinter: String { s("请选择打印机", "請選擇標籤機", "Choose a printer") }

    // MARK: Printing

    static var print: String { s("打印", "列印", "Print") }
    static var sending: String { s("发送中…", "傳送中…", "Sending…") }
    static func printPage(_ page: Int, _ total: Int) -> String {
        s("第 \(page)/\(total) 页",
          "第 \(page)/\(total) 頁",
          "Page \(page)/\(total)")
    }
    static func sent(_ n: Int) -> String {
        s("已发送 \(n) 张",
          "已送出 \(n) 張",
          "Sent \(n) \(n == 1 ? "label" : "labels")")
    }
    static var printFailed: String { s("打印失败", "列印失敗", "Print failed") }
    static func printFailedAt(_ board: String, _ n: Int, _ total: Int) -> String {
        s("“\(board)”发送失败（第 \(n)/\(total) 张），前一张也可能没打完",
          "「\(board)」傳送失敗（第 \(n)/\(total) 張），前一張也可能沒印完",
          "“\(board)” failed (label \(n) of \(total)). The one before may be incomplete too.")
    }
    static func printFailedDetail(_ detail: String) -> String {
        s("打印失败：\(detail)",
          "列印失敗：\(detail)",
          "Print failed: \(detail)")
    }

    // MARK: Errors

    static var usbNotFound: String {
        s("未找到打印机 (VID 0x3533 / PID 0x5A11)",
          "找不到標籤機 (VID 0x3533 / PID 0x5A11)",
          "Printer not found (VID 0x3533 / PID 0x5A11)")
    }
    static func usbError(_ detail: String) -> String {
        s("USB 错误: \(detail)",
          "USB 錯誤：\(detail)",
          "USB error: \(detail)")
    }
    static var noResponse: String { s("打印机无响应", "標籤機沒有回應", "The printer is not responding") }
    static var interfaceBusy: String {
        s("无法占用打印机接口 (可能被其他程序使用)",
          "無法使用標籤機介面（可能正被其他程式使用）",
          "Cannot access the printer (another app may be using it)")
    }
    static var droppedWhilePrinting: String {
        s("打印机在打印时断线，请检查电量与 USB 线，这张可能没有打完",
          "標籤機在列印時斷線，請檢查電量與 USB 線，這張可能沒有印完",
          "The printer disconnected while printing. Check its battery and USB cable; this label may be incomplete.")
    }
    static var notOpen: String { s("未打开", "未開啟", "Not open") }
    static var bluetoothOff: String { s("蓝牙未开启", "藍牙未開啟", "Bluetooth is off") }
    static var bleNotFoundDetail: String {
        s("未发现蓝牙打印机（请确认打印机已开机、未被手机 App 占用）",
          "找不到藍牙標籤機（請確認標籤機已開機，且沒有被手機 App 占用）",
          "No Bluetooth printer found (check that it is on and not connected to a phone app)")
    }
    static var bleAmbiguous: String {
        s("发现多台蓝牙打印机，请手动选择",
          "找到多台藍牙標籤機，請手動選擇",
          "Several Bluetooth printers found. Choose one.")
    }
    static func bleConnectFailed(_ detail: String) -> String {
        s("蓝牙连接失败: \(detail)",
          "藍牙連線失敗：\(detail)",
          "Bluetooth connection failed: \(detail)")
    }
    static var bleMissingCharacteristic: String {
        s("打印机缺少所需的蓝牙特征（写/通知）",
          "標籤機缺少所需的藍牙特徵（寫入／通知）",
          "The printer lacks the required Bluetooth characteristics (write/notify)")
    }
    static var transportReleased: String { s("传输已释放", "傳輸已釋放", "Transport released") }
    static var disconnected: String { s("已断开", "已中斷連線", "Disconnected") }
    static var connectTimeout: String { s("连接超时", "連線逾時", "Connection timed out") }
    static func serviceDiscoveryFailed(_ detail: String) -> String {
        s("服务发现失败: \(detail)",
          "服務探索失敗：\(detail)",
          "Service discovery failed: \(detail)")
    }
    static func characteristicDiscoveryFailed(_ detail: String) -> String {
        s("特征发现失败: \(detail)",
          "特徵探索失敗：\(detail)",
          "Characteristic discovery failed: \(detail)")
    }
    static func notifySubscribeFailed(_ detail: String) -> String {
        s("通知订阅失败: \(detail)",
          "通知訂閱失敗：\(detail)",
          "Notification subscription failed: \(detail)")
    }
    static func writeConfirmFailed(_ detail: String) -> String {
        s("写入确认失败: \(detail)",
          "寫入確認失敗：\(detail)",
          "Write confirmation failed: \(detail)")
    }
}
