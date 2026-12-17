import Cocoa
import CoreGraphics

final class AppDelegate: NSObject, NSApplicationDelegate, NSTextFieldDelegate {
    private var window: NSWindow!
    private var statusLabel: NSTextField!
    private var sharingBadge: NSTextField!
    private var toggleSharingButton: NSButton!
    private var shotButton: NSButton!
    private var previewView: NSImageView!
    private var previewPlaceholder: NSTextField!

    // Verdict banner & stats
    private var verdictBanner: NSView!
    private var verdictTitleLabel: NSTextField!
    private var verdictDetailLabel: NSTextField!
    private var statsLabel: NSTextField!

    // Interactive test controls
    private var btnLike: NSButton!
    private var btnConfirm: NSButton!
    private var btnMenu: NSButton!
    private var clickPad: ClickTargetView!
    private var mockInputField: NSTextField!
    private var btnSend: NSButton!
    private var btnClearInput: NSButton!
    private var sentHistoryLabel: NSTextField!

    // Log controls & display
    private var ignoreMoveCheck: NSButton!
    private var hideUpCheck: NSButton!
    private var copyLogBtn: NSButton!
    private var clearLogBtn: NSButton!
    private var logScrollView: NSScrollView!
    private var logTextView: NSTextView!

    // Runtime state
    private let logWriter = EventLogWriter()
    private var localMonitor: Any?
    private var shooting = false

    private var likeCount = 0
    private var confirmCount = 0
    private var menuCount = 0
    private var sentCount = 0
    private var lastInputText = ""

    private var totalEvents = 0
    private var passEvents = 0
    private var syntheticEvents = 0
    private var noDeviceEvents = 0
    private var userDataEvents = 0
    private var nonEventActions = 0
    private var logLineCount = 0
    private let maxLogLines = 800

    private var lastPointerRecord: EventRecord?
    private var lastKeyRecord: EventRecord?

    private let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss.SSS"
        return df
    }()

    // MARK: - App Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        buildUI()
        logWriter.reset()
        installEventMonitor()
        appendSystemLog("SkyDriverTestDemo 已启动 | pid=\(getpid()) | 日志路径=\(logWriter.path)")
        appendSystemLog("当前窗口默认 sharingType=none（防截屏），可配合 SkyPro 验证窗口镜像与内核虚拟 HID 输入。")
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let mon = localMonitor {
            NSEvent.removeMonitor(mon)
            localMonitor = nil
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    // MARK: - Menu Setup (enables Cmd+C/V/A/X/Q in text field)

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出 SkyDriver Test Demo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: - UI Construction

    private func buildUI() {
        let winW: CGFloat = 960
        let winH: CGFloat = 780
        window = NSWindow(
            contentRect: NSRect(x: 120, y: 80, width: winW, height: winH),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 860, height: 700)
        window.sharingType = .none
        window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.15, alpha: 1.0)

        let cv = NSView(frame: NSRect(x: 0, y: 0, width: winW, height: winH))
        window.contentView = cv

        // --- Row 1 (Top): Sharing Status + Screenshot Test + Preview ---
        let topCard = makeCard(frame: NSRect(x: 16, y: winH - 96, width: winW - 32, height: 80))
        cv.addSubview(topCard)

        sharingBadge = makeBadge(frame: NSRect(x: 14, y: 44, width: 250, height: 24))
        topCard.addSubview(sharingBadge)

        toggleSharingButton = makeButton(
            title: "切换 sharingType",
            frame: NSRect(x: 274, y: 42, width: 150, height: 28),
            action: #selector(toggleSharing),
            axID: "btn_toggle_sharing"
        )
        topCard.addSubview(toggleSharingButton)

        shotButton = makeButton(
            title: "📷 自带截图测试",
            frame: NSRect(x: 434, y: 42, width: 148, height: 28),
            action: #selector(doShot),
            axID: "btn_screenshot"
        )
        topCard.addSubview(shotButton)

        statusLabel = makeLabel(
            text: "等待测试事件…（默认 sharingType=none 防截屏）",
            frame: NSRect(x: 14, y: 12, width: 690, height: 20),
            size: 12,
            weight: .regular,
            color: NSColor(calibratedWhite: 0.78, alpha: 1.0)
        )
        topCard.addSubview(statusLabel)

        let previewBox = NSView(frame: NSRect(x: topCard.bounds.width - 190, y: 8, width: 176, height: 64))
        previewBox.wantsLayer = true
        previewBox.layer?.cornerRadius = 6
        previewBox.layer?.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 1.0).cgColor
        previewBox.layer?.borderWidth = 1
        previewBox.layer?.borderColor = NSColor(calibratedWhite: 0.28, alpha: 1.0).cgColor
        topCard.addSubview(previewBox)

        previewView = NSImageView(frame: previewBox.bounds.insetBy(dx: 2, dy: 2))
        previewView.imageScaling = .scaleProportionallyUpOrDown
        previewBox.addSubview(previewView)

        previewPlaceholder = makeLabel(
            text: "截图预览区",
            frame: NSRect(x: 0, y: 22, width: previewBox.bounds.width, height: 18),
            size: 11,
            weight: .medium,
            color: NSColor(calibratedWhite: 0.48, alpha: 1.0)
        )
        previewPlaceholder.alignment = .center
        previewBox.addSubview(previewPlaceholder)

        // --- Row 2: Live Verdict Banner ---
        verdictBanner = NSView(frame: NSRect(x: 16, y: winH - 170, width: winW - 32, height: 64))
        verdictBanner.wantsLayer = true
        verdictBanner.layer?.cornerRadius = 8
        verdictBanner.layer?.borderWidth = 1.4
        verdictBanner.layer?.backgroundColor = NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.19, alpha: 1.0).cgColor
        verdictBanner.layer?.borderColor = NSColor(calibratedWhite: 0.30, alpha: 1.0).cgColor
        cv.addSubview(verdictBanner)

        verdictTitleLabel = makeLabel(
            text: "等待点击或键盘事件 — 将实时校验 f41(来源PID) / f87(设备ID) / f42(userData) / f45(stateID)",
            frame: NSRect(x: 14, y: 36, width: verdictBanner.bounds.width - 28, height: 20),
            size: 13.5,
            weight: .bold,
            color: .white
        )
        verdictBanner.addSubview(verdictTitleLabel)

        verdictDetailLabel = makeLabel(
            text: "通用硬件放行规则：f41 == 0 && f87 != 0 && f42 == 0",
            frame: NSRect(x: 14, y: 12, width: verdictBanner.bounds.width - 28, height: 18),
            size: 11.5,
            weight: .regular,
            color: NSColor(calibratedWhite: 0.80, alpha: 1.0)
        )
        verdictBanner.addSubview(verdictDetailLabel)

        // --- Row 3: Interactive Buttons Row ---
        let btnRowY = winH - 216
        btnLike = makeButton(
            title: "👍 模拟按钮A (0)",
            frame: NSRect(x: 16, y: btnRowY, width: 164, height: 34),
            action: #selector(onMockButton(_:)),
            axID: "btn_like"
        )
        btnLike.tag = 1
        cv.addSubview(btnLike)

        btnConfirm = makeButton(
            title: "✅ 模拟按钮B (0)",
            frame: NSRect(x: 192, y: btnRowY, width: 164, height: 34),
            action: #selector(onMockButton(_:)),
            axID: "btn_confirm"
        )
        btnConfirm.tag = 2
        cv.addSubview(btnConfirm)

        btnMenu = makeButton(
            title: "⚙️ 模拟按钮C (0)",
            frame: NSRect(x: 368, y: btnRowY, width: 164, height: 34),
            action: #selector(onMockButton(_:)),
            axID: "btn_menu"
        )
        btnMenu.tag = 3
        cv.addSubview(btnMenu)

        let resetTargetsBtn = makeButton(
            title: "重置控件计数",
            frame: NSRect(x: 544, y: btnRowY, width: 124, height: 34),
            action: #selector(onResetMockTargets),
            axID: "btn_reset_targets"
        )
        cv.addSubview(resetTargetsBtn)

        statsLabel = makeLabel(
            text: "",
            frame: NSRect(x: 680, y: btnRowY + 7, width: winW - 696, height: 20),
            size: 11,
            weight: .medium,
            color: NSColor(calibratedWhite: 0.78, alpha: 1.0)
        )
        statsLabel.alignment = .right
        cv.addSubview(statsLabel)

        // --- Row 4: Click Target Pad ---
        clickPad = ClickTargetView(frame: NSRect(x: 16, y: winH - 352, width: winW - 32, height: 124))
        cv.addSubview(clickPad)

        // --- Row 5: Mock Text Input & Send ---
        let inputRowY = winH - 404
        let inputPrompt = makeLabel(
            text: "模拟输入框:",
            frame: NSRect(x: 16, y: inputRowY + 7, width: 78, height: 20),
            size: 12,
            weight: .semibold,
            color: NSColor(calibratedWhite: 0.88, alpha: 1.0)
        )
        cv.addSubview(inputPrompt)

        mockInputField = NSTextField(frame: NSRect(x: 98, y: inputRowY + 3, width: 410, height: 28))
        mockInputField.placeholderString = "点击聚焦后打字 / 中文 / Emoji / Cmd+V，回车或点发送"
        mockInputField.font = NSFont.systemFont(ofSize: 13)
        mockInputField.delegate = self
        mockInputField.setAccessibilityIdentifier("mock_input")
        cv.addSubview(mockInputField)

        btnSend = makeButton(
            title: "💬 发送",
            frame: NSRect(x: 518, y: inputRowY + 2, width: 92, height: 30),
            action: #selector(onSendMessage),
            axID: "btn_send"
        )
        cv.addSubview(btnSend)

        btnClearInput = makeButton(
            title: "清空输入",
            frame: NSRect(x: 618, y: inputRowY + 2, width: 92, height: 30),
            action: #selector(onClearInput),
            axID: "btn_clear_input"
        )
        cv.addSubview(btnClearInput)

        sentHistoryLabel = makeLabel(
            text: "最近发送：(无)",
            frame: NSRect(x: 722, y: inputRowY + 7, width: winW - 738, height: 20),
            size: 11.5,
            weight: .regular,
            color: NSColor(calibratedRed: 0.56, green: 0.84, blue: 1.0, alpha: 1.0)
        )
        sentHistoryLabel.lineBreakMode = .byTruncatingTail
        cv.addSubview(sentHistoryLabel)

        // --- Row 6: Log Toolbar ---
        let toolbarY = winH - 442
        let logHeader = makeLabel(
            text: "实时输入事件日志 (同步写入 \(logWriter.path))",
            frame: NSRect(x: 16, y: toolbarY + 5, width: 450, height: 18),
            size: 11.5,
            weight: .semibold,
            color: NSColor(calibratedWhite: 0.72, alpha: 1.0)
        )
        cv.addSubview(logHeader)

        ignoreMoveCheck = NSButton(checkboxWithTitle: "忽略鼠标移动", target: self, action: #selector(onIgnoreMoveToggled))
        ignoreMoveCheck.frame = NSRect(x: 472, y: toolbarY + 4, width: 112, height: 20)
        ignoreMoveCheck.state = .off
        cv.addSubview(ignoreMoveCheck)

        hideUpCheck = NSButton(checkboxWithTitle: "隐藏 Up 事件", target: nil, action: nil)
        hideUpCheck.frame = NSRect(x: 590, y: toolbarY + 4, width: 112, height: 20)
        hideUpCheck.state = .off
        cv.addSubview(hideUpCheck)

        copyLogBtn = makeButton(
            title: "复制日志",
            frame: NSRect(x: winW - 216, y: toolbarY, width: 96, height: 28),
            action: #selector(onCopyLogs),
            axID: "btn_copy_log"
        )
        cv.addSubview(copyLogBtn)

        clearLogBtn = makeButton(
            title: "清空日志",
            frame: NSRect(x: winW - 112, y: toolbarY, width: 96, height: 28),
            action: #selector(onClearLogs),
            axID: "btn_clear_log"
        )
        cv.addSubview(clearLogBtn)

        // --- Row 7: Scrolling Event Log ---
        let logH = toolbarY - 22
        logScrollView = NSScrollView(frame: NSRect(x: 16, y: 16, width: winW - 32, height: logH))
        logScrollView.hasVerticalScroller = true
        logScrollView.hasHorizontalScroller = true
        logScrollView.borderType = .bezelBorder
        logScrollView.autoresizingMask = [.width, .height]

        logTextView = NSTextView(frame: NSRect(x: 0, y: 0, width: logScrollView.contentSize.width, height: logScrollView.contentSize.height))
        logTextView.isEditable = false
        logTextView.isSelectable = true
        logTextView.backgroundColor = NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.09, alpha: 1.0)
        logTextView.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        logTextView.textContainerInset = NSSize(width: 8, height: 8)
        logTextView.isHorizontallyResizable = true
        logTextView.textContainer?.widthTracksTextView = false
        logTextView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        logScrollView.documentView = logTextView
        cv.addSubview(logScrollView)

        updateSharingDisplay()
        updateStatsLabel()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeCard(frame: NSRect) -> NSView {
        let v = NSView(frame: frame)
        v.wantsLayer = true
        v.layer?.cornerRadius = 8
        v.layer?.backgroundColor = NSColor(calibratedRed: 0.15, green: 0.17, blue: 0.21, alpha: 1.0).cgColor
        v.layer?.borderWidth = 1
        v.layer?.borderColor = NSColor(calibratedWhite: 0.24, alpha: 1.0).cgColor
        return v
    }

    private func makeBadge(frame: NSRect) -> NSTextField {
        let tf = NSTextField(labelWithString: "")
        tf.frame = frame
        tf.font = NSFont.systemFont(ofSize: 12, weight: .bold)
        tf.alignment = .center
        tf.wantsLayer = true
        tf.layer?.cornerRadius = 5
        tf.layer?.masksToBounds = true
        return tf
    }

    private func makeButton(title: String, frame: NSRect, action: Selector, axID: String) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.frame = frame
        b.bezelStyle = .rounded
        b.setAccessibilityIdentifier(axID)
        return b
    }

    private func makeLabel(text: String, frame: NSRect, size: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSTextField {
        let tf = NSTextField(labelWithString: text)
        tf.frame = frame
        tf.font = NSFont.systemFont(ofSize: size, weight: weight)
        tf.textColor = color
        return tf
    }

    // MARK: - Window Sharing Display

    private func updateSharingDisplay() {
        switch window.sharingType {
        case .none:
            window.title = "SkyDriver Test Demo [防截屏: sharingType=none]"
            sharingBadge.stringValue = "🛡 防截屏开启 (sharingType = none)"
            sharingBadge.textColor = .white
            sharingBadge.layer?.backgroundColor = NSColor(calibratedRed: 0.78, green: 0.22, blue: 0.22, alpha: 1.0).cgColor
        case .readOnly:
            window.title = "SkyDriver Test Demo [允许截屏: sharingType=readOnly]"
            sharingBadge.stringValue = "✅ 允许截屏 (sharingType = readOnly)"
            sharingBadge.textColor = .white
            sharingBadge.layer?.backgroundColor = NSColor(calibratedRed: 0.16, green: 0.56, blue: 0.30, alpha: 1.0).cgColor
        default:
            window.title = "SkyDriver Test Demo [可截屏: sharingType=\(window.sharingType.rawValue)]"
            sharingBadge.stringValue = "✅ 允许截屏 (sharingType = \(window.sharingType.rawValue))"
            sharingBadge.textColor = .white
            sharingBadge.layer?.backgroundColor = NSColor(calibratedRed: 0.16, green: 0.56, blue: 0.30, alpha: 1.0).cgColor
        }
    }

    // MARK: - Event Monitoring

    private func installEventMonitor() {
        if let existing = localMonitor {
            NSEvent.removeMonitor(existing)
            localMonitor = nil
        }
        var mask: NSEvent.EventTypeMask = [
            .leftMouseDown, .leftMouseUp,
            .rightMouseDown, .rightMouseUp,
            .otherMouseDown, .otherMouseUp,
            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .scrollWheel,
            .keyDown, .keyUp, .flagsChanged,
            .systemDefined
        ]
        if ignoreMoveCheck.state == .off {
            mask.insert(.mouseMoved)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.inspectIncomingEvent(event)
            return event
        }
    }

    @objc private func onIgnoreMoveToggled() {
        installEventMonitor()
    }

    private func inspectIncomingEvent(_ event: NSEvent) {
        let t = event.type
        let isMoveOrDrag = (
            t == .mouseMoved || t == .leftMouseDragged ||
            t == .rightMouseDragged || t == .otherMouseDragged
        )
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
            t == .leftMouseDragged || t == .rightMouseDragged || t == .otherMouseDragged
        )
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

        let f41 = EventFieldID.integerValue(cg, field: EventFieldID.sourceUnixProcessID)
        let f42 = EventFieldID.integerValue(cg, field: EventFieldID.sourceUserData)
        let f45 = EventFieldID.integerValue(cg, field: EventFieldID.sourceStateID)
        let f87 = EventFieldID.integerValue(cg, field: EventFieldID.hidDeviceID)
        let f7  = EventFieldID.integerValue(cg, field: EventFieldID.mouseSubtype)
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
            if abs(event.scrollingDeltaX) >= 0.01 {
                eventName = String(format: "Scroll(dy=%.1f,dx=%.1f)", event.scrollingDeltaY, event.scrollingDeltaX)
            } else {
                eventName = String(format: "Scroll(dy=%.1f)", event.scrollingDeltaY)
            }
        case .mouseMoved:
            isMouse = true; isPrimaryEventType = false
            eventName = "MouseMoved"
        case .leftMouseDragged:
            isMouse = true; isPrimaryEventType = false
            eventName = "LeftDrag"
        case .rightMouseDragged:
            isMouse = true; isPrimaryEventType = false
            eventName = "RightDrag"
        case .otherMouseDragged:
            isMouse = true; isPrimaryEventType = false
            eventName = "OtherDrag"
        case .systemDefined:
            isMouse = false; isPrimaryEventType = false
            eventName = "SystemDefined"
            keyDesc = "subtype=\(event.subtype.rawValue)"
        default:
            isMouse = false; isPrimaryEventType = false
            eventName = "Event(\(t.rawValue))"
        }

        let targetName = isMouse ? identifyMouseTarget(winPoint: winPt) : identifyKeyboardTarget()
        let cls = EventClassifier.classify(f41: f41, f87: f87, f42: f42, isPrimaryEventType: isPrimaryEventType)

        let now = CFAbsoluteTimeGetCurrent()
        let timeStr = timeFormatter.string(from: Date())
        let rec = EventRecord(
            timestamp: now,
            timeText: timeStr,
            verdict: cls.verdict,
            eventName: eventName,
            cgType: cgType,
            targetName: targetName,
            winPoint: winPt,
            screenPoint: scrPt,
            f41: f41,
            sourceLabel: cls.sourceLabel,
            f87: f87,
            f45: f45,
            f42: f42,
            f7: f7,
            isMouse: isMouse,
            keyDesc: keyDesc,
            sourceVerdict: cls.sourceVerdict
        )

        if t == .leftMouseDown || t == .rightMouseDown || t == .otherMouseDown {
            lastPointerRecord = rec
            if let cv = window.contentView {
                let ptInPad = clickPad.convert(winPt, from: cv)
                if clickPad.bounds.contains(ptInPad) {
                    let f87Hex = EventClassifier.formatDeviceID(f87)
                    let padSummary = String(
                        format: "%@ (%.0f,%.0f) | %@ | 来源=%@ | f41=%lld f87=%@",
                        eventName, ptInPad.x, ptInPad.y, cls.verdict.tag, cls.sourceLabel, f41, f87Hex
                    )
                    clickPad.recordHit(pointInSelf: ptInPad, verdict: cls.verdict, summary: padSummary)
                }
            }
        } else if t == .keyDown {
            lastKeyRecord = rec
        }

        totalEvents += 1
        switch cls.verdict {
        case .hardwarePass:       passEvents += 1
        case .syntheticPid:       syntheticEvents += 1
        case .suspiciousNoDevice: noDeviceEvents += 1
        case .suspiciousUserData: userDataEvents += 1
        case .nonEventAction:     nonEventActions += 1
        case .neutralInfo:        break
        }
        updateStatsLabel()
        updateVerdictBanner(rec)

        let f87Hex = EventClassifier.formatDeviceID(f87)
        let f42Text = EventClassifier.formatUserData(f42)
        let posOrKey: String
        if isMouse {
            posOrKey = String(format: "win(%.0f,%.0f) scr(%.0f,%.0f)", winPt.x, winPt.y, scrPt.x, scrPt.y)
        } else {
            posOrKey = "key=\(keyDesc)"
        }
        let extraMouse = isMouse ? " f7=\(f7)" : ""
        let line = "\(timeStr) [\(cls.verdict.tag)] \(pad(eventName, 14)) @\(pad(targetName, 12)) \(pad(posOrKey, 27)) | 来源=\(pad(cls.sourceLabel, 22)) | f41=\(f41) f87=\(f87Hex) f45=\(f45) f42=\(f42Text)\(extraMouse) | 判定:\(cls.sourceVerdict)"
        appendLogLine(line, color: cls.verdict.logColor)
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
        if btnLike.frame.contains(winPoint) { return "按钮A" }
        if btnConfirm.frame.contains(winPoint) { return "按钮B" }
        if btnMenu.frame.contains(winPoint) { return "按钮C" }
        if clickPad.frame.contains(winPoint) { return "点击靶区" }
        if mockInputField.frame.contains(winPoint) { return "模拟输入框" }
        if btnSend.frame.contains(winPoint) { return "发送按钮" }
        if btnClearInput.frame.contains(winPoint) { return "清空输入" }
        if clearLogBtn.frame.contains(winPoint) { return "清空日志" }
        if copyLogBtn.frame.contains(winPoint) { return "复制日志" }
        if logScrollView.frame.contains(winPoint) { return "日志窗口" }
        return "主窗口"
    }

    private func identifyKeyboardTarget() -> String {
        if let first = window.firstResponder {
            if first === mockInputField || first === mockInputField.currentEditor() {
                return "模拟输入框"
            }
        }
        return "主窗口"
    }

    // MARK: - Banner & Counters

    private func updateVerdictBanner(_ rec: EventRecord) {
        let f87Hex = EventClassifier.formatDeviceID(rec.f87)
        let f42Text = EventClassifier.formatUserData(rec.f42)
        verdictBanner.layer?.backgroundColor = rec.verdict.bannerBgColor.cgColor
        verdictBanner.layer?.borderColor = rec.verdict.bannerBorderColor.cgColor
        verdictTitleLabel.stringValue = "[\(rec.verdict.tag)] \(rec.eventName) @ \(rec.targetName) — \(rec.sourceVerdict)"
        verdictDetailLabel.stringValue = "来源=\(rec.sourceLabel) | f41=\(rec.f41) | f87=\(f87Hex) | f45=\(ProcessResolver.stateIDDescription(rec.f45)) | f42=\(f42Text)"
    }

    private func updateBannerForAction(title: String, detail: String, verdict: EventVerdict) {
        verdictBanner.layer?.backgroundColor = verdict.bannerBgColor.cgColor
        verdictBanner.layer?.borderColor = verdict.bannerBorderColor.cgColor
        verdictTitleLabel.stringValue = title
        verdictDetailLabel.stringValue = detail
    }

    private func updateStatsLabel() {
        statsLabel.stringValue = "总:\(totalEvents) 放行:\(passEvents) 合成:\(syntheticEvents) 无f87:\(noDeviceEvents) 带f42:\(userDataEvents) 无事件:\(nonEventActions)"
    }

    private func recentTriggerContext(allowKeyboard: Bool) -> (verdict: EventVerdict, summary: String, isAxSuspected: Bool) {
        let now = CFAbsoluteTimeGetCurrent()
        if let p = lastPointerRecord, now - p.timestamp < 0.8 {
            return (p.verdict, "\(p.eventName) ← \(p.sourceLabel)", false)
        }
        if allowKeyboard, let k = lastKeyRecord, now - k.timestamp < 0.8 {
            return (k.verdict, "\(k.eventName) \(k.keyDesc) ← \(k.sourceLabel)", false)
        }
        return (.nonEventAction, "AX/无事件（未检测到前置键鼠 CGEvent）", true)
    }

    // MARK: - Interactive Control Actions

    @objc private func onMockButton(_ sender: NSButton) {
        let name: String
        switch sender.tag {
        case 1:
            likeCount += 1
            sender.title = "👍 模拟按钮A (\(likeCount))"
            name = "按钮A(点赞)"
        case 2:
            confirmCount += 1
            sender.title = "✅ 模拟按钮B (\(confirmCount))"
            name = "按钮B(确认)"
        case 3:
            menuCount += 1
            sender.title = "⚙️ 模拟按钮C (\(menuCount))"
            name = "按钮C(菜单)"
        default:
            name = "未知按钮(tag=\(sender.tag))"
        }

        let ctx = recentTriggerContext(allowKeyboard: true)
        if ctx.isAxSuspected {
            nonEventActions += 1
            totalEvents += 1
            updateStatsLabel()
            updateBannerForAction(
                title: "⚡ 无事件控件触发：\(name)",
                detail: "未检测到前置键鼠 CGEvent — 疑似通过 AXUIElement(AXPress) 直接触发",
                verdict: .nonEventAction
            )
        }

        let timeStr = timeFormatter.string(from: Date())
        appendLogLine("\(timeStr) [🎯控件触发] \(name) | 触发方式=\(ctx.summary)", color: ctx.verdict.logColor)
        statusLabel.stringValue = "触发 \(name) — \(ctx.summary)"
    }

    @objc private func onResetMockTargets() {
        likeCount = 0
        confirmCount = 0
        menuCount = 0
        sentCount = 0
        btnLike.title = "👍 模拟按钮A (0)"
        btnConfirm.title = "✅ 模拟按钮B (0)"
        btnMenu.title = "⚙️ 模拟按钮C (0)"
        sentHistoryLabel.stringValue = "最近发送：(无)"
        clickPad.clearMarkers()
        appendSystemLog("已重置全部模拟按钮计数与点击靶区")
    }

    @objc private func onSendMessage() {
        let msg = mockInputField.stringValue
        sentCount += 1
        let ctx = recentTriggerContext(allowKeyboard: true)
        let timeStr = timeFormatter.string(from: Date())
        appendLogLine("\(timeStr) [💬模拟发送] #\(sentCount) 内容=\"\(msg)\" | 触发方式=\(ctx.summary)", color: ctx.verdict.logColor)
        sentHistoryLabel.stringValue = "最近发送(#\(sentCount))：\(msg.isEmpty ? "(空)" : msg)"
        statusLabel.stringValue = "模拟发送 #\(sentCount)：\"\(msg)\""
        mockInputField.stringValue = ""
        lastInputText = ""
    }

    @objc private func onClearInput() {
        mockInputField.stringValue = ""
        lastInputText = ""
        statusLabel.stringValue = "已清空模拟输入框"
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidBeginEditing(_ obj: Notification) {
        let ctx = recentTriggerContext(allowKeyboard: true)
        let timeStr = timeFormatter.string(from: Date())
        appendLogLine("\(timeStr) [📝聚焦输入] 模拟输入框获得焦点 | 触发方式=\(ctx.summary)", color: ctx.verdict.logColor)
    }

    func controlTextDidChange(_ obj: Notification) {
        let cur = mockInputField.stringValue
        let delta = cur.count - lastInputText.count
        lastInputText = cur

        let now = CFAbsoluteTimeGetCurrent()
        let method: String
        let color: NSColor
        if let k = lastKeyRecord, now - k.timestamp < 0.8 {
            method = "键盘输入 ← \(k.sourceLabel)"
            color = k.verdict.logColor
        } else if let p = lastPointerRecord, now - p.timestamp < 0.8 {
            method = "鼠标菜单粘贴/拖拽 ← \(p.sourceLabel)"
            color = NSColor(calibratedRed: 0.98, green: 0.82, blue: 0.38, alpha: 1.0)
        } else {
            nonEventActions += 1
            totalEvents += 1
            updateStatsLabel()
            method = "AX/无事件（未检测到前置键鼠 CGEvent，疑似 AXSetValue 直接注入）"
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

    // MARK: - Sharing & Screenshot Verification

    @objc private func toggleSharing() {
        window.sharingType = (window.sharingType == .none) ? .readOnly : .none
        updateSharingDisplay()
        statusLabel.stringValue = "sharingType = \(window.sharingType.rawValue)"
        appendSystemLog("切换窗口 sharingType → \(window.sharingType.rawValue) (\(window.sharingType == .none ? "防截屏开" : "可截屏"))")
    }

    @objc private func doShot() {
        guard !shooting else { return }
        shooting = true
        shotButton.isEnabled = false
        let original = window.sharingType
        window.sharingType = .readOnly
        window.title = "SkyDriver Test Demo (临时 sharingType=readOnly 截图中…)"
        statusLabel.stringValue = "请框选截图区域（可框住本窗口）…"
        appendSystemLog("开始自带截图模拟：临时将 sharingType 设为 readOnly")

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("skydriver_shot_\(UUID().uuidString).png")
        let path = tempURL.path
        try? FileManager.default.removeItem(atPath: path)

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-i", "-x", path]
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                defer { try? FileManager.default.removeItem(atPath: path) }
                guard let self = self else { return }
                self.window.sharingType = original
                self.updateSharingDisplay()
                self.shooting = false
                self.shotButton.isEnabled = true
                if let img = NSImage(contentsOfFile: path), img.size.width > 1 {
                    self.previewView.image = img
                    self.previewPlaceholder.isHidden = true
                    self.statusLabel.stringValue = "截图完成：\(Int(img.size.width))x\(Int(img.size.height))"
                    self.appendSystemLog("自带截图完成 \(Int(img.size.width))x\(Int(img.size.height))，已恢复 sharingType=\(original.rawValue)")
                } else {
                    self.statusLabel.stringValue = "已取消截图"
                    self.appendSystemLog("自带截图已取消，已恢复 sharingType=\(original.rawValue)")
                }
            }
        }
        do {
            try p.run()
        } catch {
            try? FileManager.default.removeItem(atPath: path)
            window.sharingType = original
            updateSharingDisplay()
            shooting = false
            shotButton.isEnabled = true
            statusLabel.stringValue = "启动 screencapture 失败: \(error.localizedDescription)"
        }
    }

    // MARK: - Log Utilities

    @objc private func onCopyLogs() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(logTextView.string, forType: .string)
        statusLabel.stringValue = "已复制全部事件日志到剪贴板"
    }

    @objc private func onClearLogs() {
        logTextView.string = ""
        logLineCount = 0
        totalEvents = 0
        passEvents = 0
        syntheticEvents = 0
        noDeviceEvents = 0
        userDataEvents = 0
        nonEventActions = 0
        lastPointerRecord = nil
        lastKeyRecord = nil
        clickPad.clearMarkers()
        logWriter.reset()
        updateStatsLabel()
        verdictBanner.layer?.backgroundColor = NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.19, alpha: 1.0).cgColor
        verdictBanner.layer?.borderColor = NSColor(calibratedWhite: 0.30, alpha: 1.0).cgColor
        verdictTitleLabel.stringValue = "日志已清空 — 等待下一次点击或键盘输入…"
        verdictDetailLabel.stringValue = "通用硬件放行规则：f41 == 0 && f87 != 0 && f42 == 0"
        statusLabel.stringValue = "已清空事件日志与计数"
    }

    private func displayWidth(_ s: String) -> Int {
        var w = 0
        for scalar in s.unicodeScalars {
            w += (scalar.value > 0x7F) ? 2 : 1
        }
        return w
    }

    private func pad(_ s: String, _ width: Int) -> String {
        let w = displayWidth(s)
        if w >= width { return s }
        return s + String(repeating: " ", count: width - w)
    }

    private func appendSystemLog(_ msg: String) {
        let timeStr = timeFormatter.string(from: Date())
        appendLogLine("\(timeStr) [ℹ️系统] \(msg)", color: NSColor(calibratedWhite: 0.72, alpha: 1.0))
    }

    private func appendLogLine(_ line: String, color: NSColor) {
        logWriter.appendLine(line)

        let attr = NSAttributedString(
            string: line + "\n",
            attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular),
                .foregroundColor: color
            ]
        )
        if let storage = logTextView.textStorage {
            storage.append(attr)
            logLineCount += 1
            if logLineCount > maxLogLines {
                let s = storage.string as NSString
                let range = s.lineRange(for: NSRange(location: 0, length: 0))
                storage.deleteCharacters(in: range)
                logLineCount -= 1
            }
        }
        logTextView.scrollToEndOfDocument(nil)
    }
}
