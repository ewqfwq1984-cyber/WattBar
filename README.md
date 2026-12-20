# WattBar

一个极致轻量的原生 macOS 状态栏充电与电源功率监控工具。使用纯 Swift（AppKit + SwiftUI + IOKit）编写，无任何第三方依赖，编译后仅约 `1.7 MB`。

An ultra-lightweight native macOS menu bar power & charging telemetry monitor built with pure Swift (`AppKit` + `SwiftUI` + `IOKit`), with zero third-party dependencies.

## 功能特性 / Features

- **真·1秒实时传感器**：通过 `AppleSMC` 直读硬件 ADC 传感器（`PDTR` 输入功率、`PSTR` 整机功耗、`B0AP` 电池功率、`B0AT` 温度，以及每个接口的 `AP1..APn` 功率/电压/电流），突破 `AppleSmartBattery` 约 30-60 秒缓存限制，每秒实时跳动。
- **每个 Mac 接口实时输出监控**：自动识别机身全部 `USB-C` 与 `MagSafe 3` 接口，实时显示每个端口的接入设备名称（如 `iPhone`、`Keyboard`、外接网卡/显示器）、传输协议（`USB3` / `USB2` / `PD`）、实时功率（W）、电压（V）与电流（A），以及当前 USB-C 总输出功率。
- **极低资源占用**：SMC KeyInfo 缓存 + 状态栏按需重绘 + 弹窗懒加载，后台常驻 CPU 极低。
- **状态栏实时数字**：采用等宽数字（`monospacedDigit`）避免跳动，支持 5 种显示模式：
  - `电池功率 + 电量`（例如 `+54.9W · 20%`）
  - `输入功率 + 电量`（例如 `87.38W · 20%`）
  - `输入 / 电池 + 电量`（例如 `87.4W→+54.9W · 20%`）
  - `极简功率`
  - `功率 + 电压电流`
- **三路功率流向面板**：
  - **适配器输入功率**（W / V / A）
  - **电池充放电净功率**（+/- W / V / A）
  - **整机系统负载**（System Load + 适配器转换损耗）
- **实时功率趋势图**：内置最近 90 次采样的电池功率与整机功耗双线 Sparkline 曲线。
- **USB-C PD 快充协议与对外供电**：显示适配器型号、协商额定功率、当前激活的 PD 档位（`5V / 9V / 15V / 20V`）及下游 USB-C 口对外供电功率。
- **电池健康与电芯监测**：实时电池温度（`°C`）、标称/实测健康度、循环次数、当前/满充/设计容量（`mAh`），以及各串联电芯电压与压差（`Δ mV`）。
- **插拔瞬时响应 & 开机自启**：监听 `IOPSNotificationCreateRunLoopSource` 与系统唤醒事件，支持 `1s / 2s / 5s` 刷新间隔与 LaunchAgent 开机自启。

## 系统要求 / Requirements

- macOS 13.0+（Apple Silicon）
- Xcode Command Line Tools（`swiftc`）

## 编译与安装 / Build & Install

```bash
git clone https://github.com/ewqfwq1984-cyber/WattBar.git
cd WattBar
./build.sh
cp -R build/WattBar.app /Applications/
open /Applications/WattBar.app
```

## 项目结构 / Structure

```text
WattBar/
├── Sources/
│   ├── main.swift                 # 应用入口（LSUIElement 无 Dock 图标模式）
│   ├── AppDelegate.swift          # 单实例保护与生命周期管理
│   ├── PowerTelemetry.swift       # AppleSMC + AppleSmartBattery 实时遥测读取
│   ├── SMCBridge.h / SMCBridge.c  # AppleSMC 硬件传感器直连桥接
│   ├── PowerMonitor.swift         # 定时采样、插拔监听与历史曲线缓存
│   ├── MenuBarController.swift    # 状态栏渲染、右键菜单与懒加载 Popover
│   ├── PopoverContentView.swift   # SwiftUI 详情面板与趋势图
│   └── LaunchAtLoginManager.swift # LaunchAgent 开机自启管理
├── Resources/
│   ├── Info.plist
│   └── make_icon.swift            # 原生矢量 AppIcon.icns 生成脚本
└── build.sh                       # 一键编译、生成图标与本地签名脚本
```

## License

[MIT](LICENSE)
