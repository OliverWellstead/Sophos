import AppKit

// MARK: - Palette
//
// Every colour here is sampled from the app's own mark: a deep #4170AA stroke
// and a #81B6EF sky highlight on a near-white #F7F8FA body. Zen contributes the
// quiet, low-contrast surfaces; Google the white canvas, whitespace and one
// accent.

enum Theme {

    /// The mark's two ink colours — the source of the whole palette.
    static let brandDeep = hex("4170AA")
    static let brandSky  = hex("81B6EF")

    static func hex(_ string: String, _ alpha: CGFloat = 1) -> NSColor {
        var s = string.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if s.hasPrefix("#") { s.removeFirst() }
        var value: UInt64 = 0
        Scanner(string: s).scanHexInt64(&value)
        let r = CGFloat((value & 0xFF0000) >> 16) / 255
        let g = CGFloat((value & 0x00FF00) >> 8) / 255
        let b = CGFloat(value & 0x0000FF) / 255
        return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        }
    }

    static let canvas        = dynamic(light: hex("F7F8FA"), dark: hex("181B21"))
    static let sidebarTint   = dynamic(light: hex("EDF1F8", 0.72), dark: hex("13161B", 0.62))
    static let field         = dynamic(light: hex("FFFFFF"), dark: hex("252A32"))
    static let fieldBorder   = dynamic(light: hex("1B2230", 0.10), dark: hex("FFFFFF", 0.10))
    static let fieldFocus    = dynamic(light: hex("4170AA"), dark: hex("81B6EF"))
    static let separator     = dynamic(light: hex("1B2230", 0.08), dark: hex("FFFFFF", 0.08))
    static let text          = dynamic(light: hex("1B2230"), dark: hex("E8ECF3"))
    static let subtext       = dynamic(light: hex("5D697D"), dark: hex("9BA6B8"))
    static let placeholder   = dynamic(light: hex("8994A6"), dark: hex("7C8798"))
    static let accent        = dynamic(light: hex("4170AA"), dark: hex("81B6EF"))
    static let accentSolid   = hex("4170AA")
    static let accentSoft    = dynamic(light: hex("4170AA", 0.11), dark: hex("81B6EF", 0.17))
    static let tabSelected   = dynamic(light: hex("FFFFFF", 0.92), dark: hex("252B34"))
    static let tabHover      = dynamic(light: hex("FFFFFF", 0.55), dark: hex("FFFFFF", 0.05))
    static let chipFill      = dynamic(light: hex("FFFFFF", 0.78), dark: hex("FFFFFF", 0.05))
    static let chipBorder    = dynamic(light: hex("1B2230", 0.10), dark: hex("FFFFFF", 0.10))
    static let shadow        = dynamic(light: hex("1B2230", 0.08), dark: hex("000000", 0.45))

    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: weight)
    }

    /// Rounded system face — reads friendlier than plain SF, closer to Zen's voice.
    static func rounded(_ size: CGFloat, _ weight: NSFont.Weight = .semibold) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard let desc = base.fontDescriptor.withDesign(.rounded) else { return base }
        return NSFont(descriptor: desc, size: size) ?? base
    }
}

// MARK: - Small drawing helpers

extension NSImage {
    func tinted(_ color: NSColor) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        let rect = NSRect(origin: .zero, size: size)
        draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        color.set()
        rect.fill(using: .sourceAtop)
        image.unlockFocus()
        return image
    }
}

extension NSView {
    func pin(to parent: NSView, insets: NSEdgeInsets = NSEdgeInsets()) {
        translatesAutoresizingMaskIntoConstraints = false
        if superview !== parent { parent.addSubview(self) }
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: insets.left),
            trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -insets.right),
            topAnchor.constraint(equalTo: parent.topAnchor, constant: insets.top),
            bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -insets.bottom),
        ])
    }
}

// MARK: - Base views

/// Flat rounded rectangle that redraws itself when the system appearance flips.
class FillView: NSView {
    var fill: NSColor = .clear { didSet { needsDisplay = true } }
    var border: NSColor = .clear { didSet { needsDisplay = true } }
    var borderWidth: CGFloat = 1
    var radius: CGFloat = 8

    override var isFlipped: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: borderWidth / 2, dy: borderWidth / 2)
        guard rect.width > 0, rect.height > 0 else { return }
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        if fill.alphaComponent > 0 {
            fill.setFill()
            path.fill()
        }
        if border.alphaComponent > 0 {
            border.setStroke()
            path.lineWidth = borderWidth
            path.stroke()
        }
    }
}

class CardView: FillView {
    init(radius: CGFloat = 10, fill: NSColor = Theme.field, border: NSColor = Theme.fieldBorder) {
        super.init(frame: .zero)
        self.radius = radius
        self.fill = fill
        self.border = border
    }
    required init?(coder: NSCoder) { nil }
}

/// Card that behaves as one big button — used for the address pill so clicking
/// anywhere in it starts editing.
final class ClickableCard: CardView {
    var onClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}

/// Thin accent-coloured load indicator.
final class ProgressBar: NSView {
    var value: CGFloat = 0 { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard value > 0.001, value < 0.999 else { return }
        let width = max(2, bounds.width * value)
        Theme.accent.setFill()
        let rect = NSRect(x: 0, y: 0, width: width, height: bounds.height)
        NSBezierPath(roundedRect: rect, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
    }
}

// MARK: - Buttons

/// Borderless SF Symbol button for toolbars.
final class ToolbarButton: NSButton {
    static func make(symbol: String, size: CGFloat = 12, color: NSColor = Theme.subtext) -> ToolbarButton {
        let button = ToolbarButton(frame: .zero)
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.contentTintColor = color
        button.setButtonType(.momentaryChange)
        button.focusRingType = .none
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 26),
            button.heightAnchor.constraint(equalToConstant: 26),
        ])
        return button
    }
}

/// Fully custom pill drawn by hand so chips and engine selectors match the theme.
final class PillButton: NSButton {

    var label: String = "" {
        didSet { invalidateIntrinsicContentSize(); needsDisplay = true }
    }
    var fill: NSColor = .clear { didSet { needsDisplay = true } }
    var hoverFill: NSColor? { didSet { needsDisplay = true } }
    var border: NSColor = .clear { didSet { needsDisplay = true } }
    var textColor: NSColor = Theme.text { didSet { needsDisplay = true } }
    var fontSize: CGFloat = 12 { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var fontWeight: NSFont.Weight = .medium { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var dotColor: NSColor? { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var trailingSymbol: String? { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var centered: Bool = false { didSet { needsDisplay = true } }
    var horizontalPadding: CGFloat = 10
    var height: CGFloat = 26 { didSet { invalidateIntrinsicContentSize() } }

    private var hovering = false
    private var tracking: NSTrackingArea?

    init(label: String = "", radius: CGFloat = 8) {
        super.init(frame: .zero)
        self.label = label
        self.radius = radius
        isBordered = false
        setButtonType(.momentaryChange)
        focusRingType = .none
        translatesAutoresizingMaskIntoConstraints = false
    }

    private var radius: CGFloat = 8

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        let attrs: [NSAttributedString.Key: Any] = [.font: Theme.font(fontSize, fontWeight)]
        var width = (label as NSString).size(withAttributes: attrs).width + horizontalPadding * 2
        if dotColor != nil { width += 13 }
        if trailingSymbol != nil { width += 15 }
        return NSSize(width: ceil(width), height: height)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

        let background = hovering ? (hoverFill ?? fill) : fill
        if background.alphaComponent > 0 {
            background.setFill()
            path.fill()
        }
        if border.alphaComponent > 0 {
            border.setStroke()
            path.lineWidth = 1
            path.stroke()
        }

        var contentLeft = horizontalPadding
        if let dotColor {
            let diameter: CGFloat = 7
            let dotRect = NSRect(x: contentLeft,
                                 y: (bounds.height - diameter) / 2,
                                 width: diameter, height: diameter)
            dotColor.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
            contentLeft += 13
        }

        let attrs: [NSAttributedString.Key: Any] = [
            .font: Theme.font(fontSize, fontWeight),
            .foregroundColor: textColor,
        ]
        let size = (label as NSString).size(withAttributes: attrs)
        var textRect = NSRect(x: contentLeft,
                              y: (bounds.height - size.height) / 2,
                              width: size.width,
                              height: size.height)
        if centered {
            textRect.origin.x = (bounds.width - size.width) / 2
        }
        (label as NSString).draw(in: textRect, withAttributes: attrs)

        if let symbol = trailingSymbol {
            let config = NSImage.SymbolConfiguration(pointSize: fontSize - 1, weight: .semibold)
            if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(config) {
                let tinted = image.tinted(textColor.withAlphaComponent(0.7))
                let target = NSRect(x: bounds.width - horizontalPadding - image.size.width,
                                    y: (bounds.height - image.size.height) / 2,
                                    width: image.size.width,
                                    height: image.size.height)
                tinted.draw(in: target)
            }
        }
    }
}

// MARK: - Brand mark

/// App mark used in the sidebar and on the start page. The artwork is generated
/// from the app icon by Tools/make-mark.swift, so the glyph in the window always
/// matches the one in the Dock.
final class MarkView: NSView {
    private static let lightArt = NSImage(named: "Mark")
    private static let darkArt = NSImage(named: "MarkDark")

    init(size: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size),
            heightAnchor.constraint(equalToConstant: size),
        ])
        if Self.lightArt == nil {
            NSLog("Sophos: mark artwork missing from the bundle")
        }
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    /// Rendered once per size and appearance, then blitted. Drawing the 512 px
    /// source straight into a 20 pt frame re-resampled it on every repaint.
    private static var scaled: [String: NSImage] = [:]

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        guard let art = dark ? Self.darkArt : Self.lightArt, bounds.width >= 1 else { return }
        let key = "\(Int(bounds.width.rounded())):\(dark)"
        let image: NSImage
        if let cached = Self.scaled[key] {
            image = cached
        } else {
            image = Self.scaledCopy(of: art, size: bounds.size)
            Self.scaled[key] = image
        }
        image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1)
    }

    /// A 2x bitmap so the mark stays crisp on Retina displays.
    private static func scaledCopy(of art: NSImage, size: NSSize) -> NSImage {
        let width = max(1, Int((size.width * 2).rounded()))
        let height = max(1, Int((size.height * 2).rounded()))
        let image = NSImage(size: size)
        if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0) {
            rep.size = size
            image.addRepresentation(rep)
        }
        image.lockFocus()
        art.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .sourceOver, fraction: 1)
        image.unlockFocus()
        return image
    }
}

// MARK: - Appearance settings

/// Wallpaper, glass and sidebar density. Everything the user can change about
/// the look lives here, so the settings window and the window chrome share one
/// source of truth.
enum AppearanceSettings {

    static let didChange = Notification.Name("SophosAppearanceDidChange")

    enum Wallpaper: String {
        case automatic
        case aurora
        case deep
        case photo

        var title: String {
            switch self {
            case .automatic: return "Automatic"
            case .aurora: return "Aurora"
            case .deep: return "Deep"
            case .photo: return "Photo"
            }
        }
    }

    private static let glassKey = "appearance.glass"
    private static let wallpaperKey = "appearance.wallpaper"

    static var glassEnabled: Bool {
        get { UserDefaults.standard.object(forKey: glassKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: glassKey)
            notify()
        }
    }

    static var wallpaper: Wallpaper {
        get { Wallpaper(rawValue: UserDefaults.standard.string(forKey: wallpaperKey) ?? "") ?? .automatic }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: wallpaperKey)
            notify()
        }
    }

    // MARK: Photos

    /// Chosen photos are copied into Application Support, so the wallpaper
    /// survives the original being moved, renamed or deleted.
    private static var wallpaperFolder: URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory,
                                                     in: .userDomainMask).first else { return nil }
        return support.appendingPathComponent("Sophos Browser/Wallpaper", isDirectory: true)
    }

    static var wallpaperPhotoURL: URL? {
        guard let folder = wallpaperFolder,
              let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path),
              let name = names.first(where: { !$0.hasPrefix(".") }) else { return nil }
        return folder.appendingPathComponent(name)
    }

    static var hasPhoto: Bool { wallpaperPhotoURL != nil }

    private static var photoCache: (url: URL, image: NSImage)?

    static func wallpaperImage() -> NSImage? {
        guard let url = wallpaperPhotoURL else { return nil }
        if let photoCache, photoCache.url == url { return photoCache.image }
        guard let image = NSImage(contentsOf: url) else { return nil }
        photoCache = (url, image)
        return image
    }

    static func setWallpaperPhoto(from source: URL) {
        guard let folder = wallpaperFolder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        removePhotoFiles()
        let ext = source.pathExtension.isEmpty ? "png" : source.pathExtension
        try? FileManager.default.copyItem(at: source, to: folder.appendingPathComponent("wallpaper.\(ext)"))
        photoCache = nil
        wallpaper = .photo
    }

    static func removeWallpaperPhoto() {
        removePhotoFiles()
        photoCache = nil
        if wallpaper == .photo {
            wallpaper = .automatic
        } else {
            notify()
        }
    }

    private static func removePhotoFiles() {
        guard let folder = wallpaperFolder,
              let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        for name in names {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    static var wallpaperSummary: String {
        switch wallpaper {
        case .automatic: return "The canvas colour, matching the app."
        case .aurora: return "A soft blue gradient from the mark."
        case .deep: return "A quiet, dark gradient."
        case .photo: return hasPhoto ? "Your photo, cropped to fill the page." : "No photo chosen yet."
        }
    }

    private static func notify() {
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}

// MARK: - Wallpaper

/// Start-page backdrop: the canvas, one of the built-in gradients, or the
/// user's photo drawn aspect-filled under a scrim so text stays legible.
final class WallpaperView: NSView {

    override var isFlipped: Bool { true }

    func apply() { needsDisplay = true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 1, bounds.height > 1 else { return }
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua

        // Gradients are drawn straight into the context, which is not clipped to
        // the view on its own: without this they paint over the sidebar and
        // toolbar as well.
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: bounds).addClip()
        defer { NSGraphicsContext.restoreGraphicsState() }

        switch AppearanceSettings.wallpaper {
        case .automatic:
            // The window canvas already shows through.
            return
        case .aurora:
            Self.gradient(in: bounds,
                          from: dark ? Theme.hex("1D2A3E") : Theme.hex("DCEBFD"),
                          to: dark ? Theme.hex("141821") : Theme.hex("F7F8FA"))
        case .deep:
            Self.gradient(in: bounds,
                          from: dark ? Theme.hex("0B0E14") : Theme.hex("C9D7EA"),
                          to: dark ? Theme.hex("1B2434") : Theme.hex("EEF2F9"))
        case .photo:
            guard let image = AppearanceSettings.wallpaperImage() else { return }
            drawPhoto(image, dark: dark)
        }
    }

    private static func gradient(in rect: NSRect, from top: NSColor, to bottom: NSColor) {
        guard let ctx = NSGraphicsContext.current?.cgContext,
              let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: [top.cgColor, bottom.cgColor] as CFArray,
                                        locations: [0, 1]) else { return }
        ctx.saveGState()
        ctx.drawLinearGradient(gradient,
                               start: CGPoint(x: rect.minX, y: rect.maxY),
                               end: CGPoint(x: rect.maxX, y: rect.minY),
                               options: [])
        ctx.restoreGState()
    }

    private func drawPhoto(_ image: NSImage, dark: Bool) {
        let source = image.size
        guard source.width > 0, source.height > 0 else { return }
        let scale = max(bounds.width / source.width, bounds.height / source.height)
        let size = NSSize(width: source.width * scale, height: source.height * scale)
        let target = NSRect(x: (bounds.width - size.width) / 2,
                            y: (bounds.height - size.height) / 2,
                            width: size.width,
                            height: size.height)
        // `WallpaperView` is flipped, so a plain draw() paints the photo upside
        // down; asking it to respect the flipped context keeps it upright.
        image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1,
                   respectFlipped: true, hints: nil)
        (dark ? NSColor.black.withAlphaComponent(0.36) : NSColor.white.withAlphaComponent(0.30)).setFill()
        bounds.fill()
    }
}

// MARK: - Liquid glass

/// Liquid Glass chrome where the system supports it. Everything is optional: on
/// older macOS, or with the toggle off, the existing vibrant and solid layers
/// stay exactly as they were, so the app never depends on the new material.
enum Glass {

    static var isSupported: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    static var isActive: Bool { isSupported && AppearanceSettings.glassEnabled }

    static func make(radius: CGFloat, tint: NSColor?) -> NSView? {
        guard AppearanceSettings.glassEnabled else { return nil }
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = radius
            glass.tintColor = tint
            if #available(macOS 27.0, *) {
                glass.effectIsInteractive = false
            }
            glass.translatesAutoresizingMaskIntoConstraints = false
            return glass
        }
        return nil
    }
}

/// Draggable divider on the sidebar's trailing edge. It owns the width in
/// points and remembers it across launches.
final class SidebarResizer: NSView {

    /// Room the window's traffic lights need at the top leading edge. The
    /// hidden-sidebar toolbar already starts at this inset, and the rail is
    /// exactly this wide so the lights sit inside it: at the old 64 pt the
    /// zoom button straddled the rail's edge and crowded the back button.
    static let trafficLightInset: CGFloat = 84
    /// Narrow enough to be an icon rail: the sidebar keeps collapsing past the
    /// old floor instead of stopping at a text-sized minimum.
    static let compactWidth: CGFloat = trafficLightInset
    /// Below this the sidebar shows icons only; dragging snaps it to the rail.
    static let compactThreshold: CGFloat = 110
    static let minWidth: CGFloat = compactWidth
    static let maxWidth: CGFloat = 420
    static let defaultWidth: CGFloat = 248
    private static let widthKey = "sidebar.width"

    static var storedWidth: CGFloat {
        let value = UserDefaults.standard.double(forKey: widthKey)
        return value > 0 ? clamp(value) : defaultWidth
    }

    static func clamp(_ width: CGFloat) -> CGFloat {
        min(max(width, minWidth), maxWidth)
    }

    /// Snap on release: anything under the threshold becomes the icon rail,
    /// and the dead zone between rail and readable text becomes the minimum
    /// width that actually fits a title.
    static func snap(_ width: CGFloat) -> CGFloat {
        if width < compactThreshold { return compactWidth }
        if width < 150 { return 150 }
        return clamp(width)
    }

    static func store(_ width: CGFloat) {
        UserDefaults.standard.set(Double(width), forKey: widthKey)
    }

    /// Called continuously while dragging, so the window tracks the pointer.
    var onResize: ((CGFloat) -> Void)?
    var currentWidth: CGFloat = defaultWidth

    private var dragOriginX: CGFloat = 0
    private var dragWidth: CGFloat = 0
    private var isHovered = false
    private var isDragging = false
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    /// Global pointer x for an event. The window doesn't move during the drag —
    /// only this splitter does — so window coordinates converted to the screen
    /// give a stable origin.
    private func pointerX(_ event: NSEvent) -> CGFloat {
        guard let window else { return NSEvent.mouseLocation.x }
        return window.convertPoint(toScreen: event.locationInWindow).x
    }

    override func mouseDown(with event: NSEvent) {
        dragOriginX = pointerX(event)
        dragWidth = currentWidth
        isDragging = true
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let width = Self.clamp(dragWidth + (pointerX(event) - dragOriginX))
        guard abs(width - currentWidth) > 0.01 else { return }
        currentWidth = width
        onResize?(width)
    }

    override func mouseUp(with event: NSEvent) {
        isDragging = false
        let snapped = Self.snap(currentWidth)
        if abs(snapped - currentWidth) > 0.01 {
            currentWidth = snapped
            onResize?(snapped)
        }
        needsDisplay = true
        Self.store(currentWidth)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isDragging || isHovered else { return }
        let width: CGFloat = isDragging ? 3 : 2
        let bar = NSRect(x: (bounds.width - width) / 2,
                         y: bounds.insetBy(dx: 0, dy: 6).minY,
                         width: width,
                         height: max(0, bounds.height - 12))
        Theme.accent.withAlphaComponent(isDragging ? 0.55 : 0.28).setFill()
        NSBezierPath(roundedRect: bar, xRadius: width / 2, yRadius: width / 2).fill()
    }
}

/// Soft radial accent glow used behind the new-tab search field. Rasterising a
/// full-width radial gradient cost ~8.5 ms per paint (and again on every resize
/// step), so it is rendered once at half resolution and reused — the surface is
/// a blur, so upscaling is invisible and a repaint becomes one blit.
final class GlowView: NSView {

    private struct Cache {
        var size: CGSize = .zero
        var dark = false
        var image: NSImage?
    }

    private static var cache = Cache()

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        Self.cache = Cache()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width >= 8, bounds.height >= 8 else { return }
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let image: NSImage
        if let cached = Self.cache.image, Self.cache.dark == dark,
           abs(Self.cache.size.width - bounds.width) < 1,
           abs(Self.cache.size.height - bounds.height) < 1 {
            image = cached
        } else {
            image = Self.render(size: bounds.size, dark: dark)
            Self.cache = Cache(size: bounds.size, dark: dark, image: image)
        }
        image.draw(in: bounds)
    }

    private static func render(size: CGSize, dark: Bool) -> NSImage {
        let scale: CGFloat = 0.5
        let target = NSSize(width: max(2, size.width * scale), height: max(2, size.height * scale))
        let image = NSImage(size: target)
        image.lockFocus()
        defer { image.unlockFocus() }

        guard let ctx = NSGraphicsContext.current?.cgContext else { return image }
        let color = Theme.accent
        let colors = [color.withAlphaComponent(0.14).cgColor,
                      color.withAlphaComponent(0).cgColor] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: colors,
                                        locations: [0, 1]) else { return image }
        let center = CGPoint(x: target.width / 2, y: target.height)
        ctx.drawRadialGradient(gradient,
                               startCenter: center, startRadius: 0,
                               endCenter: center,
                               endRadius: max(target.width, target.height) * 0.62,
                               options: [])

        // The glow is blitted into a fixed-height band and the radial still has
        // a few percent of alpha where the band ends, which drew a hard step —
        // on the taller start page that step landed across the middle of the
        // screen. Ramp the cache out before its far edge so there is no seam.
        let fadeColors = [NSColor.white.withAlphaComponent(0).cgColor,
                          NSColor.white.cgColor,
                          NSColor.white.cgColor] as CFArray
        if let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: fadeColors,
                                 locations: [0, 0.45, 1]) {
            ctx.setBlendMode(.destinationIn)
            ctx.drawLinearGradient(fade,
                                   start: CGPoint(x: 0, y: 0),
                                   end: CGPoint(x: 0, y: target.height),
                                   options: [])
            ctx.setBlendMode(.normal)
        }
        return image
    }
}

/// Text field used everywhere; flat, no bezel, no focus ring noise.
final class FlatTextField: NSTextField {

    /// Browser-style behaviour: clicking an unfocused field selects the whole
    /// address so typing replaces it.
    var selectAllOnFirstClick = false

    override func mouseDown(with event: NSEvent) {
        let wasEditing = currentEditor() != nil && window?.firstResponder === currentEditor()
        super.mouseDown(with: event)
        if selectAllOnFirstClick, !wasEditing {
            currentEditor()?.selectAll(nil)
        }
    }
}
