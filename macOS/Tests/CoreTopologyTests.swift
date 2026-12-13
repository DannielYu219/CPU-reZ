import Foundation

@main struct CoreTopologyTests {
    static func main() throws {
        try testIntel()
        try testApple()
        try testMacBookNeo()
        try testFallback()
        testModels()
        print("Hardware fixtures passed: \(ChipSpecification.catalog.count) Apple / \(IntelSpecification.catalog.count) Intel chips, \(MacModel.catalog.count) model IDs, topology, graphics, DIMMs, redaction and fallback")
    }

    static func testIntel() throws {
        let numbers: [String: UInt64] = [
            "hw.physicalcpu": 6, "hw.logicalcpu": 12, "hw.l1icachesize": 32768,
            "hw.l1dcachesize": 32768, "hw.l2cachesize": 262144, "hw.l3cachesize": 12582912,
            "hw.cpufrequency": 2600000000, "hw.busfrequency": 100000000, "machdep.cpu.family": 6
        ]
        let strings = [
            "hw.machine": "x86_64", "machdep.cpu.brand_string": "Intel(R) Core(TM) i7-9750H CPU @ 2.60GHz",
            "hw.model": "MacBookPro16,1", "machdep.cpu.features": "SSE SSE2 AVX1.0",
            "machdep.cpu.leaf7_features": "AVX2.0 BMI2", "machdep.cpu.extfeatures": "SSE2 RDTSCP"
        ]
        var h = Hardware.collect(number: { numbers[$0] }, string: { strings[$0] })
        precondition(h.vendor == "Intel" && h.physical == 6 && h.logical == 12 && !h.isAppleSilicon)
        precondition(h.badgeModel == "i7-9750H")
        precondition(h.clusters[0].diagramLabels == (1...6).map { "Core \($0)" })
        precondition(h.clusters.count == 1 && h.clusters[0].l1i == 32768 && h.l3 == 12582912)
        precondition(h.nominalHz == 2600000000 && h.busHz == 100000000)
        precondition(h.intel?.codeName == "Coffee Lake" && h.intel?.turbo == "4.50 GHz")
        precondition(h.bandwidth == "最高 41.8 GB/s" && h.report.contains("191045/"))
        precondition(IntelSpecification.lookup("Intel(R) Core(TM) i7-8700B CPU")?.bandwidth == nil)
        precondition(IntelSpecification.lookup("Intel(R) Core(TM) i7-8700 CPU")?.bandwidth == "41.6 GB/s")
        precondition(IntelSpecification.lookup("Intel(R) Core(TM) i7-9750HX") == nil)
        precondition(IntelSpecification.lookup("AMD i7-9750H") == nil)
        precondition(IntelSpecification.lookup("Intel(R) Xeon(R) W-3265M CPU @ 2.70GHz")?.base == "2.70 GHz")
        precondition(Set(IntelSpecification.catalog.values.map(\.url)).count == IntelSpecification.catalog.count)
        precondition(h.features == ["SSE", "SSE2", "AVX", "AVX2", "BMI2", "RDTSCP"])
        h.profile = try HardwareProfile.parse(Data(#"""
        {"SPHardwareDataType":[{"machine_name":"MacBook Pro","platform_UUID":"PRIVATE-ID","serial_number":"PRIVATE-SERIAL"},
                               {"boot_rom_version":"123.0","smc_version":"not-the-loader"}],
         "SPMemoryDataType":[{"_name":"memory","_items":[
          {"_name":"BANK 0","dimm_size":"8 GB","dimm_type":"DDR4","dimm_speed":"2667 MHz","dimm_manufacturer":"Maker A","dimm_part_number":"ABC","dimm_serial_number":"PRIVATE-DIMM"},
          {"_name":"BANK 1","dimm_size":"Empty","dimm_type":"Empty"},
          {"_name":"BANK 2","dimm_size":"8 GB","dimm_type":"DDR4","dimm_manufacturer":"Maker B"}]}],
         "SPDisplaysDataType":[{"sppci_model":"Intel Graphics","spdisplays_vram_shared":"1536 MB","spdisplays_metal":"spdisplays_supported"},
          {"sppci_model":"AMD Radeon","spdisplays_vram":"4 GB","sppci_bus":"spdisplays_pcie",
           "spdisplays_ndrvs":[{"_name":"Screen 1","_spdisplays_pixels":"3840 x 2160","_spdisplays_display-serial-number":"PRIVATE-DISPLAY"},
           {"_name":"Screen 2"}]}]}
        """#.utf8))
        let p = h.profile
        precondition(p.firmware == "123.0" && p.loader == nil)
        precondition(p.modules.count == 3 && p.modules[1].empty && p.modules[1].size == nil)
        precondition(p.memoryType == "DDR4" && p.memoryVendor == "Maker A / Maker B" && p.moduleSpeed == "2667 MHz")
        precondition(p.graphics.count == 2 && p.graphics[0].shared && !p.graphics[1].shared)
        precondition(p.graphics[1].bus == "PCIe" && p.graphics[1].displays.count == 2)
        let report = h.report
        precondition(report.contains("BANK 2") && report.contains("AMD Radeon") && report.contains("Screen 2"))
        precondition(!report.contains("PRIVATE-") && !report.contains("Apple M6") && !report.contains("LPDDR5X"))
    }

    static func testApple() throws {
        let numbers: [String: UInt64] = ["hw.physicalcpu": 8, "hw.logicalcpu": 8, "hw.nperflevels": 2,
            "hw.perflevel0.physicalcpu": 4, "hw.perflevel1.physicalcpu": 4,
            "hw.optional.neon": 1, "hw.optional.arm.FEAT_AES": 1, "hw.optional.arm.FEAT_SME": 0,
            "hw.busfrequency": 24000000, "hw.l3cachesize": 0]
        let strings = ["hw.machine": "arm64", "machdep.cpu.brand_string": "Apple M1",
                       "hw.perflevel0.name": "Performance", "hw.perflevel1.name": "Efficiency", "hw.model": "MacBookAir10,1"]
        var h = Hardware.collect(number: { numbers[$0] }, string: { strings[$0] })
        let nodes: [[String: Any]] = (0..<8).map { ["logical-cpu-id": $0, "cluster-type": Data(($0 < 4 ? "E\0" : "P\0").utf8)] }
        let ids = Hardware.clusterIDs(nodes)
        let mapped = Hardware.mapCPUIds(clusters: h.clusters, idsByType: ids, physical: 8)
        precondition(mapped?.map(\.cpuIDs) == [[4,5,6,7], [0,1,2,3]])
        precondition(mapped?.first?.diagramLabels == ["CPU 4", "CPU 5", "CPU 6", "CPU 7"])
        var incomplete = numbers
        incomplete.removeValue(forKey: "hw.perflevel1.physicalcpu")
        incomplete["hw.l1icachesize"] = 131072
        let fallback = Hardware.collect(number: { incomplete[$0] }, string: { strings[$0] })
        precondition(fallback.clusters.count == 1 && fallback.clusters[0].diagramLabels.count == 8)
        precondition(fallback.clusters[0].l1i == 131072)
        precondition(coreSelectorTitle(0, clusters: mapped!, frequencyMHz: 1200) == "CPU 0 · Efficiency · 1200 MHz")
        precondition(coreSelectorTitle(4, clusters: mapped!, frequencyMHz: nil) == "CPU 4 · Performance · —")
        precondition(Hardware.mapCPUIds(clusters: h.clusters, idsByType: ["A": [0,1,2,3], "B": [4,5,6,7]], physical: 8) == nil)
        precondition(Hardware.mapCPUIds(clusters: h.clusters, idsByType: ["P": [0,0,1,2], "E": [4,5,6,7]], physical: 8) == nil)
        precondition(h.specification?.process == "5 nm" && h.features == ["NEON", "AES"] && h.bus == nil && h.l3 == nil)
        h.profile = try HardwareProfile.parse(Data(#"""
        {"SPMemoryDataType":[{"SPMemoryDataType":"8 GB","dimm_type":"LPDDR4X","dimm_manufacturer":"Maker"}],
         "SPDisplaysDataType":[{"sppci_cores":7,"sppci_model":"Apple M1","sppci_bus":"spdisplays_builtin",
         "spdisplays_mtlgpufamilysupport":"spdisplays_metal3","spdisplays_vendor":"sppci_vendor_Apple"}]}
        """#.utf8))
        precondition(h.profile.modules.first?.size == "8 GB" && h.profile.graphics.first?.cores == 7)
        precondition(h.profile.graphics.first?.metal == "Metal 3" && h.profile.graphics.first?.vendor == "Apple")
        precondition(h.report.contains("MacBook Air") && !h.report.contains("153 GB/s"))
        precondition(h.bandwidth?.contains("68.25 GB/s") == true && h.bandwidth?.contains("理论") == true)
        let triple = [("Super", 2), ("Performance", 4), ("Efficiency", 6)].map {
            CoreCluster(name: $0.0, cores: $0.1, l1i: nil, l1d: nil, l2: nil, l2Sharing: nil)
        }
        let groups = Hardware.mapCPUIds(clusters: triple, idsByType: ["E": Array(0...5), "M": Array(8...11), "P": [6,7]], physical: 12)
        precondition(groups?.map(\.cpuIDs) == [[6,7], Array(8...11), Array(0...5)])
    }

    static func testMacBookNeo() throws {
        let inputs: [String: UInt64] = ["hw.physicalcpu": 6, "hw.logicalcpu": 6, "hw.memsize": 8 << 30]
        var neo = Hardware.collect(number: { inputs[$0] }, string: { $0 == "hw.machine" ? "arm64" : nil })
        neo.profile = try HardwareProfile.parse(Data(#"""
        {"SPHardwareDataType":[{"machine_model":"Mac17,5","chip_type":"Apple A18 Pro"}],
         "SPDisplaysDataType":[{"sppci_model":"Apple A18 Pro","sppci_bus":"spdisplays_builtin"},
                               {"sppci_model":"Apple A18 Pro","sppci_bus":"spdisplays_external"}]}
        """#.utf8))
        precondition(neo.chipLabel == "Apple A18 Pro · MacBook Neo" && neo.badgeModel == "A18 Pro")
        precondition(neo.bandwidth == "60 GB/s" && neo.specification?.neuralEngine == "16 核")
        precondition(neo.topology == "2 × Performance + 4 × Efficiency（规格）")
        precondition(neo.fallbackLayout?.diagramLabels == ["P1", "P2", "E1", "E2", "E3", "E4"])
        precondition(neo.clusters.count == 1 && neo.clusters[0].cpuIDs.isEmpty)
        precondition(neo.gpuCoreLabel(neo.profile.graphics[0]) == "5（规格）")
        precondition(neo.gpuCoreLabel(neo.profile.graphics[1]) == nil)
        precondition(neo.gpuCoreLabel(nil) == nil)
        precondition(neo.report.contains("MacBook Neo 规格: CPU 2 × Performance + 4 × Efficiency · GPU 5 核"))
        let measured = try HardwareProfile.parse(Data(#"""
        {"SPDisplaysDataType":[{"sppci_model":"Apple A18 Pro","sppci_cores":6}]}
        """#.utf8)).graphics[0]
        precondition(neo.gpuCoreLabel(measured) == "6")
        let levels = inputs.merging(["hw.nperflevels": 2, "hw.perflevel0.physicalcpu": 2,
                                     "hw.perflevel1.physicalcpu": 4]) { _, value in value }
        let labels = ["hw.machine": "arm64", "hw.model": "Mac17,5", "machdep.cpu.brand_string": "Apple A18 Pro",
                      "hw.perflevel0.name": "Performance", "hw.perflevel1.name": "Efficiency"]
        let native = Hardware.collect(number: { levels[$0] }, string: { labels[$0] })
        precondition(native.topology == "2 × Performance + 4 × Efficiency" && native.fallbackLayout == nil)
        precondition(native.gpuCoreLabel(nil) == "5（规格）" && native.profile.graphics.isEmpty)
        let partial = Hardware.collect(number: { $0 == "hw.physicalcpu" ? 4 : inputs[$0] }, string: { labels[$0] })
        precondition(partial.fallbackLayout == nil && partial.topology == "4 × CPU")
        let mapped = Hardware.mapCPUIds(clusters: native.clusters, idsByType: ["P": [4,5], "E": [0,1,2,3]], physical: 6)
        precondition(mapped?.map(\.diagramLabels) == [["CPU 4", "CPU 5"], ["CPU 0", "CPU 1", "CPU 2", "CPU 3"]])
        neo.profile.modelID = "iPhone17,1"
        precondition(neo.specification == nil && neo.bandwidth == nil && neo.chipLabel == "Apple A18 Pro")
        precondition(neo.gpuCoreLabel(neo.profile.graphics[0]) == nil && neo.gpuCoreLabel(measured) == "6")
        precondition(!neo.report.contains("MacBook Neo"))
        precondition(ChipSpecification.lookup("Apple A18 Pro", model: "Mac18,5") == nil)
        precondition(ChipSpecification.lookup("Apple A18 Pro") == nil)
        precondition(ChipSpecification.lookup("Apple A18", model: "Mac17,5") == nil)
    }

    static func testFallback() throws {
        let unknown = Hardware.collect(number: { _ in nil }, string: { _ in nil }, fallbackThreads: 4, fallbackMemory: 1 << 30)
        precondition(unknown.chip == unavailable && unknown.logical == 4 && unknown.physical == nil && unknown.specification == nil)
        precondition(unknown.memory == 1 << 30 && !unknown.isAppleSilicon)
        precondition(unknown.badgeModel == "CPU" && unknown.clusters[0].diagramLabels == [unavailable])
        let partial = try HardwareProfile.parse(Data(#"{"SPDisplaysDataType":[null,{"sppci_model":"Other GPU","sppci_cores":"8"}]}"#.utf8))
        precondition(partial.graphics.first?.cores == 8 && partial.modules.isEmpty && partial.modelName == nil)
        for invalid in ["{}", "[]", "{", #"{"SPMemoryDataType":[null]}"#] {
            precondition((try? HardwareProfile.parse(Data(invalid.utf8))) == nil)
        }
        let virtual: [String: UInt64] = ["sysctl.proc_translated": 1, "hw.cachelinesize": 64,
            "hw.cpufrequency": 2_400_000_000, "hw.cpufamily": 1463508716]
        var translated = Hardware.collect(number: { virtual[$0] },
                                          string: { $0 == "machdep.cpu.brand_string" ? "Intel" : nil })
        translated.profile.chip = "Apple M2"
        precondition(translated.isARM && translated.translated && translated.chip == "Apple M2")
        translated.applyNativeValues("hw.machine: x86_64\nhw.cachelinesize: 64")
        precondition(translated.lineBytes == nil && translated.family == nil && translated.nominal == nil)
        translated.applyNativeValues("hw.machine: arm64\nhw.cachelinesize: 128\nhw.cpufamily: 1829554956\nhw.l3cachesize: 0")
        precondition(translated.lineBytes == 128 && translated.family == 1829554956 && translated.l3 == nil)
        precondition(translated.intel == nil && translated.nominal == nil)
        let platform = PlatformInfo(["platform-name": Data("t1234\0\0".utf8), "target-type": "J123", "board-id": Data([255, 0])])
        precondition(platform.platform == "t1234" && platform.board == nil && platform.target == "J123")
    }

    static func testModels() {
        for sku in IntelSpecification.catalog.keys {
            let brand = "Intel(R) \(sku.hasPrefix("W-") ? "Xeon(R)" : "Core(TM)") \(sku) CPU @ 3.00GHz"
            let cpu = Hardware.collect(number: { _ in nil }, string: { $0 == "machdep.cpu.brand_string" ? brand : nil })
            precondition(cpu.badgeModel == sku)
        }
        for (name, spec) in ChipSpecification.catalog {
            let cpu = Hardware.collect(number: { _ in nil }, string: {
                ["hw.machine": "arm64", "machdep.cpu.brand_string": name][$0]
            })
            precondition(cpu.badgeModel.lowercased() == name.lowercased().dropFirst(6))
            precondition(ChipSpecification.lookup(name.uppercased(), model: spec.configuration?.modelID)?.process == spec.process)
            precondition(!spec.sources.isEmpty && spec.sources.allSatisfy {
                guard let url = URL(string: $0), url.scheme == "https", let host = url.host else { return false }
                return host.hasSuffix(".apple.com") || host == "research-information.bris.ac.uk"
            })
        }
        precondition(ChipSpecification.lookup(" Apple  M2   Pro ")?.process == "5 nm")
        precondition(ChipSpecification.lookup("Apple M6 Pro") == nil && ChipSpecification.lookup("Apple M60") == nil)
        precondition(MacModel.catalog["Mac14,8"]?.name.contains("Mac Pro") == true && MacModel.catalog["Mac99,1"] == nil)
        precondition(MacModel.catalog["Mac17,5"]?.name.contains("MacBook Neo") == true)
        func bandwidth(_ chip: String, _ model: String = "", _ ram: UInt64 = 16, _ gpu: Int? = nil) -> String? {
            ChipSpecification.lookup(chip)?.bandwidth.describe(model: model, memory: ram << 30, gpuCores: gpu)
        }
        precondition(bandwidth("Apple M6", "Mac18,5") == "153 GB/s" && bandwidth("Apple M6", "Mac18,5", 24) == "170 GB/s")
        precondition(bandwidth("Apple M6", "Mac99,1")?.contains("最高") == true)
        precondition(bandwidth("Apple M6", "Mac18,3")?.contains("最高") == true)
        precondition(bandwidth("Apple M6", "Mac18,1", 32) == "170 GB/s")
        precondition(bandwidth("Apple M3 Max", "", 36, 30) == "300 GB/s")
        precondition(bandwidth("Apple M5 Max", "", 64, 40) == "614 GB/s")
        precondition(bandwidth("Apple M4 Max", "", 64, 32) == "410 GB/s")
        precondition(bandwidth("Apple M4 Max", "", 64, 40) == "546 GB/s")
        precondition(bandwidth("Apple M4 Max")?.contains("可选") == true)
        precondition(byteSize(1_572_864) == "1.5 MiB" && byteSize(128) == "128 B")
    }
}
