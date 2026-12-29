import AppKit
import CoreGraphics

enum FurTextureGenerator {
    /// Soft mottled silver-grey chinchilla fur texture for Fondue (ฟองดู)
    static func makeFondueFurTexture(size: Int = 256) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        guard let ctx = NSGraphicsContext.current?.cgContext else {
            image.unlockFocus()
            return image
        }

        // Base warm silver-grey coat
        ctx.setFillColor(NSColor(calibratedRed: 0.62, green: 0.61, blue: 0.63, alpha: 1.0).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

        // Deterministic PRNG for consistent natural fur mottling
        var seed: UInt64 = 0xF0AD0E123456
        func nextRand() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((seed >> 33) & 0xFFFF) / CGFloat(0xFFFF)
        }

        // Soft fur patches (chinchilla / agouti mottling)
        for _ in 0..<260 {
            let x = nextRand() * CGFloat(size)
            let y = nextRand() * CGFloat(size)
            let r = 8 + nextRand() * 24
            let tone = 0.44 + nextRand() * 0.34
            let warmShift = (nextRand() - 0.5) * 0.04
            ctx.setFillColor(NSColor(calibratedRed: tone + warmShift, green: tone, blue: tone + 0.015, alpha: 0.22).cgColor)
            ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 1.4))
        }

        // Fine hair strokes
        ctx.setLineWidth(1.2)
        for _ in 0..<900 {
            let x = nextRand() * CGFloat(size)
            let y = nextRand() * CGFloat(size)
            let len = 5 + nextRand() * 10
            let angle = (nextRand() - 0.5) * 0.5 + .pi / 2
            let tone = 0.36 + nextRand() * 0.46
            ctx.setStrokeColor(NSColor(calibratedRed: tone, green: tone, blue: tone + 0.02, alpha: 0.28).cgColor)
            ctx.move(to: CGPoint(x: x, y: y))
            ctx.addLine(to: CGPoint(x: x + cos(angle) * len, y: y + sin(angle) * len))
            ctx.strokePath()
        }

        image.unlockFocus()
        return image
    }

    /// Darker gradient ear texture for Fondue's lop ears (darker charcoal tips)
    static func makeFondueEarTexture(size: Int = 256) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        guard let ctx = NSGraphicsContext.current?.cgContext else {
            image.unlockFocus()
            return image
        }

        let colors = [
            NSColor(calibratedRed: 0.28, green: 0.27, blue: 0.30, alpha: 1.0).cgColor, // dark tip
            NSColor(calibratedRed: 0.46, green: 0.45, blue: 0.48, alpha: 1.0).cgColor,
            NSColor(calibratedRed: 0.64, green: 0.63, blue: 0.65, alpha: 1.0).cgColor  // lighter base
        ] as CFArray
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 0.45, 1.0]) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: 0, y: CGFloat(size)),
                options: []
            )
        }

        var seed: UInt64 = 0xEA4F0AD
        func nextRand() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((seed >> 33) & 0xFFFF) / CGFloat(0xFFFF)
        }
        ctx.setLineWidth(1.0)
        for _ in 0..<450 {
            let x = nextRand() * CGFloat(size)
            let y = nextRand() * CGFloat(size)
            let tone = 0.25 + nextRand() * 0.45
            ctx.setStrokeColor(NSColor(calibratedRed: tone, green: tone, blue: tone + 0.02, alpha: 0.22).cgColor)
            ctx.move(to: CGPoint(x: x, y: y))
            ctx.addLine(to: CGPoint(x: x + (nextRand() - 0.5) * 3, y: y + 7))
            ctx.strokePath()
        }

        image.unlockFocus()
        return image
    }

    /// Creamy fluffy white fur texture for Fergie (เฟอกี้)
    static func makeFergieFurTexture(size: Int = 256) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        guard let ctx = NSGraphicsContext.current?.cgContext else {
            image.unlockFocus()
            return image
        }

        // Warm creamy-white base
        ctx.setFillColor(NSColor(calibratedRed: 0.98, green: 0.96, blue: 0.93, alpha: 1.0).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

        var seed: UInt64 = 0xFE461E778899
        func nextRand() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((seed >> 33) & 0xFFFF) / CGFloat(0xFFFF)
        }

        // Soft warm cream/ivory clouds
        for _ in 0..<220 {
            let x = nextRand() * CGFloat(size)
            let y = nextRand() * CGFloat(size)
            let r = 10 + nextRand() * 24
            let cream = 0.91 + nextRand() * 0.09
            ctx.setFillColor(NSColor(calibratedRed: cream, green: cream - 0.025, blue: cream - 0.06, alpha: 0.22).cgColor)
            ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 1.6))
        }

        // Fluffy fine white/cream fur strokes
        ctx.setLineWidth(1.3)
        for _ in 0..<800 {
            let x = nextRand() * CGFloat(size)
            let y = nextRand() * CGFloat(size)
            let len = 6 + nextRand() * 11
            let angle = (nextRand() - 0.5) * 0.7 + .pi / 2
            let bright = 0.90 + nextRand() * 0.10
            ctx.setStrokeColor(NSColor(calibratedRed: bright, green: bright - 0.02, blue: bright - 0.05, alpha: 0.30).cgColor)
            ctx.move(to: CGPoint(x: x, y: y))
            ctx.addLine(to: CGPoint(x: x + cos(angle) * len, y: y + sin(angle) * len))
            ctx.strokePath()
        }

        image.unlockFocus()
        return image
    }

    /// Soft radial shadow disc for grounding bunnies on the macOS desktop
    static func makeSoftShadowTexture(size: Int = 128) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        guard let ctx = NSGraphicsContext.current?.cgContext else {
            image.unlockFocus()
            return image
        }

        ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))
        let colors = [
            NSColor(calibratedWhite: 0.0, alpha: 0.34).cgColor,
            NSColor(calibratedWhite: 0.0, alpha: 0.16).cgColor,
            NSColor(calibratedWhite: 0.0, alpha: 0.0).cgColor
        ] as CFArray
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let center = CGPoint(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 0.55, 1.0]) {
            ctx.drawRadialGradient(
                gradient,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: CGFloat(size) / 2,
                options: []
            )
        }

        image.unlockFocus()
        return image
    }

    private static let badgeLock = NSLock()
    private static var badgeCache: [String: NSImage] = [:]

    /// Pre-warm all badge textures on the main thread so render-thread badge spawns never call NSImage.lockFocus()!
    static func prewarmBadgeTextures() {
        let presets: [(String, NSColor)] = [
            ("♥", NSColor(calibratedRed: 1.0, green: 0.36, blue: 0.56, alpha: 1.0)),
            ("♥", NSColor(calibratedRed: 1.0, green: 0.45, blue: 0.42, alpha: 1.0)),
            ("♥", NSColor(calibratedRed: 1.0, green: 0.45, blue: 0.65, alpha: 0.95)),
            ("♥", NSColor(calibratedRed: 1.0, green: 0.50, blue: 0.68, alpha: 1.0)),
            ("♥", NSColor(calibratedRed: 1.0, green: 0.50, blue: 0.72, alpha: 1.0)),
            ("♥", NSColor(calibratedRed: 1.0, green: 0.58, blue: 0.78, alpha: 1.0)),
            ("♥", NSColor(calibratedRed: 0.42, green: 0.85, blue: 0.62, alpha: 1.0)),
            ("✨", NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.25, alpha: 1.0)),
            ("✨", NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.35, alpha: 1.0)),
            ("✨", NSColor(calibratedRed: 1.0, green: 0.68, blue: 0.78, alpha: 1.0)),
            ("✨", NSColor(calibratedRed: 1.0, green: 0.58, blue: 0.78, alpha: 1.0)),
            ("✨", NSColor(calibratedRed: 0.52, green: 0.84, blue: 1.0, alpha: 1.0)),
            ("✨", NSColor(calibratedRed: 0.45, green: 0.88, blue: 0.72, alpha: 1.0)),
            ("zZ", NSColor(calibratedRed: 0.56, green: 0.72, blue: 1.0, alpha: 0.95)),
            ("zZ", NSColor(calibratedRed: 0.62, green: 0.76, blue: 1.0, alpha: 0.90)),
            ("zZ", NSColor(calibratedRed: 0.66, green: 0.80, blue: 1.0, alpha: 0.85)),
            ("~", NSColor(calibratedRed: 0.98, green: 0.65, blue: 0.72, alpha: 0.95)),
            ("!", NSColor(calibratedRed: 1.0, green: 0.45, blue: 0.42, alpha: 1.0)),
            ("!", NSColor(calibratedRed: 1.0, green: 0.28, blue: 0.45, alpha: 1.0)),
            ("💢", NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.42, alpha: 1.0)),
            ("💢", NSColor(calibratedRed: 1.0, green: 0.35, blue: 0.35, alpha: 1.0)),
            ("💨", NSColor(calibratedRed: 0.72, green: 0.88, blue: 1.0, alpha: 1.0)),
            ("💨", NSColor(calibratedRed: 0.82, green: 0.78, blue: 0.74, alpha: 0.90)),
            ("💩", NSColor(calibratedRed: 0.55, green: 0.38, blue: 0.24, alpha: 1.0)),
            ("💧", NSColor(calibratedRed: 0.98, green: 0.82, blue: 0.28, alpha: 1.0)),
            ("😳", NSColor(calibratedRed: 1.0, green: 0.65, blue: 0.65, alpha: 1.0)),
            ("♪", NSColor(calibratedRed: 1.0, green: 0.48, blue: 0.70, alpha: 1.0)),
            ("💕", NSColor(calibratedRed: 1.0, green: 0.38, blue: 0.58, alpha: 1.0)),
            ("💕", NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.64, alpha: 1.0)),
            ("💕", NSColor(calibratedRed: 1.0, green: 0.44, blue: 0.62, alpha: 1.0)),
            ("💕", NSColor(calibratedRed: 1.0, green: 0.46, blue: 0.68, alpha: 1.0)),
            ("💦", NSColor(calibratedRed: 1.0, green: 0.44, blue: 0.62, alpha: 1.0))
        ]
        for (txt, col) in presets {
            _ = makeBadgeTexture(text: txt, color: col)
        }
    }

    /// Cached cute floating text/emoji badge texture (thread-safe lookup after prewarm)
    static func makeBadgeTexture(text: String, color: NSColor, size: Int = 96) -> NSImage {
        let key = "\(text)_\(size)"
        badgeLock.lock()
        if let cached = badgeCache[key] {
            badgeLock.unlock()
            return cached
        }
        badgeLock.unlock()

        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        NSColor.clear.setFill()
        NSRect(x: 0, y: 0, width: size, height: size).fill()

        let font = NSFont.systemFont(ofSize: CGFloat(size) * 0.62, weight: .bold)
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowBlurRadius = 5
        shadow.shadowOffset = NSSize(width: 0, height: -2)

        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .shadow: shadow
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let bounds = str.size()
        let drawPoint = NSPoint(
            x: (CGFloat(size) - bounds.width) / 2,
            y: (CGFloat(size) - bounds.height) / 2
        )
        str.draw(at: drawPoint)
        image.unlockFocus()

        badgeLock.lock()
        badgeCache[key] = image
        badgeLock.unlock()
        return image
    }
}
