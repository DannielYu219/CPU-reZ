import Foundation
import Darwin

func systemString(_ name: String) -> String? {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0, size < 1_048_576 else { return nil }
    var bytes = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
    let value = String(decoding: bytes.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    return value.isEmpty ? nil : value
}

func systemInt(_ name: String) -> UInt64? {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0 else { return nil }
    if size == 4 {
        var value: UInt32 = 0
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return UInt64(value)
    }
    if size == 8 {
        var value: UInt64 = 0
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }
    return nil
}

func byteSize(_ n: UInt64) -> String {
    for (unit, scale) in [("GiB", UInt64(1 << 30)), ("MiB", 1 << 20), ("KiB", 1 << 10)] where n >= scale {
        return String(format: n % scale == 0 ? "%.0f " : "%.1f ", Double(n) / Double(scale)) + unit
    }
    return "\(n) B"
}

struct CoreCluster {
    let name: String
    let cores: Int
    let l1i: UInt64?
    let l1d: UInt64?
    let l2: UInt64?
    let l2Sharing: Int?
    var cpuIDs: [Int] = []
    var prefix = "hw."

    var summary: String {
        cores > 0 ? "\(cores) × \(name)" : name
    }

    var diagramLabels: [String] {
        guard cores > 0 else { return [unavailable] }
        if cpuIDs.count == cores { return cpuIDs.map { "CPU \($0)" } }
        // Group-local positions are not logical CPU IDs (e.g. Intel SMT).
        return (1...cores).map { "Core \($0)" }
    }
}

func coreSelectorTitle(_ id: Int, clusters: [CoreCluster], frequencyMHz: Int?) -> String {
    let cluster = clusters.first { $0.cpuIDs.contains(id) }?.name
    let name = "CPU \(id)" + (cluster.map { " · " + $0 } ?? "")
    return name + " · " + (frequencyMHz.map { "\($0) MHz" } ?? "—")
}

struct PlatformInfo {
    var board: String?
    var manufacturer: String?
    var platform: String?
    var target: String?

    init(_ row: [String: Any] = [:]) {
        func field(_ key: String) -> String? {
            if let value = row[key] as? String, !value.isEmpty { return value }
            guard let data = row[key] as? Data, !data.isEmpty,
                  let value = String(data: data.prefix(while: { $0 != 0 }), encoding: .utf8),
                  !value.isEmpty, value.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
            else { return nil }
            return value
        }
        board = field("board-id")
        target = field("target-type")
        manufacturer = field("manufacturer")
        platform = field("platform-name")
    }
}

struct Hardware {
    let brand: String?
    let identifier: String?
    let physical: Int?
    let logical: Int
    let memory: UInt64
    var clusters: [CoreCluster]
    let features: [String]
    let architecture: String
    let isARM: Bool
    let translated: Bool
    var family: UInt64?
    let cpuModel: UInt64?
    let stepping: UInt64?
    let packages: Int?
    var l3: UInt64?
    var lineBytes: UInt64?
    var nominalHz: UInt64?
    let busHz: UInt64?
    let kernel: String?
    let build: String?
    var platform = PlatformInfo()
    var profile = HardwareProfile()
    var profileError: String?
    var chip: String { brand ?? profile.chip ?? unavailable }
    var model: String { identifier ?? profile.modelID ?? unavailable }
    var modelInfo: MacModel? { MacModel.catalog[model] }
    var isAppleSilicon: Bool { isARM && chip.lowercased().hasPrefix("apple ") }
    var specification: ChipSpecification? { isAppleSilicon ? ChipSpecification.lookup(chip, model: model) : nil }
    var chipLabel: String {
        guard let config = specification?.configuration else { return chip }
        return "\(chip) · \(config.device)"
    }
    var intel: IntelSpecification? { isARM ? nil : IntelSpecification.lookup(chip) }
    var specificationSource: String? { specification?.source ?? intel?.source }
    var vendor: String {
        if isAppleSilicon { return "Apple" }
        if chip.localizedCaseInsensitiveContains("Intel") { return "Intel" }
        if chip.localizedCaseInsensitiveContains("AMD") { return "AMD" }
        return unavailable
    }
    var badgeModel: String {
        if isAppleSilicon { return String(chip.dropFirst(6)).trimmingCharacters(in: .whitespaces) }
        let parts = chip.prefix(while: { $0 != "@" }).split(whereSeparator: \.isWhitespace)
        if vendor == "Intel", let sku = parts.last(where: { $0.contains(where: \.isNumber) }) {
            return String(sku)
        }
        if vendor == "AMD", let sku = parts.first(where: { $0.count >= 4 && $0.contains(where: \.isNumber) }) {
            return String(sku)
        }
        return chip == unavailable ? "CPU" : chip
    }
    // Keep reference layouts separate from measured cache groups and logical CPU IDs.
    var fallbackLayout: ChipSpecification.Configuration? {
        guard clusters.count == 1, clusters[0].prefix == "hw.", let config = specification?.configuration,
              clusters[0].cpuIDs.isEmpty, physical == config.performance + config.efficiency,
              physical == logical else { return nil }
        return config
    }
    var topology: String { fallbackLayout.map { $0.layout + "（规格）" } ?? clusters.map(\.summary).joined(separator: " + ") }
    func isOnboard(_ adapter: GraphicsAdapter) -> Bool {
        isAppleSilicon && (adapter.bus == nil || adapter.bus == "内建")
            && ChipSpecification.normalize(adapter.name) == ChipSpecification.normalize(chip)
    }
    func gpuCoreLabel(_ adapter: GraphicsAdapter?) -> String? {
        if let cores = adapter?.cores { return String(cores) }
        guard adapter.map(isOnboard) ?? profile.graphics.isEmpty, let config = specification?.configuration else { return nil }
        return "\(config.gpu)（规格）"
    }
    var bandwidth: String? {
        if let intel { return intel.bandwidth.map { "最高 " + $0 } }
        let matching = profile.graphics.filter(isOnboard)
        return specification?.bandwidth.describe(model: model, memory: memory,
            gpuCores: matching.count == 1 ? matching.first?.cores : nil)
    }
    var nominal: String? { nominalHz.map { String(format: "%.1f MHz", Double($0) / 1e6) } ?? (translated ? nil : profile.speed) }
    var bus: String? { busHz.map { String(format: "%.2f MHz", Double($0) / 1e6) } }
    var coreCount: String { physical.map(String.init) ?? unavailable }
    var architectureLabel: String { translated ? "\(architecture) · Rosetta" : architecture }
    var familyLabel: String? { family.map { isARM ? String(format: "0x%08X", UInt32(truncatingIfNeeded: $0)) : String($0) } }

    static func collect(number: (String) -> UInt64? = systemInt, string: (String) -> String? = systemString,
                        fallbackThreads: Int = ProcessInfo.processInfo.activeProcessorCount,
                        fallbackMemory: UInt64 = ProcessInfo.processInfo.physicalMemory) -> Hardware {
        func positive(_ key: String) -> UInt64? {
            guard let n = number(key), n > 0, n != UInt64(UInt32.max), n != UInt64.max else { return nil }
            return n
        }
        func count(_ key: String) -> Int? {
            guard let n = positive(key), n <= 65536 else { return nil }
            return Int(n)
        }
        let translated = number("sysctl.proc_translated") == 1
        let machine = string("hw.machine")
        let arm = translated || machine == "arm64" || number("hw.optional.arm64") == 1 || number("hw.optional.neon") == 1
        let physical = count("hw.physicalcpu") ?? count("hw.physicalcpu_max")
        let logical = count("hw.logicalcpu") ?? count("hw.ncpu") ?? max(1, fallbackThreads)
        func group(_ key: String, _ name: String, _ cores: Int) -> CoreCluster {
            CoreCluster(name: name, cores: cores, l1i: positive(key + "l1icachesize"),
                        l1d: positive(key + "l1dcachesize"), l2: positive(key + "l2cachesize"),
                        l2Sharing: count(key + "cpusperl2"), prefix: key)
        }
        var groups: [CoreCluster] = []
        for i in 0..<min(count("hw.nperflevels") ?? 16, 256) {
            let key = "hw.perflevel\(i)."
            guard let n = count(key + "physicalcpu") else { continue }
            groups.append(group(key, string(key + "name") ?? "Group \(i + 1)", n))
        }
        // A partial set of performance levels would silently omit physical cores.
        if groups.isEmpty || (physical != nil && groups.map(\.cores).reduce(0, +) != physical) {
            groups = [group("hw.", "CPU", physical ?? 0)]
        }
        var features: [String] = []
        if arm {
            if number("hw.optional.neon") == 1 { features.append("NEON") }
            for flag in ["AES", "PMULL", "SHA1", "SHA256", "SHA512", "SHA3", "CRC32", "FP16", "BF16",
                         "FP8", "DotProd", "I8MM", "LSE", "LSE2", "RDM", "FCMA", "FHM", "FlagM", "FlagM2",
                         "PAuth", "PAuth2", "BTI", "DIT", "SME", "SME2", "SME2p1"] {
                if number("hw.optional.arm.FEAT_" + flag) == 1 || (flag == "CRC32" && number("hw.optional.armv8_crc32") == 1) {
                    features.append(flag)
                }
            }
        } else {
            var seen = Set<String>()
            for key in ["machdep.cpu.features", "machdep.cpu.leaf7_features", "machdep.cpu.extfeatures"] {
                for flag in (string(key) ?? "").split(whereSeparator: \.isWhitespace) {
                    let name = ["AVX1.0": "AVX", "AVX2.0": "AVX2"][flag.uppercased()] ?? flag.uppercased()
                    if seen.insert(name).inserted { features.append(name) }
                }
            }
        }
        let rawBrand = string("machdep.cpu.brand_string")
        return Hardware(brand: translated && rawBrand?.hasPrefix("Apple ") != true ? nil : rawBrand, identifier: string("hw.model"),
            physical: physical, logical: logical, memory: positive("hw.memsize") ?? fallbackMemory, clusters: groups,
            features: features, architecture: arm ? "arm64" : (machine ?? unavailable), isARM: arm, translated: translated,
            family: translated ? nil : number(arm ? "hw.cpufamily" : "machdep.cpu.family"), cpuModel: arm ? nil : number("machdep.cpu.model"),
            stepping: arm ? nil : number("machdep.cpu.stepping"), packages: count("hw.packages"),
            l3: translated ? nil : positive("hw.l3cachesize"), lineBytes: translated ? nil : positive("hw.cachelinesize"),
            nominalHz: translated ? nil : positive("hw.cpufrequency"), busHz: arm ? nil : positive("hw.busfrequency"),
            kernel: string("kern.osrelease"), build: string("kern.osversion"))
    }

    static func mapCPUIds(clusters: [CoreCluster], idsByType: [String: [Int]], physical: Int) -> [CoreCluster]? {
        let all = idsByType.values.flatMap { $0 }
        guard physical > 0, all.count == physical, Set(all) == Set(0..<physical),
              clusters.count == idsByType.count else { return nil }
        var remaining = idsByType
        var result = clusters
        for i in clusters.indices {
            let cluster = clusters[i]
            let matches = remaining.filter { $0.value.count == cluster.cores }
            let key: String
            if matches.count == 1, let only = matches.keys.first {
                key = only
            } else if Set(idsByType.keys) == ["P", "E"], ["performance", "efficiency"].contains(cluster.name.lowercased()) {
                key = cluster.name.lowercased() == "performance" ? "P" : "E"
            } else { return nil }
            guard let ids = remaining.removeValue(forKey: key), ids.count == cluster.cores else { return nil }
            result[i].cpuIDs = ids.sorted()
        }
        return remaining.isEmpty ? result : nil
    }

    static func clusterIDs(_ nodes: [[String: Any]]) -> [String: [Int]] {
        var result: [String: [Int]] = [:]
        for node in nodes {
            guard let id = node["logical-cpu-id"] as? Int, let raw = node["cluster-type"] as? Data,
                  let type = String(data: raw.prefix(while: { $0 != 0 }), encoding: .ascii), !type.isEmpty else { continue }
            result[type, default: []].append(id)
        }
        return result
    }

    private static func output(_ binary: String, _ arguments: [String]) throws -> Data {
        let task = Process(), pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: binary)
        task.arguments = arguments
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try task.run()
        let timeout = DispatchWorkItem { [weak task] in
            if let task, task.isRunning { task.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 25, execute: timeout)
        defer { timeout.cancel() }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
        return data
    }

    private static func registry(_ arguments: [String]) -> [String: Any]? {
        guard let data = try? output("/usr/sbin/ioreg", ["-a", "-l", "-r"] + arguments),
              let rows = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]]
        else { return nil }
        return rows.first
    }

    // Rosetta can synthesize a 2.4 GHz clock, an x86 family and 64-byte cache lines.
    mutating func applyNativeValues(_ output: String) {
        guard translated else { return }
        var values: [String: String] = [:]
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1)
            if parts.count == 2 { values[String(parts[0])] = parts[1].trimmingCharacters(in: .whitespaces) }
        }
        guard values["hw.machine"] == "arm64" else { return }
        func positive(_ key: String) -> UInt64? {
            guard let raw = values[key], let n = UInt64(raw), n > 0 else { return nil }
            return n
        }
        family = positive("hw.cpufamily")
        lineBytes = positive("hw.cachelinesize")
        nominalHz = positive("hw.cpufrequency")
        l3 = positive("hw.l3cachesize")
    }

    /// Call on a background queue. Replace the entire snapshot on refresh.
    mutating func loadProfile() {
        if translated, let data = try? Self.output("/usr/bin/arch", ["-arm64", "/usr/sbin/sysctl", "-i",
            "hw.machine", "hw.cpufamily", "hw.cachelinesize", "hw.cpufrequency", "hw.l3cachesize"]) {
            applyNativeValues(String(decoding: data, as: UTF8.self))
        }
        platform = PlatformInfo(Self.registry(["-d", "1", "-c", "IOPlatformExpertDevice"]) ?? [:])
        if isARM, let physical, physical == logical,
           let tree = Self.registry(["-p", "IODeviceTree", "-d", "2", "-n", "cpus"]),
           let nodes = tree["IORegistryEntryChildren"] as? [[String: Any]],
           let mapped = Self.mapCPUIds(clusters: clusters, idsByType: Self.clusterIDs(nodes), physical: physical) {
            clusters = mapped
        }
        do {
            let data = try Self.output("/usr/sbin/system_profiler", [
                "SPHardwareDataType", "SPMemoryDataType", "SPDisplaysDataType", "-json", "-timeout", "15"
            ])
            profile = try HardwareProfile.parse(data)
            profileError = nil
        } catch {
            profile = HardwareProfile()
            profileError = error.localizedDescription
        }
    }

    var report: String {
        var rows = ["CPU-reZ · \(ISO8601DateFormatter().string(from: Date()))", "[CPU · sysctl / SPHardwareDataType]",
            "处理器: \(chipLabel) · \(vendor) · \(architectureLabel)", "物理核心 / 逻辑线程: \(coreCount) / \(logical)",
            "封装数量: \(packages.map(String.init) ?? unavailable)", "家族: \(familyLabel ?? unavailable)",
            "型号 / 步进: \(cpuModel.map(String.init) ?? unavailable) / \(stepping.map(String.init) ?? unavailable)",
            "标称频率: \(nominal ?? unavailable) · 总线: \(bus ?? unavailable)",
            "指令集: \(features.isEmpty ? unavailable : features.joined(separator: ", "))",
            "[缓存 · sysctl / IODeviceTree]"]
        for group in clusters {
            let ids = group.cpuIDs.map(String.init).joined(separator: ", ")
            rows.append("\(group.prefix) \(group.summary) · CPU ID: \(ids.isEmpty ? unavailable : ids)")
            rows.append("L1D: \(group.l1d.map(byteSize) ?? unavailable) · L1I: \(group.l1i.map(byteSize) ?? unavailable) · L2: \(group.l2.map(byteSize) ?? unavailable) · cpusperl2: \(group.l2Sharing.map(String.init) ?? unavailable)")
        }
        rows += ["L3: \(l3.map(byteSize) ?? unavailable) · 缓存行: \(lineBytes.map(byteSize) ?? unavailable)",
            "[主板 · IOPlatformExpertDevice / SPHardwareDataType / sysctl]",
            "\(profile.modelName ?? unavailable) · \(model) · \(platform.manufacturer ?? unavailable)",
            "主板: \(platform.board ?? unavailable) · 设计标识: \(platform.target ?? unavailable) · 平台: \(platform.platform ?? unavailable)",
            "固件: \(profile.firmware ?? unavailable) · 启动加载器: \(profile.loader ?? unavailable)",
            "\(ProcessInfo.processInfo.operatingSystemVersionString) · Darwin \(kernel ?? unavailable)",
            "[内存 · hw.memsize / SPMemoryDataType]", "容量: \(byteSize(memory)) · ECC: \(profile.ecc ?? unavailable)"]
        for module in profile.modules {
            rows.append([module.label, module.size, module.type, module.speed, module.manufacturer,
                         module.partNumber, module.status].compactMap { $0 }.joined(separator: " · "))
        }
        rows.append("[图形 · SPDisplaysDataType]")
        for (index, gpu) in profile.graphics.enumerated() {
            rows.append("GPU \(index + 1): " + [gpu.name, gpu.vendor, gpu.cores.map { "\($0) 核" }, gpu.bus, gpu.deviceID,
                gpu.metal, gpu.memory.map { (gpu.shared ? "共享 " : "显存 ") + $0 }].compactMap { $0 }.joined(separator: " · "))
            rows += gpu.displays.map { "    " + $0 }
        }
        if let profileError { rows.append("system_profiler: \(profileError)") }
        rows.append("[资料库 · 非实测]")
        if let modelInfo { rows += [modelInfo.name, modelInfo.source] }
        if let spec = specification {
            if let config = spec.configuration {
                rows.append("\(config.device) 规格: CPU \(config.layout) · GPU \(config.gpu) 核")
            }
            rows += ["工艺: \(spec.process) · 神经网络引擎: \(spec.neuralEngine) · 带宽: \(bandwidth ?? unavailable)"] + spec.sources
        } else if let intel {
            rows += ["代号: \(intel.codeName) · 工艺: \(intel.process) · 基频: \(intel.base) · 最高睿频: \(intel.turbo ?? unavailable)",
                     "最大内存带宽: \(intel.bandwidth ?? unavailable)", intel.url]
        } else { rows.append("无匹配的芯片规格") }
        return rows.joined(separator: "\n")
    }
}

struct LiveReading {
    var cpu: Double?
    var active: UInt64?
    var wired: UInt64?
    var inactive: UInt64?
    var compressed: UInt64?
    var free: UInt64?
}
final class LiveSampler {
    private var previous: [UInt32]?
    func sample() -> LiveReading {
        var result = LiveReading()
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var cpu = host_cpu_load_info_data_t()
        var cpuCount = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let cpuStatus = withUnsafeMutablePointer(to: &cpu) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(cpuCount)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &cpuCount)
            }
        }
        if cpuStatus == KERN_SUCCESS {
            let ticks: [UInt32] = [cpu.cpu_ticks.0, cpu.cpu_ticks.1, cpu.cpu_ticks.2, cpu.cpu_ticks.3]
            if let old = previous {
                let deltas = zip(ticks, old).map { UInt64($0 &- $1) }
                let total = deltas.reduce(0, +)
                if total > 0 { result.cpu = Double(total - deltas[2]) / Double(total) * 100 }
            }
            previous = ticks
        }
        var vm = vm_statistics64_data_t()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let vmStatus = withUnsafeMutablePointer(to: &vm) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &vmCount)
            }
        }
        if vmStatus == KERN_SUCCESS {
            let page = vm_kernel_page_size
            result.active = UInt64(vm.active_count) * UInt64(page)
            result.wired = UInt64(vm.wire_count) * UInt64(page)
            result.inactive = UInt64(vm.inactive_count) * UInt64(page)
            result.compressed = UInt64(vm.compressor_page_count) * UInt64(page)
            result.free = UInt64(vm.free_count) * UInt64(page)
        }
        return result
    }
}
