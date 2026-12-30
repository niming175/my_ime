//
//  SquirrelTheme.swift
//  Squirrel
//
//  Created by Leo Liu on 5/9/24.
//

import AppKit

enum SquirrelBackgroundImageMode: String, Codable, CaseIterable {
  case fill
  case fit
  case stretch
  case original

  var displayName: String {
    switch self {
    case .fill: return "铺满"
    case .fit: return "自适应"
    case .stretch: return "拉伸"
    case .original: return "原始大小"
    }
  }
}

enum SquirrelBackgroundImageAlignment: String, Codable, CaseIterable {
  case left
  case center
  case right

  var displayName: String {
    switch self {
    case .left: return "左对齐"
    case .center: return "居中"
    case .right: return "右对齐"
    }
  }
}

enum SquirrelBackgroundImageHelper {
  static let builtinSogou = "builtin:sogou"

  private static func loadBundleCGImage(_ name: String) -> CGImage? {
    guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
          let data = try? Data(contentsOf: url) else { return nil }
    return NSBitmapImageRep(data: data)?.cgImage
  }

  private static let sogou1x = loadBundleCGImage("sogou_watermark")
  private static let sogou2x = loadBundleCGImage("sogou_watermark@2x")
  private static var cache: [String: (mtime: Date?, cgImage: CGImage, nsImage: NSImage, pointSize: CGSize)] = [:]

  static func loadImage(source: String?, backingScale: CGFloat = 2) -> (cgImage: CGImage, nsImage: NSImage, pointSize: CGSize)? {
    guard let raw = source?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
      return nil
    }
    if raw == builtinSogou {
      let cg = backingScale > 1 ? (sogou2x ?? sogou1x) : (sogou1x ?? sogou2x)
      guard let cg else { return nil }
      let size = CGSize(width: 32, height: 30)
      let ns = NSImage(cgImage: cg, size: size)
      return (cg, ns, size)
    }
    let resolvedPath = resolvePath(raw)
    let mtime = (try? FileManager.default.attributesOfItem(atPath: resolvedPath)[.modificationDate]) as? Date
    if let cached = cache[resolvedPath], cached.mtime == mtime {
      return (cached.cgImage, cached.nsImage, cached.pointSize)
    }
    guard let nsImage = NSImage(contentsOfFile: resolvedPath) else { return nil }
    var proposed = NSRect(origin: .zero, size: nsImage.size)
    guard let cgImage = nsImage.cgImage(forProposedRect: &proposed, context: nil, hints: nil) else { return nil }
    let scale = max(1, backingScale)
    let pointSize: CGSize = if nsImage.size.width > 0 && nsImage.size.height > 0 {
      nsImage.size
    } else {
      CGSize(width: CGFloat(cgImage.width) / scale, height: CGFloat(cgImage.height) / scale)
    }
    cache[resolvedPath] = (mtime, cgImage, nsImage, pointSize)
    return (cgImage, nsImage, pointSize)
  }

  static func resolvePath(_ path: String) -> String {
    let expanded = (path as NSString).expandingTildeInPath
    if expanded.hasPrefix("/") { return expanded }
    let userCandidate = SquirrelApp.userDir.appendingPathComponent(expanded).path()
    if FileManager.default.fileExists(atPath: userCandidate) { return userCandidate }
    if let shared = Bundle.main.sharedSupportURL?.appendingPathComponent(expanded).path(),
       FileManager.default.fileExists(atPath: shared) {
      return shared
    }
    return userCandidate
  }

  static func frame(imageSize: CGSize, in bounds: CGRect, mode: SquirrelBackgroundImageMode, alignment: SquirrelBackgroundImageAlignment) -> CGRect {
    guard imageSize.width > 0, imageSize.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
    switch mode {
    case .stretch:
      return bounds
    case .original:
      let width = imageSize.width
      let height = imageSize.height
      let originX: CGFloat = switch alignment {
      case .left: bounds.minX + 1
      case .center: bounds.minX + (bounds.width - width) / 2
      case .right: bounds.maxX - width - 1
      }
      let originY: CGFloat = alignment == .center
        ? bounds.minY + (bounds.height - height) / 2
        : bounds.minY + 1
      return CGRect(x: originX, y: originY, width: width, height: height)
    case .fit:
      let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
      let width = imageSize.width * scale
      let height = imageSize.height * scale
      let originX: CGFloat = switch alignment {
      case .left: bounds.minX
      case .center: bounds.minX + (bounds.width - width) / 2
      case .right: bounds.maxX - width
      }
      return CGRect(x: originX, y: bounds.minY + (bounds.height - height) / 2, width: width, height: height)
    case .fill:
      let scale = max(bounds.width / imageSize.width, bounds.height / imageSize.height)
      let width = imageSize.width * scale
      let height = imageSize.height * scale
      let originX: CGFloat = switch alignment {
      case .left: bounds.minX
      case .center: bounds.minX + (bounds.width - width) / 2
      case .right: bounds.maxX - width
      }
      return CGRect(x: originX, y: bounds.minY + (bounds.height - height) / 2, width: width, height: height)
    }
  }
}

final class SquirrelTheme {
  static let offsetHeight: CGFloat = 5
  static let defaultFontSize: CGFloat = NSFont.systemFontSize
  static let showStatusDuration: Double = 1.2
  static let defaultFont = NSFont.userFont(ofSize: defaultFontSize)!

  enum StatusMessageType: String {
    case long, short, mix
  }
  enum RimeColorSpace {
    case displayP3, sRGB
    static func from(name: String) -> Self {
      if name == "display_p3" {
        return .displayP3
      } else {
        return .sRGB
      }
    }
  }

  private(set) var available = true
  private(set) var native = true
  private(set) var memorizeSize = true
  private var colorSpace: RimeColorSpace = .sRGB

  var backgroundColor: NSColor = .windowBackgroundColor
  var highlightedPreeditColor: NSColor?
  var highlightedBackColor: NSColor? = .selectedTextBackgroundColor
  var preeditBackgroundColor: NSColor?
  var candidateBackColor: NSColor?
  var borderColor: NSColor?

  private var textColor: NSColor = .secondaryLabelColor
  private var highlightedTextColor: NSColor = .labelColor
  private var candidateTextColor: NSColor = .labelColor
  private var highlightedCandidateTextColor: NSColor = .labelColor
  private var candidateLabelColor: NSColor? = .secondaryLabelColor
  private var highlightedCandidateLabelColor: NSColor? = .secondaryLabelColor
  private var commentTextColor: NSColor? = .secondaryLabelColor
  private var highlightedCommentTextColor: NSColor? = .secondaryLabelColor

  private(set) var cornerRadius: CGFloat = 0
  private(set) var hilitedCornerRadius: CGFloat = 0
  private(set) var surroundingExtraExpansion: CGFloat = 0
  private(set) var shadowSize: CGFloat = 0
  private(set) var borderWidth: CGFloat = 0
  private(set) var borderHeight: CGFloat = 0
  private(set) var linespace: CGFloat = 0
  private(set) var preeditLinespace: CGFloat = 0
  private(set) var baseOffset: CGFloat = 0
  private(set) var alpha: CGFloat = 1

  private(set) var translucency = false
  private(set) var backgroundOpacity: CGFloat?
  private(set) var blurStrength: CGFloat = 0.8
  private(set) var mutualExclusive = false
  private(set) var linear = false
  private(set) var vertical = false
  private(set) var inlinePreedit = false
  private(set) var inlineCandidate = false
  private(set) var showPaging = false
  private(set) var backgroundImage: String?
  private(set) var backgroundImageMode: SquirrelBackgroundImageMode = .original
  private(set) var backgroundImageAlignment: SquirrelBackgroundImageAlignment = .right
  private(set) var backgroundImageOpacity: CGFloat = 1

  private var fonts = [NSFont]()
  private var labelFonts = [NSFont]()
  private var commentFonts = [NSFont]()
  private var fontSize: CGFloat?
  private var labelFontSize: CGFloat?
  private var commentFontSize: CGFloat?

  private var _candidateFormat = "[label]. [candidate] [comment]"
  private(set) var statusMessageType: StatusMessageType = .mix

  private var defaultFont: NSFont {
    if let size = fontSize {
      Self.defaultFont.withSize(size)
    } else {
      Self.defaultFont
    }
  }

  private(set) lazy var font: NSFont = combineFonts(fonts, size: fontSize) ?? defaultFont
  private(set) lazy var labelFont: NSFont = {
    if let font = combineFonts(labelFonts, size: labelFontSize ?? fontSize) {
      return font
    } else if let size = labelFontSize {
      return self.font.withSize(size)
    } else {
      return self.font
    }
  }()
  private(set) lazy var commentFont: NSFont = {
    if let font = combineFonts(commentFonts, size: commentFontSize ?? fontSize) {
      return font
    } else if let size = commentFontSize {
      return self.font.withSize(size)
    } else {
      return self.font
    }
  }()
  private(set) lazy var attrs: [NSAttributedString.Key: Any] = [
    .foregroundColor: candidateTextColor,
    .font: font,
    .baselineOffset: baseOffset
  ]
  private(set) lazy var highlightedAttrs: [NSAttributedString.Key: Any] = [
    .foregroundColor: highlightedCandidateTextColor,
    .font: font,
    .baselineOffset: baseOffset
  ]
  private(set) lazy var labelAttrs: [NSAttributedString.Key: Any] = [
    .foregroundColor: candidateLabelColor ?? blendColor(foregroundColor: self.candidateTextColor, backgroundColor: self.backgroundColor),
    .font: labelFont,
    .baselineOffset: baseOffset + (!vertical ? (font.pointSize - labelFont.pointSize) / 2.5 : 0)
  ]
  private(set) lazy var labelHighlightedAttrs: [NSAttributedString.Key: Any] = [
    .foregroundColor: highlightedCandidateLabelColor ?? blendColor(foregroundColor: highlightedCandidateTextColor, backgroundColor: highlightedBackColor),
    .font: labelFont,
    .baselineOffset: baseOffset + (!vertical ? (font.pointSize - labelFont.pointSize) / 2.5 : 0)
  ]
  private(set) lazy var commentAttrs: [NSAttributedString.Key: Any] = [
    .foregroundColor: commentTextColor ?? candidateTextColor,
    .font: commentFont,
    .baselineOffset: baseOffset + (!vertical ? (font.pointSize - commentFont.pointSize) / 2.5 : 0)
  ]
  private(set) lazy var commentHighlightedAttrs: [NSAttributedString.Key: Any] = [
    .foregroundColor: highlightedCommentTextColor ?? highlightedCandidateTextColor,
    .font: commentFont,
    .baselineOffset: baseOffset + (!vertical ? (font.pointSize - commentFont.pointSize) / 2.5 : 0)
  ]
  private(set) lazy var preeditAttrs: [NSAttributedString.Key: Any] = [
    .foregroundColor: textColor,
    .font: font,
    .baselineOffset: baseOffset
  ]
  private(set) lazy var preeditHighlightedAttrs: [NSAttributedString.Key: Any] = [
    .foregroundColor: highlightedTextColor,
    .font: font,
    .baselineOffset: baseOffset
  ]

  private(set) lazy var firstParagraphStyle: NSParagraphStyle = {
    let style = NSParagraphStyle.default.mutableCopy() as! NSMutableParagraphStyle
    style.paragraphSpacing = linespace / 2
    style.paragraphSpacingBefore = preeditLinespace / 2 + hilitedCornerRadius / 2
    return style as NSParagraphStyle
  }()
  private(set) lazy var paragraphStyle: NSParagraphStyle = {
    let style = NSParagraphStyle.default.mutableCopy() as! NSMutableParagraphStyle
    style.paragraphSpacing = linespace / 2
    style.paragraphSpacingBefore = linespace / 2
    return style as NSParagraphStyle
  }()
  private(set) lazy var preeditParagraphStyle: NSParagraphStyle = {
    let style = NSMutableParagraphStyle.default.mutableCopy() as! NSMutableParagraphStyle
    style.paragraphSpacing = preeditLinespace / 2 + hilitedCornerRadius / 2
    style.lineSpacing = linespace
    return style as NSParagraphStyle
  }()
  private(set) lazy var edgeInset: NSSize = if self.vertical {
    NSSize(width: borderHeight + cornerRadius, height: borderWidth + cornerRadius)
  } else {
    NSSize(width: borderWidth + cornerRadius, height: borderHeight + cornerRadius)
  }
  private(set) lazy var borderLineWidth: CGFloat = min(borderHeight, borderWidth)
  private(set) var candidateFormat: String {
    get {
      _candidateFormat
    } set {
      var newTemplate = newValue
      if newTemplate.contains(/%@/) {
        newTemplate.replace(/%@/, with: "[candidate] [comment]")
      }
      if newTemplate.contains(/%c/) {
        newTemplate.replace(/%c/, with: "[label]")
      }
      _candidateFormat = newTemplate
    }
  }
  var pagingOffset: CGFloat {
    if showPaging {
      (labelFontSize ?? fontSize ?? Self.defaultFontSize) * 1.5
    } else {
      0
    }
  }

  func load(config: SquirrelConfig, dark: Bool) {
    linear ?= config.getString("style/candidate_list_layout").map { $0 == "linear" }
    vertical ?= config.getString("style/text_orientation").map { $0 == "vertical" }
    inlinePreedit ?= config.getBool("style/inline_preedit")
    inlineCandidate ?= config.getBool("style/inline_candidate")
    translucency ?= config.getBool("style/translucency")
    mutualExclusive ?= config.getBool("style/mutual_exclusive")
    memorizeSize ?= config.getBool("style/memorize_size")
    showPaging ?= config.getBool("style/show_paging")
    backgroundImage ?= config.getString("style/background_image")
    backgroundImageMode ?= config.getString("style/background_image_mode").flatMap(SquirrelBackgroundImageMode.init(rawValue:))
    backgroundImageAlignment ?= config.getString("style/background_image_alignment").flatMap(SquirrelBackgroundImageAlignment.init(rawValue:))
    backgroundImageOpacity ?= config.getDouble("style/background_image_opacity").map { max(0.05, min(1, $0)) }

    statusMessageType ?= .init(rawValue: config.getString("style/status_message_type") ?? "")
    candidateFormat ?= config.getString("style/candidate_format")

    alpha ?= config.getDouble("style/alpha").map { min(1, max(0, $0)) }
    cornerRadius ?= config.getDouble("style/corner_radius")
    hilitedCornerRadius ?= config.getDouble("style/hilited_corner_radius")
    surroundingExtraExpansion ?= config.getDouble("style/surrounding_extra_expansion")
    borderHeight ?= config.getDouble("style/border_height")
    borderWidth ?= config.getDouble("style/border_width")
    linespace ?= config.getDouble("style/line_spacing")
    preeditLinespace ?= config.getDouble("style/spacing")
    baseOffset ?= config.getDouble("style/base_offset")
    shadowSize ?= config.getDouble("style/shadow_size").map { max(0, $0) }

    var fontName = config.getString("style/font_face")
    var fontSize = config.getDouble("style/font_point")
    var labelFontName = config.getString("style/label_font_face")
    var labelFontSize = config.getDouble("style/label_font_point")
    var commentFontName = config.getString("style/comment_font_face")
    var commentFontSize = config.getDouble("style/comment_font_point")

    let uiPrefs = SquirrelUIPreferences.load()
    let colorSchemeOption = dark ? "style/color_scheme_dark" : "style/color_scheme"
    let overrideScheme = dark ? uiPrefs.darkColorScheme : uiPrefs.lightColorScheme
    let resolvedScheme = overrideScheme ?? config.getString(colorSchemeOption)
    if let colorScheme = resolvedScheme {
      if colorScheme != "native" {
        native = false
        let prefix = "preset_color_schemes/\(colorScheme)"
        colorSpace = .from(name: config.getString("\(prefix)/color_space") ?? "")
        backgroundColor ?= config.getColor("\(prefix)/back_color", inSpace: colorSpace)
        highlightedPreeditColor = config.getColor("\(prefix)/hilited_back_color", inSpace: colorSpace)
        highlightedBackColor = config.getColor("\(prefix)/hilited_candidate_back_color", inSpace: colorSpace) ?? highlightedPreeditColor
        preeditBackgroundColor = config.getColor("\(prefix)/preedit_back_color", inSpace: colorSpace)
        candidateBackColor = config.getColor("\(prefix)/candidate_back_color", inSpace: colorSpace)
        borderColor = config.getColor("\(prefix)/border_color", inSpace: colorSpace)

        textColor ?= config.getColor("\(prefix)/text_color", inSpace: colorSpace)
        highlightedTextColor = config.getColor("\(prefix)/hilited_text_color", inSpace: colorSpace) ?? textColor
        candidateTextColor = config.getColor("\(prefix)/candidate_text_color", inSpace: colorSpace) ?? textColor
        highlightedCandidateTextColor = config.getColor("\(prefix)/hilited_candidate_text_color", inSpace: colorSpace) ?? highlightedTextColor
        candidateLabelColor = config.getColor("\(prefix)/label_color", inSpace: colorSpace)
        highlightedCandidateLabelColor = config.getColor("\(prefix)/hilited_candidate_label_color", inSpace: colorSpace)
        commentTextColor = config.getColor("\(prefix)/comment_text_color", inSpace: colorSpace)
        highlightedCommentTextColor = config.getColor("\(prefix)/hilited_comment_text_color", inSpace: colorSpace)

        // the following per-color-scheme configurations, if exist, will
        // override configurations with the same name under the global 'style'
        // section
        linear ?= config.getString("\(prefix)/candidate_list_layout").map { $0 == "linear" }
        vertical ?= config.getString("\(prefix)/text_orientation").map { $0 == "vertical" }
        inlinePreedit ?= config.getBool("\(prefix)/inline_preedit")
        inlineCandidate ?= config.getBool("\(prefix)/inline_candidate")
        translucency ?= config.getBool("\(prefix)/translucency")
        mutualExclusive ?= config.getBool("\(prefix)/mutual_exclusive")
        showPaging ?= config.getBool("\(prefix)/show_paging")
        if let schemeBg = config.getString("\(prefix)/background_image") {
          backgroundImage = schemeBg.isEmpty ? nil : schemeBg
        } else {
          let legacyWatermark = config.getBool("\(prefix)/show_sogou_watermark") ?? (colorScheme == "orange_ink")
          if legacyWatermark && backgroundImage == nil {
            backgroundImage = SquirrelBackgroundImageHelper.builtinSogou
          }
        }
        backgroundImageMode ?= config.getString("\(prefix)/background_image_mode").flatMap(SquirrelBackgroundImageMode.init(rawValue:))
        backgroundImageAlignment ?= config.getString("\(prefix)/background_image_alignment").flatMap(SquirrelBackgroundImageAlignment.init(rawValue:))
        backgroundImageOpacity ?= config.getDouble("\(prefix)/background_image_opacity").map { max(0.05, min(1, $0)) }
        candidateFormat ?= config.getString("\(prefix)/candidate_format")
        fontName ?= config.getString("\(prefix)/font_face")
        fontSize ?= config.getDouble("\(prefix)/font_point")
        labelFontName ?= config.getString("\(prefix)/label_font_face")
        labelFontSize ?= config.getDouble("\(prefix)/label_font_point")
        commentFontName ?= config.getString("\(prefix)/comment_font_face")
        commentFontSize ?= config.getDouble("\(prefix)/comment_font_point")

        alpha ?= config.getDouble("\(prefix)/alpha").map { max(0, min(1, $0)) }
        cornerRadius ?= config.getDouble("\(prefix)/corner_radius")
        hilitedCornerRadius ?= config.getDouble("\(prefix)/hilited_corner_radius")
        surroundingExtraExpansion ?= config.getDouble("\(prefix)/surrounding_extra_expansion")
        borderHeight ?= config.getDouble("\(prefix)/border_height")
        borderWidth ?= config.getDouble("\(prefix)/border_width")
        linespace ?= config.getDouble("\(prefix)/line_spacing")
        preeditLinespace ?= config.getDouble("\(prefix)/spacing")
        baseOffset ?= config.getDouble("\(prefix)/base_offset")
        shadowSize ?= config.getDouble("\(prefix)/shadow_size").map { max(0, $0) }
      }
    } else {
      available = false
    }

    // 应用图形界面覆盖设置（优先级高于主题预设值，确保滑块与取色器立即生效）
    if let layout = uiPrefs.candidateListLayout {
      linear = (layout == "linear")
    }
    inlinePreedit ?= uiPrefs.inlinePreedit
    translucency ?= uiPrefs.translucency
    backgroundOpacity = uiPrefs.backgroundOpacity.map { max(0, min(1, CGFloat($0))) }
    blurStrength ?= uiPrefs.blurStrength.map { max(0, min(1, CGFloat($0))) }
    showPaging ?= uiPrefs.showPaging
    if let enabled = uiPrefs.backgroundImageEnabled {
      if enabled {
        let path = uiPrefs.backgroundImagePath?.trimmingCharacters(in: .whitespacesAndNewlines)
        backgroundImage = (path?.isEmpty == false) ? path : SquirrelBackgroundImageHelper.builtinSogou
      } else {
        backgroundImage = nil
      }
    } else if let legacyWatermark = uiPrefs.showSogouWatermark {
      backgroundImage = legacyWatermark ? SquirrelBackgroundImageHelper.builtinSogou : nil
    }
    if let modeRaw = uiPrefs.backgroundImageMode, let mode = SquirrelBackgroundImageMode(rawValue: modeRaw) {
      backgroundImageMode = mode
    }
    if let alignRaw = uiPrefs.backgroundImageAlignment, let align = SquirrelBackgroundImageAlignment(rawValue: alignRaw) {
      backgroundImageAlignment = align
    }
    backgroundImageOpacity ?= uiPrefs.backgroundImageOpacity.map { max(0.05, min(1, CGFloat($0))) }
    cornerRadius ?= uiPrefs.cornerRadius.map { CGFloat($0) }
    shadowSize ?= uiPrefs.shadowSize.map { max(0, CGFloat($0)) }
    borderWidth ?= uiPrefs.borderWidth.map { CGFloat($0) }
    borderHeight ?= uiPrefs.borderHeight.map { CGFloat($0) }
    if let customFont = uiPrefs.fontFace, !customFont.isEmpty {
      fontName = customFont
    }
    fontSize ?= uiPrefs.fontPoint.map { CGFloat($0) }
    labelFontSize ?= uiPrefs.labelFontPoint.map { CGFloat($0) }
    commentFontSize ?= uiPrefs.commentFontPoint.map { CGFloat($0) }
    if uiPrefs.customColorsEnabled {
      native = false
      backgroundColor ?= uiPrefs.backColorHex.flatMap(SquirrelUIPreferences.nsColor(fromHex:))
      if let borderHex = uiPrefs.borderColorHex {
        borderColor = SquirrelUIPreferences.nsColor(fromHex: borderHex)
      }
      if let textHex = uiPrefs.candidateTextColorHex, let color = SquirrelUIPreferences.nsColor(fromHex: textHex) {
        candidateTextColor = color
        textColor = color
      }
      highlightedCandidateTextColor ?= uiPrefs.hilitedTextColorHex.flatMap(SquirrelUIPreferences.nsColor(fromHex:))
      highlightedTextColor = highlightedCandidateTextColor
      if let hilitedBackHex = uiPrefs.hilitedBackColorHex {
        highlightedBackColor = SquirrelUIPreferences.nsColor(fromHex: hilitedBackHex)
      }
      candidateLabelColor ?= uiPrefs.labelColorHex.flatMap(SquirrelUIPreferences.nsColor(fromHex:))
      highlightedCandidateLabelColor ?= uiPrefs.hilitedLabelColorHex.flatMap(SquirrelUIPreferences.nsColor(fromHex:))
      commentTextColor ?= uiPrefs.commentTextColorHex.flatMap(SquirrelUIPreferences.nsColor(fromHex:))
    }

    fonts = decodeFonts(from: fontName)
    self.fontSize = fontSize
    labelFonts = decodeFonts(from: labelFontName ?? fontName)
    self.labelFontSize = labelFontSize
    commentFonts = decodeFonts(from: commentFontName ?? fontName)
    self.commentFontSize = commentFontSize
  }
}

private extension SquirrelTheme {
  func combineFonts(_ fonts: [NSFont], size: CGFloat?) -> NSFont? {
    if fonts.count == 0 { return nil }
    if fonts.count == 1 {
      if let size = size {
        return fonts[0].withSize(size)
      } else {
        return fonts[0]
      }
    }
    let attribute = [NSFontDescriptor.AttributeName.cascadeList: fonts[1...].map { $0.fontDescriptor } ]
    let fontDescriptor = fonts[0].fontDescriptor.addingAttributes(attribute)
    return NSFont.init(descriptor: fontDescriptor, size: size ?? fonts[0].pointSize)
  }

  func decodeFonts(from fontString: String?) -> [NSFont] {
    guard let fontString = fontString else { return [] }
    var seenFontFamilies = Set<String>()
    let fontStrings = fontString.split(separator: ",")
    var fonts = [NSFont]()
    for string in fontStrings {
      if let matchedFontName = try? /^\s*(.+)-([^-]+)\s*$/.firstMatch(in: string) {
        let family = String(matchedFontName.output.1)
        let style = String(matchedFontName.output.2)
        if seenFontFamilies.contains(family) { continue }
        let fontDescriptor = NSFontDescriptor(fontAttributes: [.family: family, .face: style])
        if let font = NSFont(descriptor: fontDescriptor, size: Self.defaultFontSize) {
          fonts.append(font)
          seenFontFamilies.insert(family)
          continue
        }
      }
      let fontName = string.trimmingCharacters(in: .whitespaces)
      if seenFontFamilies.contains(fontName) { continue }
      let fontDescriptor = NSFontDescriptor(fontAttributes: [.name: fontName])
      if let font = NSFont(descriptor: fontDescriptor, size: Self.defaultFontSize) {
        fonts.append(font)
        seenFontFamilies.insert(fontName)
        continue
      }
    }
    return fonts
  }

  func blendColor(foregroundColor: NSColor, backgroundColor: NSColor?) -> NSColor {
    let foregroundColor = foregroundColor.usingColorSpace(NSColorSpace.deviceRGB)!
    let backgroundColor = (backgroundColor ?? NSColor.gray).usingColorSpace(NSColorSpace.deviceRGB)!
    func blend(foreground: CGFloat, background: CGFloat) -> CGFloat {
      return (foreground * 2 + background) / 3
    }
    return NSColor(deviceRed: blend(foreground: foregroundColor.redComponent, background: backgroundColor.redComponent),
                   green: blend(foreground: foregroundColor.greenComponent, background: backgroundColor.greenComponent),
                   blue: blend(foreground: foregroundColor.blueComponent, background: backgroundColor.blueComponent),
                   alpha: blend(foreground: foregroundColor.alphaComponent, background: backgroundColor.alphaComponent))
  }
}
