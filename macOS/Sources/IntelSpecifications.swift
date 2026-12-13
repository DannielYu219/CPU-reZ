import Foundation

/// ARK maxima describe a processor SKU, not the OEM's sustained clocks or installed RAM.
struct IntelSpecification {
    let codeName: String
    let process: String
    let base: String
    let turbo: String?
    let bandwidth: String?
    let url: String
    var source: String { "Intel 产品规格 · 非实时测量\n" + url }

    private init(_ code: String, _ process: String, _ base: String, _ turbo: String?, _ bandwidth: String?, _ path: String) {
        codeName = code
        self.process = process
        self.base = base
        self.turbo = turbo
        self.bandwidth = bandwidth
        url = "https://www.intel.com/content/www/us/en/products/sku/\(path)/specifications.html"
    }

    static func lookup(_ brand: String) -> IntelSpecification? {
        let parts = brand.split(whereSeparator: \.isWhitespace)
        guard let first = parts.first, ["intel", "intel(r)", "intel®"].contains(first.lowercased()) else { return nil }
        let matches = parts.compactMap { catalog[String($0)] }
        return matches.count == 1 ? matches.first : nil
    }

    static let catalog: [String: IntelSpecification] = [
        "W-3223": .init("Cascade Lake", "14 nm", "3.50 GHz", "4.00 GHz", nil, "193739/intel-xeon-w3223-processor-16-5m-cache-3-50-ghz"),
        "W-3235": .init("Cascade Lake", "14 nm", "3.30 GHz", "4.40 GHz", nil, "193749/intel-xeon-w3235-processor-19-25m-cache-3-30-ghz"),
        "W-3245": .init("Cascade Lake", "14 nm", "3.20 GHz", "4.40 GHz", nil, "193753/intel-xeon-w3245-processor-22m-cache-3-20-ghz"),
        "W-3265M": .init("Cascade Lake", "14 nm", "2.70 GHz", "4.40 GHz", nil, "193750/intel-xeon-w3265m-processor-33m-cache-2-70-ghz"),
        "W-3275M": .init("Cascade Lake", "14 nm", "2.50 GHz", "4.40 GHz", nil, "193754/intel-xeon-w3275m-processor-38-5m-cache-2-50-ghz"),
        "i3-8100": .init("Coffee Lake", "14 nm", "3.60 GHz", nil, "37.5 GB/s", "126688/intel-core-i38100-processor-6m-cache-3-60-ghz"),
        "i3-8100B": .init("Coffee Lake", "14 nm", "3.60 GHz", nil, nil, "189980/intel-core-i38100b-processor-4m-cache-3-60-ghz"),
        "i5-10500": .init("Comet Lake", "14 nm", "3.10 GHz", "4.50 GHz", "41.6 GB/s", "199277/intel-core-i510500-processor-12m-cache-up-to-4-50-ghz"),
        "i5-10600": .init("Comet Lake", "14 nm", "3.30 GHz", "4.80 GHz", "41.6 GB/s", "199273/intel-core-i510600-processor-12m-cache-up-to-4-80-ghz"),
        "i5-8210Y": .init("Amber Lake Y", "14 nm", "1.60 GHz", "3.60 GHz", "33.3 GB/s", "189912/intel-core-i58210y-processor-4m-cache-up-to-3-60-ghz"),
        "i5-8257U": .init("Coffee Lake", "14 nm", "1.40 GHz", "3.90 GHz", "37.5 GB/s", "191067/intel-core-i58257u-processor-6m-cache-up-to-3-90-ghz"),
        "i5-8259U": .init("Coffee Lake", "14 nm", "2.30 GHz", "3.80 GHz", "37.5 GB/s", "135935/intel-core-i58259u-processor-6m-cache-up-to-3-80-ghz"),
        "i5-8279U": .init("Coffee Lake", "14 nm", "2.40 GHz", "4.10 GHz", "37.5 GB/s", "191070/intel-core-i58279u-processor-6m-cache-up-to-4-10-ghz"),
        "i5-8500": .init("Coffee Lake", "14 nm", "3.00 GHz", "4.10 GHz", "41.6 GB/s", "140643/intel-core-i58500-processor-9m-cache-up-to-4-10-ghz-includes-intel-optane-memory-16gb"),
        "i5-8500B": .init("Coffee Lake", "14 nm", "3.00 GHz", "4.10 GHz", nil, "134892/intel-core-i58500b-processor-9m-cache-up-to-4-10-ghz"),
        "i5-8600": .init("Coffee Lake", "14 nm", "3.10 GHz", "4.30 GHz", "41.6 GB/s", "129937/intel-core-i58600-processor-9m-cache-up-to-4-30-ghz"),
        "i5-9600K": .init("Coffee Lake", "14 nm", "3.70 GHz", "4.60 GHz", "41.6 GB/s", "134896/intel-core-i59600k-processor-9m-cache-up-to-4-60-ghz"),
        "i7-10700K": .init("Comet Lake", "14 nm", "3.80 GHz", "5.10 GHz", "45.8 GB/s", "199335/intel-core-i710700k-processor-16m-cache-up-to-5-10-ghz"),
        "i7-8557U": .init("Coffee Lake", "14 nm", "1.70 GHz", "4.50 GHz", "37.5 GB/s", "192996/intel-core-i78557u-processor-8m-cache-up-to-4-50-ghz"),
        "i7-8559U": .init("Coffee Lake", "14 nm", "2.70 GHz", "4.50 GHz", "37.5 GB/s", "137979/intel-core-i78559u-processor-8m-cache-up-to-4-50-ghz"),
        "i7-8569U": .init("Coffee Lake", "14 nm", "2.80 GHz", "4.70 GHz", "37.5 GB/s", "191050/intel-core-i78569u-processor-8m-cache-up-to-4-70-ghz"),
        "i7-8700": .init("Coffee Lake", "14 nm", "3.20 GHz", "4.60 GHz", "41.6 GB/s", "126686/intel-core-i78700-processor-12m-cache-up-to-4-60-ghz"),
        "i7-8700B": .init("Coffee Lake", "14 nm", "3.20 GHz", "4.60 GHz", nil, "134905/intel-core-i78700b-processor-12m-cache-up-to-4-60-ghz"),
        "i7-8750H": .init("Coffee Lake", "14 nm", "2.20 GHz", "4.10 GHz", "41.8 GB/s", "134906/intel-core-i78750h-processor-9m-cache-up-to-4-10-ghz"),
        "i7-8850H": .init("Coffee Lake", "14 nm", "2.60 GHz", "4.30 GHz", nil, "134899/intel-core-i78850h-processor-9m-cache-up-to-4-30-ghz"),
        "i7-9750H": .init("Coffee Lake", "14 nm", "2.60 GHz", "4.50 GHz", "41.8 GB/s", "191045/intel-core-i79750h-processor-12m-cache-up-to-4-50-ghz"),
        "i9-10900K": .init("Comet Lake", "14 nm", "3.70 GHz", "5.30 GHz", "45.8 GB/s", "199332/intel-core-i910900k-processor-20m-cache-up-to-5-30-ghz"),
        "i9-8950HK": .init("Coffee Lake", "14 nm", "2.90 GHz", "4.80 GHz", "41.8 GB/s", "134903/intel-core-i98950hk-processor-12m-cache-up-to-4-80-ghz"),
        "i9-9880H": .init("Coffee Lake", "14 nm", "2.30 GHz", "4.80 GHz", "41.8 GB/s", "192987/intel-core-i99880h-processor-16m-cache-up-to-4-80-ghz"),
        "i9-9900K": .init("Coffee Lake", "14 nm", "3.60 GHz", "5.00 GHz", "41.6 GB/s", "186605/intel-core-i99900k-processor-16m-cache-up-to-5-00-ghz"),
        "i9-9980HK": .init("Coffee Lake", "14 nm", "2.40 GHz", "5.00 GHz", "41.8 GB/s", "192990/intel-core-i99980hk-processor-16m-cache-up-to-5-00-ghz"),
    ]
}
