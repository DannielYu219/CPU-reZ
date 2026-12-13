import AppKit

extension AppDelegate {
    func benchmarkPage() {
        func scores(_ title: String, _ y: CGFloat) -> (ScoreBar, NSTextField) {
            let container = group(title, y: y, h: 81, source: "CPU-reZ · \(BenchmarkBackend.name)")
            let bar = ScoreBar(frame: NSRect(x: 14, y: 25, width: 455, height: 46))
            container.addSubview(bar)
            let ratio = Classic.label("—", NSRect(x: 472, y: 25, width: 103, height: 21),
                                      size: 14, color: Classic.accent, weight: .semibold, align: .right)
            container.addSubview(ratio)
            container.addSubview(Classic.label("相对参考", NSRect(x: 473, y: 49, width: 102, height: 18),
                                               size: 11, color: Classic.subdued, align: .right))
            return (bar, ratio)
        }
        (singleBar, singleRatio) = scores("CPU 单线程", 0)
        (multiBar, multiRatio) = scores("CPU 多线程", 88)
        let config = group("基准测试", y: 176, h: 129)
        config.addSubview(Classic.label("线程数", NSRect(x: 11, y: 28, width: 72, height: 18), align: .right))
        let choices = (1...min(1024, hardware.logical)).map(String.init)
        threadPopup = popup(choices, selected: threadCount - 1, frame: NSRect(x: 91, y: 24, width: 90, height: 25),
                            in: config, action: #selector(changeThreads), id: "threads", label: "线程数")
        config.addSubview(Classic.label("\(BenchmarkBackend.name)  ·  多线程 10 秒  /  单线程 10 秒",
                                        NSRect(x: 197, y: 28, width: 376, height: 20), color: Classic.subdued))
        config.addSubview(Classic.label("参考处理器", NSRect(x: 9, y: 59, width: 74, height: 18), align: .right))
        referencePopup = popup(referenceCPUs.map(\.name), selected: referenceIndex,
                               frame: NSRect(x: 91, y: 55, width: 487, height: 25), in: config,
                               action: #selector(changeReference), id: "reference", label: "参考处理器")
        for (item, cpu) in zip(referencePopup?.itemArray ?? [], referenceCPUs) {
            item.toolTip = cpu.note
        }
        func action(_ title: String, _ selector: Selector, _ id: String, _ x: CGFloat) -> NSButton {
            let control = button(title, frame: NSRect(x: x, y: 87, width: 181, height: 27),
                                 target: self, action: selector, id: id)
            config.addSubview(control)
            return control
        }
        runButton = action("开始跑分", #selector(runBench), "run-benchmark", 12)
        stressButton = action("压力测试", #selector(runStress), "run-stress", 205)
        stopButton = action("停止", #selector(stopBench), "stop-benchmark", 398)
        let status = Classic.label(benchmarkStatus, NSRect(x: 9, y: 315, width: 574, height: 19), color: Classic.accent)
        page.addSubview(status)
        benchStatusField = status
        let track = ClassicProgress(frame: NSRect(x: 10, y: 338, width: 572, height: 5))
        progress = track
        page.addSubview(track)
        let scroll = NSScrollView(frame: NSRect(x: 2, y: 351, width: 588, height: 96))
        scroll.borderType = .lineBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let log = NSTextView(frame: NSRect(origin: .zero, size: scroll.contentSize))
        log.isEditable = false
        log.isRichText = false
        log.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        log.backgroundColor = Classic.recess
        log.textContainerInset = NSSize(width: 7, height: 6)
        log.autoresizingMask = [.width]
        log.isVerticallyResizable = true
        log.isHorizontallyResizable = false
        log.textContainer?.widthTracksTextView = true
        log.string = benchmarkText
        scroll.documentView = log
        page.addSubview(scroll)
        logView = log
        page.addSubview(Classic.label("CPU-reZ 社区内核 · WoA 与 Windows X86 参考分数 · 跨平台对比仅供参考",
                                      NSRect(x: 8, y: 453, width: 576, height: 18), size: 11, color: Classic.subdued))
        updateBenchmarkUI()
    }

    func aboutPage() {
        let app = group("CPU-reZ for macOS", y: 0, h: 151)
        let icon = NSImageView(frame: NSRect(x: 18, y: 32, width: 91, height: 91))
        icon.image = NSApp.applicationIconImage
        app.addSubview(icon)
        app.row("版本", version, y: 25, x: 115, width: 463)
        app.row("架构", hardware.architectureLabel, y: 52, x: 115, width: 463)
        app.row("跑分内核", "CPU-reZ · " + BenchmarkBackend.name, y: 79, x: 115, width: 463)
        app.row("许可证", "AGPL-3.0", y: 106, x: 115, width: 463)
        let sources = group("数据来源", y: 157, h: 187)
        sources.row("处理器", "sysctl  /  IODeviceTree", y: 25)
        sources.row("硬件信息", "system_profiler  /  IORegistry", y: 52)
        sources.row("实时统计", helperBundled ? "Mach  /  powermetrics" : "Mach", y: 79)
        sources.row("离线规格", "Apple \(ChipSpecification.catalog.count) 款 · Intel \(IntelSpecification.catalog.count) 款 · \(MacModel.catalog.count) 个机型标识",
                    y: 106, source: hardware.specificationSource)
        sources.row("参考处理器", "WoA \(woaReferenceCount) 项 · Windows X86 \(referenceCPUs.count - woaReferenceCount) 项", y: 133)
        let tools = group("项目与报告", y: 350, h: 122)
        tools.note("DannielYu219 / CPU-reZ   ·   社区 macOS 界面   ·   非 CPUID 官方产品", y: 26)
        for (i, choice) in [("项目源码", #selector(openSource)), ("数据说明", #selector(openHardwareNotes)),
                            ("复制报告", #selector(copyReport)), ("导出报告…", #selector(exportReport))].enumerated() {
            tools.addSubview(button(choice.0, frame: NSRect(x: 11 + 144 * CGFloat(i), y: 61, width: 136, height: 28),
                                    target: self, action: choice.1, id: "about-action-\(i)"))
        }
    }

    @objc func openHardwareNotes() {
        if let url = Bundle.main.url(forResource: "HARDWARE", withExtension: "md", subdirectory: "Source/macOS") {
            NSWorkspace.shared.open(url)
        }
    }
}
