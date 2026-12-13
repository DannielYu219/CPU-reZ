import AppKit

enum Classic {
    static let ink = NSColor.labelColor
    static let subdued = NSColor.secondaryLabelColor
    static let accent = adaptive(0x173f9b, 0x99c4ff)
    static let line = adaptive(0xb7bcc6, 0x575b64)
    static let surface = adaptive(0xf5f5f6, 0x292a2d)
    static let recess = adaptive(0xfcfcfd, 0x202124)
    static let tab = adaptive(0xe6e7ea, 0x36373c)

    static func adaptive(_ light: Int, _ dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }
    }

    static func font(_ size: CGFloat = 12, weight: NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
    }

    static func label(_ text: String, _ frame: NSRect, size: CGFloat = 12, color: NSColor = ink,
                      weight: NSFont.Weight = .regular, align: NSTextAlignment = .left) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.frame = frame
        label.font = font(size, weight: weight)
        label.textColor = color
        label.alignment = align
        label.lineBreakMode = .byTruncatingTail
        label.toolTip = text
        return label
    }

    static func rounded(_ rect: NSRect, radius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    }
}

class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class Canvas: FlippedView {
    override func draw(_ dirtyRect: NSRect) {
        Classic.tab.setFill()
        bounds.fill()
        let body = NSRect(x: 9.5, y: 36.5, width: bounds.width - 19, height: bounds.height - 81)
        Classic.surface.setFill()
        body.fill()
        Classic.line.setStroke()
        NSBezierPath(rect: body).stroke()
    }
}

final class ClassicTab: NSButton {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let selected = state == .on
        let rect = NSRect(x: 0.5, y: selected ? 0.5 : 3.5, width: bounds.width - 1,
                          height: bounds.height - (selected ? 1 : 4))
        let path = Classic.rounded(rect, radius: 3)
        (selected || isHighlighted ? Classic.surface : Classic.tab).setFill()
        path.fill()
        Classic.line.setStroke()
        path.stroke()
        if selected {
            Classic.surface.setFill()
            NSRect(x: 1, y: bounds.height - 4, width: bounds.width - 2, height: 4).fill()
            Classic.accent.setFill()
            NSRect(x: 2, y: 0, width: bounds.width - 4, height: 2).fill()
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: Classic.font(12, weight: selected ? .semibold : .regular),
            .foregroundColor: selected ? Classic.accent : Classic.ink
        ]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: floor(rect.midX - size.width / 2),
                                             y: floor(rect.midY - size.height / 2)), withAttributes: attrs)
        if window?.firstResponder === self {
            NSColor.keyboardFocusIndicatorColor.setStroke()
            NSBezierPath(rect: rect.insetBy(dx: 3, dy: 3)).stroke()
        }
    }
}

private final class ReadoutCell: NSTextFieldCell {
    override func drawingRect(forBounds bounds: NSRect) -> NSRect {
        let rect = super.drawingRect(forBounds: bounds)
        let height = super.cellSize(forBounds: bounds).height
        guard height > 0, height < rect.height else { return rect }
        return rect.insetBy(dx: 0, dy: (rect.height - height) / 2)
    }

    // Mouse clicks use edit, while keyboard selection uses select. Both must
    // position the field editor where the unfocused cell draws its text.
    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                       delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj,
                   delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                         delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj,
                     delegate: delegate, start: selStart, length: selLength)
    }
}

final class Readout: NSTextField {
    private let source: String?
    override var stringValue: String {
        didSet { updateValue() }
    }

    init(_ value: String?, frame: NSRect, source: String?) {
        self.source = source
        super.init(frame: frame)
        cell = ReadoutCell(textCell: "")
        isEditable = false
        isSelectable = true
        isBezeled = false
        isBordered = false
        drawsBackground = false
        font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        alignment = .center
        usesSingleLineMode = true
        lineBreakMode = .byTruncatingTail
        focusRingType = .none
        stringValue = value ?? unavailable
        updateValue()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func updateValue() {
        textColor = [unavailable, "—", "读取中…"].contains(stringValue) ? Classic.subdued : Classic.accent
        toolTip = [stringValue, source].compactMap { $0 }.joined(separator: "\n")
        setAccessibilityHelp(source)
    }

    override func draw(_ dirtyRect: NSRect) {
        Classic.recess.setFill()
        bounds.fill()
        Classic.line.withAlphaComponent(0.72).setStroke()
        NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5)).stroke()
        super.draw(dirtyRect)
    }
}

final class Group: FlippedView {
    let source: String?
    private let titleLabel: NSTextField

    init(_ title: String, _ frame: NSRect, source: String?) {
        self.source = source
        titleLabel = Classic.label(title, .zero, size: 12, weight: .semibold)
        super.init(frame: frame)
        titleLabel.sizeToFit()
        titleLabel.frame.origin = NSPoint(x: 13, y: 0)
        titleLabel.toolTip = source
        addSubview(titleLabel)
        setAccessibilityRole(.group)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let border = NSRect(x: 0.5, y: 8.5, width: bounds.width - 1, height: bounds.height - 9)
        Classic.line.setStroke()
        Classic.rounded(border, radius: 3).stroke()
        Classic.surface.setFill()
        titleLabel.frame.insetBy(dx: -4, dy: 0).fill()
    }

    @discardableResult
    func row(_ name: String, _ value: String?, y: CGFloat, x: CGFloat = 10, width: CGFloat? = nil,
             labelWidth: CGFloat = 85, id: String? = nil, source: String? = nil,
             align: NSTextAlignment = .center) -> Readout {
        let width = width ?? bounds.width - x - 10
        addSubview(Classic.label(name, NSRect(x: x, y: y + 2, width: labelWidth - 7, height: 18), align: .right))
        let field = Readout(value, frame: NSRect(x: x + labelWidth, y: y, width: width - labelWidth, height: 21),
                            source: source ?? self.source)
        field.alignment = align
        field.setAccessibilityLabel(name)
        if let id {
            field.identifier = NSUserInterfaceItemIdentifier(id)
            field.setAccessibilityIdentifier(id)
        }
        addSubview(field)
        return field
    }

    func note(_ text: String, y: CGFloat, height: CGFloat = 20) {
        let label = Classic.label(text, NSRect(x: 13, y: y, width: bounds.width - 26, height: height),
                                  size: 11, color: Classic.subdued)
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.isSelectable = true
        addSubview(label)
    }
}

/// A single SKU-independent badge. The text is drawn from the detected CPU.
final class ChipBadge: FlippedView {
    private let vendor: String
    private let model: String
    private let arch: String

    init(_ hardware: Hardware, frame: NSRect) {
        vendor = hardware.vendor
        arch = hardware.architecture
        model = hardware.badgeModel
        super.init(frame: frame)
        toolTip = hardware.chipLabel
        setAccessibilityLabel(hardware.chipLabel)
        setAccessibilityRole(.image)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let outer = bounds.insetBy(dx: 5, dy: 5)
        let pins = NSBezierPath()
        for i in 1...10 {
            let p = CGFloat(i) * outer.width / 11 + outer.minX
            pins.move(to: NSPoint(x: p, y: 1))
            pins.line(to: NSPoint(x: p, y: bounds.height - 1))
            pins.move(to: NSPoint(x: 1, y: p))
            pins.line(to: NSPoint(x: bounds.width - 1, y: p))
        }
        Classic.line.setStroke()
        pins.lineWidth = 3
        pins.stroke()
        NSColor(srgbRed: 0.10, green: 0.16, blue: 0.28, alpha: 1).setFill()
        Classic.rounded(outer, radius: 5).fill()
        NSColor.white.withAlphaComponent(0.35).setStroke()
        Classic.rounded(outer.insetBy(dx: 4, dy: 4), radius: 3).stroke()
        let upper = vendor == unavailable ? "CPU" : vendor.uppercased()
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        let width = outer.width - 12
        for (line, size, dy) in [(upper, 10.0, -24.0), (model, 22.0, 0.0), (arch, 10.0, 24.0)] {
            let text = line as NSString
            var font = Classic.font(size, weight: .semibold)
            while font.pointSize > 10 && text.size(withAttributes: [.font: font]).width > width {
                font = Classic.font(font.pointSize - 1, weight: .semibold)
            }
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white, .paragraphStyle: style]
            let height = ceil(text.size(withAttributes: attrs).height)
            text.draw(in: NSRect(x: outer.minX + 6, y: floor(outer.midY - height / 2 + dy),
                                 width: width, height: height), withAttributes: attrs)
        }
    }
}

final class ScoreBar: FlippedView {
    var measured: Double? { didSet { needsDisplay = true } }
    var reference: Double = 820 { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        let maxValue = max(measured ?? 0, reference, 1) * 1.12
        for (index, value) in [measured ?? 0, reference].enumerated() {
            let y = CGFloat(index) * 23
            ((index == 0 ? "本机" : "参考") as NSString).draw(at: NSPoint(x: 0, y: y + 3),
                withAttributes: [.font: Classic.font(10), .foregroundColor: Classic.subdued])
            let track = NSRect(x: 34, y: y + 3, width: bounds.width - 120, height: 13)
            let path = Classic.rounded(track, radius: 2)
            NSColor.labelColor.withAlphaComponent(0.055).setFill(); path.fill()
            let fillWidth = max(0, track.width * CGFloat(value / maxValue))
            if fillWidth > 0 {
                let fill = Classic.rounded(NSRect(x: track.minX, y: track.minY, width: max(3, fillWidth), height: track.height), radius: 2)
                let color: NSColor = index == 0 ? .systemBlue : .systemTeal
                color.setFill(); fill.fill()
                NSColor.white.withAlphaComponent(0.26).setStroke(); fill.lineWidth = 0.6; fill.stroke()
            }
            let score = (index == 0 && measured == nil) ? "—" : String(format: "%.1f", value)
            (score as NSString).draw(at: NSPoint(x: bounds.width - 78, y: y + 2),
                withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: index == 0 ? .semibold : .regular),
                                 .foregroundColor: index == 0 ? Classic.ink : Classic.subdued])
        }
    }
}
final class ClassicPopup: NSPopUpButton {
    override init(frame buttonFrame: NSRect, pullsDown flag: Bool) {
        super.init(frame: buttonFrame, pullsDown: flag)
        font = Classic.font(12); bezelStyle = .rounded; controlSize = .small
    }
    required init?(coder: NSCoder) { fatalError() }
}
func button(_ title: String, frame: NSRect, target: AnyObject, action: Selector, id: String) -> NSButton {
    let b = NSButton(title: title, target: target, action: action)
    b.frame = frame; b.font = Classic.font(11, weight: .medium)
    b.bezelStyle = .rounded; b.controlSize = .small
    b.identifier = NSUserInterfaceItemIdentifier(id); b.setAccessibilityIdentifier(id)
    if id == "run-benchmark" { b.bezelColor = .controlAccentColor; b.keyEquivalent = String(UnicodeScalar(13)) }
    if id == "stop-benchmark" { b.contentTintColor = .systemRed }
    return b
}

/// A lightweight progress track keeps benchmark updates inexpensive.
final class ClassicProgress: FlippedView {
    var isIndeterminate = false { didSet { needsDisplay = true } }
    var isDisplayedWhenStopped = false
    var maxValue = 100.0
    var doubleValue = 0.0 { didSet { needsDisplay = true } }
    private var animation: Timer?
    private var phase: CGFloat = 0
    private var active = false
    func startAnimation(_ sender: Any?) {
        active = true
        if isIndeterminate && animation == nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            animation = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.phase = (self.phase + 0.012).truncatingRemainder(dividingBy: 1)
                self.needsDisplay = true
            }
        } else if !isIndeterminate { animation?.invalidate(); animation = nil }
        needsDisplay = true
    }
    func stopAnimation(_ sender: Any?) {
        active = false; animation?.invalidate(); animation = nil; needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        guard active || isDisplayedWhenStopped else { return }
        let track = Classic.rounded(bounds, radius: bounds.height / 2)
        NSColor.labelColor.withAlphaComponent(0.08).setFill(); track.fill()
        NSGraphicsContext.saveGraphicsState(); track.addClip()
        let fraction = CGFloat(min(1, max(0, doubleValue / max(1, maxValue))))
        let rect = isIndeterminate ? NSRect(x: (bounds.width + bounds.width * 0.3) * phase - bounds.width * 0.3,
                                           y: 0, width: bounds.width * 0.3, height: bounds.height)
                                   : NSRect(x: 0, y: 0, width: bounds.width * fraction, height: bounds.height)
        let fill = Classic.rounded(rect, radius: bounds.height / 2)
        NSColor.controlAccentColor.setFill(); fill.fill()
        NSGraphicsContext.restoreGraphicsState()
    }
    deinit { animation?.invalidate() }
}
