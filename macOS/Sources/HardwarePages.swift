import AppKit

extension AppDelegate {
    @discardableResult
    func group(_ title: String, y: CGFloat, h: CGFloat, x: CGFloat = 0, w: CGFloat = 592,
               source: String? = nil) -> Group {
        let group = Group(title, NSRect(x: x, y: y, width: w, height: h), source: source)
        page.addSubview(group)
        return group
    }

    @discardableResult
    func popup(_ titles: [String], selected: Int, frame: NSRect, in parent: NSView,
               action: Selector, id: String, label: String) -> NSPopUpButton? {
        guard titles.count > 1 else {
            let text = titles.first ?? (profileLoading ? "读取中…" : unavailable)
            let value = Readout(text, frame: frame.insetBy(dx: 0, dy: 2), source: (parent as? Group)?.source)
            value.identifier = NSUserInterfaceItemIdentifier(id)
            value.setAccessibilityIdentifier(id)
            value.setAccessibilityLabel(label)
            parent.addSubview(value)
            return nil
        }
        let popup = ClassicPopup(frame: frame, pullsDown: false)
        // addItems(withTitles:) removes duplicates. Identical GPUs or DIMMs must stay selectable.
        for title in titles {
            popup.menu?.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: ""))
        }
        popup.selectItem(at: titles.indices.contains(selected) ? selected : 0)
        popup.target = self
        popup.action = action
        popup.setAccessibilityIdentifier(id)
        popup.setAccessibilityLabel(label)
        popup.toolTip = popup.titleOfSelectedItem
        parent.addSubview(popup)
        return popup
    }

    private func selectedGroup() -> CoreCluster? {
        if hardware.clusters.count == 1 { return hardware.clusters.first }
        return hardware.clusters.first { $0.cpuIDs.contains(cpuIndex) }
    }

    @objc func chooseCPU(_ sender: NSPopUpButton) {
        guard (0..<hardware.logical).contains(sender.indexOfSelectedItem) else { return }
        cpuIndex = sender.indexOfSelectedItem
        showTab(0)
    }

    @objc func toggleClocks() {
        allFrequencies.toggle()
        showTab(0)
    }

    func cpuPage() {
        let h = hardware, spec = h.specification
        let cpu = group("处理器", y: 0, h: 215, source: "macOS · sysctl")
        let brandSource = h.brand == nil ? "system_profiler · SPHardwareDataType" : "sysctl · machdep.cpu.brand_string"
        cpu.row("名称", h.chipLabel, y: 23, width: 453, id: "cpu-name",
                source: spec?.configuration == nil ? brandSource : brandSource + " · " + h.model)
        cpu.row("制造商", h.vendor, y: 50, width: 221, source: "处理器品牌字符串")
        cpu.row("架构", h.architectureLabel, y: 50, x: 235, width: 228, labelWidth: 66,
                source: "hw.machine / hw.optional.arm64 / sysctl.proc_translated")
        cpu.row("制程", spec?.process ?? h.intel?.process, y: 77, width: 221, source: h.specificationSource ?? "无对应型号的已核实规格")
        cpu.row("CPU 家族", h.familyLabel, y: 77, x: 235, width: 228, labelWidth: 76,
                source: h.isARM ? "hw.cpufamily" : "machdep.cpu.family")
        cpu.row("设备标识", h.model, y: 104, width: 221, source: "hw.model / machine_model")
        if h.isARM {
            cpu.row("芯片平台", h.platform.platform, y: 104, x: 235, width: 228, labelWidth: 76,
                    source: "IOPlatformExpertDevice · platform-name")
        } else {
            let model = h.cpuModel.map(String.init) ?? unavailable
            let stepping = h.stepping.map(String.init) ?? unavailable
            cpu.row("型号 / 步进", "\(model) / \(stepping)", y: 104, x: 235, width: 228, labelWidth: 76,
                    source: "machdep.cpu.model / machdep.cpu.stepping")
        }
        cpu.addSubview(ChipBadge(h, frame: NSRect(x: 474, y: 21, width: 106, height: 106)))
        if let intel = h.intel {
            cpu.row("代号", intel.codeName, y: 131, width: 280, source: intel.source)
            cpu.row("基频规格", intel.base, y: 131, x: 295, width: 285, source: intel.source)
        } else {
            cpu.row("核心布局", h.topology, y: 131, source: h.fallbackLayout == nil ? "hw.perflevel* / hw.physicalcpu" : h.specificationSource)
        }
        let instructions = h.features.joined(separator: ", ")
        let flags = cpu.row("指令集", instructions.isEmpty ? nil : instructions, y: 158, id: "features",
                            source: h.isARM ? "hw.optional.*" : "machdep.cpu.features / leaf7_features / extfeatures", align: .left)
        flags.usesSingleLineMode = false
        flags.cell?.wraps = true
        flags.lineBreakMode = .byWordWrapping
        flags.font = Classic.font(11)
        flags.frame.size.height = 47

        let clocks = group("时钟 · CPU \(cpuIndex)", y: 221, h: 175, w: 283, source: "sysctl")
        if h.isARM {
            frequencyFields[cpuIndex] = clocks.row("核心频率", "—", y: 24, id: "cpu-frequency-\(cpuIndex)",
                                                   source: "powermetrics · 约 1 秒采样窗口")
        } else {
            clocks.row("最高睿频", h.intel?.turbo, y: 24, source: h.intel?.source ?? "无对应睿频规格")
        }
        clocks.row("标称频率", h.nominal, y: 51, source: "hw.cpufrequency / SPHardwareDataType")
        clocks.row("总线频率", h.bus, y: 78, source: "hw.busfrequency · 不使用系统计时基准")
        if h.isARM {
            let start = button("启用采样", frame: NSRect(x: 9, y: 108, width: 126, height: 26),
                               target: self, action: #selector(samplePowerMetrics), id: "sample-frequencies")
            start.toolTip = helperBundled ? "打开核心选择菜单也会启动采样；此按钮可重试采样" : powerMetricsStatus
            clocks.addSubview(start)
            frequencyButton = start
            clocks.addSubview(button(allFrequencies ? "收起逐核" : "逐核频率", frame: NSRect(x: 137, y: 108, width: 135, height: 26),
                                     target: self, action: #selector(toggleClocks), id: "all-frequencies"))
        } else {
            liveFields["cpu"] = clocks.row("CPU 负载", "—", y: 107, source: "Mach · HOST_CPU_LOAD_INFO")
        }
        let status = Classic.label(powerMetricsStatus, NSRect(x: 9, y: 143, width: 265, height: 19),
                                   size: 11, color: Classic.subdued, align: .center)
        clocks.addSubview(status)
        frequencyStatusField = status
        let c = selectedGroup()
        let cache = group("缓存", y: 221, h: 175, x: 291, w: 301, source: c?.prefix ?? "分组映射未提供")
        let entries: [(String, KeyPath<CoreCluster, UInt64?>)] = [("L1 数据", \.l1d), ("L1 指令", \.l1i), ("L2", \.l2)]
        for (i, entry) in entries.enumerated() {
            let values = h.clusters.compactMap { $0[keyPath: entry.1] }.map(byteSize)
            let value = c == nil ? (values.isEmpty ? nil : values.joined(separator: " / ")) : c?[keyPath: entry.1].map(byteSize)
            cache.row(entry.0, value, y: 24 + 27 * CGFloat(i), labelWidth: 73,
                      source: c?.prefix ?? "按 hw.perflevel 顺序，未映射至单核")
        }
        cache.row("L3", h.l3.map(byteSize), y: 105, labelWidth: 73, source: "hw.l3cachesize · 未返回不代表没有 L3")
        cache.row("缓存行", h.lineBytes.map(byteSize), y: 132, labelWidth: 73, source: "hw.cachelinesize")
        let selection = group("选择", y: 402, h: 70, source: "hw.physicalcpu / hw.logicalcpu")
        let labels = (0..<h.logical).map { id -> String in
            let name = h.clusters.first { $0.cpuIDs.contains(id) }?.name
            return "CPU \(id)" + (name.map { " · " + $0 } ?? "")
        }
        cpuSelectorPopup = popup(labels, selected: cpuIndex, frame: NSRect(x: 12, y: 25, width: 250, height: 25),
                                  in: selection, action: #selector(chooseCPU(_:)), id: "cpu-selector", label: "逻辑处理器")
        cpuSelectorPopup?.menu?.delegate = self
        updateCPUSelectorFrequencies(frequencies.snapshot()?.coreFrequenciesMHz)
        selection.row("核心", h.coreCount, y: 27, x: 267, width: 132, labelWidth: 42)
        selection.row("线程", String(h.logical), y: 27, x: 408, width: 172, labelWidth: 62)
        if allFrequencies && h.isARM {
            let detail = group("逐核频率 · MHz", y: 480, h: 37 + CGFloat((h.logical + 3) / 4) * 26,
                               source: "powermetrics · CPU ID")
            for id in 0..<h.logical {
                let field = detail.row("CPU \(id)", "—", y: 24 + CGFloat(id / 4) * 26,
                                       x: 7 + 145 * CGFloat(id % 4), width: 140, labelWidth: 61, id: "detail-\(id)")
                liveFields["clock-\(id)"] = field
            }
        }
    }

    func updateCPUSelectorFrequencies(_ readings: [Int: Int]?) {
        guard let popup = cpuSelectorPopup, let menu = popup.menu else { return }
        for id in 0..<min(hardware.logical, menu.numberOfItems) {
            menu.item(at: id)?.title = coreSelectorTitle(id, clusters: hardware.clusters,
                                                          frequencyMHz: readings?[id])
        }
        if popup.indexOfSelectedItem >= 0, let title = popup.item(at: popup.indexOfSelectedItem)?.title {
            popup.title = title
        }
        popup.needsDisplay = true
    }

    @objc private func chooseCacheView(_ sender: NSSegmentedControl) {
        cacheDiagram = sender.selectedSegment == 1
        showTab(1)
        page.scroll(.zero)
    }

    func cachePage() {
        let mode = NSSegmentedControl(labels: ["缓存列表", "核心分组图"], trackingMode: .selectOne,
                                      target: self, action: #selector(chooseCacheView(_:)))
        mode.selectedSegment = cacheDiagram ? 1 : 0
        mode.frame = NSRect(x: 0, y: 0, width: 188, height: 26)
        mode.setAccessibilityIdentifier("cache-mode")
        mode.setAccessibilityLabel("缓存视图")
        page.addSubview(mode)
        page.addSubview(Classic.label(hardware.chipLabel, NSRect(x: 195, y: 4, width: 388, height: 19),
                                      color: Classic.accent, weight: .medium, align: .right))
        var y: CGFloat = 31
        let height: CGFloat = hardware.clusters.count < 3 ? 138 : 108
        for c in hardware.clusters {
            if cacheDiagram {
                y += cacheGroupDiagram(c, y: y) + 6
                continue
            }
            let group = group(c.summary, y: y, h: height, source: "sysctl · \(c.prefix)")
            group.row("L1 数据", c.l1d.map(byteSize), y: 23, width: 275, source: c.prefix + "l1dcachesize")
            group.row("L1 指令", c.l1i.map(byteSize), y: 23, x: 295, width: 286, source: c.prefix + "l1icachesize")
            group.row("L2", c.l2.map(byteSize), y: 50, width: 275, source: c.prefix + "l2cachesize")
            group.row("每 L2 核数", c.l2Sharing.map(String.init), y: 50, x: 295, width: 286,
                      source: c.prefix + "cpusperl2 · 本组报告值")
            let ids = c.cpuIDs.map(String.init).joined(separator: ", ")
            group.row("CPU ID", ids.isEmpty ? nil : ids, y: 77, source: "IODeviceTree · logical-cpu-id / cluster-type")
            if height > 120 { group.note("来源：sysctl · \(c.prefix)  /  IODeviceTree", y: 108) }
            y += height + 6
        }
        let common = group("全局缓存信息", y: y, h: 98, source: "sysctl")
        common.row("L3", hardware.l3.map(byteSize), y: 23, width: 275, source: "hw.l3cachesize")
        common.row("缓存行", hardware.lineBytes.map(byteSize), y: 23, x: 295, width: 286, source: "hw.cachelinesize")
        common.note("L2 为各性能组的系统报告值，共享缓存可能重复出现。未报告容量并不代表该级缓存不存在。", y: 56, height: 36)
    }

    private func cacheGroupDiagram(_ c: CoreCluster, y: CGFloat) -> CGFloat {
        let mapped = !c.cpuIDs.isEmpty && c.cpuIDs.count == c.cores
        let layout = hardware.fallbackLayout
        let names = layout?.diagramLabels ?? c.diagramLabels
        let columns = min(8, names.count)
        let height = 59 + 26 * CGFloat((names.count + columns - 1) / columns)
        let box = group(layout == nil ? c.summary : hardware.topology, y: y, h: height, source: "sysctl · \(c.prefix) / IODeviceTree")
        let width = 576 / CGFloat(columns)
        let tileSource = layout != nil ? hardware.specificationSource :
            (mapped ? "IODeviceTree · logical-cpu-id" : "组内序号，系统未提供逻辑 CPU 编号映射")
        for (index, name) in names.enumerated() {
            let frame = NSRect(x: 10 + CGFloat(index % columns) * width, y: 22 + 26 * CGFloat(index / columns),
                               width: width - 4, height: 21)
            let tile = Readout(name, frame: frame, source: tileSource)
            tile.setAccessibilityLabel(c.name + " · " + name)
            box.addSubview(tile)
        }
        for (i, item) in [("L1D", c.l1d), ("L1I", c.l1i), ("L2", c.l2)].enumerated() {
            box.row(item.0, item.1.map(byteSize), y: height - 30, x: 10 + 192 * CGFloat(i), width: 188, labelWidth: 43)
        }
        return height
    }

    func boardPage() {
        let h = hardware
        let board = group("主板", y: 0, h: 190, source: "IORegistry · IOPlatformExpertDevice")
        board.row("制造商", h.platform.manufacturer, y: 24, source: "manufacturer")
        board.row("设备名称", h.profile.modelName, y: 51, source: "SPHardwareDataType · machine_name")
        board.row("型号标识", h.model, y: 78, source: "hw.model / machine_model")
        board.row("整机资料", h.modelInfo?.name, y: 105, source: h.modelInfo?.source ?? "无匹配的机型资料")
        board.row("主板 ID", h.platform.board, y: 132, width: 305, source: "board-id")
        board.row("设计标识", h.platform.target, y: 132, x: 320, width: 261, source: "target-type")
        board.note("来源：IORegistry、系统信息及 Apple 机型识别资料", y: 164)
        let firmware = group("固件", y: 196, h: 89, source: "SPHardwareDataType")
        firmware.row("固件版本", h.profile.firmware, y: 24, source: "boot_rom_version / system_firmware_version")
        firmware.row("启动加载器", h.profile.loader, y: 51, source: "os_loader_version")
        let os = group("系统", y: 291, h: 181, source: "sysctl / ProcessInfo")
        os.row("macOS", ProcessInfo.processInfo.operatingSystemVersionString, y: 24)
        os.row("Darwin", h.kernel, y: 51, width: 277, source: "kern.osrelease")
        os.row("构建版本", h.build, y: 51, x: 294, width: 287, source: "kern.osversion")
        os.row("架构", h.architectureLabel, y: 78, width: 277, source: "hw.machine / sysctl.proc_translated")
        os.row("封装数", h.packages.map(String.init), y: 78, x: 294, width: 287, source: "hw.packages")
        os.row("处理器", h.chipLabel, y: 105)
        os.row("物理内存", byteSize(h.memory), y: 132, source: "hw.memsize / ProcessInfo")
    }
}
