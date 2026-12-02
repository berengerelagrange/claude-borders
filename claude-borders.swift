// claude-borders: per-conversation JankyBorders colors for the Claude desktop app,
// plus a floating palette listing every open Claude window with its status.
// https://github.com/berengerelagrange/claude-borders  (MIT License)
//
// Color overrides: ~/.config/borders/claude-colors.conf   (lines "keyword = 0xAARRGGBB")
// Status rules:    ~/.config/borders/claude-status.conf   (lines "run = pattern" / "ask = pattern")
import Cocoa
import ApplicationServices

let bordersBin = ["/opt/homebrew/bin/borders", "/usr/local/bin/borders"]
    .first { FileManager.default.isExecutableFile(atPath: $0) } ?? "/opt/homebrew/bin/borders"
let claudeBundle = "com.anthropic.claudefordesktop"
let neutralColor = "0xffb4b4b4"          // border color when another app is frontmost
let configPath = NSString(string: "~/.config/borders/claude-colors.conf").expandingTildeInPath

let palette = [
    "0xffef4444", "0xfff97316", "0xfff59e0b", "0xff84cc16", "0xff22c55e", "0xff14b8a6",
    "0xff06b6d4", "0xff3b82f6", "0xff6366f1", "0xffa855f7", "0xffec4899", "0xfff43f5e",
]

func log(_ s: String) { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }

func stableIndex(_ s: String, _ n: Int) -> Int {
    var h: UInt64 = 0xcbf29ce484222325
    for b in s.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
    return Int(h % UInt64(n))
}

// ---------- Colors ----------
var overrides: [(String, String)] = []
var configMTime: Date? = nil

func loadConfigIfChanged() {
    let mtime = (try? FileManager.default.attributesOfItem(atPath: configPath))?[.modificationDate] as? Date
    if mtime == configMTime { return }
    configMTime = mtime
    overrides = []
    guard let text = try? String(contentsOfFile: configPath, encoding: .utf8) else { return }
    for raw in text.split(separator: "\n") {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty || line.hasPrefix("#") { continue }
        let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 2, !parts[0].isEmpty { overrides.append((parts[0].lowercased(), parts[1])) }
    }
    log("color config reloaded: \(overrides.count) override(s)")
}

func colorFor(title: String) -> String {
    let t = title.lowercased()
    for (kw, color) in overrides where t.contains(kw) { return color }
    return palette[stableIndex(title, palette.count)]
}

var currentBorder = ""
func applyBorder(_ color: String) {
    if color == currentBorder { return }
    currentBorder = color
    let p = Process()
    p.executableURL = URL(fileURLWithPath: bordersBin)
    p.arguments = ["active_color=\(color)"]
    try? p.run()
    p.waitUntilExit()
}

// ---------- Accessibility ----------
func axAttr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
}

func focusedWindow(_ app: AXUIElement) -> AXUIElement? {
    guard let w = axAttr(app, kAXFocusedWindowAttribute) else { return nil }
    return (w as! AXUIElement)
}

func claudeWindows(_ app: AXUIElement) -> [AXUIElement] {
    guard let list = axAttr(app, kAXWindowsAttribute) as? [AXUIElement] else { return [] }
    return list.filter { w in
        (axAttr(w, kAXSubroleAttribute) as? String) == (kAXStandardWindowSubrole as String)
            && !((axAttr(w, kAXTitleAttribute) as? String) ?? "").isEmpty
    }
}

// ---------- Palette (AppKit) ----------
struct WinItem: Equatable {
    let title: String
    let color: String
    let minimized: Bool
    let focused: Bool
    let status: String      // "" / "run" / "ask" / "new"
}

let statusEmoji = ["run": "⏳", "ask": "❓", "new": "🔵"]
let statusText = ["run": "Claude is working", "ask": "waiting for your answer", "new": "new reply"]

// ---------- Conversation status detection ----------
func axString(_ e: AXUIElement, _ n: String) -> String { (axAttr(e, n) as? String) ?? "" }

// Status rules live in a plain text file so they can be tuned without recompiling
// (recompiling invalidates the macOS accessibility permission).
let statusRulesPath = NSString(string: "~/.config/borders/claude-status.conf").expandingTildeInPath
let defaultStatusRules = """
# Patterns that decide a conversation's status in the palette (reloaded automatically).
# A pattern is matched, case-insensitively, against the labels of buttons and other elements
# at the end of the conversation (message text itself is ignored).
# ask = Claude is waiting for your answer (❓), takes priority over run = Claude is working (⏳).
# The French patterns below were verified with the French UI of the Claude desktop app;
# the English ones are best guesses: please open an issue or PR if you find the exact labels.
run = Arrêter la réponse
run = Stop response
run = en cours d
run = sous-agents en cours
run = sous-agent en cours
run = in progress
ask = Ignorer
ask = Commentaire (facultatif)
ask = Comment (optional)
ask = Skip
"""
var runRules: [String] = []
var askRules: [String] = []
var rulesMTime: Date? = nil
let rulesLock = NSLock()

func loadStatusRulesIfChanged() {
    if !FileManager.default.fileExists(atPath: statusRulesPath) {
        try? defaultStatusRules.write(toFile: statusRulesPath, atomically: true, encoding: .utf8)
    }
    let mtime = (try? FileManager.default.attributesOfItem(atPath: statusRulesPath))?[.modificationDate] as? Date
    if mtime == rulesMTime { return }
    rulesMTime = mtime
    var r: [String] = [], k: [String] = []
    let text = (try? String(contentsOfFile: statusRulesPath, encoding: .utf8)) ?? defaultStatusRules
    for raw in text.split(separator: "\n") {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty || line.hasPrefix("#") { continue }
        let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, !parts[1].isEmpty else { continue }
        if parts[0] == "run" { r.append(parts[1].lowercased()) }
        if parts[0] == "ask" { k.append(parts[1].lowercased()) }
    }
    rulesLock.lock(); runRules = r; askRules = k; rulesLock.unlock()
    log("status rules: \(r.count) run, \(k.count) ask")
}

func scanWindow(_ w: AXUIElement) -> (running: Bool, asking: Bool) {
    rulesLock.lock(); let rr = runRules, ar = askRules; rulesLock.unlock()
    var running = false, asking = false, n = 0
    func check(_ label: String) {
        let l = label.lowercased()
        if !running && rr.contains(where: { l.contains($0) }) { running = true }
        if !asking && ar.contains(where: { l.contains($0) }) { asking = true }
    }
    func walk(_ e: AXUIElement, _ d: Int) {
        if n > 6000 || d > 80 || (running && asking) { return }
        n += 1
        let role = axString(e, kAXRoleAttribute)
        if role == "AXStaticText" || role == "AXImage" || role == "AXHeading" { return }
        let label = axString(e, kAXTitleAttribute) + "|" + axString(e, kAXDescriptionAttribute)
            + ((role == "AXTextArea" || role == "AXTextField") ? "|" + axString(e, "AXPlaceholderValue") : "")
        if label != "|" { check(label) }
        if role == "AXButton" || role == "AXTextArea" || role == "AXTextField" { return }
        let kids = (axAttr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? []
        // In the transcript, only look inside the last two messages
        let msgIdx = kids.indices.filter { axString(kids[$0], kAXDescriptionAttribute).hasPrefix("Message ") }
        let skip = Set(msgIdx.dropLast(2))
        for (i, c) in kids.enumerated().reversed() where !skip.contains(i) { walk(c, d + 1) }
    }
    walk(w, 0)
    return (running, asking)
}

func nsColor(_ hex: String) -> NSColor {
    let v = UInt32(hex.replacingOccurrences(of: "0x", with: ""), radix: 16) ?? 0xff888888
    return NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                   blue: CGFloat(v & 0xff) / 255, alpha: 1)
}

func roundedMask(_ r: CGFloat) -> NSImage {
    let img = NSImage(size: NSSize(width: 2 * r + 1, height: 2 * r + 1), flipped: false) { rect in
        NSColor.black.set()
        NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
        return true
    }
    img.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
    img.resizingMode = .stretch
    return img
}

func symbol(_ name: String, _ size: CGFloat) -> NSImageView {
    let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: .bold)
    let iv = NSImageView(image: NSImage(systemSymbolName: name, accessibilityDescription: nil)!.withSymbolConfiguration(cfg)!)
    iv.contentTintColor = .secondaryLabelColor
    iv.translatesAutoresizingMaskIntoConstraints = false
    return iv
}

func dotView(_ color: NSColor, _ d: CGFloat) -> NSView {
    let v = NSView()
    v.wantsLayer = true
    v.layer?.backgroundColor = color.cgColor
    v.layer?.cornerRadius = d / 2
    v.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([v.widthAnchor.constraint(equalToConstant: d), v.heightAnchor.constraint(equalToConstant: d)])
    return v
}

// Clickable view with hover highlight
class ClickView: NSView {
    var onClick: () -> Void = {}
    var hover = false { didSet { updateBackground() } }
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layer?.cornerRadius = 7 }
    required init?(coder: NSCoder) { fatalError() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false }
    override func mouseDown(with event: NSEvent) { onClick() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    func updateBackground() {
        layer?.backgroundColor = hover ? NSColor.labelColor.withAlphaComponent(0.08).cgColor : NSColor.clear.cgColor
    }
}

final class RowView: ClickView {
    var focused = false
    var tint = NSColor.gray
    convenience init(item: WinItem, width: CGFloat, onClick: @escaping () -> Void) {
        self.init(frame: .zero)
        self.onClick = onClick
        focused = item.focused
        tint = nsColor(item.color)
        translatesAutoresizingMaskIntoConstraints = false
        let dot = dotView(tint, 10)
        let label = NSTextField(wrappingLabelWithString: item.title)
        label.font = .systemFont(ofSize: 12, weight: item.focused ? .semibold : .regular)
        label.maximumNumberOfLines = 2
        label.lineBreakMode = .byTruncatingTail
        label.cell?.truncatesLastVisibleLine = true
        label.isSelectable = false
        label.preferredMaxLayoutWidth = width - 34
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dot); addSubview(label)
        var trailingRef = trailingAnchor
        var trailingGap: CGFloat = -8
        if let emo = statusEmoji[item.status] {
            let st = NSTextField(labelWithString: emo)
            st.font = .systemFont(ofSize: 12)
            st.translatesAutoresizingMaskIntoConstraints = false
            addSubview(st)
            NSLayoutConstraint.activate([
                st.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
                st.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
            trailingRef = st.leadingAnchor
            trailingGap = -6
        }
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: width),
            dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            dot.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingRef, constant: trailingGap),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
        ])
        if item.minimized { alphaValue = 0.55 }
        var tip = item.title
        if item.minimized { tip += " (minimized)" }
        if let st = statusText[item.status] { tip += " · \(st)" }
        toolTip = tip
        updateBackground()
    }
    override func updateBackground() {
        if focused { layer?.backgroundColor = tint.withAlphaComponent(0.25).cgColor } else { super.updateBackground() }
    }
}

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
}

// ---------- Controller ----------
final class Controller {
    let panel: Panel
    var items: [WinItem] = []
    var elements: [AXUIElement] = []
    var collapsed = UserDefaults.standard.bool(forKey: "collapsed")
    var claudePID: pid_t = 0
    var lastTitle = ""
    let rowWidth: CGFloat = 248
    var status: [String: String] = [:]
    var tickCount = 0
    var scanning = false
    var axEnabledPID: pid_t = 0
    let scanQueue = DispatchQueue(label: "claude-borders.scan", qos: .utility)

    func scanStatuses(focusedTitle: String?) {
        guard !scanning,
              let ra = NSRunningApplication.runningApplications(withBundleIdentifier: claudeBundle).first else { return }
        scanning = true
        let pid = ra.processIdentifier
        let needEnable = axEnabledPID != pid
        axEnabledPID = pid
        let prevStatus = status
        scanQueue.async {
            let ax = AXUIElementCreateApplication(pid)
            if needEnable {
                AXUIElementSetAttributeValue(ax, "AXManualAccessibility" as CFString, kCFBooleanTrue)
                Thread.sleep(forTimeInterval: 2)
            }
            let t0 = Date()
            var results: [String: (Bool, Bool)] = [:]
            for w in claudeWindows(ax) {
                let r = scanWindow(w)
                results[axString(w, kAXTitleAttribute)] = (r.running, r.asking)
            }
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            DispatchQueue.main.async {
                if ms > 400 { log("slow scan: \(ms) ms") }
                var newStatus: [String: String] = [:]
                for (t, r) in results {
                    let prev = self.status[t] ?? prevStatus[t] ?? ""
                    var s = ""
                    if r.1 { s = "ask" } else if r.0 { s = "run" }
                    else if prev != "" && t != self.lastTitle { s = "new" }
                    newStatus[t] = s
                }
                if newStatus != self.status { log("statuses: \(newStatus.filter { $0.value != "" })") }
                self.status = newStatus
                self.scanning = false
            }
        }
    }

    init() {
        panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 100),
                      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    }

    func setCollapsed(_ c: Bool) {
        collapsed = c
        UserDefaults.standard.set(c, forKey: "collapsed")
        rebuild()
    }

    func rebuild() {
        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.maskImage = roundedMask(collapsed ? 8 : 12)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false

        if collapsed {
            let tab = ClickView(frame: .zero)
            tab.translatesAutoresizingMaskIntoConstraints = false
            tab.onClick = { [weak self] in self?.setCollapsed(false) }
            tab.toolTip = "Show Claude windows"
            let inner = NSStackView()
            inner.orientation = .vertical
            inner.alignment = .centerX
            inner.spacing = 5
            inner.translatesAutoresizingMaskIntoConstraints = false
            inner.addArrangedSubview(symbol("chevron.left", 10))
            for it in items.prefix(8) {
                if let emo = statusEmoji[it.status] {
                    let st = NSTextField(labelWithString: emo)
                    st.font = .systemFont(ofSize: 9)
                    inner.addArrangedSubview(st)
                } else {
                    inner.addArrangedSubview(dotView(nsColor(it.color), 6))
                }
            }
            tab.addSubview(inner)
            NSLayoutConstraint.activate([
                tab.widthAnchor.constraint(equalToConstant: 20),
                inner.centerXAnchor.constraint(equalTo: tab.centerXAnchor),
                inner.topAnchor.constraint(equalTo: tab.topAnchor, constant: 8),
                inner.bottomAnchor.constraint(equalTo: tab.bottomAnchor, constant: -8),
            ])
            stack.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
            stack.addArrangedSubview(tab)
        } else {
            stack.edgeInsets = NSEdgeInsets(top: 6, left: 6, bottom: 6, right: 6)
            let header = NSView()
            header.translatesAutoresizingMaskIntoConstraints = false
            let title = NSTextField(labelWithString: "Claude windows (\(items.count))")
            title.font = .systemFont(ofSize: 11, weight: .medium)
            title.textColor = .secondaryLabelColor
            title.translatesAutoresizingMaskIntoConstraints = false
            let btn = ClickView(frame: .zero)
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.toolTip = "Collapse"
            btn.onClick = { [weak self] in self?.setCollapsed(true) }
            let chev = symbol("chevron.right", 10)
            btn.addSubview(chev)
            header.addSubview(title); header.addSubview(btn)
            NSLayoutConstraint.activate([
                header.widthAnchor.constraint(equalToConstant: rowWidth),
                header.heightAnchor.constraint(equalToConstant: 22),
                title.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 8),
                title.centerYAnchor.constraint(equalTo: header.centerYAnchor),
                btn.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -2),
                btn.centerYAnchor.constraint(equalTo: header.centerYAnchor),
                btn.widthAnchor.constraint(equalToConstant: 20), btn.heightAnchor.constraint(equalToConstant: 20),
                chev.centerXAnchor.constraint(equalTo: btn.centerXAnchor),
                chev.centerYAnchor.constraint(equalTo: btn.centerYAnchor),
            ])
            stack.addArrangedSubview(header)
            if items.isEmpty {
                let empty = NSTextField(labelWithString: "No window found")
                empty.font = .systemFont(ofSize: 11)
                empty.textColor = .secondaryLabelColor
                stack.addArrangedSubview(empty)
            }
            for (i, it) in items.enumerated() {
                stack.addArrangedSubview(RowView(item: it, width: rowWidth) { [weak self] in self?.select(i) })
            }
        }

        effect.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            stack.topAnchor.constraint(equalTo: effect.topAnchor),
            stack.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        panel.contentView = effect
        let size = stack.fittingSize
        guard let screen = NSScreen.main else { return }
        let vf = screen.visibleFrame
        let x = vf.maxX - size.width - (collapsed ? 0 : 8)
        let y = vf.maxY - size.height - 60
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        panel.invalidateShadow()
    }

    func select(_ i: Int) {
        guard i < elements.count else { return }
        let w = elements[i]
        AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
        NSRunningApplication(processIdentifier: claudePID)?.activate()
    }

    func tick() {
        loadConfigIfChanged()
        loadStatusRulesIfChanged()
        tickCount += 1
        if tickCount % 4 == 1 { scanStatuses(focusedTitle: nil) }
        guard let front = NSWorkspace.shared.frontmostApplication else { return }
        guard front.bundleIdentifier == claudeBundle else {
            lastTitle = ""
            applyBorder(neutralColor)
            if panel.isVisible { panel.orderOut(nil) }
            return
        }
        claudePID = front.processIdentifier
        let app = AXUIElementCreateApplication(claudePID)
        let fw = focusedWindow(app)
        let title = fw.flatMap { axAttr($0, kAXTitleAttribute) as? String } ?? "Claude"
        if title != lastTitle { lastTitle = title; log("focused: \(title)") }
        if status[title] == "new" { status[title] = "" }
        applyBorder(colorFor(title: title))

        let wins = claudeWindows(app)
        var newItems: [WinItem] = []
        for w in wins {
            let t = (axAttr(w, kAXTitleAttribute) as? String) ?? ""
            let mini = (axAttr(w, kAXMinimizedAttribute) as? Bool) ?? false
            let isFocused = fw.map { CFEqual($0, w) } ?? false
            newItems.append(WinItem(title: t, color: colorFor(title: t), minimized: mini, focused: isFocused,
                                    status: status[t] ?? ""))
        }
        elements = wins
        if newItems != items || panel.contentView == nil {
            items = newItems
            rebuild()
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
}

// ---------- Launch ----------
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
if !AXIsProcessTrustedWithOptions(opts) {
    log("Waiting for accessibility permission (System Settings > Privacy & Security > Accessibility, or Device Control and Data Access)")
}

let controller = Controller()
let timer = Timer(timeInterval: 0.4, repeats: true) { _ in controller.tick() }
RunLoop.main.add(timer, forMode: .common)
controller.tick()
app.run()
