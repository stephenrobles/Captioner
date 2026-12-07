// Draws the App Store screenshots for iPhone, iPad, iPhone Duo and the Mac: a headline over each, and
// the app in Apple's device frames (a window, on the Mac), on a dark purple taken from the icon. Asked for by Stephen on 2026-12-05, in the
// style of WaveCast's store pages (a headline at the top, the device running off the bottom edge).
//
//     cd Marketing && swift make-store-shots.swift
//
// Reads AppStore/iPhone-iPad/framed/ (the captures in raw/, put in their devices by the Frames
// CLI: see the README there) and writes AppStore/iPhone-iPad/iphone-0N.png (1320 × 2868) and
// ipad-0N.png (2064 × 2752). The Mac pages (AppStore/Mac/mac-0N.png, 2880 × 1800) are drawn from
// the window captures in AppStore/Mac/raw/, and the iPhone Duo pages (AppStore/iPhone-Duo/duo-0N.png,
// 2853 × 2007) from AppStore/iPhone-Duo/framed/. A set whose captures are missing is skipped.
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
let folder = "AppStore/iPhone-iPad"

func load(_ path: String) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fatalError("missing \(path)") }
    return image
}

/// A device in its frame on a clear background, cut down to the device itself.
func framed(_ name: String, in folder: String = folder) -> CGImage {
    let image = load("\(folder)/framed/\(name)_framed.png")
    let w = image.width, h = image.height
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: sRGB,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    var minX = w, minY = h, maxX = -1, maxY = -1
    for y in 0..<h {
        for x in 0..<w where pixels[(y * w + x) * 4 + 3] > 24 {
            if x < minX { minX = x }
            if x > maxX { maxX = x }
            if y < minY { minY = y }
            if y > maxY { maxY = y }
        }
    }
    // The bitmap's rows run bottom-up; cropping counts from the top.
    guard maxX > minX, maxY > minY,
          let cut = image.cropping(to: CGRect(x: minX, y: h - 1 - maxY, width: maxX - minX + 1, height: maxY - minY + 1)) else { return image }
    return cut
}

final class Canvas {
    let w: Int, h: Int
    let ctx: CGContext
    init(_ w: Int, _ h: Int) {
        self.w = w; self.h = h
        ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.interpolationQuality = .high
    }
    /// A top-left rect in CoreGraphics' own (bottom-left) terms.
    func cg(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: CGFloat(h) - r.maxY, width: r.width, height: r.height) }
    func cg(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: CGFloat(h) - p.y) }

    /// The icon's purples, darkened, top to bottom, with soft glows of its magenta and violet.
    func background() {
        func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
            NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
        }
        let g = CGGradient(colorsSpace: sRGB, colors: [color(0x1C0A2E).cgColor, color(0x3D1263).cgColor, color(0x150826).cgColor] as CFArray, locations: [0, 0.55, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: CGFloat(h)), end: CGPoint(x: 0, y: 0), options: [])
        func glow(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ hex: Int, _ alpha: CGFloat) {
            let halo = CGGradient(colorsSpace: sRGB, colors: [color(hex, alpha).cgColor, color(hex, 0).cgColor] as CFArray, locations: [0, 1])!
            let p = cg(CGPoint(x: x, y: y))
            ctx.drawRadialGradient(halo, startCenter: p, startRadius: 0, endCenter: p, endRadius: radius, options: [])
        }
        let W = CGFloat(w), H = CGFloat(h)
        glow(W * 0.08, H * 0.62, W * 0.55, 0xD623B9, 0.34)
        glow(W * 0.95, H * 0.80, W * 0.50, 0x9B5CF6, 0.26)
        glow(W * 0.50, H * 0.18, W * 0.60, 0x6D28D9, 0.34)
    }

    /// Lines of text, centred, each as large as `size` allows within `width`; returns the bottom.
    @discardableResult
    func headline(_ lines: [String], size: CGFloat, top: CGFloat, width: CGFloat) -> CGFloat {
        func line(_ text: String, _ size: CGFloat) -> CTLine {
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: .bold),
                                                        NSAttributedString.Key(kCTForegroundColorAttributeName as String): NSColor.white.cgColor, .kern: -size * 0.025]
            return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        }
        var size = size
        while size > 20, lines.contains(where: { CTLineGetTypographicBounds(line($0, size), nil, nil, nil) > Double(width) }) { size -= 2 }
        var y = top
        for text in lines {
            let l = line(text, size)
            var ascent: CGFloat = 0, descent: CGFloat = 0
            let lw = CGFloat(CTLineGetTypographicBounds(l, &ascent, &descent, nil))
            ctx.textPosition = cg(CGPoint(x: (CGFloat(w) - lw) / 2, y: y + ascent))
            CTLineDraw(l, ctx)
            y += size * 1.06
        }
        return y
    }

    /// The app's icon and name, side by side, centred, above the first headline.
    func brandMark(top: CGFloat, iconSize: CGFloat) -> CGFloat {
        let icon = load("../CaptionerMobile/Assets.xcassets/AppIcon.appiconset/icon_ios_1024.png")
        let name = NSAttributedString(string: "Captioner", attributes: [.font: NSFont.systemFont(ofSize: iconSize * 0.52, weight: .semibold),
                                                                      NSAttributedString.Key(kCTForegroundColorAttributeName as String): NSColor(white: 1, alpha: 0.92).cgColor])
        let l = CTLineCreateWithAttributedString(name)
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let lw = CGFloat(CTLineGetTypographicBounds(l, &ascent, &descent, nil))
        let gap = iconSize * 0.3, total = iconSize + gap + lw
        let left = (CGFloat(w) - total) / 2
        let rect = CGRect(x: left, y: top, width: iconSize, height: iconSize)
        let path = CGPath(roundedRect: cg(rect), cornerWidth: iconSize * 0.2237, cornerHeight: iconSize * 0.2237, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -iconSize * 0.09), blur: iconSize * 0.25, color: NSColor.black.withAlphaComponent(0.35).cgColor)
        ctx.addPath(path); ctx.setFillColor(NSColor(white: 0.1, alpha: 1).cgColor); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        ctx.draw(icon, in: cg(rect))
        ctx.restoreGState()
        ctx.textPosition = cg(CGPoint(x: left + iconSize + gap, y: top + iconSize / 2 + (ascent - descent) / 2))
        CTLineDraw(l, ctx)
        return top + iconSize
    }

    /// A framed device `width` wide, its top at `top`, centred on `x`, with the shadow it throws.
    func device(_ image: CGImage, x: CGFloat, top: CGFloat, width: CGFloat) {
        let rect = CGRect(x: x - width / 2, y: top, width: width, height: width * CGFloat(image.height) / CGFloat(image.width))
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -width * 0.03), blur: width * 0.08, color: NSColor.black.withAlphaComponent(0.45).cgColor)
        ctx.draw(image, in: cg(rect))
        ctx.restoreGState()
    }

    func save(_ path: String) {
        let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        print("wrote \(path) \(w)x\(h)")
    }
}

let headlines = [
    ["Animated captions,", "word by word"],
    ["Fifteen styles,", "all yours to change"],
    ["Fix the words,", "retime on a timeline"],
    ["Save projects,", "pick up where you left off"],
]

let phone = (editor: framed("iphone-editor"), gallery: framed("iphone-gallery"), style: framed("iphone-style"),
             headline: framed("iphone-headline"), save: framed("iphone-save"), home: framed("iphone-home"))
let pad = (editor: framed("ipad-editor"), gallery: framed("ipad-gallery"), headline: framed("ipad-headline"), home: framed("ipad-home"))

// MARK: - iPhone, 1320 × 2868

do {
    let W: CGFloat = 1320
    func page(_ n: Int, draw: (Canvas, CGFloat) -> Void) {
        let c = Canvas(1320, 2868)
        c.background()
        var top: CGFloat = 230
        if n == 1 { top = c.brandMark(top: 170, iconSize: 120) + 70 }
        let bottom = c.headline(headlines[n - 1], size: 112, top: top, width: W - 140)
        draw(c, bottom + 90)
        c.save("\(folder)/iphone-0\(n).png")
    }
    page(1) { c, top in c.device(phone.editor, x: W / 2, top: top, width: 1040) }
    page(2) { c, top in
        c.device(phone.gallery, x: W * 0.33, top: top, width: 820)
        c.device(phone.style, x: W * 0.67, top: top + 170, width: 820)
    }
    page(3) { c, top in
        c.device(pad.headline, x: W * 0.70, top: top, width: 1240)
        c.device(phone.headline, x: W * 0.30, top: top + 280, width: 640)
    }
    page(4) { c, top in
        c.device(phone.save, x: W * 0.33, top: top, width: 820)
        c.device(phone.home, x: W * 0.67, top: top + 170, width: 820)
    }
}

// MARK: - iPad, 2064 × 2752

do {
    let W: CGFloat = 2064
    func page(_ n: Int, draw: (Canvas, CGFloat) -> Void) {
        let c = Canvas(2064, 2752)
        c.background()
        var top: CGFloat = 200
        if n == 1 { top = c.brandMark(top: 150, iconSize: 130) + 70 }
        let bottom = c.headline(headlines[n - 1], size: 132, top: top, width: W - 360)
        draw(c, bottom + 100)
        c.save("\(folder)/ipad-0\(n).png")
    }
    page(1) { c, top in c.device(pad.editor, x: W / 2, top: top, width: 1720) }
    page(2) { c, top in
        c.device(pad.gallery, x: W * 0.44, top: top, width: 1560)
        c.device(phone.style, x: W * 0.78, top: top + 520, width: 700)
    }
    page(3) { c, top in
        c.device(pad.headline, x: W * 0.58, top: top, width: 1560)
        c.device(phone.headline, x: W * 0.20, top: top + 500, width: 640)
    }
    page(4) { c, top in
        c.device(pad.home, x: W * 0.44, top: top, width: 1560)
        c.device(phone.save, x: W * 0.78, top: top + 520, width: 700)
    }
}

// MARK: - Mac, 2880 × 1800

// One line of headline, and the app's window (captured with `screencapture -o -l`, so its corners
// are clear and it has no shadow of its own) running off the bottom edge.
if FileManager.default.fileExists(atPath: "AppStore/Mac/raw/editor.png") {
    let W: CGFloat = 2880
    let lines = ["Animated captions, word by word", "Fifteen styles, all yours to change",
                 "Fix the words, retime on a timeline", "Save projects, pick up where you left off"]
    for (n, name) in ["editor", "gallery", "timeline", "home"].enumerated() {
        let c = Canvas(2880, 1800)
        c.background()
        var top: CGFloat = 120
        if n == 0 { top = c.brandMark(top: 80, iconSize: 104) + 44 }
        let bottom = c.headline([lines[n]], size: 118, top: top, width: W - 400)
        c.device(load("AppStore/Mac/raw/\(name).png"), x: W / 2, top: bottom + 70, width: n == 0 ? 2300 : 2440)
        c.save("AppStore/Mac/mac-0\(n + 1).png")
    }
}

// MARK: - iPhone Duo, 2853 × 2007 (the inner display, unfolded)

if FileManager.default.fileExists(atPath: "AppStore/iPhone-Duo/framed/editor_framed.png") {
    let W: CGFloat = 2853
    let lines = ["Animated captions, word by word", "Fifteen styles, all yours to change",
                 "Fix the words, retime on a timeline", "Save projects, pick up where you left off"]
    for (n, name) in ["editor", "gallery", "timeline", "home"].enumerated() {
        let c = Canvas(2853, 2007)
        c.background()
        var top: CGFloat = 130
        if n == 0 { top = c.brandMark(top: 90, iconSize: 110) + 48 }
        let bottom = c.headline([lines[n]], size: 124, top: top, width: W - 400)
        c.device(framed(name, in: "AppStore/iPhone-Duo"), x: W / 2, top: bottom + 80, width: n == 0 ? 2300 : 2480)
        c.save("AppStore/iPhone-Duo/duo-0\(n + 1).png")
    }
}
