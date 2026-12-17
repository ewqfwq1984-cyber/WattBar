import Foundation
import Combine
import AppKit
import IOKit.ps

enum StatusBarDisplayMode: String, CaseIterable, Identifiable {
    case batteryAndPercent = "battery_percent"
    case adapterAndPercent = "adapter_percent"
    case dualPowerAndPercent = "dual_percent"
    case powerOnly = "power_only"
    case detailed = "detailed"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .batteryAndPercent: return "电池功率 + 电量"
        case .adapterAndPercent: return "输入功率 + 电量"
        case .dualPowerAndPercent: return "输入 / 电池 + 电量"
        case .powerOnly: return "极简功率"
        case .detailed: return "功率 + 电压电流"
        }
    }

    var shortTitle: String {
        switch self {
        case .batteryAndPercent: return "电池+%"
        case .adapterAndPercent: return "输入+%"
        case .dualPowerAndPercent: return "双功率"
        case .powerOnly: return "仅功率"
        case .detailed: return "详细"
        }
    }
}

struct PowerSample: Identifiable {
    let id = UUID()
    let timestamp: Date
    let batteryPowerW: Double
    let systemLoadW: Double
    let adapterInW: Double
}

@MainActor
final class PowerMonitor: ObservableObject {
    @Published private(set) var snapshot: BatterySnapshot = .empty
    @Published private(set) var history: [PowerSample] = []

    @Published var refreshInterval: Double {
        didSet {
            UserDefaults.standard.set(refreshInterval, forKey: Keys.refreshInterval)
            restartTimer()
        }
    }

    @Published var displayMode: StatusBarDisplayMode {
        didSet {
            UserDefaults.standard.set(displayMode.rawValue, forKey: Keys.displayMode)
        }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            if !LaunchAtLoginManager.setEnabled(launchAtLogin) {
                launchAtLogin = LaunchAtLoginManager.isEnabled
            }
        }
    }

    private enum Keys {
        static let refreshInterval = "wattbar.refreshInterval"
        static let displayMode = "wattbar.displayMode"
    }

    private var timer: Timer?
    private var powerSourceRunLoopSource: CFRunLoopSource?
    private var wakeObserver: NSObjectProtocol?
    private let maxHistoryCount = 90

    init() {
        let savedInterval = UserDefaults.standard.double(forKey: Keys.refreshInterval)
        self.refreshInterval = [1.0, 2.0, 5.0].contains(savedInterval) ? savedInterval : 1.0

        if let rawMode = UserDefaults.standard.string(forKey: Keys.displayMode),
           let mode = StatusBarDisplayMode(rawValue: rawMode) {
            self.displayMode = mode
        } else {
            self.displayMode = .batteryAndPercent
        }

        self.launchAtLogin = LaunchAtLoginManager.isEnabled

        refreshNow()
        restartTimer()
        installPowerSourceObserver()
        installWakeObserver()
    }

    func refreshNow() {
        let next = PowerTelemetryReader.read()
        snapshot = next

        let sample = PowerSample(
            timestamp: next.timestamp,
            batteryPowerW: next.batteryPowerW,
            systemLoadW: next.systemLoadW,
            adapterInW: next.adapterInW ?? 0
        )
        history.append(sample)
        if history.count > maxHistoryCount {
            history.removeFirst(history.count - maxHistoryCount)
        }
    }

    private func restartTimer() {
        timer?.invalidate()
        let interval = refreshInterval
        let newTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshNow()
            }
        }
        newTimer.tolerance = min(0.5, interval * 0.15)
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func installPowerSourceObserver() {
        let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        if let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(ctx).takeUnretainedValue()
            Task { @MainActor in
                monitor.refreshNow()
            }
        }, context)?.takeRetainedValue() {
            powerSourceRunLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    private func installWakeObserver() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshNow()
            }
        }
    }
}
