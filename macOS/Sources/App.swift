import AppKit
import UniformTypeIdentifiers
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    var window: NSWindow!
    var root: Canvas!
    var pageScroll: NSScrollView!
    var page: FlippedView!
    var hardware = Hardware.collect()
    var timer: Timer?
    let sampler = LiveSampler()
    var reading = LiveReading()
    var tabButtons: [NSButton] = []
    let tabs = ["CPU", "Caches", "Mainboard", "Memory", "SPD", "Graphics", "Bench", "About"]
    var selectedTab = 0
    var liveFields: [String: NSTextField] = [:]
    var footer: NSTextField!
    var runner: BenchmarkRunner?
    var referenceIndex = defaultReference
    var threadCount = 1
    var single: BenchScore?
    var multi: BenchScore?
    var liveSingle: Double?
    var liveMulti: Double?
    var liveSampleCounts: [String: Int] = [:]
    var phaseOrder: [String] = []
    var benchmarkText = "尚未运行测试。"
    var benchmarkStatus = "就绪 · " + BenchmarkBackend.name
    var benchStatusField: NSTextField?
    var singleBar: ScoreBar?
    var multiBar: ScoreBar?
    var singleRatio: NSTextField?
    var multiRatio: NSTextField?
    var threadPopup: NSPopUpButton?
    var referencePopup: NSPopUpButton?
    var runButton: NSButton?
    var stressButton: NSButton?
    var stopButton: NSButton?
    var progress: ClassicProgress?
    var logView: NSTextView?
    var startedAt: Date?
    var benchmarkProgress = 0.0
    var sleepActivity: NSObjectProtocol?
    var isStress = false
    var profileLoading = false
    var testOutputPath: String?
    var frequencies = FrequencyCache()
    var powerMetricsStatus = "管理员助手尚未启用"
    var powerMetricsLoading = false
    var powerMetricsStreaming = false
    var frequencyFields: [Int: NSTextField] = [:]
    var cpuSelectorPopup: NSPopUpButton?
    var cpuIndex = 0
    var moduleIndex = 0
    var gpuIndex = 0
    var allFrequencies = false
    var cacheDiagram = false
    var afterProfile: (() -> Void)?
    var helperBundled: Bool {
        Bundle.main.object(forInfoDictionaryKey: "CPUReZFrequencyHelper") as? Bool == true && hardware.isARM
    }
    var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Dev"
    }
    var gpuFrequencyField: NSTextField?
    var frequencyStatusField: NSTextField?
    var frequencyButton: NSButton?

    var benchURL: URL? { Bundle.main.url(forResource: "rez_bench", withExtension: nil) }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        threadCount = min(hardware.logical, 1024)
        configureMenu()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 636, height: 572),
                          styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "CPU-reZ"
        window.titleVisibility = .visible
        window.isOpaque = true; window.backgroundColor = .windowBackgroundColor
        window.delegate = self; window.center()
        root = Canvas(frame: NSRect(x: 0, y: 0, width: 636, height: 572))
        window.contentView = root
        let sizes: [CGFloat] = [59, 76, 99, 81, 56, 90, 72, 69]
        var x: CGFloat = 10
        for (i, title) in tabs.enumerated() {
            let tab = ClassicTab(title: title, target: self, action: #selector(selectTab(_:)))
            tab.frame = NSRect(x: x, y: 7, width: sizes[i], height: 31)
            tab.tag = i
            tab.setButtonType(.toggle)
            tab.setAccessibilityIdentifier("tab-\(i)")
            tab.setAccessibilityLabel(title)
            root.addSubview(tab)
            tabButtons.append(tab)
            x += sizes[i] + 2
        }
        root.addSubview(Classic.label("CPU-reZ", NSRect(x: 14, y: 537, width: 96, height: 25),
                                      size: 18, color: Classic.subdued, weight: .heavy))
        root.addSubview(Classic.label("v\(version)", NSRect(x: 106, y: 542, width: 60, height: 18),
                                      size: 11, color: Classic.subdued))
        footer = Classic.label("", NSRect(x: 160, y: 541, width: 212, height: 20),
                               size: 11, color: Classic.subdued, align: .center)
        root.addSubview(footer)
        let tools = button("工具 ▾", frame: NSRect(x: 376, y: 536, width: 76, height: 27),
                           target: self, action: #selector(showTools(_:)), id: "tools")
        root.addSubview(tools)
        root.addSubview(button("保存报告…", frame: NSRect(x: 454, y: 536, width: 100, height: 27),
                               target: self, action: #selector(exportReport), id: "export-report"))
        root.addSubview(button("关闭", frame: NSRect(x: 556, y: 536, width: 70, height: 27),
                               target: self, action: #selector(closeWindow), id: "close"))
        let args = CommandLine.arguments
        if args.contains("--dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if args.contains("--light") { NSApp.appearance = NSAppearance(named: .aqua) }
        if !helperBundled { powerMetricsStatus = hardware.isARM ? "此构建未包含频率助手" : "频率为系统标称值或厂商规格" }
        if let i = args.firstIndex(of: "--self-test"), args.indices.contains(i + 1) {
            testOutputPath = args[i + 1]
            afterProfile = { [weak self] in self?.showTab(6); self?.startBenchmark(stress: false) }
        } else if let i = args.firstIndex(of: "--snapshots"), args.indices.contains(i + 1) {
            afterProfile = { [weak self] in self?.saveSnapshots(args[i + 1]) { NSApp.terminate(nil) } }
        } else if helperBundled && (args.contains("--diagnose-frequencies") ||
                    SMAppService.daemon(plistName: PowerMetricsSampler.daemonPlist).status == .enabled) {
            startPowerMetricsStream()
        }
        reading = sampler.sample()
        showTab(0)
        window.makeKeyAndOrderFront(nil)
        if afterProfile == nil { NSApp.activate(ignoringOtherApps: true) }
        timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.reading = self.sampler.sample()
            self.updateLive()
            self.updateFrequencyUI()
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
        refresh()
    }
    func configureMenu() {
        let menu = NSMenu(); let appItem = NSMenuItem(); let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 CPU-reZ", action: #selector(about), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 CPU-reZ", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu; menu.addItem(appItem)
        let edit = NSMenuItem(); let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.submenu = editMenu; menu.addItem(edit)
        let view = NSMenuItem(), pages = NSMenu(title: "显示")
        for (i, name) in tabs.enumerated() {
            let item = pages.addItem(withTitle: name, action: #selector(selectTab(_:)), keyEquivalent: String(i + 1))
            item.target = self
            item.tag = i
        }
        pages.addItem(.separator())
        pages.addItem(withTitle: "刷新硬件信息", action: #selector(refresh), keyEquivalent: "r").target = self
        view.submenu = pages
        menu.addItem(view)
        NSApp.mainMenu = menu
    }
    @objc func about() { showTab(7) }
    func menuWillOpen(_ menu: NSMenu) {
        guard let cpuMenu = cpuSelectorPopup?.menu, cpuMenu === menu else { return }
        startPowerMetricsStream()
    }
    @objc func selectTab(_ sender: AnyObject) {
        if let b = sender as? NSButton { showTab(b.tag) }
        if let item = sender as? NSMenuItem { showTab(item.tag) }
    }
    func showTab(_ index: Int) {
        guard tabs.indices.contains(index) else { return }
        let offset = selectedTab == index ? pageScroll?.contentView.bounds.origin.y ?? 0 : 0
        selectedTab = index
        for b in tabButtons { b.state = b.tag == index ? .on : .off; b.needsDisplay = true }
        pageScroll?.removeFromSuperview()
        liveFields.removeAll()
        frequencyFields.removeAll(); cpuSelectorPopup = nil
        gpuFrequencyField = nil; frequencyStatusField = nil; frequencyButton = nil
        singleBar = nil; multiBar = nil; singleRatio = nil; multiRatio = nil
        threadPopup = nil; referencePopup = nil; runButton = nil; stressButton = nil; stopButton = nil
        logView = nil; progress?.stopAnimation(nil); progress = nil; benchStatusField = nil
        pageScroll = NSScrollView(frame: NSRect(x: 19, y: 45, width: 606, height: 474))
        pageScroll.borderType = .noBorder; pageScroll.hasVerticalScroller = true
        pageScroll.drawsBackground = false; pageScroll.autohidesScrollers = true
        page = FlippedView(frame: NSRect(x: 0, y: 0, width: 592, height: 474))
        pageScroll.documentView = page
        root.addSubview(pageScroll)
        switch index {
        case 0: cpuPage()
        case 1: cachePage()
        case 2: boardPage()
        case 3: memoryPage()
        case 4: spdPage()
        case 5: graphicsPage()
        case 6: benchmarkPage()
        default: aboutPage()
        }
        let height = page.subviews.map { $0.frame.maxY }.max() ?? 0
        page.setFrameSize(NSSize(width: 592, height: max(474, height)))
        pageScroll.hasVerticalScroller = height > 474
        page.scroll(NSPoint(x: 0, y: min(offset, max(0, height - 474))))
        updateFrequencyUI()
        updateLive()
    }
    @objc func closeWindow() { window.performClose(nil) }
    @objc func showTools(_ sender: NSButton) {
        let menu = NSMenu()
        for (title, action) in [("刷新硬件信息", #selector(refresh)), ("复制报告", #selector(copyReport)),
                                ("导出报告…", #selector(exportReport)), ("打开项目源码", #selector(openSource))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self; menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: sender.frame.minX, y: sender.frame.minY), in: root)
    }
    @objc func openSource() {
        if let local = Bundle.main.url(forResource: "Source", withExtension: nil) { NSWorkspace.shared.open(local) }
    }
    @objc func refresh() {
        guard !profileLoading else { return }
        profileLoading = true
        updateLive()
        DispatchQueue.global(qos: .utility).async {
            var next = Hardware.collect()
            next.loadProfile()
            let snapshot = next
            DispatchQueue.main.async {
                self.hardware = snapshot
                self.profileLoading = false
                self.gpuIndex = min(self.gpuIndex, max(0, snapshot.profile.graphics.count - 1))
                self.moduleIndex = min(self.moduleIndex, max(0, snapshot.profile.modules.count - 1))
                self.cpuIndex = min(self.cpuIndex, snapshot.logical - 1)
                if self.runner == nil { self.threadCount = min(self.threadCount, snapshot.logical) }
                if self.selectedTab != 6 || self.runner == nil { self.showTab(self.selectedTab) }
                let callback = self.afterProfile
                self.afterProfile = nil
                callback?()
            }
        }
    }
    @objc func samplePowerMetrics() {
        startPowerMetricsStream()
    }
    func startPowerMetricsStream() {
        guard helperBundled && !powerMetricsLoading && !powerMetricsStreaming else { return }
        powerMetricsLoading = true; powerMetricsStatus = "正在检查系统管理员助手…"; updateFrequencyUI()
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try PowerMetricsSampler.registerHelper() }
            DispatchQueue.main.async {
                switch result {
                case .success(false):
                    self.powerMetricsLoading = false
                    self.powerMetricsStatus = "请在系统设置 > 通用 > 登录项中允许 CPU-reZ 管理员助手"
                case .success(true):
                    self.powerMetricsStreaming = true
                    self.powerMetricsStatus = "正在连接实时频率数据…"
                    DispatchQueue.global(qos: .userInitiated).async { self.consumePowerMetricsStream() }
                case .failure(let error):
                    self.powerMetricsLoading = false
                    self.powerMetricsStatus = error.localizedDescription
                }
                self.updateFrequencyUI()
            }
        }
    }
    func consumePowerMetricsStream() {
        do {
            try PowerMetricsSampler.stream { reading in
                DispatchQueue.main.async {
                    self.frequencies.insert(reading)
                    self.powerMetricsStatus = "实时读取 · 每秒更新"
                    if self.powerMetricsLoading {
                        self.powerMetricsLoading = false
                        self.updateFrequencyUI()
                    }
                }
            }
        } catch {
            DispatchQueue.main.async {
                self.frequencies = FrequencyCache()
                self.powerMetricsLoading = false
                self.powerMetricsStreaming = false
                self.powerMetricsStatus = error.localizedDescription + " · 可重试"
                self.updateFrequencyUI()
            }
        }
    }
    func updateFrequencyUI() {
        let powerMetrics = frequencies.snapshot()
        if powerMetricsStreaming && !powerMetricsLoading && powerMetrics == nil {
            powerMetricsStatus = "采样已中断"
        }
        for (index, field) in frequencyFields {
            field.stringValue = powerMetrics?.coreFrequenciesMHz[index].map { "\($0) MHz" } ?? "—"
        }
        updateCPUSelectorFrequencies(powerMetrics?.coreFrequenciesMHz)
        if allFrequencies && selectedTab == 0 {
            for id in 0..<hardware.logical {
                liveFields["clock-\(id)"]?.stringValue = powerMetrics?.coreFrequenciesMHz[id].map { "\($0) MHz" } ?? "—"
            }
        }
        gpuFrequencyField?.stringValue = powerMetrics?.gpuFrequencyMHz.map { "\($0) MHz" } ?? "—"
        frequencyStatusField?.stringValue = powerMetricsStatus
        frequencyStatusField?.toolTip = powerMetricsStatus
        frequencyButton?.title = powerMetricsLoading ? "连接中…" : (powerMetricsStreaming ? "采样中" : "启用采样")
        frequencyButton?.isEnabled = helperBundled && !powerMetricsLoading && !powerMetricsStreaming
    }
    func updateLive() {
        let cpu = reading.cpu.map { String(format: "%.1f%%", $0) } ?? "—"
        footer?.stringValue = profileLoading ? "正在读取硬件…" :
            (hardware.profileError != nil ? "系统报告读取失败" : "\(hardware.architectureLabel)  ·  CPU \(cpu)")
        footer?.toolTip = hardware.profileError ?? hardware.chip
        liveFields["cpu"]?.stringValue = cpu
        let memory = ["active": reading.active, "wired": reading.wired, "compressed": reading.compressed,
                      "inactive": reading.inactive, "free": reading.free]
        for (key, value) in memory { liveFields[key]?.stringValue = value.map(byteSize) ?? "—" }
        if runner != nil, let start = startedAt {
            benchStatusField?.stringValue = benchmarkStatus + String(format: "  ·  %.0f 秒", Date().timeIntervalSince(start))
        }
    }
    @objc func changeReference() { guard let i = referencePopup?.indexOfSelectedItem, referenceCPUs.indices.contains(i) else { return }
        referenceIndex = i
        updateBenchmarkUI()
     }
    @objc func changeThreads() { threadCount = Int(threadPopup?.titleOfSelectedItem ?? "1") ?? 1 }
    func updateBenchmarkUI() {
        let r = referenceCPUs[referenceIndex]
        referencePopup?.toolTip = r.note
        let singleValue = single?.headline ?? liveSingle
        let multiValue = multi?.headline ?? liveMulti
        singleBar?.measured = singleValue; singleBar?.reference = r.single
        multiBar?.measured = multiValue; multiBar?.reference = r.multi
        singleRatio?.stringValue = singleValue.map { String(format: "%.1f%%", $0 / r.single * 100) } ?? "—"
        multiRatio?.stringValue = multiValue.map { String(format: "%.1f%%", $0 / r.multi * 100) } ?? "—"
        runButton?.isEnabled = runner == nil; stressButton?.isEnabled = runner == nil
        stopButton?.isEnabled = runner != nil; threadPopup?.isEnabled = runner == nil; referencePopup?.isEnabled = runner == nil
        benchStatusField?.stringValue = benchmarkStatus
        progress?.isIndeterminate = isStress
        progress?.doubleValue = benchmarkProgress
        if runner != nil { progress?.startAnimation(nil) } else { progress?.stopAnimation(nil) }
        if let log = logView, log.string != benchmarkText {
            log.string = benchmarkText; log.scrollToEndOfDocument(nil)
        }
    }
    @objc func runBench() { startBenchmark(stress: false) }
    @objc func runStress() { startBenchmark(stress: true) }
    @objc func stopBench() { runner?.cancel(); benchmarkStatus = "正在停止…"; updateBenchmarkUI() }
    func startBenchmark(stress: Bool) {
        guard runner == nil else { return }
        guard let benchURL else {
            let status = "跑分程序缺失，请重新构建。"
            finishBenchmark(status, error: BenchError.failed(status))
            return
        }
        let job = BenchmarkRunner(executable: benchURL); runner = job
        let count = threadCount; let ref = referenceIndex
        isStress = stress; startedAt = Date(); benchmarkProgress = 0
        sleepActivity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "CPU-reZ CPU benchmark")
        benchmarkText = "\(hardware.chipLabel) · \(BenchmarkBackend.name) · 参考：\(referenceCPUs[ref].name)\n"
        benchmarkText += stress ? "持续压力测试 · 每轮 4 秒 · 不计入跑分成绩\n" : "多线程 10 秒 → 单线程 10 秒 · 总计约 20 秒\n"
        liveSingle = nil; liveMulti = nil; liveSampleCounts = [:]; phaseOrder = []
        if !stress { single = nil; multi = nil }
        benchmarkStatus = stress ? "压力测试进行中 · \(count) 线程 · 点击停止结束" : "多线程测试中 · \(count) 线程"
        updateBenchmarkUI()
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                if stress {
                    try job.stress(threads: count, reference: ref) { event in
                        DispatchQueue.main.async {
                            guard self.runner === job, !job.isCancelled else { return }
                            if event.kind == "stress" {
                                self.benchmarkText += "压力轮次 \(event.cycle) 已完成（4 秒）\n"
                                if self.benchmarkText.count > 24_000 { self.benchmarkText = String(self.benchmarkText.suffix(16_000)) }
                            }
                            self.benchmarkStatus = event.kind == "warmup" ? "压力测试预热中" :
                                "压力测试 · \(count) 线程 · 第 \(max(1, event.cycle)) 轮 · 点击停止结束"
                            self.updateBenchmarkUI()
                        }
                    }
                }
                let result = try job.benchmark(threads: count, reference: ref) { event in
                    self.receiveBenchmarkEvent(event, job: job)
                }
                DispatchQueue.main.async {
                    guard self.runner === job else { return }
                    self.single = result.single; self.multi = result.multi
                    self.benchmarkText += "\n[多线程 · \(count)T]\n" + result.multi.displayText
                    self.benchmarkText += "\n[单线程]\n" + result.single.displayText
                    self.finishBenchmark("测试完成 · 1T / \(count)T · 比值 \(String(format: "%.2f", result.multi.headline / result.single.headline))", error: nil)
                }
            } catch {
                DispatchQueue.main.async { self.finishBenchmark(error.localizedDescription, error: error) }
            }
        }
    }
    func receiveBenchmarkEvent(_ event: BenchEvent, job: BenchmarkRunner) {
        DispatchQueue.main.async {
            guard self.runner === job, !job.isCancelled, ["multi", "single"].contains(event.test) else { return }
            let multi = event.test == "multi"
            let mode = multi ? "多线程" : "单线程"
            if event.kind == "phase" {
                self.phaseOrder.append(event.test)
                if multi { self.liveMulti = nil } else { self.liveSingle = nil }
            }
            if let score = event.score, score > 0 {
                if multi { self.liveMulti = score } else { self.liveSingle = score }
                if event.kind == "progress" { self.liveSampleCounts[event.test, default: 0] += 1 }
            }
            let fraction = min(1, Double(event.elapsedMS) / Double(max(1, event.durationMS)))
            self.benchmarkProgress = (multi ? 0 : 50) + fraction * 50
            self.benchmarkStatus = "\(mode) · \(event.threads) 线程 · \(min(10, event.elapsedMS / 1000))/10 秒"
            self.updateBenchmarkUI()
            if self.testOutputPath != nil, event.kind == "progress", self.liveSampleCounts[event.test] == 50 {
                self.saveLiveSnapshot(event.test)
            }
        }
    }
    func saveLiveSnapshot(_ test: String) {
        guard let path = testOutputPath else { return }
        let dir = URL(fileURLWithPath: path).deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        root.displayIfNeeded()
        if let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds) {
            root.cacheDisplay(in: root.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("live-" + test + ".png"))
        }
    }
    func finishBenchmark(_ status: String, error: Error?) {
        runner = nil; benchmarkStatus = status
        liveSingle = nil; liveMulti = nil
        if error != nil && !isStress { single = nil; multi = nil }
        if error == nil { benchmarkProgress = 100 }
        if let activity = sleepActivity { ProcessInfo.processInfo.endActivity(activity); sleepActivity = nil }
        if let error { benchmarkText += "\n" + error.localizedDescription + "\n" }
        updateBenchmarkUI()
        if let path = testOutputPath {
            var result: [String: Any] = ["hardware": hardware.chip, "threads": threadCount, "status": status,
                "single": single?.headline ?? 0, "multi": multi?.headline ?? 0, "success": error == nil,
                "singleOutput": single?.output ?? "", "multiOutput": multi?.output ?? "",
                "elapsedSeconds": startedAt.map { Date().timeIntervalSince($0) } ?? 0,
                "phaseOrder": phaseOrder, "liveSamples": liveSampleCounts]
            if let error { result["error"] = error.localizedDescription }
            try? FileManager.default.createDirectory(at: URL(fileURLWithPath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]) { try? data.write(to: URL(fileURLWithPath: path)) }
            saveSnapshots(URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("screenshots").path) { NSApp.terminate(nil) }
        }
    }
    var report: String {
        [hardware.report, "\n[频率采样]", frequencyReport, "\n[跑分]", benchmarkStatus, benchmarkText,
         "当前参考: \(referenceCPUs[referenceIndex].name) · \(referenceCPUs[referenceIndex].note)",
         "[原始测量记录]", multi?.output ?? "", single?.output ?? "",
         "CPU-reZ \(BenchmarkBackend.name) · 社区重写内核，非 CPUID 官方成绩。"].joined(separator: "\n")
    }
    var frequencyReport: String {
        guard let powerMetrics = frequencies.snapshot() else { return powerMetricsStreaming ? "暂无有效采样" : powerMetricsStatus }
        let date = ISO8601DateFormatter().string(from: powerMetrics.sampledAt)
        let cores = powerMetrics.coreFrequenciesMHz.keys.sorted().map { "CPU \($0): \(powerMetrics.coreFrequenciesMHz[$0]!) MHz" }.joined(separator: ", ")
        let gpu = powerMetrics.gpuFrequencyMHz.map { "\($0) MHz" } ?? "未返回"
        return "最新采样时间: \(date)\n核心频率: \(cores.isEmpty ? "未返回" : cores)\nGPU 频率: \(gpu)\n频率是约 1 秒采样窗口内的动态读数。"
    }
    @objc func copyReport() { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(report, forType: .string); footer.stringValue = "已复制硬件与跑分报告" }
    @objc func exportReport() {
        let panel = NSSavePanel(); panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "CPU-reZ-report.txt"
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do { try self.report.write(to: url, atomically: true, encoding: .utf8); self.footer.stringValue = "报告已导出" }
            catch { let alert = NSAlert(error: error); alert.beginSheetModal(for: self.window) }
        }
    }
    func saveSnapshots(_ directory: String, completion: @escaping () -> Void = {}) {
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let old = selectedTab, oldDiagram = cacheDiagram
        let captures = tabs.indices.map { ($0, "tab-\($0)", false) } + [(1, "cache-diagram", true)]
        func capture(_ index: Int) {
            guard index < captures.count else { cacheDiagram = oldDiagram; showTab(old); completion(); return }
            let (tab, name, diagram) = captures[index]
            cacheDiagram = diagram
            showTab(tab)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                self.root.layoutSubtreeIfNeeded(); self.root.displayIfNeeded()
                if let rep = self.root.bitmapImageRepForCachingDisplay(in: self.root.bounds) {
                    self.root.cacheDisplay(in: self.root.bounds, to: rep)
                    if let data = rep.representation(using: .png, properties: [:]) {
                        try? data.write(to: URL(fileURLWithPath: directory).appendingPathComponent(name + ".png"))
                    }
                }
                capture(index + 1)
            }
        }
        capture(0)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) {
        runner?.cancel(); timer?.invalidate()
        if let activity = sleepActivity { ProcessInfo.processInfo.endActivity(activity) }
    }
}
