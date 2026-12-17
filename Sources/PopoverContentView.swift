import SwiftUI

struct PopoverContentView: View {
    @ObservedObject var monitor: PowerMonitor
    let onQuit: () -> Void

    private var s: BatterySnapshot { monitor.snapshot }

    var body: some View {
        VStack(spacing: 10) {
            headerCard
            powerFlowSection
            sparklineCard
            if s.externalConnected || !s.usbOutPorts.isEmpty {
                adapterAndPortsCard
            }
            batteryHealthCard
            footerBar
        }
        .padding(12)
        .frame(width: 356)
    }

    // MARK: - Header

    private var headerCard: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(statusAccentColor.opacity(0.16))
                        .frame(width: 32, height: 32)
                    Image(systemName: headerSymbolName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(statusAccentColor)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(s.chargingStatusLabel)
                        .font(.system(size: 13, weight: .semibold))
                    Text(headerSubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(s.stateOfCharge)%")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    if let timeStr = formattedRemainingTime {
                        Text(timeStr)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }

            // Sleek battery progress bar
            GeometryReader { geo in
                let fraction = max(0.0, min(1.0, Double(s.stateOfCharge) / 100.0))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.09))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [statusAccentColor.opacity(0.85), statusAccentColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(6, geo.size.width * fraction))
                }
            }
            .frame(height: 6)
        }
        .padding(10)
        .background(cardBackground)
    }

    // MARK: - Power Flow (3 Metric Tiles)

    private var powerFlowSection: some View {
        HStack(spacing: 8) {
            PowerMetricTile(
                title: "输入功率",
                value: s.adapterInW.map { String(format: "%.2f W", $0) } ?? "未接入",
                detail: adapterInputDetail,
                accent: s.externalConnected ? .blue : .secondary
            )

            PowerMetricTile(
                title: s.batteryPowerW >= 0 ? "电池充电" : "电池放电",
                value: formattedSignedWatts(s.batteryPowerW),
                detail: String(format: "%.2fV · %+.2fA", s.batteryVoltageV, s.batteryAmperageA),
                accent: batteryPowerColor
            )

            PowerMetricTile(
                title: "整机功耗",
                value: String(format: "%.2f W", s.systemLoadW),
                detail: s.adapterLossW.map { String(format: "损耗 %.1fW", $0) } ?? (s.isLiveSMC ? "SMC 实时" : "系统负载"),
                accent: .cyan
            )
        }
    }

    // MARK: - Live Sparkline

    private var sparklineCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                HStack(spacing: 5) {
                    Circle().fill(batteryPowerColor).frame(width: 6, height: 6)
                    Text("电池功率")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Circle().fill(Color.cyan).frame(width: 6, height: 6)
                        .padding(.leading, 4)
                    Text("整机功耗")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let maxBat = monitor.history.map({ abs($0.batteryPowerW) }).max(), maxBat > 0.1 {
                    Text(String(format: "峰值 %.1fW", maxBat))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            PowerSparklineView(
                samples: monitor.history,
                batteryColor: batteryPowerColor,
                loadColor: .cyan
            )
            .frame(height: 44)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(cardBackground)
    }

    // MARK: - Adapter & PD Info

    private var adapterAndPortsCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            if s.externalConnected {
                HStack {
                    Label("适配器与快充协议", systemImage: "powerplug.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let rated = s.adapterRatedWatts {
                        let negStr = formatNegotiatedSpec()
                        Text(negStr.isEmpty ? "协商 \(rated)W" : "协商 \(rated)W (\(negStr))")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.primary)
                            .monospacedDigit()
                    }
                }

                if !s.pdProfiles.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(s.pdProfiles) { p in
                            Text(String(format: "%.0fV·%.1fA", p.voltageV, p.maxCurrentA))
                                .font(.system(size: 10, weight: p.isActive ? .semibold : .regular))
                                .monospacedDigit()
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(
                                    Capsule()
                                        .fill(p.isActive ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
                                )
                                .overlay(
                                    Capsule()
                                        .stroke(p.isActive ? Color.accentColor.opacity(0.55) : Color.clear, lineWidth: 0.8)
                                )
                                .foregroundStyle(p.isActive ? Color.accentColor : .secondary)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }

            if !s.usbOutPorts.isEmpty {
                if s.externalConnected {
                    Divider().opacity(0.4)
                }
                HStack(alignment: .top) {
                    Text("USB-C 对外供电")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        ForEach(s.usbOutPorts) { port in
                            Text(String(format: "端口#%d: %.1fW (%.1fV · %.2fA)", port.id, port.watts, port.voltageV, port.currentA))
                                .font(.system(size: 10.5, weight: .medium))
                                .monospacedDigit()
                        }
                    }
                }
            }

            if s.notChargingReason != 0 || s.slowChargingReason != 0 || s.thermallyLimitedSeconds > 0 {
                Text(diagnosticNotice)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
            }
        }
        .padding(10)
        .background(cardBackground)
    }

    // MARK: - Battery Health & Cells

    private var batteryHealthCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("电池状态与电芯", systemImage: "battery.100")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let temp = s.temperatureC {
                    Text(String(format: "%.1f °C", temp))
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(temp >= 38 ? .orange : .primary)
                }
            }

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                GridRow {
                    InfoPair(label: "电池健康", value: String(format: "%.1f%% 标称 (%.1f%% 实测)", s.healthNominalPercent, s.healthMeasuredPercent))
                    InfoPair(label: "循环次数", value: "\(s.cycleCount) / \(s.designCycleCount)")
                }
                GridRow {
                    InfoPair(label: "当前 / 满充", value: "\(s.rawCurrentCapacityMah) / \(s.fullChargeCapacityMah) mAh")
                    InfoPair(label: "设计容量", value: "\(s.designCapacityMah) mAh")
                }
            }

            if !s.cellVoltagesV.isEmpty {
                HStack {
                    Text("电芯电压")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    let cellText = s.cellVoltagesV.map { String(format: "%.3fV", $0) }.joined(separator: " · ")
                    Text(cellText)
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                    if let delta = s.cellImbalanceMV {
                        Text("(Δ\(delta)mV)")
                            .font(.system(size: 10))
                            .foregroundStyle(delta > 50 ? .orange : .secondary)
                            .monospacedDigit()
                    }
                }
            }
        }
        .padding(10)
        .background(cardBackground)
    }

    // MARK: - Footer Controls

    private var footerBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(StatusBarDisplayMode.allCases) { mode in
                        Button {
                            monitor.displayMode = mode
                        } label: {
                            if monitor.displayMode == mode {
                                Label(mode.title, systemImage: "checkmark")
                            } else {
                                Text(mode.title)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "menubar.rectangle")
                        Text(monitor.displayMode.shortTitle)
                    }
                    .font(.system(size: 11, weight: .medium))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Spacer()

                Picker("", selection: $monitor.refreshInterval) {
                    Text("1s").tag(1.0)
                    Text("2s").tag(2.0)
                    Text("5s").tag(5.0)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 104)
                .controlSize(.small)
            }

            HStack {
                Toggle("开机自启", isOn: $monitor.launchAtLogin)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .controlSize(.small)

                Spacer()

                Button {
                    monitor.refreshNow()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help("立即刷新")

                Button("退出 WattBar", role: .destructive) {
                    onQuit()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .font(.system(size: 11))
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    // MARK: - Helpers

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.65))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
    }

    private var statusAccentColor: Color {
        if s.externalConnected {
            if s.fullyCharged { return .blue }
            if s.isCharging { return .green }
            return .teal
        }
        if s.stateOfCharge <= 20 { return .red }
        return .orange
    }

    private var batteryPowerColor: Color {
        if s.batteryPowerW > 0.3 { return .green }
        if s.batteryPowerW < -0.3 { return .orange }
        return .secondary
    }

    private var headerSymbolName: String {
        if s.externalConnected {
            return s.isCharging ? "bolt.fill" : "powerplug.fill"
        }
        switch s.stateOfCharge {
        case 88...100: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 15..<38: return "battery.25"
        default: return "battery.0"
        }
    }

    private var headerSubtitle: String {
        if s.externalConnected {
            if let name = s.adapterName, !name.isEmpty {
                return name
            }
            if let watts = s.adapterRatedWatts {
                return "\(watts)W USB-C 电源适配器"
            }
            return "已连接外部电源"
        }
        return "使用电池供电 · \(s.rawCurrentCapacityMah) mAh 剩余"
    }

    private var adapterInputDetail: String {
        guard s.externalConnected,
              let v = s.adapterInVoltageV,
              let a = s.adapterInCurrentA else {
            return s.externalConnected ? "PD 电源" : "电池模式"
        }
        return String(format: "%.2fV · %.2fA", v, a)
    }

    private var formattedRemainingTime: String? {
        if s.fullyCharged && s.externalConnected {
            return "已充满"
        }
        if let mins = s.timeToFullMinutes {
            return "约 \(formatMinutes(mins)) 充满"
        }
        if let mins = s.timeToEmptyMinutes {
            return "约可用 \(formatMinutes(mins))"
        }
        if s.externalConnected && s.isCharging {
            return "估算中…"
        }
        return nil
    }

    private func formatMinutes(_ mins: Int) -> String {
        let h = mins / 60
        let m = mins % 60
        if h > 0 {
            return "\(h)h\(String(format: "%02d", m))m"
        }
        return "\(m)m"
    }

    private func formattedSignedWatts(_ w: Double) -> String {
        if abs(w) < 0.005 { return "0.00 W" }
        return String(format: "%+.2f W", w)
    }

    private func formatNegotiatedSpec() -> String {
        guard let v = s.adapterNegotiatedVoltageV, let a = s.adapterNegotiatedCurrentA else {
            return ""
        }
        return String(format: "%.0fV·%.2fA", v, a)
    }

    private var diagnosticNotice: String {
        var parts: [String] = []
        if s.thermallyLimitedSeconds > 0 {
            parts.append("温控限流 \(s.thermallyLimitedSeconds)s")
        }
        if s.slowChargingReason != 0 {
            parts.append("慢充代码 \(s.slowChargingReason)")
        }
        if s.notChargingReason != 0 {
            parts.append("暂停充电代码 \(s.notChargingReason)")
        }
        return parts.joined(separator: " · ")
    }
}

private struct PowerMetricTile: View {
    let title: String
    let value: String
    let detail: String
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(detail)
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.65))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
        )
    }
}

private struct InfoPair: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PowerSparklineView: View {
    let samples: [PowerSample]
    let batteryColor: Color
    let loadColor: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            if samples.count < 2 {
                HStack {
                    Spacer()
                    Text("采集中…")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
                .frame(height: h)
            } else {
                let batValues = samples.map { abs($0.batteryPowerW) }
                let loadValues = samples.map { $0.systemLoadW }
                let maxVal = max(10.0, (batValues + loadValues).max() ?? 10.0)

                ZStack {
                    // Subtle baseline
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: h - 1))
                        p.addLine(to: CGPoint(x: w, y: h - 1))
                    }
                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.6)

                    // System load line
                    linePath(values: loadValues, maxVal: maxVal, width: w, height: h)
                        .stroke(loadColor.opacity(0.75), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))

                    // Battery power fill + line
                    areaPath(values: batValues, maxVal: maxVal, width: w, height: h)
                        .fill(
                            LinearGradient(
                                colors: [batteryColor.opacity(0.24), batteryColor.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    linePath(values: batValues, maxVal: maxVal, width: w, height: h)
                        .stroke(batteryColor, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }

    private func linePath(values: [Double], maxVal: Double, width: CGFloat, height: CGFloat) -> Path {
        Path { path in
            guard values.count >= 2 else { return }
            let stepX = width / CGFloat(values.count - 1)
            for (idx, val) in values.enumerated() {
                let x = CGFloat(idx) * stepX
                let y = height - CGFloat(max(0, min(1, val / maxVal))) * (height - 4) - 2
                if idx == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }
        }
    }

    private func areaPath(values: [Double], maxVal: Double, width: CGFloat, height: CGFloat) -> Path {
        Path { path in
            guard values.count >= 2 else { return }
            let stepX = width / CGFloat(values.count - 1)
            path.move(to: CGPoint(x: 0, y: height))
            for (idx, val) in values.enumerated() {
                let x = CGFloat(idx) * stepX
                let y = height - CGFloat(max(0, min(1, val / maxVal))) * (height - 4) - 2
                path.addLine(to: CGPoint(x: x, y: y))
            }
            path.addLine(to: CGPoint(x: width, y: height))
            path.closeSubpath()
        }
    }
}
