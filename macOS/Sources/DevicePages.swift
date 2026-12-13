import AppKit

extension AppDelegate {
    func memoryPage() {
        let h = hardware, p = hardware.profile
        let general = group("内存", y: 0, h: 173, source: "system_profiler · SPMemoryDataType")
        general.row("类型", p.memoryType, y: 24, width: 279)
        general.row("容量", byteSize(h.memory), y: 24, x: 298, width: 283, source: "hw.memsize / ProcessInfo")
        general.row("制造商", p.memoryVendor, y: 51)
        general.row("设备速率", p.moduleSpeed, y: 78, width: 279, source: "dimm_speed · 设备报告值")
        general.row("ECC", p.ecc, y: 78, x: 298, width: 283)
        general.row("带宽规格", h.bandwidth, y: 105, source: h.specificationSource ?? "无对应带宽资料")
        general.note(h.isAppleSilicon ? "统一内存 · 带宽为资料值，非本机测速。" : "设备速率取自内存记录，不等同于实时 DRAM 时钟。", y: 138)
        let layout = group("配置", y: 180, h: 211, w: 287, source: "SPMemoryDataType")
        let installed = p.modules.filter { !$0.empty }
        layout.row("内存记录", p.modules.isEmpty ? nil : String(p.modules.count), y: 26)
        layout.row("非空记录", p.modules.isEmpty ? nil : String(installed.count), y: 57)
        layout.row("内存架构", h.isAppleSilicon ? "统一内存" : p.memoryType, y: 88)
        layout.row("DRAM 时钟", nil, y: 119, source: "系统报告不含实时 DRAM 时钟")
        layout.row("时序", nil, y: 150, source: "未读取原始 SPD 或时序寄存器")
        let live = group("内存统计", y: 180, h: 211, x: 295, w: 297, source: "Mach · HOST_VM_INFO64")
        for (i, item) in [("活动", "active"), ("驻留", "wired"), ("非活跃", "inactive"),
                          ("已压缩", "compressed"), ("空闲", "free")].enumerated() {
            liveFields[item.1] = live.row(item.0, "—", y: 26 + 31 * CGFloat(i), id: "memory-" + item.1)
        }
        live.note("每秒更新 · 各项不直接相加", y: 180)
        let source = group("数据源", y: 398, h: 74)
        source.note(h.profileError ?? "容量：macOS 系统信息及 sysctl    ·    内存统计：Mach 虚拟内存计数器", y: 29, height: 36)
    }

    @objc func chooseModule(_ sender: NSPopUpButton) {
        guard hardware.profile.modules.indices.contains(sender.indexOfSelectedItem) else { return }
        moduleIndex = sender.indexOfSelectedItem
        showTab(4)
    }

    func spdPage() {
        let modules = hardware.profile.modules
        let current = modules.indices.contains(moduleIndex) ? modules[moduleIndex] : nil
        let unified = hardware.isAppleSilicon
        let selector = group(unified ? "统一内存记录" : "内存设备", y: 0, h: 71, source: "SPMemoryDataType")
        let labels = modules.enumerated().map { index, item in
            let name = unified ? "统一内存 \(index + 1)" : item.label
            return name + (item.empty ? " · 空插槽" : item.size.map { " · \($0)" } ?? "")
        }
        popup(labels, selected: moduleIndex, frame: NSRect(x: 11, y: 26, width: 350, height: 25),
              in: selector, action: #selector(chooseModule(_:)), id: "module-selector", label: "内存设备")
        selector.row("记录", current == nil ? nil : "\(moduleIndex + 1) / \(modules.count)",
                     y: 27, x: 375, width: 205, labelWidth: 64)
        let info = group("设备信息", y: 78, h: 205, source: "system_profiler · SPMemoryDataType")
        info.row("类型", current?.type, y: 25, width: 280, id: "module-type")
        info.row("容量", current?.size, y: 25, x: 293, width: 288, id: "module-size")
        info.row("制造商", current?.manufacturer, y: 55, id: "module-vendor")
        info.row("部件号", current?.partNumber, y: 85)
        info.row("速率", current?.speed, y: 115, width: 280)
        info.row("状态", current?.status, y: 115, x: 293, width: 288)
        info.row("记录名称", current?.label, y: 145)
        info.note(hardware.profileError ?? "来源：system_profiler · SPMemoryDataType", y: 176)
        let timing = group("SPD 与时序", y: 290, h: 182, source: "系统信息 · 非原始 SPD")
        timing.row("原始 SPD", "未读取", y: 27, width: 278)
        timing.row("JEDEC / XMP", nil, y: 27, x: 294, width: 287, labelWidth: 102)
        timing.row("CAS 延迟", nil, y: 57, width: 278)
        timing.row("tRCD / tRP", nil, y: 57, x: 294, width: 287, labelWidth: 102)
        timing.row("tRAS", nil, y: 87, width: 278)
        timing.row("电压", nil, y: 87, x: 294, width: 287, labelWidth: 102)
        let note = unified ? "系统返回的是统一内存信息，并非可更换的 DIMM 插槽或 SPD 数据。"
            : "系统报告中的内存设备信息不包含原始 SPD 时序表。"
        timing.note(note, y: 125, height: 44)
    }

    @objc func chooseGPU(_ sender: NSPopUpButton) {
        guard hardware.profile.graphics.indices.contains(sender.indexOfSelectedItem) else { return }
        gpuIndex = sender.indexOfSelectedItem
        showTab(5)
    }

    func graphicsPage() {
        let adapters = hardware.profile.graphics
        let current = adapters.indices.contains(gpuIndex) ? adapters[gpuIndex] : nil
        let onboard = current.map(hardware.isOnboard) ?? false
        let gpuCores = profileLoading && current == nil ? nil : hardware.gpuCoreLabel(current)
        let specOnly = current == nil && gpuCores != nil
        let selector = group("图形设备", y: 0, h: 69, source: "SPDisplaysDataType")
        let labels = adapters.enumerated().map { "GPU \($0.offset + 1) · \($0.element.name)" }
        popup(labels, selected: gpuIndex, frame: NSRect(x: 11, y: 25, width: 569, height: 25),
              in: selector, action: #selector(chooseGPU(_:)), id: "gpu-selector", label: "图形设备")
        let gpu = group(specOnly ? "内建图形处理器（机型规格）" : "图形处理器", y: 76, h: 145,
                        source: specOnly ? hardware.specificationSource : "system_profiler · SPDisplaysDataType")
        gpu.row("名称", specOnly ? hardware.chipLabel : current?.name, y: 24, id: "gpu-name")
        gpu.row("厂商", current?.vendor, y: 51, width: 279)
        gpu.row("GPU 核心", gpuCores, y: 51, x: 292, width: 289, id: "gpu-cores",
                source: current?.cores == nil && gpuCores != nil ? hardware.specificationSource : nil)
        gpu.row("连接", current?.bus, y: 78, width: 279)
        gpu.row("设备 ID", current?.deviceID, y: 78, x: 292, width: 289)
        gpu.row("Metal", current?.metal, y: 105)
        let memory = group("显存和时钟", y: 228, h: 116, source: "SPDisplaysDataType")
        memory.row("内存类型", onboard ? "统一内存" : current.flatMap { $0.shared ? "共享" : ($0.memory == nil ? nil : "独立显存") },
                   y: 24, width: 279)
        memory.row(onboard ? "整机容量" : "显存容量", onboard ? byteSize(hardware.memory) : current?.memory,
                   y: 24, x: 292, width: 289, source: onboard ? "hw.memsize · 非专属显存" : "spdisplays_vram / spdisplays_vram_shared")
        let frequency = memory.row("GPU 频率", "—", y: 51, width: 279, id: "gpu-frequency",
                                   source: "powermetrics · 单个集成 GPU 的活跃频率")
        if onboard && adapters.count == 1 { gpuFrequencyField = frequency }
        memory.row("神经引擎", onboard || specOnly ? hardware.specification?.neuralEngine : nil, y: 51, x: 292, width: 289,
                   source: hardware.specification?.source ?? "SoC 规格")
        memory.note(specOnly ? "系统未报告图形设备，GPU 核心数和神经引擎来自机型规格。" :
                    (onboard ? "神经引擎为 SoC 规格，统一内存容量由整机共享。" : "来源：macOS 图形卡与显示器报告"), y: 82)
        let displays = current?.displays ?? []
        let screen = group("显示器", y: 351, h: max(121, 35 + 28 * CGFloat(displays.count)),
                           source: "SPDisplaysDataType · spdisplays_ndrvs")
        if displays.isEmpty { screen.note(hardware.profileError ?? "系统未报告连接的显示器。", y: 33, height: 46) }
        for (i, name) in displays.enumerated() {
            screen.row("显示器 \(i + 1)", name, y: 25 + 28 * CGFloat(i))
        }
    }
}
