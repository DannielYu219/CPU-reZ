import Foundation

/// Offline reference only. Never use SKU maxima as the detected core or memory count.
struct ChipSpecification {
    enum Bandwidth {
        case fixed(String)
        case gpu([Int: Int])
        case memory([String: [Int: Int]], ceiling: Int)

        func describe(model: String, memory: UInt64, gpuCores: Int?) -> String? {
            switch self {
            case let .fixed(value): return value
            case let .gpu(options):
                if let gpuCores, let value = options[gpuCores] { return "\(value) GB/s" }
                return options.values.sorted().map(String.init).joined(separator: " / ") + " GB/s（可选）"
            case let .memory(configurations, ceiling):
                if let options = configurations[model],
                   let option = options.first(where: { UInt64($0.key) << 30 == memory }) {
                    return "\(option.value) GB/s"
                }
                return "最高 \(ceiling) GB/s"
            }
        }
    }

    struct Configuration {
        let modelID: String
        let device: String
        let performance: Int
        let efficiency: Int
        let gpu: Int

        var layout: String { "\(performance) × Performance + \(efficiency) × Efficiency" }
        var diagramLabels: [String] {
            (0..<performance).map { "P\($0 + 1)" } + (0..<efficiency).map { "E\($0 + 1)" }
        }
    }

    let configuration: Configuration?
    let process: String
    let neuralEngine: String
    let bandwidth: Bandwidth
    let sources: [String]
    var source: String { "离线资料 · 非实时测量\n" + sources.joined(separator: "\n") }

    private init(_ nm: Int, _ cores: String, _ bandwidth: Bandwidth, _ sources: [String],
                 configuration: Configuration? = nil) {
        self.configuration = configuration
        process = "\(nm) nm"
        neuralEngine = cores + " 核"
        self.bandwidth = bandwidth
        self.sources = sources
    }

    static func normalize(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    static func lookup(_ chip: String, model: String? = nil) -> ChipSpecification? {
        guard let spec = catalog[normalize(chip)] else { return nil }
        if let config = spec.configuration, model != config.modelID { return nil }
        return spec
    }

    static let catalog: [String: ChipSpecification] = {
        func news(_ path: String) -> String { "https://www.apple.com/newsroom/\(path)/" }
        func specs(_ article: Int) -> String { "https://support.apple.com/en-us/\(article)" }
        let m1 = news("2020/11/apple-unleashes-m1")
        let m1Peak = "https://research-information.bris.ac.uk/files/314256436/paper.pdf#page=6"
        let m1Pro = news("2021/10/introducing-m1-pro-and-m1-max-the-most-powerful-chips-apple-has-ever-built")
        let m1Ultra = news("2022/03/apple-unveils-m1-ultra-the-worlds-most-powerful-chip-for-a-personal-computer")
        let m2 = news("2022/06/apple-unveils-m2-with-breakthrough-performance-and-capabilities")
        let m2Pro = news("2023/01/apple-unveils-m2-pro-and-m2-max-next-generation-chips-for-next-level-workflows")
        let m2Ultra = news("2023/06/apple-introduces-m2-ultra")
        let m3 = news("2023/10/apple-unveils-m3-m3-pro-and-m3-max-the-most-advanced-chips-for-a-personal-computer")
        let m3Ultra = news("2025/03/apple-reveals-m3-ultra-taking-apple-silicon-to-a-new-extreme")
        let m4 = news("2024/10/apple-introduces-m4-pro-and-m4-max")
        let m5 = news("2025/10/apple-unleashes-m5-the-next-big-leap-in-ai-performance-for-apple-silicon")
        let m5Pro = news("2026/03/apple-debuts-m5-pro-and-m5-max-to-supercharge-the-most-demanding-pro-workflows")
        let m6 = news("2026/08/apple-introduces-m6-and-m5-ultra-for-a-big-leap-in-performance-and-ai-compute")
        let a18 = news("2024/09/apple-debuts-iphone-16-pro-and-iphone-16-pro-max")
        let bins = [16: 153, 24: 170, 32: 170]
        return [
            "apple m1": .init(5, "16", .fixed("68.25 GB/s（论文理论峰值）"), [m1, specs(111883), m1Peak]),
            "apple m1 pro": .init(5, "16", .fixed("最高 200 GB/s"), [m1Pro]),
            "apple m1 max": .init(5, "16", .fixed("最高 400 GB/s"), [m1Pro]),
            "apple m1 ultra": .init(5, "32", .fixed("800 GB/s"), [m1Ultra, m1Pro]),
            "apple m2": .init(5, "16", .fixed("100 GB/s"), [m2, specs(111867)]),
            "apple m2 pro": .init(5, "16", .fixed("200 GB/s"), [m2Pro]),
            "apple m2 max": .init(5, "16", .fixed("400 GB/s"), [m2Pro]),
            "apple m2 ultra": .init(5, "32", .fixed("800 GB/s"), [m2Ultra]),
            "apple m3": .init(3, "16", .fixed("100 GB/s"), [m3, specs(117735)]),
            "apple m3 pro": .init(3, "16", .fixed("150 GB/s"), [m3, specs(117736)]),
            "apple m3 max": .init(3, "16", .gpu([30: 300, 40: 400]), [m3, specs(117736)]),
            "apple m3 ultra": .init(3, "32", .fixed("819 GB/s"), [m3Ultra, m3, specs(122211)]),
            "apple m4": .init(3, "16", .fixed("120 GB/s"), [m4, specs(121552)]),
            "apple m4 pro": .init(3, "16", .fixed("273 GB/s"), [m4, specs(121554)]),
            "apple m4 max": .init(3, "16", .gpu([32: 410, 40: 546]), [m4, specs(121554), specs(122211)]),
            "apple m5": .init(3, "16", .fixed("153 GB/s"), [m5]),
            "apple m5 pro": .init(3, "16", .fixed("307 GB/s"), [m5Pro, specs(126319)]),
            "apple m5 max": .init(3, "16", .gpu([32: 460, 40: 614]), [m5Pro, specs(126318), specs(128107)]),
            "apple m5 ultra": .init(3, "32", .fixed("1.2 TB/s"), [m6, m5Pro, specs(128107)]),
            "apple m6": .init(2, "2 × 16", .memory(["Mac18,5": bins, "Mac18,1": bins], ceiling: 170),
                               [m6, specs(128108), specs(148300), specs(148298), specs(148299)]),
            "apple a18 pro": .init(3, "16", .fixed("60 GB/s"), [specs(126322), a18],
                                   configuration: .init(modelID: MacModel.neoID, device: "MacBook Neo",
                                                        performance: 2, efficiency: 4, gpu: 5))
        ]
    }()
}

/// Some identifiers describe more than one SKU. These labels deliberately
/// describe only the enclosure/generation, not the installed chip or options.
struct MacModel {
    static let neoID = "Mac17,5"
    let name: String
    let source: String

    static let catalog: [String: MacModel] = {
        var result: [String: MacModel] = [:]
        func add(_ family: String, _ article: Int, _ rows: [(String, String)]) {
            for (ids, description) in rows {
                let entry = MacModel(name: family + " · " + description,
                                     source: "https://support.apple.com/en-us/\(article)")
                for id in ids.split(separator: " ") {
                    precondition(result[String(id)] == nil)
                    result[String(id)] = entry
                }
            }
        }
        add("MacBook Pro", 108052, [
            ("MacBookPro15,1 MacBookPro15,3", "15″ · 2018–2019"),
            ("MacBookPro15,2", "13″ · 2018–2019"), ("MacBookPro15,4", "13″ · 2019"),
            ("MacBookPro16,1 MacBookPro16,4", "16″ · 2019"),
            ("MacBookPro16,2 MacBookPro16,3 MacBookPro17,1", "13″ · 2020"),
            ("MacBookPro18,1 MacBookPro18,2", "16″ · 2021"),
            ("MacBookPro18,3 MacBookPro18,4", "14″ · 2021"),
            ("Mac14,7", "13″ · 2022"),
            ("Mac14,5 Mac14,9", "14″ · 2023.01"), ("Mac14,6 Mac14,10", "16″ · 2023.01"),
            ("Mac15,3 Mac15,6 Mac15,8 Mac15,10", "14″ · 2023.11"),
            ("Mac15,7 Mac15,9 Mac15,11", "16″ · 2023.11"),
            ("Mac16,1 Mac16,6 Mac16,8", "14″ · 2024"), ("Mac16,5 Mac16,7", "16″ · 2024"),
            ("Mac17,2", "14″ · 2025"), ("Mac17,7 Mac17,9 Mac18,1", "14″ · 2026"),
            ("Mac17,6 Mac17,8", "16″ · 2026"), ("Mac17,11 Mac17,13", "14″ PROLED XDR · 2026"),
            ("Mac17,10 Mac17,12", "16″ PROLED XDR · 2026")
        ])
        add("MacBook Air", 102869, [
            ("MacBookAir8,1", "13″ · 2018"), ("MacBookAir8,2", "13″ · 2019"),
            ("MacBookAir9,1 MacBookAir10,1", "13″ · 2020"), ("Mac14,2", "13″ · 2022"),
            ("Mac14,15", "15″ · 2023"), ("Mac15,12", "13″ · 2024"), ("Mac15,13", "15″ · 2024"),
            ("Mac16,12", "13″ · 2025"), ("Mac16,13", "15″ · 2025"),
            ("Mac17,3", "13″ · 2026"), ("Mac17,4", "15″ · 2026")
        ])
        add("Mac mini", 102852, [
            ("Macmini8,1", "2018"), ("Macmini9,1", "2020"), ("Mac14,3 Mac14,12", "2023"),
            ("Mac16,10 Mac16,11", "2024"), ("Mac17,16 Mac18,5", "2026")
        ])
        add("Mac Studio", 102231, [
            ("Mac13,1 Mac13,2", "2022"), ("Mac14,13 Mac14,14", "2023"),
            ("Mac16,9 Mac15,14", "2025"), ("Mac17,14 Mac17,15", "2026")
        ])
        add("iMac", 108054, [
            ("iMac19,1", "27″ · 2019"), ("iMac19,2", "21.5″ · 2019"),
            ("iMac20,1 iMac20,2", "27″ · 2020"), ("iMac21,1 iMac21,2", "24″ · 2021"),
            ("Mac15,4 Mac15,5", "24″ · 2023"), ("Mac16,2 Mac16,3", "24″ · 2024"),
            ("Mac18,3", "24″ · 双端口 · 2026"), ("Mac18,4", "24″ · 四端口 · 2026")
        ])
        add("iMac Pro", 108054, [("iMacPro1,1", "27″ · 2017")])
        // macOS CoreTypes maps Mac17,5 to com.apple.macbookneo-2026.
        result[neoID] = MacModel(name: "MacBook Neo · 13″ · 2026",
                                      source: "macOS CoreTypes · com.apple.macbookneo-2026\nhttps://support.apple.com/en-us/126322")
        add("Mac Pro", 102887, [("MacPro7,1", "2019"), ("Mac14,8", "2023")])
        return result
    }()
}
