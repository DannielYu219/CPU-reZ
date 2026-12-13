import Foundation

let unavailable = "未提供"

struct MemoryModule {
    let label: String
    let size: String?
    let type: String?
    let speed: String?
    let manufacturer: String?
    let partNumber: String?
    let status: String?
    let empty: Bool
}

struct GraphicsAdapter {
    let name: String
    let vendor: String?
    let cores: Int?
    let memory: String?
    let shared: Bool
    let metal: String?
    let bus: String?
    let deviceID: String?
    let displays: [String]
}

private typealias Record = [String: Any]

private extension Dictionary where Key == String, Value == Any {
    func field(_ keys: String...) -> String? {
        for key in keys {
            let raw = self[key] as? String ?? (self[key] as? NSNumber)?.stringValue
            guard let raw else { continue }
            let value = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !["", "unknown", "not available", "spdisplays_unknown", "dimm_unknown", "n/a", "null"].contains(value.lowercased()) {
                return value
            }
        }
        return nil
    }

    func children(_ key: String) -> [Record] {
        (self[key] as? [Any] ?? []).compactMap { $0 as? Record }
    }
}

struct HardwareProfile {
    var modelName: String?
    var modelID: String?
    var chip: String?
    var firmware: String?
    var loader: String?
    var speed: String?
    var ecc: String?
    var modules: [MemoryModule] = []
    var graphics: [GraphicsAdapter] = []
    var memoryType: String? { list(\.type) }
    var memoryVendor: String? { list(\.manufacturer) }
    var moduleSpeed: String? { list(\.speed) }

    private func list(_ key: KeyPath<MemoryModule, String?>) -> String? {
        let values = Set(modules.filter { !$0.empty }.compactMap { $0[keyPath: key] })
        return values.isEmpty ? nil : values.sorted().joined(separator: " / ")
    }

    static func parse(_ data: Data) throws -> HardwareProfile {
        guard let root = try JSONSerialization.jsonObject(with: data) as? Record,
              ["SPHardwareDataType", "SPMemoryDataType", "SPDisplaysDataType"].contains(where: { !root.children($0).isEmpty })
        else { throw CocoaError(.fileReadCorruptFile) }

        let systems = root.children("SPHardwareDataType")
        var profile = HardwareProfile()
        for row in systems {
            profile.modelName = profile.modelName ?? row.field("machine_name")
            profile.modelID = profile.modelID ?? row.field("machine_model")
            profile.chip = profile.chip ?? row.field("chip_type", "cpu_type")
            profile.firmware = profile.firmware ?? row.field("boot_rom_version", "system_firmware_version")
            profile.loader = profile.loader ?? row.field("os_loader_version")
            profile.speed = profile.speed ?? row.field("current_processor_speed", "processor_speed")
        }

        // Intel reports banks below _items; Apple silicon generally reports one flat record.
        func visit(_ row: Record) {
            profile.ecc = profile.ecc ?? row.field("ecc_enabled", "ecc")
            let children = row.children("_items")
            if !children.isEmpty { children.forEach(visit); return }
            let size = row.field("dimm_size", "SPMemoryDataType", "SPMemoryDataType_capacity", "_capacity")
            let type = row.field("dimm_type", "dimm_type_detail")
            let status = row.field("dimm_status")
            let maker = row.field("dimm_manufacturer", "dimm_vendor")
            let label = row.field("dimm_slot", "dimm_name", "_name")
            let empty = [size, type, status].compactMap { $0?.lowercased() }.contains {
                ["empty", "dimm_empty", "not_installed", "dimm_status_empty", "0 gb", "0 mb", "空"].contains($0)
            }
            guard size != nil || type != nil || maker != nil || status != nil ||
                    row.keys.contains(where: { $0.hasPrefix("dimm_") && !$0.contains("serial") }) else { return }
            profile.modules.append(MemoryModule(label: label ?? "内存记录 \(profile.modules.count + 1)",
                size: empty ? nil : size, type: empty ? nil : type,
                speed: row.field("dimm_speed", "dimm_speed_detail"), manufacturer: maker,
                partNumber: row.field("dimm_part_number", "dimm_part"),
                status: empty ? "空插槽" : (status == "dimm_status_ok" ? "正常" : status), empty: empty))
        }
        root.children("SPMemoryDataType").forEach(visit)
        for item in root.children("SPDisplaysDataType") {
            guard let name = item.field("sppci_model", "spdisplays_model", "_name") else { continue }
            let vendor = item.field("spdisplays_vendor", "sppci_vendor")?
                .replacingOccurrences(of: "sppci_vendor_", with: "")
                .replacingOccurrences(of: "spdisplays_vendor_", with: "")
            let rawBus = item.field("sppci_bus", "spdisplays_bus", "spdisplays_connection_type")
            let bus = rawBus.map { ["spdisplays_builtin": "内建", "spdisplays_pcie": "PCIe",
                                    "spdisplays_pci": "PCI", "spdisplays_external": "外接"][$0] ?? $0 }
            let metal = item.field("spdisplays_mtlgpufamilysupport", "spdisplays_metal", "spdisplays_metalfamily")?
                .replacingOccurrences(of: "spdisplays_metal", with: "Metal ")
                .replacingOccurrences(of: "spdisplays_supported", with: "支持")
                .replacingOccurrences(of: "spdisplays_unsupported", with: "不支持")
            let dedicated = item.field("spdisplays_vram", "sppci_vram")
            let shared = item.field("spdisplays_vram_shared")
            let displays = item.children("spdisplays_ndrvs").compactMap { display -> String? in
                let parts = [display.field("_name"), display.field("_spdisplays_pixels", "_spdisplays_resolution",
                                                                   "spdisplays_resolution")].compactMap { $0 }
                return parts.isEmpty ? nil : parts.joined(separator: " · ")
            }
            let cores = item.field("sppci_cores", "spdisplays_cores").flatMap(Int.init)
            profile.graphics.append(GraphicsAdapter(name: name, vendor: vendor,
                cores: cores.flatMap { $0 > 0 ? $0 : nil }, memory: dedicated ?? shared,
                shared: dedicated == nil && shared != nil, metal: metal, bus: bus,
                deviceID: item.field("spdisplays_device-id", "sppci_device-id"), displays: displays))
        }
        return profile
    }
}
