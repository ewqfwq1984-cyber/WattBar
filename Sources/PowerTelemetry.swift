import Foundation
import IOKit
import IOKit.ps

struct USBCProfile: Identifiable, Equatable {
    let id: Int
    let voltageV: Double
    let maxCurrentA: Double
    let isActive: Bool

    var watts: Double { voltageV * maxCurrentA }
}

struct USBOutPort: Identifiable, Equatable {
    let id: Int // portIndex
    let watts: Double
    let voltageV: Double
    let currentA: Double
}

struct BatterySnapshot: Equatable {
    let timestamp: Date

    // Connection & Charging State
    let externalConnected: Bool
    let externalChargeCapable: Bool
    let isCharging: Bool
    let fullyCharged: Bool
    let stateOfCharge: Int

    // Capacity & Health
    let rawCurrentCapacityMah: Int
    let fullChargeCapacityMah: Int
    let nominalChargeCapacityMah: Int
    let designCapacityMah: Int
    let cycleCount: Int
    let designCycleCount: Int

    // Time remaining (minutes, nil if calculating/unknown)
    let timeToFullMinutes: Int?
    let timeToEmptyMinutes: Int?

    // Battery electrical
    let batteryVoltageV: Double
    let batteryAmperageA: Double
    let batteryPowerW: Double // signed: + charging, - discharging

    // System & Adapter telemetry
    let adapterInW: Double?
    let adapterInVoltageV: Double?
    let adapterInCurrentA: Double?
    let systemLoadW: Double
    let adapterLossW: Double?

    // Adapter details
    let adapterName: String?
    let adapterManufacturer: String?
    let adapterRatedWatts: Int?
    let adapterNegotiatedVoltageV: Double?
    let adapterNegotiatedCurrentA: Double?
    let adapterDescription: String?
    let pdProfiles: [USBCProfile]

    // Thermal & Cells
    let temperatureC: Double?
    let cellVoltagesV: [Double]

    // Downstream USB-C power out
    let usbOutPorts: [USBOutPort]

    // Diagnostics
    let notChargingReason: Int
    let slowChargingReason: Int
    let thermallyLimitedSeconds: Int
    let isLiveSMC: Bool

    var healthNominalPercent: Double {
        guard designCapacityMah > 0 else { return 0 }
        let base = nominalChargeCapacityMah > 0 ? nominalChargeCapacityMah : fullChargeCapacityMah
        return min(100.0, Double(base) / Double(designCapacityMah) * 100.0)
    }

    var healthMeasuredPercent: Double {
        guard designCapacityMah > 0 else { return 0 }
        return min(100.0, Double(fullChargeCapacityMah) / Double(designCapacityMah) * 100.0)
    }

    var cellImbalanceMV: Int? {
        guard cellVoltagesV.count >= 2,
              let minV = cellVoltagesV.min(),
              let maxV = cellVoltagesV.max() else { return nil }
        return Int(((maxV - minV) * 1000.0).rounded())
    }

    var chargingStatusLabel: String {
        if !externalConnected {
            return "电池供电中"
        }
        if fullyCharged {
            return "已充满 · 电源直供"
        }
        if isCharging {
            if batteryPowerW >= 40 {
                return "正在高速快充"
            } else if batteryPowerW >= 15 {
                return "正在充电"
            } else if batteryPowerW > 0.5 {
                return "涓流充电中"
            } else {
                return "已接入电源"
            }
        }
        if notChargingReason != 0 || !externalChargeCapable {
            return "暂缓充电（电源直供）"
        }
        return "已接电源 · 未充电"
    }

    static let empty = BatterySnapshot(
        timestamp: Date(),
        externalConnected: false,
        externalChargeCapable: false,
        isCharging: false,
        fullyCharged: false,
        stateOfCharge: 0,
        rawCurrentCapacityMah: 0,
        fullChargeCapacityMah: 0,
        nominalChargeCapacityMah: 0,
        designCapacityMah: 0,
        cycleCount: 0,
        designCycleCount: 1000,
        timeToFullMinutes: nil,
        timeToEmptyMinutes: nil,
        batteryVoltageV: 0,
        batteryAmperageA: 0,
        batteryPowerW: 0,
        adapterInW: nil,
        adapterInVoltageV: nil,
        adapterInCurrentA: nil,
        systemLoadW: 0,
        adapterLossW: nil,
        adapterName: nil,
        adapterManufacturer: nil,
        adapterRatedWatts: nil,
        adapterNegotiatedVoltageV: nil,
        adapterNegotiatedCurrentA: nil,
        adapterDescription: nil,
        pdProfiles: [],
        temperatureC: nil,
        cellVoltagesV: [],
        usbOutPorts: [],
        notChargingReason: 0,
        slowChargingReason: 0,
        thermallyLimitedSeconds: 0,
        isLiveSMC: false
    )
}

enum PowerTelemetryReader {
    static func read() -> BatterySnapshot {
        let smc = smc_read_power_sample()
        let matching = IOServiceMatching("AppleSmartBattery")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != MACH_PORT_NULL else {
            return .empty
        }
        defer { IOObjectRelease(service) }

        var unmanagedProps: Unmanaged<CFMutableDictionary>?
        let kr = IORegistryEntryCreateCFProperties(service, &unmanagedProps, kCFAllocatorDefault, 0)
        guard kr == KERN_SUCCESS, let props = unmanagedProps?.takeRetainedValue() as? [String: Any] else {
            return .empty
        }

        // Read child pack & bank data (temperature, cell voltages)
        let (packTempC, cellVoltages) = readPackAndCells(parent: service)

        let externalConnected = boolValue(props["ExternalConnected"])
        let externalChargeCapable = boolValue(props["ExternalChargeCapable"])
        let isCharging = boolValue(props["IsCharging"])
        let fullyCharged = boolValue(props["FullyCharged"])
        let soc = intValue(props["CurrentCapacity"]) ?? 0

        let batteryData = props["BatteryData"] as? [String: Any]
        let rawCurrentMah = intValue(batteryData?["AppleRawCurrentCapacity"])
            ?? intValue(batteryData?["RemainingCapacity"]) ?? 0
        let fullChargeMah = intValue(batteryData?["AppleRawMaxCapacity"])
            ?? intValue(batteryData?["FullChargeCapacity"]) ?? 0
        let nominalMah = intValue(batteryData?["NominalChargeCapacity"]) ?? 0
        let designMah = intValue(batteryData?["DesignCapacity"]) ?? 0

        let cycleCount = intValue(props["CycleCount"])
            ?? intValue(batteryData?["CycleCount"]) ?? 0
        let designCycleCount = intValue(props["DesignCycleCount9C"]) ?? 1000

        let avgTimeToFullRaw = intValue(props["AvgTimeToFull"]) ?? intValue(props["TimeRemaining"])
        let avgTimeToEmptyRaw = intValue(props["AvgTimeToEmpty"]) ?? intValue(props["TimeRemaining"])
        let timeToFull = (externalConnected && !fullyCharged && isCharging)
            ? validMinutes(avgTimeToFullRaw) : nil
        let timeToEmpty = (!externalConnected)
            ? validMinutes(avgTimeToEmptyRaw) : nil

        // Electrical values (prefer real-time AppleSMC ADC sensors, fallback to AppleSmartBattery)
        let voltageMv = Double(intValue(props["Voltage"]) ?? intValue(props["AppleRawBatteryVoltage"]) ?? 0)
        let ioregVoltageV = voltageMv / 1000.0
        let voltageV = (smc.valid && smc.hasBatteryVoltage && smc.batteryVoltageV > 1.0)
            ? smc.batteryVoltageV
            : ioregVoltageV

        let rawAmperageMa = signedInt64(props["InstantAmperage"])
            ?? signedInt64(props["Amperage"])
            ?? signedInt64(batteryData?["InstantAmperage"])
            ?? 0
        let ioregAmperageA = Double(rawAmperageMa) / 1000.0
        let amperageA = (smc.valid && smc.hasBatteryCurrent)
            ? smc.batteryCurrentA
            : ioregAmperageA

        // PowerTelemetryData (Apple Silicon cached mW telemetry)
        let telemetry = props["PowerTelemetryData"] as? [String: Any]
        let telemetryBatteryMw = signedInt64(telemetry?["BatteryPower"])
        let telemetrySystemInMw = signedInt64(telemetry?["SystemPowerIn"])
        let telemetrySystemInMv = intValue(telemetry?["SystemVoltageIn"])
        let telemetrySystemInMa = signedInt64(telemetry?["SystemCurrentIn"])
        let telemetrySystemLoadMw = signedInt64(telemetry?["SystemLoad"])
        let telemetryLossMw = signedInt64(telemetry?["AdapterEfficiencyLoss"])

        let computedBatteryPowerW = voltageV * amperageA
        let batteryPowerW: Double
        if smc.valid && smc.hasBatteryPower {
            batteryPowerW = smc.batteryPowerW
        } else if let tbMw = telemetryBatteryMw {
            // Note: PowerTelemetryData.BatteryPower can be positive magnitude or signed;
            // align sign with amperageA when amperageA != 0 so discharging is always negative.
            let tbW = Double(tbMw) / 1000.0
            if amperageA < -0.01 && tbW > 0 {
                batteryPowerW = -tbW
            } else if amperageA > 0.01 && tbW < 0 {
                batteryPowerW = abs(tbW)
            } else {
                batteryPowerW = tbW
            }
        } else {
            batteryPowerW = computedBatteryPowerW
        }

        let powerDistribution = props["PowerDistribution"] as? [String: Any]
        let ipdInputPowerMw = signedInt64(powerDistribution?["IPDInputPower"])
        let ipdInputVoltageMv = intValue(powerDistribution?["IPDInputVoltage"])
        let ipdInputCurrentMa = signedInt64(powerDistribution?["IPDInputCurrent"])

        var adapterInW: Double?
        var adapterInVoltageV: Double?
        var adapterInCurrentA: Double?
        if externalConnected {
            if smc.valid && smc.hasDcInPower && smc.dcInPowerW >= 0 {
                adapterInW = smc.dcInPowerW
            } else if let mw = telemetrySystemInMw, mw > 0 {
                adapterInW = Double(mw) / 1000.0
            } else if let mw = ipdInputPowerMw, mw > 0 {
                adapterInW = Double(mw) / 1000.0
            }
            if smc.valid && smc.hasDcInVoltage && smc.dcInVoltageV > 0.5 {
                adapterInVoltageV = smc.dcInVoltageV
            } else if let mv = telemetrySystemInMv ?? ipdInputVoltageMv, mv > 0 {
                adapterInVoltageV = Double(mv) / 1000.0
            }
            if smc.valid && smc.hasDcInCurrent && smc.dcInCurrentA >= 0 {
                adapterInCurrentA = smc.dcInCurrentA
            } else if let ma = telemetrySystemInMa ?? ipdInputCurrentMa, ma > 0 {
                adapterInCurrentA = Double(ma) / 1000.0
            }
        }

        let systemLoadW: Double
        if smc.valid && smc.hasSystemPower && smc.systemPowerW > 0 {
            systemLoadW = smc.systemPowerW
        } else if let loadMw = telemetrySystemLoadMw, loadMw > 0 {
            systemLoadW = Double(loadMw) / 1000.0
        } else if externalConnected, let inW = adapterInW {
            systemLoadW = max(0, inW - max(0, batteryPowerW))
        } else {
            systemLoadW = abs(batteryPowerW)
        }

        let adapterLossW: Double? = (externalConnected && telemetryLossMw != nil && (telemetryLossMw ?? 0) >= 0)
            ? Double(telemetryLossMw!) / 1000.0
            : nil

        // Adapter Details
        let adapterDetails = props["AdapterDetails"] as? [String: Any]
        let adapterName = (adapterDetails?["Name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let adapterManufacturer = (adapterDetails?["Manufacturer"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let adapterRatedWatts = intValue(adapterDetails?["Watts"])
        let adapterNegotiatedVoltageV = intValue(adapterDetails?["AdapterVoltage"]).map { Double($0) / 1000.0 }
        let adapterNegotiatedCurrentA = intValue(adapterDetails?["Current"]).map { Double($0) / 1000.0 }
        let adapterDescription = adapterDetails?["Description"] as? String

        let activeHvcIndex = intValue(adapterDetails?["UsbHvcHvcIndex"]) ?? -1
        var pdProfiles: [USBCProfile] = []
        if let menu = adapterDetails?["UsbHvcMenu"] as? [[String: Any]] {
            for item in menu {
                if let idx = intValue(item["Index"]),
                   let mv = intValue(item["MaxVoltage"]),
                   let ma = intValue(item["MaxCurrent"]) {
                    pdProfiles.append(
                        USBCProfile(
                            id: idx,
                            voltageV: Double(mv) / 1000.0,
                            maxCurrentA: Double(ma) / 1000.0,
                            isActive: idx == activeHvcIndex
                        )
                    )
                }
            }
            pdProfiles.sort { $0.id < $1.id }
        }

        // Downstream USB-C power out
        var usbOutPorts: [USBOutPort] = []
        if let powerOutList = props["PowerOutDetails"] as? [[String: Any]] {
            for port in powerOutList {
                let portIndex = intValue(port["PortIndex"]) ?? 0
                let mw = Double(intValue(port["Watts"]) ?? 0)
                let mv = Double(intValue(port["AdapterVoltage"]) ?? 0)
                let ma = Double(intValue(port["Current"]) ?? 0)
                if mw >= 150 { // show ports drawing >= 0.15W
                    usbOutPorts.append(
                        USBOutPort(
                            id: portIndex,
                            watts: mw / 1000.0,
                            voltageV: mv / 1000.0,
                            currentA: ma / 1000.0
                        )
                    )
                }
            }
            usbOutPorts.sort { $0.id < $1.id }
        }

        // Temperature (prefer live SMC, fallback to AppleSmartBatteryPack)
        let topTempRaw = intValue(props["Temperature"]) ?? intValue(batteryData?["Temperature"])
        let ioregTempC = packTempC ?? topTempRaw.map { Double($0) / 100.0 }
        let temperatureC = (smc.valid && smc.hasBatteryTemp && smc.batteryTempC > 0 && smc.batteryTempC < 100)
            ? smc.batteryTempC
            : ioregTempC

        // Diagnostics
        let chargerData = props["ChargerData"] as? [String: Any]
        let notChargingReason = intValue(chargerData?["NotChargingReason"]) ?? 0
        let slowChargingReason = intValue(chargerData?["SlowChargingReason"]) ?? 0
        let thermallyLimitedSeconds = intValue(chargerData?["TimeChargingThermallyLimited"]) ?? 0

        return BatterySnapshot(
            timestamp: Date(),
            externalConnected: externalConnected,
            externalChargeCapable: externalChargeCapable,
            isCharging: isCharging,
            fullyCharged: fullyCharged,
            stateOfCharge: soc,
            rawCurrentCapacityMah: rawCurrentMah,
            fullChargeCapacityMah: fullChargeMah,
            nominalChargeCapacityMah: nominalMah,
            designCapacityMah: designMah,
            cycleCount: cycleCount,
            designCycleCount: designCycleCount,
            timeToFullMinutes: timeToFull,
            timeToEmptyMinutes: timeToEmpty,
            batteryVoltageV: voltageV,
            batteryAmperageA: amperageA,
            batteryPowerW: batteryPowerW,
            adapterInW: adapterInW,
            adapterInVoltageV: adapterInVoltageV,
            adapterInCurrentA: adapterInCurrentA,
            systemLoadW: systemLoadW,
            adapterLossW: adapterLossW,
            adapterName: adapterName,
            adapterManufacturer: adapterManufacturer,
            adapterRatedWatts: adapterRatedWatts,
            adapterNegotiatedVoltageV: adapterNegotiatedVoltageV,
            adapterNegotiatedCurrentA: adapterNegotiatedCurrentA,
            adapterDescription: adapterDescription,
            pdProfiles: pdProfiles,
            temperatureC: temperatureC,
            cellVoltagesV: cellVoltages,
            usbOutPorts: usbOutPorts,
            notChargingReason: notChargingReason,
            slowChargingReason: slowChargingReason,
            thermallyLimitedSeconds: thermallyLimitedSeconds,
            isLiveSMC: smc.valid && (smc.hasDcInPower || smc.hasBatteryPower || smc.hasSystemPower)
        )
    }

    private static func readPackAndCells(parent: io_service_t) -> (Double?, [Double]) {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(parent, kIOServicePlane, &iterator) == KERN_SUCCESS else {
            return (nil, [])
        }
        defer { IOObjectRelease(iterator) }

        var temperatureC: Double?
        var cellVoltages: [Double] = []

        var child = IOIteratorNext(iterator)
        while child != MACH_PORT_NULL {
            defer {
                IOObjectRelease(child)
                child = IOIteratorNext(iterator)
            }
            var nameBuffer = [CChar](repeating: 0, count: 128)
            IORegistryEntryGetName(child, &nameBuffer)
            let className = String(cString: nameBuffer)

            if className == "AppleSmartBatteryPack" {
                if let props = copyProperties(child),
                   let bData = props["BatteryData"] as? [String: Any],
                   let tempRaw = intValue(bData["Temperature"]) ?? intValue(bData["VirtualTemperature"]) {
                    temperatureC = Double(tempRaw) / 100.0
                }
                // Walk banks -> cells
                var bankIter: io_iterator_t = 0
                if IORegistryEntryGetChildIterator(child, kIOServicePlane, &bankIter) == KERN_SUCCESS {
                    defer { IOObjectRelease(bankIter) }
                    var bank = IOIteratorNext(bankIter)
                    while bank != MACH_PORT_NULL {
                        defer {
                            IOObjectRelease(bank)
                            bank = IOIteratorNext(bankIter)
                        }
                        if let bankProps = copyProperties(bank),
                           let bankData = bankProps["BatteryData"] as? [String: Any],
                           let mv = intValue(bankData["CellVoltage"]), mv > 0 {
                            cellVoltages.append(Double(mv) / 1000.0)
                        }
                    }
                }
            }
        }
        return (temperatureC, cellVoltages)
    }

    private static func copyProperties(_ entry: io_registry_entry_t) -> [String: Any]? {
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS else {
            return nil
        }
        return props?.takeRetainedValue() as? [String: Any]
    }

    private static func validMinutes(_ value: Int?) -> Int? {
        guard let v = value, v > 0, v < 60000 else { return nil }
        return v
    }

    private static func boolValue(_ any: Any?) -> Bool {
        if let b = any as? Bool { return b }
        if let n = any as? NSNumber { return n.boolValue }
        return false
    }

    private static func intValue(_ any: Any?) -> Int? {
        if let i = any as? Int { return i }
        if let n = any as? NSNumber { return n.intValue }
        return nil
    }

    private static func signedInt64(_ any: Any?) -> Int64? {
        if let n = any as? NSNumber {
            return Int64(bitPattern: n.uint64Value)
        }
        if let i = any as? Int64 { return i }
        if let i = any as? Int { return Int64(i) }
        return nil
    }
}
