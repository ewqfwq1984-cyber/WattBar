import AppKit
import SwiftUI
import Combine

@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let monitor: PowerMonitor
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private var cancellables = Set<AnyCancellable>()
    private var eventMonitor: Any?

    init(monitor: PowerMonitor) {
        self.monitor = monitor
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()

        configurePopover()
        configureStatusButton()
        bindUpdates()
        updateStatusButton(with: monitor.snapshot, mode: monitor.displayMode)
    }

    func showPopover() {
        guard let button = statusItem.button else { return }
        monitor.refreshNow()
        if popover.contentViewController == nil {
            let rootView = PopoverContentView(monitor: monitor) {
                NSApp.terminate(nil)
            }
            let hostingController = NSHostingController(rootView: rootView)
            hostingController.sizingOptions = .preferredContentSize
            popover.contentViewController = hostingController
        }
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            installOutsideClickMonitor()
        }
    }

    func closePopover() {
        if popover.isShown {
            popover.performClose(nil)
        }
        removeOutsideClickMonitor()
    }

    func popoverDidClose(_ notification: Notification) {
        removeOutsideClickMonitor()
        popover.contentViewController = nil
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    private func configureStatusButton() {
        guard let button = statusItem.button else { return }
        button.imagePosition = .imageLeading
        button.target = self
        button.action = #selector(handleStatusButtonClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func bindUpdates() {
        monitor.$snapshot
            .combineLatest(monitor.$displayMode)
            .receive(on: RunLoop.main)
            .sink { [weak self] snapshot, mode in
                self?.updateStatusButton(with: snapshot, mode: mode)
            }
            .store(in: &cancellables)
    }

    private func updateStatusButton(with s: BatterySnapshot, mode: StatusBarDisplayMode) {
        guard let button = statusItem.button else { return }

        let symbolName: String
        if s.externalConnected {
            if s.isCharging {
                symbolName = "bolt.fill"
            } else if s.fullyCharged {
                symbolName = "powerplug.fill"
            } else {
                symbolName = "powerplug"
            }
        } else {
            switch s.stateOfCharge {
            case 88...100: symbolName = "battery.100"
            case 63..<88: symbolName = "battery.75"
            case 38..<63: symbolName = "battery.50"
            case 15..<38: symbolName = "battery.25"
            default: symbolName = "battery.0"
            }
        }

        let config = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .semibold)
        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "WattBar")?
            .withSymbolConfiguration(config) {
            image.isTemplate = true
            button.image = image
        }

        let text = formatStatusText(snapshot: s, mode: mode)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        button.attributedTitle = NSAttributedString(
            string: " " + text,
            attributes: [
                .font: font,
                .foregroundColor: NSColor.labelColor
            ]
        )

        button.toolTip = buildTooltip(s)
    }

    private func formatStatusText(snapshot s: BatterySnapshot, mode: StatusBarDisplayMode) -> String {
        let batWattsStr = formatSignedWattsCompact(s.batteryPowerW)

        switch mode {
        case .batteryAndPercent:
            if s.externalConnected && s.fullyCharged && abs(s.batteryPowerW) < 0.5 {
                return String(format: "%.2fW · %d%%", s.adapterInW ?? s.systemLoadW, s.stateOfCharge)
            }
            return "\(batWattsStr) · \(s.stateOfCharge)%"

        case .adapterAndPercent:
            if s.externalConnected, let inW = s.adapterInW {
                return String(format: "%.2fW · %d%%", inW, s.stateOfCharge)
            }
            return "\(batWattsStr) · \(s.stateOfCharge)%"

        case .dualPowerAndPercent:
            if s.externalConnected, let inW = s.adapterInW {
                return String(format: "%.1fW→%@ · %d%%", inW, batWattsStr, s.stateOfCharge)
            }
            return "\(batWattsStr) · \(s.stateOfCharge)%"

        case .powerOnly:
            if s.externalConnected && s.fullyCharged && abs(s.batteryPowerW) < 0.5 {
                return String(format: "%.2fW", s.adapterInW ?? s.systemLoadW)
            }
            return batWattsStr

        case .detailed:
            return String(format: "%@ · %.2fV %.2fA", batWattsStr, s.batteryVoltageV, s.batteryAmperageA)
        }
    }

    private func formatSignedWattsCompact(_ w: Double) -> String {
        if abs(w) < 0.05 { return "0.0W" }
        return String(format: "%+.1fW", w)
    }

    private func buildTooltip(_ s: BatterySnapshot) -> String {
        var lines: [String] = ["WattBar · \(s.chargingStatusLabel) (\(s.stateOfCharge)%)"]
        if let inW = s.adapterInW {
            lines.append(String(format: "适配器输入: %.1f W", inW))
        }
        lines.append(String(format: "电池功率: %+.1f W (%.2fV, %+.2fA)", s.batteryPowerW, s.batteryVoltageV, s.batteryAmperageA))
        lines.append(String(format: "整机功耗: %.1f W", s.systemLoadW))
        if let temp = s.temperatureC {
            lines.append(String(format: "电池温度: %.1f °C", temp))
        }
        return lines.joined(separator: "\n")
    }

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            closePopover()
            showContextMenu(from: sender)
            return
        }

        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()

        let header = NSMenuItem(title: "WattBar · \(monitor.snapshot.chargingStatusLabel)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        let modeMenu = NSMenu()
        for mode in StatusBarDisplayMode.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(selectDisplayMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (monitor.displayMode == mode) ? .on : .off
            modeMenu.addItem(item)
        }
        let modeParent = NSMenuItem(title: "状态栏显示格式", action: nil, keyEquivalent: "")
        modeParent.submenu = modeMenu
        menu.addItem(modeParent)

        let rateMenu = NSMenu()
        for sec in [1.0, 2.0, 5.0] {
            let item = NSMenuItem(title: "\(Int(sec)) 秒", action: #selector(selectRefreshInterval(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = sec
            item.state = (monitor.refreshInterval == sec) ? .on : .off
            rateMenu.addItem(item)
        }
        let rateParent = NSMenuItem(title: "刷新频率", action: nil, keyEquivalent: "")
        rateParent.submenu = rateMenu
        menu.addItem(rateParent)

        let loginItem = NSMenuItem(title: "开机自动启动", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = monitor.launchAtLogin ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "退出 WattBar", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func selectDisplayMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let mode = StatusBarDisplayMode(rawValue: raw) {
            monitor.displayMode = mode
        }
    }

    @objc private func selectRefreshInterval(_ sender: NSMenuItem) {
        if let sec = sender.representedObject as? Double {
            monitor.refreshInterval = sec
        }
    }

    @objc private func toggleLaunchAtLogin() {
        monitor.launchAtLogin.toggle()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closePopover()
            }
        }
    }

    private func removeOutsideClickMonitor() {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
    }
}
