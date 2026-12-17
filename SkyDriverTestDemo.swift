import Cocoa
import CoreGraphics
import Darwin

// MARK: - libproc bindings for resolving source PID (f41) to process name

@_silgen_name("proc_name")
private func c_proc_name(_ pid: Int32, _ buffer: UnsafeMutableRawPointer, _ buffersize: UInt32) -> Int32

@_silgen_name("proc_pidpath")
private func c_proc_pidpath(_ pid: Int32, _ buffer: UnsafeMutableRawPointer, _ buffersize: UInt32) -> Int32

private func resolveProcessName(pid: Int64) -> String {
    guard pid > 0 else { return "硬件HID" }
    if pid == Int64(getpid()) {
        return "SkyDriverTestDemo(自身)"
    }
    let p = pid_t(pid)
    if let app = NSRunningApplication(processIdentifier: p),
       let name = app.localizedName, !name.isEmpty {
        return name
    }
    var nameBuf = [CChar](repeating: 0, count: 256)
    let len = c_proc_name(p, &nameBuf, UInt32(nameBuf.count))
    if len > 0 {
        let s = String(cString: nameBuf)
        if !s.isEmpty { return s }
    }
    var pathBuf = [CChar](repeating: 0, count: 4096)
    let plen = c_proc_pidpath(p, &pathBuf, UInt32(pathBuf.count))
    if plen > 0 {
        let full = String(cString: pathBuf)
        let base = (full as NSString).lastPathComponent
        if !base.isEmpty { return base }
    }
    return "未知进程"
}

private func stateIDName(_ f45: Int64) -> String {
    switch f45 {
    case 1: return "1(HID)"
    case 0: return "0(Combined)"
    case -1: return "-1(Private)"
    default: return "\(f45)"
    }
}

// MARK: - Event classification (generic input-source verification)

enum EventVerdict {
    case hardwarePass       // f41 == 0 && f87 != 0 && f42 == 0 -> hardware event, pass
    case syntheticPid       // f41 > 0 -> synthetic event from another process
    case suspiciousNoDevice // f41 == 0 && f87 == 0 (click/key) -> missing device ID
    case suspiciousUserData // f41 == 0 && f87 != 0 && f42 != 0 -> 带 userData 标记
    case neutralInfo        // 滚轮/修饰键/移动等非主检测类型且 f41==0
    case nonEventAction     // 控件触发但无前置键鼠 CGEvent（疑似 AXUIElement / 程序调用）

    var tag: String {
        switch self {
        case .hardwarePass:       return "✅硬件/放行"
        case .syntheticPid:       return "🚨合成/告警"
        case .suspiciousNoDevice: return "⚠️异常/无f87"
        case .suspiciousUserData: return "⚠️带f42标记"
        case .neutralInfo:        return "ℹ️常规事件"
        case .nonEventAction:     return "⚡无事件/AX"
        }
    }

    var shortSourceLabel: String {
        switch self {
        case .hardwarePass:       return "真实硬件/已伪装"
        case .syntheticPid:       return "进程合成注入"
        case .suspiciousNoDevice: return "无硬件ID(f87=0)"
        case .suspiciousUserData: return "带userData标记"
        case .neutralInfo:        return "常规系统事件"
        case .nonEventAction:     return "无CGEvent(疑似AX)"
        }
    }

    var logColor: NSColor {
        switch self {
        case .hardwarePass:       return NSColor(calibratedRed: 0.36, green: 0.90, blue: 0.54, alpha: 1.0)
        case .syntheticPid:       return NSColor(calibratedRed: 1.00, green: 0.42, blue: 0.42, alpha: 1.0)
        case .suspiciousNoDevice: return NSColor(calibratedRed: 1.00, green: 0.72, blue: 0.28, alpha: 1.0)
        case .suspiciousUserData: return NSColor(calibratedRed: 0.98, green: 0.85, blue: 0.35, alpha: 1.0)
        case .neutralInfo:        return NSColor(calibratedRed: 0.68, green: 0.82, blue: 0.98, alpha: 1.0)
        case .nonEventAction:     return NSColor(calibratedRed: 0.86, green: 0.56, blue: 1.00, alpha: 1.0)
        }
    }

    var dotColor: NSColor {
        switch self {
        case .hardwarePass:       return NSColor(calibratedRed: 0.20, green: 0.84, blue: 0.45, alpha: 1.0)
        case .syntheticPid:       return NSColor(calibratedRed: 0.96, green: 0.28, blue: 0.28, alpha: 1.0)
        case .suspiciousNoDevice: return NSColor(calibratedRed: 0.98, green: 0.62, blue: 0.16, alpha: 1.0)
        case .suspiciousUserData: return NSColor(calibratedRed: 0.96, green: 0.80, blue: 0.20, alpha: 1.0)
        case .neutralInfo:        return NSColor(calibratedRed: 0.38, green: 0.68, blue: 0.98, alpha: 1.0)
        case .nonEventAction:     return NSColor(calibratedRed: 0.78, green: 0.40, blue: 0.98, alpha: 1.0)
        }
    }

    var bannerBgColor: NSColor {
        switch self {
        case .hardwarePass:       return NSColor(calibratedRed: 0.08, green: 0.24, blue: 0.14, alpha: 1.0)
        case .syntheticPid:       return NSColor(calibratedRed: 0.30, green: 0.09, blue: 0.09, alpha: 1.0)
        case .suspiciousNoDevice: return NSColor(calibratedRed: 0.28, green: 0.18, blue: 0.06, alpha: 1.0)
        case .suspiciousUserData: return NSColor(calibratedRed: 0.26, green: 0.22, blue: 0.06, alpha: 1.0)
        case .neutralInfo:        return NSColor(calibratedRed: 0.12, green: 0.18, blue: 0.26, alpha: 1.0)
        case .nonEventAction:     return NSColor(calibratedRed: 0.22, green: 0.10, blue: 0.28, alpha: 1.0)
        }
    }
}

struct EventRecord {
    let timestamp: CFAbsoluteTime
    let timeText: String
    let verdict: EventVerdict
    let eventName: String
    let cgType: UInt32
    let targetName: String
    let winPoint: NSPoint
    let screenPoint: CGPoint
    let f41: Int64
    let sourceLabel: String
    let f87: Int64
    let f45: Int64
    let f42: Int64
    let f7: Int64
    let isMouse: Bool
    let keyDesc: String
    let sourceVerdict: String
}

// MARK: - Interactive Click Target Pad

struct ClickMarker {
    let point: NSPoint
    let verdict: EventVerdict
    let index: Int
}

final class ClickTargetView: NSView {
    private var markers: [ClickMarker] = []
    private var clickSeq: Int = 0
    private var lastSummary: String = "点击此处任意位置（左键 / 右键 / 双击 / 滚轮），实时标记落点与来源颜色"

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 1
        layer?.borderColor = NSColor(calibratedWhite: 0.32, alpha: 1).cgColor
        layer?.backgroundColor = NSColor(calibratedRed: 0.11, green: 0.13, blue: 0.17, alpha: 1).cgColor
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("点击测试靶区")
        setAccessibilityIdentifier("click_target_pad")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    func recordHit(pointInSelf: NSPoint, verdict: EventVerdict, summary: String) {
        clickSeq += 1
        markers.append(ClickMarker(point: pointInSelf, verdict: verdict, index: clickSeq))
        if markers.count > 16 {
            markers.removeFirst(markers.count - 16)
        }
        lastSummary = "#\(clickSeq) \(summary)"
        needsDisplay = true
    }

    func clearMarkers() {
        markers.removeAll()
        clickSeq = 0
        lastSummary = "已清空落点 — 点击此处测试左键 / 右键 / 双击 / 滚轮"
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let b = bounds

        // Subtle grid & crosshair
        let gridPath = NSBezierPath()
        let step: CGFloat = 28
        var x = step
        while x < b.width {
            gridPath.move(to: NSPoint(x: x, y: 0))
            gridPath.line(to: NSPoint(x: x, y: b.height))
            x += step
        }
        var y = step
        while y < b.height {
            gridPath.move(to: NSPoint(x: 0, y: y))
            gridPath.line(to: NSPoint(x: b.width, y: y))
            y += step
        }
        NSColor(calibratedWhite: 1.0, alpha: 0.05).setStroke()
        gridPath.lineWidth = 1
        gridPath.stroke()

        // Center crosshair
        let cross = NSBezierPath()
        cross.move(to: NSPoint(x: b.midX - 14, y: b.midY))
        cross.line(to: NSPoint(x: b.midX + 14, y: b.midY))
        cross.move(to: NSPoint(x: b.midX, y: b.midY - 14))
        cross.line(to: NSPoint(x: b.midX, y: b.midY + 14))
        NSColor(calibratedWhite: 1.0, alpha: 0.16).setStroke()
        cross.lineWidth = 1
        cross.stroke()

        // Markers (oldest faint -> newest bright)
        let count = markers.count
        for (idx, m) in markers.enumerated() {
            let isLatest = (idx == count - 1)
            let alpha: CGFloat = isLatest ? 1.0 : max(0.22, CGFloat(idx + 1) / CGFloat(max(count, 1)) * 0.7)
            let c = m.verdict.dotColor.withAlphaComponent(alpha)

            if isLatest {
                let halo = NSBezierPath(ovalIn: NSRect(x: m.point.x - 14, y: m.point.y - 14, width: 28, height: 28))
                m.verdict.dotColor.withAlphaComponent(0.22).setFill()
                halo.fill()
                let ring = NSBezierPath(ovalIn: NSRect(x: m.point.x - 10, y: m.point.y - 10, width: 20, height: 20))
                c.setStroke()
                ring.lineWidth = 1.5
                ring.stroke()
            }

            let r: CGFloat = isLatest ? 4.5 : 3.2
            let dot = NSBezierPath(ovalIn: NSRect(x: m.point.x - r, y: m.point.y - r, width: r * 2, height: r * 2))
            c.setFill()
            dot.fill()

            let tag = "#\(m.index)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 9.5, weight: isLatest ? .bold : .regular),
                .foregroundColor: NSColor.white.withAlphaComponent(alpha)
            ]
            tag.draw(at: NSPoint(x: m.point.x + 7, y: m.point.y + 3), withAttributes: attrs)
        }

        // Top-left title & legend
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor(calibratedWhite: 0.85, alpha: 0.9)
        ]
        ("点击测试靶区" as NSString).draw(at: NSPoint(x: 10, y: b.height - 20), withAttributes: titleAttrs)

        let legendAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10),
            .foregroundColor: NSColor(calibratedWhite: 0.65, alpha: 0.9)
        ]
        let legendStr = "●绿=硬件放行  ●红=进程注入  ●橙=无f87" as NSString
        let legendSize = legendStr.size(withAttributes: legendAttrs)
        legendStr.draw(at: NSPoint(x: max(100, b.width - legendSize.width - 10), y: b.height - 19), withAttributes: legendAttrs)

        // Bottom summary line
        let sumAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular),
            .foregroundColor: NSColor(calibratedWhite: 0.92, alpha: 0.95)
        ]
        let sumRect = NSRect(x: 10, y: 6, width: b.width - 20, height: 16)
        (lastSummary as NSString).draw(in: sumRect, withAttributes: sumAttrs)
    }
}

// MARK: - Helper to build styled section card

private func makeCardView(bg: NSColor = NSColor(calibratedWhite: 0.14, alpha: 0.06)) -> NSView {
    let box = NSView()
    box.translatesAutoresizingMaskIntoConstraints = false
    box.wantsLayer = true
    box.layer?.cornerRadius = 8
    box.layer?.borderWidth = 1
    box.layer?.borderColor = NSColor.separatorColor.cgColor
    box.layer?.backgroundColor = bg.cgColor
    return box
}

// MARK: - AppDelegate

class AppDelegate: NSObject, NSApplicationDelegate, NSTextFieldDelegate {
    var window: NSWindow!
    var label: NSTextField!
    var sharingBadge: NSTextField!
    var statusLabel: NSTextField!
    var shotButton: NSButton!
    var toggleSharingBtn: NSButton!
    var previewView: NSImageView!
    var previewPlaceholder: NSTextField!

    // Interactive mock controls
    var btnLike: NSButton!
    var btnConfirm: NSButton!
    var btnMenu: NSButton!
    var btnResetCounts: NSButton!
    var clickPad: ClickTargetView!

    // Mock input area
    var sentHistoryLabel: NSTextField!
    var inputField: NSTextField!
    var sendBtn: NSButton!
    var clearInputBtn: NSButton!
    var sentMessages: [String] = []
    var lastInputText: String = ""

    // Bottom debug log panel
    var verdictBanner: NSView!
    var verdictTitleLabel: NSTextField!
    var verdictDetailLabel: NSTextField!
    var statsLabel: NSTextField!
    var ignoreMoveCheck: NSButton!
    var hideUpCheck: NSButton!
    var autoScrollCheck: NSButton!
    var copyLogBtn: NSButton!
    var clearLogBtn: NSButton!
    var logScrollView: NSScrollView!
    var logTextView: NSTextView!

    // State & counters
    var windowID: Int = 0
    var shooting = false
    var likeCount = 0
    var confirmCount = 0
    var menuCount = 0

    var totalEvents = 0
    var passEvents = 0
    var syntheticEvents = 0
    var noDeviceEvents = 0
    var nonEventActions = 0
    var logLineCount = 0
    let maxLogLines = 600

    var lastPointerRecord: EventRecord?
    var lastKeyRecord: EventRecord?
    var localMonitor: Any?

    let logFilePath = "/tmp/skydriver_testdemo_events.log"
    let logWriteQueue = DispatchQueue(label: "com.skydriver.testdemo.logwrite", qos: .utility)
    lazy var timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    // MARK: - App lifecycle

    func applicationDidFinishLaunching(_ n: Notification) {
        setupMainMenu()
        resetLogFile()
        buildUI()
        installEventMonitor()

        window.makeKeyAndOrderFront(nil)
        windowID = window.windowNumber
        print("WINDOW_ID \(windowID) sharingType=\(window.sharingType.rawValue) screenRecPerm=\(CGPreflightScreenCaptureAccess())")
        fflush(stdout)
        NSApp.activate(ignoringOtherApps: true)

        appendSystemLog("SkyDriver Test Demo 调试窗口已启动 | wid=\(windowID) sharingType=\(window.sharingType.rawValue) pid=\(getpid()) | 日志同步写入 \(logFilePath)")
        appendSystemLog("来源判定规则：f41(来源PID)==0 且 f87(设备ID)!=0 → 放行(硬件事件)；f41>0 或 f87==0 → 告警(合成事件)")
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            window.makeKeyAndOrderFront(nil)
        }
        return true
    }

    // Standard menu so Cmd+C / Cmd+V / Cmd+A / Cmd+Q work inside mock input box
    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "退出 SkyDriver Test Demo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z"))
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Build UI

    private func buildUI() {
        let W: CGFloat = 960, H: CGFloat = 740
        let rect = NSRect(x: 110, y: 150, width: W, height: H)
        window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 880, height: 650)
        window.isReleasedWhenClosed = false
        window.level = .normal

        let sm = ProcessInfo.processInfo.environment["SHARING"] ?? "none"
        if sm == "readonly" {
            window.sharingType = .readOnly
        } else if sm == "readwrite" {
            window.sharingType = .readWrite
        } else {
            window.sharingType = .none
        }

        let root = NSView(frame: NSRect(x: 0, y: 0, width: W, height: H))
        window.contentView = root

        // ===== TOP CONTAINER =====
        let topContainer = NSView()
        topContainer.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(topContainer)

        let leftCol = NSView()
        leftCol.translatesAutoresizingMaskIntoConstraints = false
        topContainer.addSubview(leftCol)

        // Top-Left Header Row
        label = NSTextField(labelWithString: "SKYDRIVER-TEST-TEXT-12345")
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = NSFont.boldSystemFont(ofSize: 20)
        leftCol.addSubview(label)

        sharingBadge = NSTextField(labelWithString: "")
        sharingBadge.translatesAutoresizingMaskIntoConstraints = false
        sharingBadge.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold)
        sharingBadge.alignment = .center
        sharingBadge.wantsLayer = true
        sharingBadge.layer?.cornerRadius = 5
        leftCol.addSubview(sharingBadge)

        let subLabel = NSTextField(labelWithString: "不可截屏测试靶子 (invisible to screen capture) · 输入事件来源检测")
        subLabel.translatesAutoresizingMaskIntoConstraints = false
        subLabel.font = NSFont.systemFont(ofSize: 12)
        subLabel.textColor = .secondaryLabelColor
        leftCol.addSubview(subLabel)

        // Screenshot & sharingType control row
        shotButton = NSButton(title: "开始截图（模拟截屏）", target: self, action: #selector(doShot))
        shotButton.translatesAutoresizingMaskIntoConstraints = false
        shotButton.bezelStyle = .rounded
        shotButton.setAccessibilityIdentifier("btn_screenshot")
        leftCol.addSubview(shotButton)

        toggleSharingBtn = NSButton(title: "Toggle sharingType", target: self, action: #selector(toggleSharing))
        toggleSharingBtn.translatesAutoresizingMaskIntoConstraints = false
        toggleSharingBtn.bezelStyle = .rounded
        toggleSharingBtn.setAccessibilityIdentifier("btn_toggle_sharing")
        leftCol.addSubview(toggleSharingBtn)

        statusLabel = NSTextField(labelWithString: "ready")
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = NSFont.systemFont(ofSize: 11.5)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        leftCol.addSubview(statusLabel)

        // ===== CARD 1: 模拟被点击区域 =====
        let clickCard = makeCardView()
        leftCol.addSubview(clickCard)

        let clickCardTitle = NSTextField(labelWithString: "模拟被点击的地方（点击任意按钮或下方靶区，底部立即显示来源）")
        clickCardTitle.translatesAutoresizingMaskIntoConstraints = false
        clickCardTitle.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        clickCard.addSubview(clickCardTitle)

        btnLike = NSButton(title: "按钮A · 点赞 (0)", target: self, action: #selector(onMockButton(_:)))
        btnLike.translatesAutoresizingMaskIntoConstraints = false
        btnLike.bezelStyle = .rounded
        btnLike.tag = 1
        btnLike.setAccessibilityIdentifier("btn_like")
        clickCard.addSubview(btnLike)

        btnConfirm = NSButton(title: "按钮B · 确认 (0)", target: self, action: #selector(onMockButton(_:)))
        btnConfirm.translatesAutoresizingMaskIntoConstraints = false
        btnConfirm.bezelStyle = .rounded
        btnConfirm.tag = 2
        btnConfirm.setAccessibilityIdentifier("btn_confirm")
        clickCard.addSubview(btnConfirm)

        btnMenu = NSButton(title: "按钮C · 菜单 (0)", target: self, action: #selector(onMockButton(_:)))
        btnMenu.translatesAutoresizingMaskIntoConstraints = false
        btnMenu.bezelStyle = .rounded
        btnMenu.tag = 3
        btnMenu.setAccessibilityIdentifier("btn_menu")
        clickCard.addSubview(btnMenu)

        btnResetCounts = NSButton(title: "重置", target: self, action: #selector(onResetMockTargets))
        btnResetCounts.translatesAutoresizingMaskIntoConstraints = false
        btnResetCounts.bezelStyle = .rounded
        btnResetCounts.setAccessibilityIdentifier("btn_reset_targets")
        clickCard.addSubview(btnResetCounts)

        clickPad = ClickTargetView(frame: .zero)
        clickPad.translatesAutoresizingMaskIntoConstraints = false
        clickCard.addSubview(clickPad)

        // ===== CARD 2: 模拟输入框 =====
        let inputCard = makeCardView()
        leftCol.addSubview(inputCard)

        let inputCardTitle = NSTextField(labelWithString: "测试输入框（测试点击聚焦、打字、Cmd+V 粘贴、回车或点发送）")
        inputCardTitle.translatesAutoresizingMaskIntoConstraints = false
        inputCardTitle.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        inputCard.addSubview(inputCardTitle)

        sentHistoryLabel = NSTextField(labelWithString: "💬 已发送记录：暂无（在下方输入框打字并回车或点「发送」）")
        sentHistoryLabel.translatesAutoresizingMaskIntoConstraints = false
        sentHistoryLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        sentHistoryLabel.textColor = .secondaryLabelColor
        sentHistoryLabel.lineBreakMode = .byTruncatingMiddle
        inputCard.addSubview(sentHistoryLabel)

        inputField = NSTextField(string: "")
        inputField.translatesAutoresizingMaskIntoConstraints = false
        inputField.placeholderString = "点这里输入或让 Agent 输入文字，按回车模拟发送..."
        inputField.font = NSFont.systemFont(ofSize: 13)
        inputField.delegate = self
        inputField.isEditable = true
        inputField.isSelectable = true
        inputField.isBezeled = true
        inputField.bezelStyle = .roundedBezel
        inputField.setAccessibilityIdentifier("mock_input")
        inputField.setAccessibilityLabel("测试输入框")
        inputCard.addSubview(inputField)

        sendBtn = NSButton(title: "发送", target: self, action: #selector(onSendMessage))
        sendBtn.translatesAutoresizingMaskIntoConstraints = false
        sendBtn.bezelStyle = .rounded
        sendBtn.setAccessibilityIdentifier("btn_send")
        inputCard.addSubview(sendBtn)

        clearInputBtn = NSButton(title: "清空", target: self, action: #selector(onClearInput))
        clearInputBtn.translatesAutoresizingMaskIntoConstraints = false
        clearInputBtn.bezelStyle = .rounded
        clearInputBtn.setAccessibilityIdentifier("btn_clear_input")
        inputCard.addSubview(clearInputBtn)

        // ===== TOP-RIGHT: 截图预览 =====
        let rightBox = NSView()
        rightBox.translatesAutoresizingMaskIntoConstraints = false
        rightBox.wantsLayer = true
        rightBox.layer?.cornerRadius = 8
        rightBox.layer?.backgroundColor = NSColor(calibratedWhite: 0.12, alpha: 1).cgColor
        rightBox.layer?.borderColor = NSColor(calibratedWhite: 0.32, alpha: 1).cgColor
        rightBox.layer?.borderWidth = 1
        topContainer.addSubview(rightBox)

        let ptitle = NSTextField(labelWithString: "截图预览（自带截图模拟）")
        ptitle.translatesAutoresizingMaskIntoConstraints = false
        ptitle.textColor = NSColor(calibratedWhite: 0.88, alpha: 1)
        ptitle.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        rightBox.addSubview(ptitle)

        previewPlaceholder = NSTextField(labelWithString: "点击左侧「开始截图（模拟截屏）」\n结果将显示在这里")
        previewPlaceholder.translatesAutoresizingMaskIntoConstraints = false
        previewPlaceholder.alignment = .center
        previewPlaceholder.textColor = NSColor(calibratedWhite: 0.52, alpha: 1)
        previewPlaceholder.font = NSFont.systemFont(ofSize: 12)
        rightBox.addSubview(previewPlaceholder)

        previewView = NSImageView()
        previewView.translatesAutoresizingMaskIntoConstraints = false
        previewView.imageScaling = .scaleProportionallyUpOrDown
        previewView.imageAlignment = .alignCenter
        rightBox.addSubview(previewView)

        // ===== BOTTOM PANEL: 点击 & 输入来源实时日志窗口 =====
        let bottomPanel = NSView()
        bottomPanel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(bottomPanel)

        let sep = NSBox()
        sep.translatesAutoresizingMaskIntoConstraints = false
        sep.boxType = .separator
        bottomPanel.addSubview(sep)

        // Live latest-verdict banner
        verdictBanner = NSView()
        verdictBanner.translatesAutoresizingMaskIntoConstraints = false
        verdictBanner.wantsLayer = true
        verdictBanner.layer?.cornerRadius = 7
        verdictBanner.layer?.borderWidth = 1
        verdictBanner.layer?.borderColor = NSColor(calibratedWhite: 0.30, alpha: 1).cgColor
        verdictBanner.layer?.backgroundColor = NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.19, alpha: 1).cgColor
        bottomPanel.addSubview(verdictBanner)

        verdictTitleLabel = NSTextField(labelWithString: "等待点击或键盘事件… 点击上方按钮、靶区或模拟输入框查看来源判定")
        verdictTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        verdictTitleLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .bold)
        verdictTitleLabel.textColor = .white
        verdictTitleLabel.lineBreakMode = .byTruncatingTail
        verdictBanner.addSubview(verdictTitleLabel)

        verdictDetailLabel = NSTextField(labelWithString: "检测字段：f41(来源PID) · f87(HID设备ID) · f45(EventSourceState) · f42(UserData) · f7(MouseSubtype)")
        verdictDetailLabel.translatesAutoresizingMaskIntoConstraints = false
        verdictDetailLabel.font = NSFont.monospacedSystemFont(ofSize: 10.8, weight: .regular)
        verdictDetailLabel.textColor = NSColor(calibratedWhite: 0.80, alpha: 1)
        verdictDetailLabel.lineBreakMode = .byTruncatingTail
        verdictBanner.addSubview(verdictDetailLabel)

        // Stats + filter toolbar
        statsLabel = NSTextField(labelWithString: "总计 0 ｜ ✅硬件放行 0 ｜ 🚨合成告警 0 ｜ ⚠️无f87 0 ｜ ⚡AX/无事件 0")
        statsLabel.translatesAutoresizingMaskIntoConstraints = false
        statsLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)
        bottomPanel.addSubview(statsLabel)

        ignoreMoveCheck = NSButton(checkboxWithTitle: "忽略鼠标移动", target: self, action: #selector(onIgnoreMoveToggled))
        ignoreMoveCheck.translatesAutoresizingMaskIntoConstraints = false
        ignoreMoveCheck.state = .on
        ignoreMoveCheck.font = NSFont.systemFont(ofSize: 11)
        bottomPanel.addSubview(ignoreMoveCheck)

        hideUpCheck = NSButton(checkboxWithTitle: "隐藏松开(Up)", target: nil, action: nil)
        hideUpCheck.translatesAutoresizingMaskIntoConstraints = false
        hideUpCheck.state = .off
        hideUpCheck.font = NSFont.systemFont(ofSize: 11)
        bottomPanel.addSubview(hideUpCheck)

        autoScrollCheck = NSButton(checkboxWithTitle: "自动滚动", target: nil, action: nil)
        autoScrollCheck.translatesAutoresizingMaskIntoConstraints = false
        autoScrollCheck.state = .on
        autoScrollCheck.font = NSFont.systemFont(ofSize: 11)
        bottomPanel.addSubview(autoScrollCheck)

        copyLogBtn = NSButton(title: "复制日志", target: self, action: #selector(onCopyLogs))
        copyLogBtn.translatesAutoresizingMaskIntoConstraints = false
        copyLogBtn.bezelStyle = .rounded
        copyLogBtn.controlSize = .small
        bottomPanel.addSubview(copyLogBtn)

        clearLogBtn = NSButton(title: "清空日志", target: self, action: #selector(onClearLogs))
        clearLogBtn.translatesAutoresizingMaskIntoConstraints = false
        clearLogBtn.bezelStyle = .rounded
        clearLogBtn.controlSize = .small
        bottomPanel.addSubview(clearLogBtn)

        // Monospace dark log view
        logScrollView = NSScrollView()
        logScrollView.translatesAutoresizingMaskIntoConstraints = false
        logScrollView.hasVerticalScroller = true
        logScrollView.hasHorizontalScroller = true
        logScrollView.borderType = .bezelBorder
        logScrollView.wantsLayer = true
        logScrollView.layer?.cornerRadius = 6

        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 920, height: 240))
        tv.isEditable = false
        tv.isSelectable = true
        tv.isRichText = true
        tv.backgroundColor = NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.12, alpha: 1)
        tv.textContainerInset = NSSize(width: 8, height: 6)
        tv.minSize = NSSize(width: 860, height: 200)
        tv.maxSize = NSSize(width: 4000, height: CGFloat.greatestFiniteMagnitude)
        tv.isHorizontallyResizable = true
        tv.isVerticallyResizable = true
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.containerSize = NSSize(width: 4000, height: CGFloat.greatestFiniteMagnitude)
        logTextView = tv
        logScrollView.documentView = tv
        bottomPanel.addSubview(logScrollView)

        // ===== AUTO LAYOUT CONSTRAINTS =====
        NSLayoutConstraint.activate([
            // Top container
            topContainer.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            topContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            topContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            topContainer.heightAnchor.constraint(equalToConstant: 360),

            // Left col vs Right preview box
            leftCol.topAnchor.constraint(equalTo: topContainer.topAnchor),
            leftCol.leadingAnchor.constraint(equalTo: topContainer.leadingAnchor),
            leftCol.bottomAnchor.constraint(equalTo: topContainer.bottomAnchor),
            leftCol.trailingAnchor.constraint(equalTo: rightBox.leadingAnchor, constant: -14),

            rightBox.topAnchor.constraint(equalTo: topContainer.topAnchor),
            rightBox.trailingAnchor.constraint(equalTo: topContainer.trailingAnchor),
            rightBox.bottomAnchor.constraint(equalTo: topContainer.bottomAnchor),
            rightBox.widthAnchor.constraint(equalToConstant: 310),

            // Left header
            label.topAnchor.constraint(equalTo: leftCol.topAnchor),
            label.leadingAnchor.constraint(equalTo: leftCol.leadingAnchor),

            sharingBadge.centerYAnchor.constraint(equalTo: label.centerYAnchor),
            sharingBadge.trailingAnchor.constraint(equalTo: leftCol.trailingAnchor),
            sharingBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 156),
            sharingBadge.heightAnchor.constraint(equalToConstant: 22),

            subLabel.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 3),
            subLabel.leadingAnchor.constraint(equalTo: leftCol.leadingAnchor),
            subLabel.trailingAnchor.constraint(equalTo: leftCol.trailingAnchor),

            // Control row
            shotButton.topAnchor.constraint(equalTo: subLabel.bottomAnchor, constant: 8),
            shotButton.leadingAnchor.constraint(equalTo: leftCol.leadingAnchor),
            shotButton.heightAnchor.constraint(equalToConstant: 28),

            toggleSharingBtn.centerYAnchor.constraint(equalTo: shotButton.centerYAnchor),
            toggleSharingBtn.leadingAnchor.constraint(equalTo: shotButton.trailingAnchor, constant: 8),
            toggleSharingBtn.heightAnchor.constraint(equalToConstant: 28),

            statusLabel.centerYAnchor.constraint(equalTo: shotButton.centerYAnchor),
            statusLabel.leadingAnchor.constraint(equalTo: toggleSharingBtn.trailingAnchor, constant: 10),
            statusLabel.trailingAnchor.constraint(equalTo: leftCol.trailingAnchor),

            // Click Card
            clickCard.topAnchor.constraint(equalTo: shotButton.bottomAnchor, constant: 10),
            clickCard.leadingAnchor.constraint(equalTo: leftCol.leadingAnchor),
            clickCard.trailingAnchor.constraint(equalTo: leftCol.trailingAnchor),
            clickCard.heightAnchor.constraint(equalToConstant: 162),

            clickCardTitle.topAnchor.constraint(equalTo: clickCard.topAnchor, constant: 8),
            clickCardTitle.leadingAnchor.constraint(equalTo: clickCard.leadingAnchor, constant: 10),
            clickCardTitle.trailingAnchor.constraint(equalTo: clickCard.trailingAnchor, constant: -10),

            btnLike.topAnchor.constraint(equalTo: clickCardTitle.bottomAnchor, constant: 7),
            btnLike.leadingAnchor.constraint(equalTo: clickCard.leadingAnchor, constant: 10),

            btnConfirm.centerYAnchor.constraint(equalTo: btnLike.centerYAnchor),
            btnConfirm.leadingAnchor.constraint(equalTo: btnLike.trailingAnchor, constant: 8),

            btnMenu.centerYAnchor.constraint(equalTo: btnLike.centerYAnchor),
            btnMenu.leadingAnchor.constraint(equalTo: btnConfirm.trailingAnchor, constant: 8),

            btnResetCounts.centerYAnchor.constraint(equalTo: btnLike.centerYAnchor),
            btnResetCounts.trailingAnchor.constraint(equalTo: clickCard.trailingAnchor, constant: -10),

            clickPad.topAnchor.constraint(equalTo: btnLike.bottomAnchor, constant: 8),
            clickPad.leadingAnchor.constraint(equalTo: clickCard.leadingAnchor, constant: 10),
            clickPad.trailingAnchor.constraint(equalTo: clickCard.trailingAnchor, constant: -10),
            clickPad.bottomAnchor.constraint(equalTo: clickCard.bottomAnchor, constant: -9),

            // Input Card
            inputCard.topAnchor.constraint(equalTo: clickCard.bottomAnchor, constant: 10),
            inputCard.leadingAnchor.constraint(equalTo: leftCol.leadingAnchor),
            inputCard.trailingAnchor.constraint(equalTo: leftCol.trailingAnchor),
            inputCard.bottomAnchor.constraint(equalTo: leftCol.bottomAnchor),

            inputCardTitle.topAnchor.constraint(equalTo: inputCard.topAnchor, constant: 8),
            inputCardTitle.leadingAnchor.constraint(equalTo: inputCard.leadingAnchor, constant: 10),
            inputCardTitle.trailingAnchor.constraint(equalTo: inputCard.trailingAnchor, constant: -10),

            sentHistoryLabel.topAnchor.constraint(equalTo: inputCardTitle.bottomAnchor, constant: 5),
            sentHistoryLabel.leadingAnchor.constraint(equalTo: inputCard.leadingAnchor, constant: 10),
            sentHistoryLabel.trailingAnchor.constraint(equalTo: inputCard.trailingAnchor, constant: -10),

            inputField.topAnchor.constraint(equalTo: sentHistoryLabel.bottomAnchor, constant: 7),
            inputField.leadingAnchor.constraint(equalTo: inputCard.leadingAnchor, constant: 10),
            inputField.trailingAnchor.constraint(equalTo: sendBtn.leadingAnchor, constant: -8),
            inputField.heightAnchor.constraint(equalToConstant: 26),

            sendBtn.centerYAnchor.constraint(equalTo: inputField.centerYAnchor),
            sendBtn.trailingAnchor.constraint(equalTo: clearInputBtn.leadingAnchor, constant: -6),
            sendBtn.widthAnchor.constraint(equalToConstant: 64),

            clearInputBtn.centerYAnchor.constraint(equalTo: inputField.centerYAnchor),
            clearInputBtn.trailingAnchor.constraint(equalTo: inputCard.trailingAnchor, constant: -10),
            clearInputBtn.widthAnchor.constraint(equalToConstant: 56),

            // Right preview box contents
            ptitle.topAnchor.constraint(equalTo: rightBox.topAnchor, constant: 10),
            ptitle.leadingAnchor.constraint(equalTo: rightBox.leadingAnchor, constant: 12),
            ptitle.trailingAnchor.constraint(equalTo: rightBox.trailingAnchor, constant: -12),

            previewPlaceholder.centerXAnchor.constraint(equalTo: rightBox.centerXAnchor),
            previewPlaceholder.centerYAnchor.constraint(equalTo: rightBox.centerYAnchor, constant: 10),
            previewPlaceholder.leadingAnchor.constraint(equalTo: rightBox.leadingAnchor, constant: 16),
            previewPlaceholder.trailingAnchor.constraint(equalTo: rightBox.trailingAnchor, constant: -16),

            previewView.topAnchor.constraint(equalTo: ptitle.bottomAnchor, constant: 8),
            previewView.leadingAnchor.constraint(equalTo: rightBox.leadingAnchor, constant: 8),
            previewView.trailingAnchor.constraint(equalTo: rightBox.trailingAnchor, constant: -8),
            previewView.bottomAnchor.constraint(equalTo: rightBox.bottomAnchor, constant: -8),

            // Bottom panel
            bottomPanel.topAnchor.constraint(equalTo: topContainer.bottomAnchor, constant: 10),
            bottomPanel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            bottomPanel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            bottomPanel.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),

            sep.topAnchor.constraint(equalTo: bottomPanel.topAnchor),
            sep.leadingAnchor.constraint(equalTo: bottomPanel.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: bottomPanel.trailingAnchor),

            verdictBanner.topAnchor.constraint(equalTo: sep.bottomAnchor, constant: 10),
            verdictBanner.leadingAnchor.constraint(equalTo: bottomPanel.leadingAnchor),
            verdictBanner.trailingAnchor.constraint(equalTo: bottomPanel.trailingAnchor),
            verdictBanner.heightAnchor.constraint(equalToConstant: 46),

            verdictTitleLabel.topAnchor.constraint(equalTo: verdictBanner.topAnchor, constant: 6),
            verdictTitleLabel.leadingAnchor.constraint(equalTo: verdictBanner.leadingAnchor, constant: 12),
            verdictTitleLabel.trailingAnchor.constraint(equalTo: verdictBanner.trailingAnchor, constant: -12),

            verdictDetailLabel.topAnchor.constraint(equalTo: verdictTitleLabel.bottomAnchor, constant: 2),
            verdictDetailLabel.leadingAnchor.constraint(equalTo: verdictBanner.leadingAnchor, constant: 12),
            verdictDetailLabel.trailingAnchor.constraint(equalTo: verdictBanner.trailingAnchor, constant: -12),

            // Toolbar
            statsLabel.topAnchor.constraint(equalTo: verdictBanner.bottomAnchor, constant: 8),
            statsLabel.leadingAnchor.constraint(equalTo: bottomPanel.leadingAnchor),

            clearLogBtn.centerYAnchor.constraint(equalTo: statsLabel.centerYAnchor),
            clearLogBtn.trailingAnchor.constraint(equalTo: bottomPanel.trailingAnchor),

            copyLogBtn.centerYAnchor.constraint(equalTo: statsLabel.centerYAnchor),
            copyLogBtn.trailingAnchor.constraint(equalTo: clearLogBtn.leadingAnchor, constant: -6),

            autoScrollCheck.centerYAnchor.constraint(equalTo: statsLabel.centerYAnchor),
            autoScrollCheck.trailingAnchor.constraint(equalTo: copyLogBtn.leadingAnchor, constant: -10),

            hideUpCheck.centerYAnchor.constraint(equalTo: statsLabel.centerYAnchor),
            hideUpCheck.trailingAnchor.constraint(equalTo: autoScrollCheck.leadingAnchor, constant: -8),

            ignoreMoveCheck.centerYAnchor.constraint(equalTo: statsLabel.centerYAnchor),
            ignoreMoveCheck.trailingAnchor.constraint(equalTo: hideUpCheck.leadingAnchor, constant: -8),

            // Log scrollview
            logScrollView.topAnchor.constraint(equalTo: statsLabel.bottomAnchor, constant: 7),
            logScrollView.leadingAnchor.constraint(equalTo: bottomPanel.leadingAnchor),
            logScrollView.trailingAnchor.constraint(equalTo: bottomPanel.trailingAnchor),
            logScrollView.bottomAnchor.constraint(equalTo: bottomPanel.bottomAnchor)
        ])

        updateSharingDisplay()
    }

    private func updateSharingDisplay() {
        switch window.sharingType {
        case .none:
            window.title = "SkyDriver Test Demo (sharingType=none)"
            sharingBadge.stringValue = " sharingType=none (防截屏开) "
            sharingBadge.textColor = NSColor(calibratedRed: 0.28, green: 0.92, blue: 0.56, alpha: 1)
            sharingBadge.layer?.backgroundColor = NSColor(calibratedRed: 0.08, green: 0.25, blue: 0.14, alpha: 1).cgColor
        case .readOnly:
            window.title = "SkyDriver Test Demo (sharingType=readOnly)"
            sharingBadge.stringValue = " sharingType=readOnly "
            sharingBadge.textColor = NSColor(calibratedRed: 1.0, green: 0.80, blue: 0.32, alpha: 1)
            sharingBadge.layer?.backgroundColor = NSColor(calibratedRed: 0.28, green: 0.20, blue: 0.06, alpha: 1).cgColor
        default:
            window.title = "SkyDriver Test Demo (sharingType=readWrite)"
            sharingBadge.stringValue = " sharingType=readWrite (可截屏) "
            sharingBadge.textColor = NSColor(calibratedRed: 1.0, green: 0.65, blue: 0.30, alpha: 1)
            sharingBadge.layer?.backgroundColor = NSColor(calibratedRed: 0.30, green: 0.15, blue: 0.06, alpha: 1).cgColor
        }
    }

    // MARK: - Event monitoring & source analysis

    private func installEventMonitor() {
        if let m = localMonitor {
            NSEvent.removeMonitor(m)
            localMonitor = nil
        }
        var mask: NSEvent.EventTypeMask = [
            .leftMouseDown, .leftMouseUp,
            .rightMouseDown, .rightMouseUp,
            .otherMouseDown, .otherMouseUp,
            .keyDown, .keyUp, .flagsChanged,
            .scrollWheel, .systemDefined
        ]
        if ignoreMoveCheck.state == .off {
            mask.insert([.mouseMoved, .leftMouseDragged, .rightMouseDragged])
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.inspectIncomingEvent(event)
            return event
        }
    }

    @objc func onIgnoreMoveToggled() {
        installEventMonitor()
    }

    private func inspectIncomingEvent(_ event: NSEvent) {
        let t = event.type
        let isMoveOrDrag = (t == .mouseMoved || t == .leftMouseDragged || t == .rightMouseDragged)
        if isMoveOrDrag && ignoreMoveCheck.state == .on {
            return
        }
        let isUp = (t == .leftMouseUp || t == .rightMouseUp || t == .otherMouseUp || t == .keyUp)
        if isUp && hideUpCheck.state == .on {
            return
        }
        if t == .scrollWheel && abs(event.scrollingDeltaY) < 0.01 && abs(event.scrollingDeltaX) < 0.01 {
            return
        }

        let isMouseLike = (
            t == .leftMouseDown || t == .leftMouseUp ||
            t == .rightMouseDown || t == .rightMouseUp ||
            t == .otherMouseDown || t == .otherMouseUp ||
            t == .scrollWheel || t == .mouseMoved ||
            t == .leftMouseDragged || t == .rightMouseDragged
        )
        // Mouse events must target our main window (event.window == nil means another app / outside click)
        if isMouseLike {
            guard event.window === self.window else { return }
        } else {
            if let ew = event.window {
                guard ew === self.window else { return }
            } else {
                guard self.window.isKeyWindow else { return }
            }
        }

        guard let cg = event.cgEvent else { return }

        let f41 = cg.getIntegerValueField(CGEventField(rawValue: 41)!) // kCGEventSourceUnixProcessID
        let f42 = cg.getIntegerValueField(CGEventField(rawValue: 42)!) // kCGEventSourceUserData
        let f45 = cg.getIntegerValueField(CGEventField(rawValue: 45)!) // kCGEventSourceStateID
        let f87 = cg.getIntegerValueField(CGEventField(rawValue: 87)!) // HID sender/device ID
        let f7  = cg.getIntegerValueField(CGEventField(rawValue: 7)!)  // kCGMouseEventSubtype
        let cgType = cg.type.rawValue
        let scrPt = cg.location
        let winPt = event.locationInWindow

        let isMouse: Bool
        let isPrimaryEventType: Bool
        let eventName: String
        var keyDesc = ""

        switch t {
        case .leftMouseDown:
            isMouse = true; isPrimaryEventType = true
            eventName = event.clickCount >= 2 ? "LeftDown(\(event.clickCount)x)" : "LeftDown"
        case .leftMouseUp:
            isMouse = true; isPrimaryEventType = true
            eventName = "LeftUp"
        case .rightMouseDown:
            isMouse = true; isPrimaryEventType = true
            eventName = "RightDown"
        case .rightMouseUp:
            isMouse = true; isPrimaryEventType = true
            eventName = "RightUp"
        case .otherMouseDown:
            isMouse = true; isPrimaryEventType = true
            eventName = "OtherDown(\(event.buttonNumber))"
        case .otherMouseUp:
            isMouse = true; isPrimaryEventType = true
            eventName = "OtherUp(\(event.buttonNumber))"
        case .keyDown:
            isMouse = false; isPrimaryEventType = true
            eventName = event.isARepeat ? "KeyDown(rep)" : "KeyDown"
            keyDesc = formatKeyDescription(event)
        case .keyUp:
            isMouse = false; isPrimaryEventType = true
            eventName = "KeyUp"
            keyDesc = formatKeyDescription(event)
        case .flagsChanged:
            isMouse = false; isPrimaryEventType = false
            eventName = "FlagsChanged"
            keyDesc = "code=\(event.keyCode)"
        case .scrollWheel:
            isMouse = true; isPrimaryEventType = false
            eventName = String(format: "Scroll(dy=%.1f)", event.scrollingDeltaY)
        case .mouseMoved:
            isMouse = true; isPrimaryEventType = false
            eventName = "MouseMoved"
        case .leftMouseDragged:
            isMouse = true; isPrimaryEventType = false
            eventName = "LeftDrag"
        case .rightMouseDragged:
            isMouse = true; isPrimaryEventType = false
            eventName = "RightDrag"
        case .systemDefined:
            isMouse = false; isPrimaryEventType = false
            eventName = "SystemDefined"
            keyDesc = "subtype=\(event.subtype.rawValue)"
        default:
            isMouse = false; isPrimaryEventType = false
            eventName = "Event(\(t.rawValue))"
        }

        // Resolve target control name
        let targetName = isMouse ? identifyMouseTarget(winPoint: winPt) : identifyKeyboardTarget()

        // Evaluate source-verification logic:
        // Hardware events have f87 != 0 && f41 < 1 (i.e. f41 == 0)
        let verdict: EventVerdict
        let sourceLabel: String
        let sourceVerdict: String

        if f41 > 0 {
            let pname = resolveProcessName(pid: f41)
            verdict = .syntheticPid
            sourceLabel = "PID:\(f41)(\(pname))"
            sourceVerdict = "告警(检测到进程注入)"
        } else if f87 == 0 {
            if isPrimaryEventType {
                verdict = .suspiciousNoDevice
                sourceLabel = "疑似合成(f41=0,f87=0)"
                sourceVerdict = "告警(缺少硬件设备ID)"
            } else {
                verdict = .neutralInfo
                sourceLabel = "系统事件(f41=0,f87=0)"
                sourceVerdict = "非主检类型"
            }
        } else if f42 != 0 {
            verdict = .suspiciousUserData
            sourceLabel = "硬件/已改写(f42!=0)"
            sourceVerdict = "放行但含userData"
        } else {
            verdict = .hardwarePass
            sourceLabel = "硬件HID"
            sourceVerdict = "放行(硬件事件)"
        }

        let now = CFAbsoluteTimeGetCurrent()
        let timeStr = timeFormatter.string(from: Date())
        let rec = EventRecord(
            timestamp: now,
            timeText: timeStr,
            verdict: verdict,
            eventName: eventName,
            cgType: cgType,
            targetName: targetName,
            winPoint: winPt,
            screenPoint: scrPt,
            f41: f41,
            sourceLabel: sourceLabel,
            f87: f87,
            f45: f45,
            f42: f42,
            f7: f7,
            isMouse: isMouse,
            keyDesc: keyDesc,
            sourceVerdict: sourceVerdict
        )

        if t == .leftMouseDown || t == .rightMouseDown || t == .otherMouseDown {
            lastPointerRecord = rec
            // If click landed inside clickPad, paint visual dot immediately
            if let cv = window.contentView {
                let ptInPad = clickPad.convert(winPt, from: cv)
                if clickPad.bounds.contains(ptInPad) {
                    let f87Hex = String(format: "0x%llx", UInt64(bitPattern: f87))
                    let padSummary = String(
                        format: "%@ (%.0f,%.0f) | %@ | 来源=%@ | f41=%lld f87=%@",
                        eventName, ptInPad.x, ptInPad.y, verdict.tag, sourceLabel, f41, f87Hex
                    )
                    clickPad.recordHit(pointInSelf: ptInPad, verdict: verdict, summary: padSummary)
                }
            }
        } else if t == .keyDown {
            lastKeyRecord = rec
        }

        // Update stats
        totalEvents += 1
        switch verdict {
        case .hardwarePass:       passEvents += 1
        case .syntheticPid:       syntheticEvents += 1
        case .suspiciousNoDevice: noDeviceEvents += 1
        case .suspiciousUserData: noDeviceEvents += 1
        case .nonEventAction:     nonEventActions += 1
        case .neutralInfo:        break
        }
        updateStatsLabel()

        // Update live banner (skip noisy mouseMoved unless user explicitly watches them)
        updateVerdictBanner(rec)

        // Format and append log line
        let f87Hex = String(format: "0x%llx", UInt64(bitPattern: f87))
        let posOrKey: String
        if isMouse {
            posOrKey = String(format: "win(%.0f,%.0f) scr(%.0f,%.0f)", winPt.x, winPt.y, scrPt.x, scrPt.y)
        } else {
            posOrKey = "key=\(keyDesc)"
        }
        let extraMouse = isMouse ? " f7=\(f7)" : ""
        let line = "\(timeStr) [\(verdict.tag)] \(pad(eventName, 12)) @\(pad(targetName, 12)) \(pad(posOrKey, 27)) | 来源=\(pad(sourceLabel, 22)) | f41=\(f41) f87=\(f87Hex) f45=\(f45) f42=\(f42)\(extraMouse) | 判定:\(sourceVerdict)"
        appendLogLine(line, color: verdict.logColor)
    }

    private func formatKeyDescription(_ event: NSEvent) -> String {
        var mods = ""
        let flags = event.modifierFlags
        if flags.contains(.command) { mods += "⌘" }
        if flags.contains(.control) { mods += "⌃" }
        if flags.contains(.option)  { mods += "⌥" }
        if flags.contains(.shift)   { mods += "⇧" }

        let ch: String
        switch event.keyCode {
        case 36, 76: ch = "Enter"
        case 48: ch = "Tab"
        case 49: ch = "Space"
        case 51: ch = "Backspace"
        case 53: ch = "Esc"
        case 123: ch = "←"
        case 124: ch = "→"
        case 125: ch = "↓"
        case 126: ch = "↑"
        default:
            let raw = (event.characters?.isEmpty == false) ? event.characters : event.charactersIgnoringModifiers
            if let s = raw, !s.isEmpty {
                let clean = s
                    .replacingOccurrences(of: "\r", with: "\\r")
                    .replacingOccurrences(of: "\n", with: "\\n")
                    .replacingOccurrences(of: "\t", with: "\\t")
                ch = "\"\(clean)\""
            } else {
                ch = "code(\(event.keyCode))"
            }
        }
        return "\(mods)\(ch)(kc=\(event.keyCode))"
    }

    private func identifyMouseTarget(winPoint: NSPoint) -> String {
        guard let cv = window.contentView else { return "主窗口" }
        if winPoint.x < 0 || winPoint.x > cv.bounds.width || winPoint.y < 0 {
            return "窗口边缘"
        }
        if winPoint.y > cv.bounds.height {
            return "窗口标题栏"
        }
        guard var v = cv.hitTest(winPoint) else { return "窗口空白区" }
        while true {
            if v === clickPad { return "点击靶区" }
            if v === inputField { return "模拟输入框" }
            if let tv = v as? NSTextView, (tv.delegate as AnyObject?) === inputField {
                return "模拟输入框"
            }
            if v === btnLike { return "按钮A·点赞" }
            if v === btnConfirm { return "按钮B·确认" }
            if v === btnMenu { return "按钮C·菜单" }
            if v === btnResetCounts { return "重置按钮" }
            if v === sendBtn { return "发送按钮" }
            if v === clearInputBtn { return "清空输入" }
            if v === shotButton { return "开始截图" }
            if v === toggleSharingBtn { return "切换sharing" }
            if v === previewView { return "截图预览" }
            if v === logTextView || v === logScrollView { return "日志窗口" }
            if v === copyLogBtn { return "复制日志" }
            if v === clearLogBtn { return "清空日志" }
            if v === ignoreMoveCheck || v === hideUpCheck || v === autoScrollCheck { return "日志过滤项" }
            guard let sup = v.superview, sup !== cv else { break }
            v = sup
        }
        return "窗口空白区"
    }

    private func identifyKeyboardTarget() -> String {
        if let fr = window.firstResponder {
            if fr === inputField { return "模拟输入框" }
            if let tv = fr as? NSTextView, (tv.delegate as AnyObject?) === inputField {
                return "模拟输入框"
            }
            if fr === logTextView { return "日志窗口" }
        }
        return "主窗口"
    }

    private func updateVerdictBanner(_ rec: EventRecord) {
        let f87Hex = String(format: "0x%llx", UInt64(bitPattern: rec.f87))
        verdictBanner.layer?.backgroundColor = rec.verdict.bannerBgColor.cgColor
        verdictBanner.layer?.borderColor = rec.verdict.dotColor.withAlphaComponent(0.65).cgColor
        verdictTitleLabel.stringValue = "\(rec.verdict.tag)  最新事件：\(rec.eventName) @ \(rec.targetName)  →  来源：\(rec.sourceLabel)（来源判定：\(rec.sourceVerdict)）"
        let locPart = rec.isMouse
            ? String(format: "win=(%.0f,%.0f) scr=(%.0f,%.0f) f7=%lld", rec.winPoint.x, rec.winPoint.y, rec.screenPoint.x, rec.screenPoint.y, rec.f7)
            : "key=\(rec.keyDesc)"
        verdictDetailLabel.stringValue = "f41(来源PID)=\(rec.f41)   f87(设备ID)=\(f87Hex)   f45(状态)=\(stateIDName(rec.f45))   f42(userData)=\(rec.f42)   cgType=\(rec.cgType)   \(locPart)"
    }

    private func updateBannerForAction(title: String, detail: String, verdict: EventVerdict) {
        verdictBanner.layer?.backgroundColor = verdict.bannerBgColor.cgColor
        verdictBanner.layer?.borderColor = verdict.dotColor.withAlphaComponent(0.65).cgColor
        verdictTitleLabel.stringValue = title
        verdictDetailLabel.stringValue = detail
    }

    private func updateStatsLabel() {
        statsLabel.stringValue = "总计 \(totalEvents) ｜ ✅硬件放行 \(passEvents) ｜ 🚨合成告警 \(syntheticEvents) ｜ ⚠️无f87 \(noDeviceEvents) ｜ ⚡AX/无事件 \(nonEventActions)"
    }

    private func recentTriggerContext(allowKeyboard: Bool) -> (verdict: EventVerdict, summary: String, isAxSuspected: Bool) {
        let now = CFAbsoluteTimeGetCurrent()
        var best: EventRecord?
        if let p = lastPointerRecord, now - p.timestamp <= 0.45 {
            best = p
        }
        if allowKeyboard, let k = lastKeyRecord, now - k.timestamp <= 0.45 {
            if best == nil || k.timestamp > best!.timestamp {
                best = k
            }
        }
        if let r = best {
            let f87Hex = String(format: "0x%llx", UInt64(bitPattern: r.f87))
            return (r.verdict, "\(r.sourceLabel) [\(r.eventName) f41=\(r.f41) f87=\(f87Hex)]", false)
        }
        return (.nonEventAction, "未检测到前置鼠标/键盘 CGEvent（疑似 AXUIElement / 程序直接调用）", true)
    }

    // MARK: - Mock button & input box actions

    @objc func onMockButton(_ sender: NSButton) {
        let name: String
        let count: Int
        switch sender.tag {
        case 1:
            likeCount += 1; count = likeCount; name = "按钮A·点赞"
            btnLike.title = "按钮A · 点赞 (\(count))"
        case 2:
            confirmCount += 1; count = confirmCount; name = "按钮B·确认"
            btnConfirm.title = "按钮B · 确认 (\(count))"
        default:
            menuCount += 1; count = menuCount; name = "按钮C·菜单"
            btnMenu.title = "按钮C · 菜单 (\(count))"
        }

        let ctx = recentTriggerContext(allowKeyboard: true)
        if ctx.isAxSuspected {
            nonEventActions += 1
            totalEvents += 1
            updateStatsLabel()
            updateBannerForAction(
                title: "⚡ 无事件触发(AX)：\(name) 被激活（第\(count)次）→ 无前置鼠标/键盘 CGEvent",
                detail: "推测来源：AXUIElementPerformAction(AXPress) 或 AppKit 直接调用，不经过 CGEventTap",
                verdict: .nonEventAction
            )
        }
        let timeStr = timeFormatter.string(from: Date())
        let tag = ctx.isAxSuspected ? "⚡无事件/AX" : "🎯控件触发"
        let color = ctx.isAxSuspected ? EventVerdict.nonEventAction.logColor : NSColor(calibratedRed: 0.45, green: 0.85, blue: 1.0, alpha: 1.0)
        appendLogLine("\(timeStr) [\(tag)] \(name) 被点击 (累计 \(count) 次) ← 关联来源：\(ctx.summary)", color: color)
    }

    @objc func onResetMockTargets() {
        likeCount = 0; confirmCount = 0; menuCount = 0
        btnLike.title = "按钮A · 点赞 (0)"
        btnConfirm.title = "按钮B · 确认 (0)"
        btnMenu.title = "按钮C · 菜单 (0)"
        clickPad.clearMarkers()
        appendSystemLog("已重置模拟按钮计数与点击靶区落点")
    }

    @objc func onSendMessage() {
        let text = inputField.stringValue
        let ctx = recentTriggerContext(allowKeyboard: true)
        if ctx.isAxSuspected {
            nonEventActions += 1
            totalEvents += 1
            updateStatsLabel()
        }
        let timeStr = timeFormatter.string(from: Date())
        if text.isEmpty {
            appendLogLine("\(timeStr) [💬模拟发送] 输入框为空，未发送 ← 关联来源：\(ctx.summary)", color: .lightGray)
            return
        }
        sentMessages.append(text)
        let idx = sentMessages.count
        let shortSrc = ctx.isAxSuspected ? "AX/无事件" : ctx.verdict.shortSourceLabel
        sentHistoryLabel.stringValue = "💬 已发送 [#\(idx)]: \"\(text)\"  (\(shortSrc))"
        sentHistoryLabel.textColor = .labelColor
        inputField.stringValue = ""
        lastInputText = ""

        let color = ctx.isAxSuspected ? EventVerdict.nonEventAction.logColor : NSColor(calibratedRed: 0.40, green: 0.92, blue: 0.92, alpha: 1.0)
        appendLogLine("\(timeStr) [💬模拟发送] #\(idx) 内容=\"\(text)\" ← 关联来源：\(ctx.summary)", color: color)
    }

    @objc func onClearInput() {
        inputField.stringValue = ""
        lastInputText = ""
        appendSystemLog("已清空模拟输入框")
    }

    // NSTextFieldDelegate
    func controlTextDidBeginEditing(_ obj: Notification) {
        let ctx = recentTriggerContext(allowKeyboard: true)
        let timeStr = timeFormatter.string(from: Date())
        let color = ctx.isAxSuspected ? EventVerdict.nonEventAction.logColor : NSColor(calibratedRed: 0.65, green: 0.85, blue: 1.0, alpha: 1.0)
        appendLogLine("\(timeStr) [✏️输入焦点] 模拟输入框获得焦点 ← 关联来源：\(ctx.summary)", color: color)
    }

    func controlTextDidChange(_ obj: Notification) {
        let cur = inputField.stringValue
        let delta = cur.count - lastInputText.count
        lastInputText = cur

        let now = CFAbsoluteTimeGetCurrent()
        let recentKey = (lastKeyRecord != nil && (now - lastKeyRecord!.timestamp) <= 0.35)
        let recentClick = (lastPointerRecord != nil && (now - lastPointerRecord!.timestamp) <= 0.35)

        let method: String
        let color: NSColor
        if recentKey {
            let r = lastKeyRecord!
            if r.keyDesc.contains("⌘\"v\"") || r.keyDesc.contains("⌘\"V\"") {
                method = "快捷键粘贴(⌘V) ← \(r.sourceLabel)"
                color = NSColor(calibratedRed: 0.98, green: 0.82, blue: 0.38, alpha: 1.0)
            } else if delta > 1 {
                method = "输入法上屏/批量写入(+\(delta)字) ← \(r.sourceLabel)"
                color = NSColor(calibratedRed: 0.52, green: 0.88, blue: 0.98, alpha: 1.0)
            } else {
                method = "键盘输入 ← \(r.sourceLabel) [f41=\(r.f41)]"
                color = NSColor(calibratedRed: 0.55, green: 0.86, blue: 0.95, alpha: 1.0)
            }
        } else if recentClick {
            method = "菜单粘贴/拖拽 ← \(lastPointerRecord!.sourceLabel)"
            color = NSColor(calibratedRed: 0.98, green: 0.82, blue: 0.38, alpha: 1.0)
        } else {
            nonEventActions += 1
            totalEvents += 1
            updateStatsLabel()
            method = "无前置按键事件（疑似 AXSetValue / 剪贴板或程序直接注入！）"
            color = EventVerdict.nonEventAction.logColor
            updateBannerForAction(
                title: "⚡ 无事件文本写入：模拟输入框内容变为 \"\(cur)\"",
                detail: "未检测到前置键盘/鼠标 CGEvent → 疑似通过 AXUIElement(AXSetValue) 或程序直接修改",
                verdict: .nonEventAction
            )
        }

        let timeStr = timeFormatter.string(from: Date())
        let sign = delta >= 0 ? "+\(delta)" : "\(delta)"
        appendLogLine("\(timeStr) [⌨️输入变更] 文本=\"\(cur)\" (Δ=\(sign)字) | 方式=\(method)", color: color)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            onSendMessage()
            return true
        }
        return false
    }

    // MARK: - Test demo actions (sharingType & built-in screenshot)

    @objc func toggleSharing() {
        window.sharingType = (window.sharingType == .none) ? .readWrite : .none
        updateSharingDisplay()
        statusLabel.stringValue = "sharingType = \(window.sharingType.rawValue)"
        print("sharingType now \(window.sharingType.rawValue)")
        fflush(stdout)
        appendSystemLog("切换窗口 sharingType → \(window.sharingType.rawValue) (\(window.sharingType == .none ? "防截屏开" : "可截屏"))")
    }

    @objc func doShot() {
        guard !shooting else { return }
        shooting = true
        shotButton.isEnabled = false
        let original = window.sharingType
        window.sharingType = .readOnly
        window.title = "SkyDriver Test Demo (临时 sharingType=readOnly 截图中…)"
        statusLabel.stringValue = "请框选截图区域（可框住本窗口）…"
        appendSystemLog("开始自带截图模拟：临时将 sharingType 设为 readOnly")

        let path = "/tmp/skydriver_testdemo_shot_\(getpid()).png"
        try? FileManager.default.removeItem(atPath: path)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-i", "-x", path]
        p.terminationHandler = { _ in
            DispatchQueue.main.async {
                self.window.sharingType = original
                self.updateSharingDisplay()
                self.shooting = false
                self.shotButton.isEnabled = true
                if let img = NSImage(contentsOfFile: path), img.size.width > 1 {
                    try? FileManager.default.removeItem(atPath: path)
                    self.previewView.image = img
                    self.previewPlaceholder.isHidden = true
                    self.statusLabel.stringValue = "截图完成：\(Int(img.size.width))x\(Int(img.size.height))"
                    print("SHOT_RESULT preview \(Int(img.size.width))x\(Int(img.size.height)) (not saved)")
                    self.appendSystemLog("自带截图完成 \(Int(img.size.width))x\(Int(img.size.height))，已恢复 sharingType=\(original.rawValue)")
                } else {
                    self.statusLabel.stringValue = "已取消截图"
                    self.appendSystemLog("自带截图已取消，已恢复 sharingType=\(original.rawValue)")
                }
                fflush(stdout)
            }
        }
        do {
            try p.run()
        } catch {
            window.sharingType = original
            updateSharingDisplay()
            shooting = false
            shotButton.isEnabled = true
            statusLabel.stringValue = "启动 screencapture 失败: \(error)"
        }
    }

    // MARK: - Log window utilities

    @objc func onCopyLogs() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(logTextView.string, forType: .string)
        statusLabel.stringValue = "已复制全部事件日志到剪贴板"
    }

    @objc func onClearLogs() {
        logTextView.string = ""
        logLineCount = 0
        totalEvents = 0
        passEvents = 0
        syntheticEvents = 0
        noDeviceEvents = 0
        nonEventActions = 0
        updateStatsLabel()
        verdictBanner.layer?.backgroundColor = NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.19, alpha: 1).cgColor
        verdictBanner.layer?.borderColor = NSColor(calibratedWhite: 0.30, alpha: 1).cgColor
        verdictTitleLabel.stringValue = "日志已清空 — 等待下一次点击或键盘输入…"
        verdictDetailLabel.stringValue = "检测字段：f41(来源PID) · f87(HID设备ID) · f45(EventSourceState) · f42(UserData) · f7(MouseSubtype)"
        resetLogFile()
        appendSystemLog("日志已清空")
    }

    private func displayWidth(_ s: String) -> Int {
        var w = 0
        for scalar in s.unicodeScalars {
            w += (scalar.value < 0x80) ? 1 : 2
        }
        return w
    }

    private func pad(_ s: String, _ width: Int) -> String {
        let w = displayWidth(s)
        if w >= width { return s }
        return s + String(repeating: " ", count: width - w)
    }

    private func resetLogFile() {
        let path = logFilePath
        logWriteQueue.async {
            try? "".write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    private func writeLogFileLine(_ line: String) {
        let path = logFilePath
        let out = line + "\n"
        guard let data = out.data(using: .utf8) else { return }
        logWriteQueue.async {
            if let fh = FileHandle(forWritingAtPath: path) {
                fh.seekToEndOfFile()
                fh.write(data)
                try? fh.close()
            } else {
                FileManager.default.createFile(atPath: path, contents: data, attributes: nil)
            }
        }
    }

    private func appendSystemLog(_ msg: String) {
        let timeStr = timeFormatter.string(from: Date())
        appendLogLine("\(timeStr) [SYS] \(msg)", color: NSColor(calibratedWhite: 0.62, alpha: 1))
    }

    private func appendLogLine(_ line: String, color: NSColor) {
        writeLogFileLine(line)

        let font = NSFont.monospacedSystemFont(ofSize: 11.2, weight: .regular)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color
        ]
        let attrStr = NSAttributedString(string: line + "\n", attributes: attrs)
        if let storage = logTextView.textStorage {
            storage.beginEditing()
            storage.append(attrStr)
            logLineCount += 1
            if logLineCount > maxLogLines {
                // Trim oldest 100 lines to keep UI snappy
                let str = storage.string as NSString
                var cutIdx = 0
                var removed = 0
                while removed < 100 && cutIdx < str.length {
                    let r = str.range(of: "\n", options: [], range: NSRange(location: cutIdx, length: str.length - cutIdx))
                    if r.location == NSNotFound { break }
                    cutIdx = r.location + 1
                    removed += 1
                }
                if cutIdx > 0 {
                    storage.deleteCharacters(in: NSRange(location: 0, length: cutIdx))
                    logLineCount -= removed
                }
            }
            storage.endEditing()
        }
        if autoScrollCheck.state == .on {
            logTextView.scrollToEndOfDocument(nil)
        }
    }
}

let app = NSApplication.shared
let d = AppDelegate()
app.delegate = d
app.setActivationPolicy(.regular)
app.run()
