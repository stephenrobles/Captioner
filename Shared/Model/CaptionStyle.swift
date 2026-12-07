import CoreGraphics
import Foundation

/// A color that can live in UserDefaults and cross threads; converted to CGColor when drawing.
nonisolated struct RGBAColor: Codable, Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    init(_ hex: UInt32, alpha: Double = 1) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, alpha: alpha)
    }

    init(cgColor: CGColor) {
        let srgb = cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil) ?? cgColor
        let c = srgb.components ?? [0, 0, 0, 1]
        if c.count >= 4 {
            self.init(red: c[0], green: c[1], blue: c[2], alpha: c[3])
        } else if c.count >= 2 {
            self.init(red: c[0], green: c[0], blue: c[0], alpha: c[1])
        } else {
            self.init(red: 0, green: 0, blue: 0, alpha: 1)
        }
    }

    var cgColor: CGColor {
        CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    func withAlpha(_ alpha: Double) -> RGBAColor {
        RGBAColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    static let white = RGBAColor(0xFFFFFF)
    static let black = RGBAColor(0x000000)
    static let clear = RGBAColor(0x000000, alpha: 0)
}

nonisolated enum FontDesign: String, Codable, CaseIterable, Sendable {
    case sansSerif, rounded, serif, monospaced

    var title: String {
        switch self {
        case .sansSerif: "Sans Serif"
        case .rounded: "Rounded"
        case .serif: "Serif"
        case .monospaced: "Monospaced"
        }
    }
}

/// Which typeface a style uses.
nonisolated enum FontChoice: Codable, Hashable, Sendable {
    /// The system font in one of its designs.
    case system(FontDesign)
    /// A font family installed on this Mac.
    case installed(family: String)
    /// A font file added to Captioner, by file name inside the app's Fonts folder.
    case custom(fileName: String)

    var title: String {
        switch self {
        case .system(let design): design.title
        case .installed(let family): family
        case .custom(let fileName): (fileName as NSString).deletingPathExtension
        }
    }

    // MARK: - Codable

    // Two forms. Saved styles in the app's settings keep the form Swift has always written,
    // {"system":{"_0":"sansSerif"}}. Project files use the form Captioner for Android shares,
    // {"type":"system","design":"sansSerif"}. Either one can be read anywhere.

    private enum SettingsKeys: String, CodingKey { case system, installed, custom }
    private enum SystemKeys: String, CodingKey { case design = "_0" }
    private enum InstalledKeys: String, CodingKey { case family }
    private enum CustomKeys: String, CodingKey { case fileName }
    private enum ProjectKeys: String, CodingKey { case type, design, family, fileName }

    init(from decoder: Decoder) throws {
        let project = try decoder.container(keyedBy: ProjectKeys.self)
        if let type = try project.decodeIfPresent(String.self, forKey: .type) {
            switch type {
            case "installed": self = .installed(family: try project.decode(String.self, forKey: .family))
            case "custom": self = .custom(fileName: try project.decode(String.self, forKey: .fileName))
            default: self = .system(try project.decodeIfPresent(FontDesign.self, forKey: .design) ?? .sansSerif)
            }
            return
        }
        let c = try decoder.container(keyedBy: SettingsKeys.self)
        if c.contains(.installed) {
            self = .installed(family: try c.nestedContainer(keyedBy: InstalledKeys.self, forKey: .installed).decode(String.self, forKey: .family))
        } else if c.contains(.custom) {
            self = .custom(fileName: try c.nestedContainer(keyedBy: CustomKeys.self, forKey: .custom).decode(String.self, forKey: .fileName))
        } else {
            self = .system(try c.nestedContainer(keyedBy: SystemKeys.self, forKey: .system).decode(FontDesign.self, forKey: .design))
        }
    }

    func encode(to encoder: Encoder) throws {
        if encoder.userInfo[.projectFile] as? Bool == true {
            var c = encoder.container(keyedBy: ProjectKeys.self)
            switch self {
            case .system(let design):
                try c.encode("system", forKey: .type)
                try c.encode(design, forKey: .design)
            case .installed(let family):
                try c.encode("installed", forKey: .type)
                try c.encode(family, forKey: .family)
            case .custom(let fileName):
                try c.encode("custom", forKey: .type)
                try c.encode(fileName, forKey: .fileName)
            }
            return
        }
        var c = encoder.container(keyedBy: SettingsKeys.self)
        switch self {
        case .system(let design):
            var nested = c.nestedContainer(keyedBy: SystemKeys.self, forKey: .system)
            try nested.encode(design, forKey: .design)
        case .installed(let family):
            var nested = c.nestedContainer(keyedBy: InstalledKeys.self, forKey: .installed)
            try nested.encode(family, forKey: .family)
        case .custom(let fileName):
            var nested = c.nestedContainer(keyedBy: CustomKeys.self, forKey: .custom)
            try nested.encode(fileName, forKey: .fileName)
        }
    }
}

nonisolated enum FontWeight: String, Codable, CaseIterable, Sendable {
    case regular, medium, semibold, bold, heavy, black

    var title: String { rawValue.capitalized }

    /// Core Text's weight trait: -1…1, where 0 is regular and 0.62 is black.
    var traitValue: Double {
        switch self {
        case .regular: 0
        case .medium: 0.23
        case .semibold: 0.3
        case .bold: 0.4
        case .heavy: 0.56
        case .black: 0.62
        }
    }
}

nonisolated enum LetterCase: String, Codable, CaseIterable, Sendable {
    case asSpoken, uppercase, lowercase

    var title: String {
        switch self {
        case .asSpoken: "As spoken"
        case .uppercase: "UPPERCASE"
        case .lowercase: "lowercase"
        }
    }

    func apply(to text: String) -> String {
        switch self {
        case .asSpoken: text
        case .uppercase: text.uppercased()
        case .lowercase: text.lowercased()
        }
    }
}

/// How the word being spoken stands out.
nonisolated enum HighlightKind: String, Codable, CaseIterable, Sendable {
    case none, box, color, underline

    var title: String {
        switch self {
        case .none: "None"
        case .box: "Box behind word"
        case .color: "Text color"
        case .underline: "Underline"
        }
    }
}

/// Everything about how captions look. Sizes are fractions of the font size (which itself is a
/// fraction of the frame), so a style looks the same on a 1080p export and a 4K one.
nonisolated struct CaptionStyle: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var name: String

    var font: FontChoice = .system(.sansSerif)
    var weight: FontWeight = .bold
    /// Font size as a fraction of the frame's shorter side.
    var sizeScale: Double = 0.05
    var letterCase: LetterCase = .asSpoken
    /// Tracking in ems.
    var letterSpacing: Double = 0
    /// Extra space between lines as a fraction of the font size.
    var lineSpacing: Double = 0.18

    var textColor: RGBAColor = .white
    /// Outline thickness as a fraction of the font size; 0 for none.
    var strokeWidth: Double = 0
    var strokeColor: RGBAColor = .black
    /// Shadow blur as a fraction of the font size; 0 for none.
    var shadowRadius: Double = 0.08
    var shadowOpacity: Double = 0.5
    var shadowColor: RGBAColor = .black

    var highlight: HighlightKind = .box
    var activeTextColor: RGBAColor = .white
    /// Box or underline color.
    var highlightColor: RGBAColor = RGBAColor(0xD623B9)
    /// Scales the active word up briefly as it is spoken.
    var popActiveWord: Bool = false

    var lineBackground: Bool = false
    var lineBackgroundColor: RGBAColor = RGBAColor(0x000000, alpha: 0.7)
    /// Corner radius for boxes as a fraction of the font size.
    var cornerRadius: Double = 0.22

    /// Words appear one by one as they are spoken instead of the whole caption at once.
    var progressiveReveal: Bool = false
    /// Only the word being spoken is on screen, one word at a time.
    var singleWord: Bool = false
    /// Evens out the lines of a caption that wraps, so it never ends on one word by itself.
    var balanceLines: Bool = true

    var grouping: CaptionGrouping = CaptionGrouping()

    /// Text colors for speakers 1…4 once speakers have been identified; unlabelled captions
    /// (a voiceover) keep `textColor`. Broadcast convention: yellow, cyan, green, magenta.
    var speakerColors: [RGBAColor] = Self.defaultSpeakerColors

    static let defaultSpeakerColors = [RGBAColor(0xFFD60A), RGBAColor(0x64D2FF), RGBAColor(0x30D158), RGBAColor(0xFF6EDC)]
    static let maxSpeakers = 4

    /// The color a caption's text is drawn in: the speaker's, or the plain text color.
    func textColor(forSpeaker speaker: Int?) -> RGBAColor {
        guard let speaker, speaker >= 1, speaker <= speakerColors.count else { return textColor }
        return speakerColors[speaker - 1]
    }

    var isMultiline: Bool { !singleWord && grouping.maxLines > 1 }

    /// The gallery category this style belongs to.
    var layoutName: String {
        if singleWord { return "Single word" }
        return isMultiline ? "Multiline" : "Monoline"
    }

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case id, name, font, weight, sizeScale, letterCase, letterSpacing, lineSpacing
        case textColor, strokeWidth, strokeColor, shadowRadius, shadowOpacity, shadowColor
        case highlight, activeTextColor, highlightColor, popActiveWord
        case lineBackground, lineBackgroundColor, cornerRadius
        case progressiveReveal, singleWord, grouping, speakerColors, balanceLines
    }

    /// Styles saved by an earlier version lack the keys added since; each one falls back to its
    /// default so a saved style or the default style is never lost on upgrade.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        font = try c.decodeIfPresent(FontChoice.self, forKey: .font) ?? font
        weight = try c.decodeIfPresent(FontWeight.self, forKey: .weight) ?? weight
        sizeScale = try c.decodeIfPresent(Double.self, forKey: .sizeScale) ?? sizeScale
        letterCase = try c.decodeIfPresent(LetterCase.self, forKey: .letterCase) ?? letterCase
        letterSpacing = try c.decodeIfPresent(Double.self, forKey: .letterSpacing) ?? letterSpacing
        lineSpacing = try c.decodeIfPresent(Double.self, forKey: .lineSpacing) ?? lineSpacing
        textColor = try c.decodeIfPresent(RGBAColor.self, forKey: .textColor) ?? textColor
        strokeWidth = try c.decodeIfPresent(Double.self, forKey: .strokeWidth) ?? strokeWidth
        strokeColor = try c.decodeIfPresent(RGBAColor.self, forKey: .strokeColor) ?? strokeColor
        shadowRadius = try c.decodeIfPresent(Double.self, forKey: .shadowRadius) ?? shadowRadius
        shadowOpacity = try c.decodeIfPresent(Double.self, forKey: .shadowOpacity) ?? shadowOpacity
        shadowColor = try c.decodeIfPresent(RGBAColor.self, forKey: .shadowColor) ?? shadowColor
        highlight = try c.decodeIfPresent(HighlightKind.self, forKey: .highlight) ?? highlight
        activeTextColor = try c.decodeIfPresent(RGBAColor.self, forKey: .activeTextColor) ?? activeTextColor
        highlightColor = try c.decodeIfPresent(RGBAColor.self, forKey: .highlightColor) ?? highlightColor
        popActiveWord = try c.decodeIfPresent(Bool.self, forKey: .popActiveWord) ?? popActiveWord
        lineBackground = try c.decodeIfPresent(Bool.self, forKey: .lineBackground) ?? lineBackground
        lineBackgroundColor = try c.decodeIfPresent(RGBAColor.self, forKey: .lineBackgroundColor) ?? lineBackgroundColor
        cornerRadius = try c.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? cornerRadius
        progressiveReveal = try c.decodeIfPresent(Bool.self, forKey: .progressiveReveal) ?? progressiveReveal
        singleWord = try c.decodeIfPresent(Bool.self, forKey: .singleWord) ?? singleWord
        grouping = try c.decodeIfPresent(CaptionGrouping.self, forKey: .grouping) ?? grouping
        balanceLines = try c.decodeIfPresent(Bool.self, forKey: .balanceLines) ?? balanceLines
        var colors = try c.decodeIfPresent([RGBAColor].self, forKey: .speakerColors) ?? Self.defaultSpeakerColors
        while colors.count < Self.maxSpeakers { colors.append(Self.defaultSpeakerColors[colors.count]) }
        speakerColors = Array(colors.prefix(Self.maxSpeakers))
    }

    // MARK: - Presets

    static let `default` = presets[0]

    static func preset(id: String) -> CaptionStyle? {
        presets.first { $0.id == id }
    }

    static let presets: [CaptionStyle] = [
        {
            var s = CaptionStyle(id: "highlight", name: "Highlight")
            s.font = .system(.sansSerif)
            s.weight = .bold
            s.highlight = .box
            s.highlightColor = RGBAColor(0xD623B9)
            s.grouping = CaptionGrouping(maxWordsPerLine: 5, maxLines: 1, maxCharactersPerLine: 24, maxDuration: 4, pauseBreak: 0.8)
            return s
        }(),
        {
            var s = CaptionStyle(id: "outline", name: "Outline")
            s.weight = .black
            s.strokeWidth = 0.09
            s.shadowRadius = 0
            s.highlight = .color
            s.activeTextColor = RGBAColor(0xFFD60A)
            s.grouping = CaptionGrouping(maxWordsPerLine: 4, maxLines: 1, maxCharactersPerLine: 22, maxDuration: 4, pauseBreak: 0.8)
            return s
        }(),
        {
            var s = CaptionStyle(id: "boxed", name: "Boxed")
            s.weight = .bold
            s.shadowRadius = 0
            s.lineBackground = true
            s.lineBackgroundColor = RGBAColor(0x000000, alpha: 0.78)
            s.highlight = .color
            s.activeTextColor = RGBAColor(0xFFD60A)
            s.cornerRadius = 0.3
            s.grouping = CaptionGrouping(maxWordsPerLine: 5, maxLines: 1, maxCharactersPerLine: 24, maxDuration: 4, pauseBreak: 0.8)
            return s
        }(),
        {
            var s = CaptionStyle(id: "pop", name: "Pop")
            s.weight = .black
            s.strokeWidth = 0.06
            s.shadowRadius = 0.1
            s.highlight = .color
            s.activeTextColor = RGBAColor(0xFFD60A)
            s.popActiveWord = true
            s.grouping = CaptionGrouping(maxWordsPerLine: 3, maxLines: 1, maxCharactersPerLine: 18, maxDuration: 3, pauseBreak: 0.7)
            return s
        }(),
        {
            var s = CaptionStyle(id: "rounded", name: "Bubble")
            s.font = .system(.rounded)
            s.weight = .black
            s.strokeWidth = 0.1
            s.shadowRadius = 0
            s.highlight = .box
            s.highlightColor = RGBAColor(0x0A84FF)
            s.cornerRadius = 0.35
            s.popActiveWord = true
            s.grouping = CaptionGrouping(maxWordsPerLine: 3, maxLines: 1, maxCharactersPerLine: 18, maxDuration: 3, pauseBreak: 0.7)
            return s
        }(),
        {
            var s = CaptionStyle(id: "headline", name: "Headline")
            s.weight = .black
            s.letterCase = .uppercase
            s.letterSpacing = 0.02
            s.shadowRadius = 0
            s.highlight = .box
            s.highlightColor = RGBAColor(0xD623B9)
            s.cornerRadius = 0.1
            s.grouping = CaptionGrouping(maxWordsPerLine: 4, maxLines: 1, maxCharactersPerLine: 18, maxDuration: 3.5, pauseBreak: 0.7)
            return s
        }(),
        {
            var s = CaptionStyle(id: "glow", name: "Glow")
            s.font = .system(.rounded)
            s.weight = .bold
            s.textColor = RGBAColor(0x5EF2FF)
            s.shadowRadius = 0.3
            s.shadowOpacity = 1
            s.shadowColor = RGBAColor(0x00C8FF)
            s.highlight = .color
            s.activeTextColor = .white
            s.grouping = CaptionGrouping(maxWordsPerLine: 4, maxLines: 1, maxCharactersPerLine: 22, maxDuration: 4, pauseBreak: 0.8)
            return s
        }(),
        {
            var s = CaptionStyle(id: "karaoke", name: "Karaoke")
            s.weight = .bold
            s.shadowRadius = 0.1
            s.shadowOpacity = 0.7
            s.highlight = .color
            s.activeTextColor = RGBAColor(0xFF9F0A)
            s.grouping = CaptionGrouping(maxWordsPerLine: 4, maxLines: 2, maxCharactersPerLine: 24, maxDuration: 5, pauseBreak: 0.9)
            return s
        }(),
        {
            var s = CaptionStyle(id: "serif", name: "Serif")
            s.font = .system(.serif)
            s.weight = .bold
            s.shadowRadius = 0.12
            s.shadowOpacity = 0.7
            s.highlight = .underline
            s.highlightColor = RGBAColor(0xF5C542)
            s.grouping = CaptionGrouping(maxWordsPerLine: 4, maxLines: 2, maxCharactersPerLine: 24, maxDuration: 5, pauseBreak: 0.9)
            return s
        }(),
        {
            var s = CaptionStyle(id: "typewriter", name: "Typewriter")
            s.font = .system(.monospaced)
            s.weight = .bold
            s.sizeScale = 0.042
            s.shadowRadius = 0
            s.lineBackground = true
            s.lineBackgroundColor = RGBAColor(0x000000, alpha: 0.8)
            s.cornerRadius = 0.1
            s.highlight = .color
            s.activeTextColor = RGBAColor(0xA6E3A1)
            s.progressiveReveal = true
            s.grouping = CaptionGrouping(maxWordsPerLine: 5, maxLines: 2, maxCharactersPerLine: 26, maxDuration: 5, pauseBreak: 0.9)
            return s
        }(),
        {
            var s = CaptionStyle(id: "solo", name: "Solo")
            s.weight = .black
            s.sizeScale = 0.075
            s.shadowRadius = 0.12
            s.shadowOpacity = 0.7
            s.highlight = .none
            s.popActiveWord = true
            s.singleWord = true
            return s
        }(),
        {
            var s = CaptionStyle(id: "stamp", name: "Stamp")
            s.weight = .black
            s.sizeScale = 0.07
            s.letterCase = .uppercase
            s.letterSpacing = 0.03
            s.shadowRadius = 0
            s.highlight = .box
            s.highlightColor = RGBAColor(0xD623B9)
            s.cornerRadius = 0.12
            s.singleWord = true
            return s
        }(),
        {
            var s = CaptionStyle(id: "spotlight", name: "Spotlight")
            s.font = .system(.rounded)
            s.weight = .black
            s.sizeScale = 0.08
            s.strokeWidth = 0.1
            s.shadowRadius = 0.15
            s.shadowOpacity = 0.8
            s.highlight = .color
            s.activeTextColor = RGBAColor(0xFFD60A)
            s.popActiveWord = true
            s.singleWord = true
            return s
        }(),
        {
            var s = CaptionStyle(id: "subtitle", name: "Subtitle")
            s.weight = .semibold
            s.sizeScale = 0.038
            s.shadowRadius = 0
            s.lineBackground = true
            s.lineBackgroundColor = RGBAColor(0x000000, alpha: 0.6)
            s.cornerRadius = 0.15
            s.highlight = .none
            s.grouping = CaptionGrouping(maxWordsPerLine: 7, maxLines: 2, maxCharactersPerLine: 36, maxDuration: 6, pauseBreak: 1)
            return s
        }(),
        {
            var s = CaptionStyle(id: "minimal", name: "Minimal")
            s.weight = .medium
            s.sizeScale = 0.042
            s.shadowRadius = 0.15
            s.shadowOpacity = 0.8
            s.highlight = .none
            s.progressiveReveal = true
            s.grouping = CaptionGrouping(maxWordsPerLine: 6, maxLines: 2, maxCharactersPerLine: 30, maxDuration: 5, pauseBreak: 0.9)
            return s
        }(),
    ]
}
