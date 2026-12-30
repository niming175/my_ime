//
//  SquirrelPreferencesStore.swift
//  Squirrel
//

import AppKit
import SwiftUI

enum SquirrelAutoRestoreMode: String, Codable, CaseIterable {
  case off
  case secureOnly
  case alwaysLock

  var displayName: String {
    switch self {
    case .off: return "关闭"
    case .secureOnly: return "仅密码安全输入后恢复"
    case .alwaysLock: return "防掉线自动拉回（推荐）"
    }
  }
}

struct SquirrelUIPreferences: Codable, Equatable {
  var lightColorScheme: String?
  var darkColorScheme: String?
  var customColorsEnabled: Bool = false
  var backColorHex: String?
  var borderColorHex: String?
  var candidateTextColorHex: String?
  var hilitedTextColorHex: String?
  var hilitedBackColorHex: String?
  var labelColorHex: String?
  var hilitedLabelColorHex: String?
  var commentTextColorHex: String?

  var candidateListLayout: String?
  var inlinePreedit: Bool?
  var translucency: Bool?
  var backgroundOpacity: Double?
  var blurStrength: Double?
  var showPaging: Bool?
  var showSogouWatermark: Bool?
  var backgroundImageEnabled: Bool?
  var backgroundImagePath: String?
  var backgroundImageMode: String?
  var backgroundImageAlignment: String?
  var backgroundImageOpacity: Double?
  var cornerRadius: Double?
  var shadowSize: Double?
  var borderWidth: Double?
  var borderHeight: Double?

  var fontFace: String?
  var fontPoint: Double?
  var labelFontPoint: Double?
  var commentFontPoint: Double?

  var showNotificationsWhen: String?
  var autoRestoreAfterPassword: Bool?
  var autoRestoreMode: String?
  var appAsciiModeOverrides: [String: Bool] = [:]

  static let fileURL = SquirrelApp.userDir.appendingPathComponent("ui_preferences.json")
  private static var cached: SquirrelUIPreferences?

  static func load() -> SquirrelUIPreferences {
    if let cached {
      return cached
    }
    guard let data = try? Data(contentsOf: fileURL),
          let decoded = try? JSONDecoder().decode(SquirrelUIPreferences.self, from: data) else {
      let empty = SquirrelUIPreferences()
      cached = empty
      return empty
    }
    cached = decoded
    return decoded
  }

  func save() throws {
    let fileManager = FileManager.default
    if !fileManager.fileExists(atPath: SquirrelApp.userDir.path()) {
      try fileManager.createDirectory(at: SquirrelApp.userDir, withIntermediateDirectories: true)
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(self)
    try data.write(to: Self.fileURL, options: [.atomic])
    Self.cached = self
  }

  static func resetFile() throws {
    let fileManager = FileManager.default
    if fileManager.fileExists(atPath: fileURL.path()) {
      try fileManager.removeItem(at: fileURL)
    }
    cached = SquirrelUIPreferences()
  }

  static func invalidateCache() {
    cached = nil
  }

  static func nsColor(fromHex hex: String) -> NSColor? {
    let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: "#", with: "")
    guard cleaned.count == 6 || cleaned.count == 8,
          let value = UInt64(cleaned, radix: 16) else {
      return nil
    }
    let red, green, blue, alpha: CGFloat
    if cleaned.count == 8 {
      red = CGFloat((value >> 24) & 0xFF) / 255
      green = CGFloat((value >> 16) & 0xFF) / 255
      blue = CGFloat((value >> 8) & 0xFF) / 255
      alpha = CGFloat(value & 0xFF) / 255
    } else {
      red = CGFloat((value >> 16) & 0xFF) / 255
      green = CGFloat((value >> 8) & 0xFF) / 255
      blue = CGFloat(value & 0xFF) / 255
      alpha = 1
    }
    return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
  }

  static func hexString(from color: NSColor) -> String {
    let rgb = color.usingColorSpace(.sRGB) ?? color
    let red = Int(round(max(0, min(1, rgb.redComponent)) * 255))
    let green = Int(round(max(0, min(1, rgb.greenComponent)) * 255))
    let blue = Int(round(max(0, min(1, rgb.blueComponent)) * 255))
    let alpha = Int(round(max(0, min(1, rgb.alphaComponent)) * 255))
    if alpha < 255 {
      return String(format: "#%02X%02X%02X%02X", red, green, blue, alpha)
    }
    return String(format: "#%02X%02X%02X", red, green, blue)
  }
}

struct SquirrelSchemePalette: Equatable {
  var backColor: NSColor
  var borderColor: NSColor
  var candidateTextColor: NSColor
  var hilitedTextColor: NSColor
  var hilitedBackColor: NSColor
  var labelColor: NSColor
  var hilitedLabelColor: NSColor
  var commentTextColor: NSColor
}

struct SquirrelColorSchemeInfo: Identifiable, Equatable {
  let id: String
  let name: String
  let palette: SquirrelSchemePalette
  let linear: Bool?
  let inlinePreedit: Bool?
  let translucency: Bool?
  let showPaging: Bool?
  let backgroundImage: String?
  let backgroundImageMode: SquirrelBackgroundImageMode?
  let backgroundImageAlignment: SquirrelBackgroundImageAlignment?
  let backgroundImageOpacity: Double?
  let cornerRadius: Double?
  let shadowSize: Double?
  let borderWidth: Double?
  let borderHeight: Double?
  let fontFace: String?
  let fontPoint: Double?
  let labelFontPoint: Double?
  let commentFontPoint: Double?
}

struct SquirrelEngineSettings: Equatable {
  var pageSize: Int = 6
  var goodOldCapsLock: Bool = false
  var capsLockAction: String = "commit_code"
  var shiftLAction: String = "noop"
  var shiftRAction: String = "noop"
  var pageWithMinusEqual: Bool = true
  var pageWithCommaPeriod: Bool = false
}

struct SquirrelAppRuleItem: Identifiable, Equatable {
  var id: String { bundleId }
  let bundleId: String
  var asciiMode: Bool
  let displayName: String
  let appURL: URL?
}

final class SquirrelPreferencesStore: ObservableObject {
  @Published var availableSchemes: [SquirrelColorSchemeInfo] = []
  @Published var availableFonts: [String] = []

  // 外观与主题
  @Published var lightColorScheme: String = "native"
  @Published var darkColorScheme: String = "native"
  @Published var customColorsEnabled: Bool = false
  @Published var backColor: Color = .white
  @Published var borderColor: Color = Color(nsColor: .separatorColor)
  @Published var candidateTextColor: Color = .primary
  @Published var hilitedTextColor: Color = .accentColor
  @Published var hilitedBackColor: Color = .clear
  @Published var labelColor: Color = .secondary
  @Published var hilitedLabelColor: Color = .accentColor
  @Published var commentTextColor: Color = .secondary

  @Published var candidateListLayout: String = "linear"
  @Published var inlinePreedit: Bool = true
  @Published var translucency: Bool = false
  @Published var backgroundOpacity: Double = 0.58
  @Published var blurStrength: Double = 0.8
  @Published var showPaging: Bool = true
  @Published var backgroundImageEnabled: Bool = false
  @Published var backgroundImagePath: String = SquirrelBackgroundImageHelper.builtinSogou
  @Published var backgroundImageMode: SquirrelBackgroundImageMode = .original
  @Published var backgroundImageAlignment: SquirrelBackgroundImageAlignment = .right
  @Published var backgroundImageOpacity: Double = 1.0
  @Published var cornerRadius: Double = 6
  @Published var shadowSize: Double = 0
  @Published var borderWidth: Double = 4
  @Published var borderHeight: Double = 2

  // 字体
  @Published var fontFace: String = ""
  @Published var fontPoint: Double = 16
  @Published var labelFontPoint: Double = 13
  @Published var commentFontPoint: Double = 14

  // 输入与按键
  @Published var showNotificationsWhen: String = "appropriate"
  @Published var autoRestoreMode: SquirrelAutoRestoreMode = .alwaysLock
  @Published var engineSettings = SquirrelEngineSettings()

  // 应用规则
  @Published var appRules: [SquirrelAppRuleItem] = []

  // 词库管理
  @Published var userDictionaries: [SquirrelUserDictionaryEntry] = []
  @Published var dictionaryStatus = SquirrelDictionaryStatus()
  @Published var pendingValidationResult: SquirrelDictValidationResult?
  @Published var pendingGrammarValidation: SquirrelGrammarValidationResult?

  // UI 状态
  @Published var statusMessage: String = ""
  @Published var isErrorStatus: Bool = false
  @Published var isSaving: Bool = false

  private var initialEngineSettings = SquirrelEngineSettings()
  private var baseAppAsciiModes: [String: Bool] = [:]
  private var baseLightScheme: String = "native"
  private var baseDarkScheme: String = "native"

  static let switchKeyOptions: [(value: String, label: String)] = [
    ("commit_code", "上屏编码并切英文"),
    ("commit_text", "上屏候选词并切英文"),
    ("inline_ascii", "临时英文（回车恢复）"),
    ("clear", "清除编码并切英文"),
    ("noop", "不切换（禁用）")
  ]

  static let notificationOptions: [(value: String, label: String)] = [
    ("always", "总是显示"),
    ("appropriate", "按需显示"),
    ("never", "从不显示")
  ]

  static let commonApps: [(bundleId: String, label: String)] = [
    ("com.apple.Terminal", "终端 (Terminal)"),
    ("com.googlecode.iterm2", "iTerm2"),
    ("com.microsoft.VSCode", "Visual Studio Code"),
    ("com.todesktop.230313mzl4w4u92", "Cursor"),
    ("com.apple.dt.Xcode", "Xcode"),
    ("com.apple.Spotlight", "聚焦搜索 (Spotlight)"),
    ("com.runningwithcrayons.Alfred", "Alfred"),
    ("com.raycast.macos", "Raycast"),
    ("com.jetbrains.intellij", "IntelliJ IDEA")
  ]

  init() {
    availableFonts = NSFontManager.shared.availableFontFamilies.sorted()
    reload()
  }

  func reload() {
    SquirrelUIPreferences.invalidateCache()
    let uiPrefs = SquirrelUIPreferences.load()
    let config = SquirrelConfig()
    let opened = config.openBaseConfig()

    if opened {
      loadSchemes(from: config)
      baseLightScheme = config.getString("style/color_scheme") ?? "native"
      baseDarkScheme = config.getString("style/color_scheme_dark") ?? baseLightScheme
      lightColorScheme = uiPrefs.lightColorScheme ?? baseLightScheme
      darkColorScheme = uiPrefs.darkColorScheme ?? baseDarkScheme

      let activeScheme = schemeInfo(for: lightColorScheme)
      let baseLayout = activeScheme?.linear.map { $0 ? "linear" : "stacked" }
        ?? config.getString("style/candidate_list_layout") ?? "linear"
      candidateListLayout = uiPrefs.candidateListLayout ?? baseLayout
      inlinePreedit = uiPrefs.inlinePreedit ?? activeScheme?.inlinePreedit ?? config.getBool("style/inline_preedit") ?? true
      translucency = uiPrefs.translucency ?? activeScheme?.translucency ?? config.getBool("style/translucency") ?? false
      backgroundOpacity = uiPrefs.backgroundOpacity ?? 0.58
      blurStrength = uiPrefs.blurStrength ?? 0.8
      showPaging = uiPrefs.showPaging ?? activeScheme?.showPaging ?? config.getBool("style/show_paging") ?? false
      let defaultBg = activeScheme?.backgroundImage ?? config.getString("style/background_image")
      if let enabled = uiPrefs.backgroundImageEnabled {
        backgroundImageEnabled = enabled
      } else if let legacy = uiPrefs.showSogouWatermark {
        backgroundImageEnabled = legacy
      } else {
        backgroundImageEnabled = (defaultBg?.isEmpty == false)
      }
      backgroundImagePath = uiPrefs.backgroundImagePath ?? defaultBg ?? SquirrelBackgroundImageHelper.builtinSogou
      backgroundImageMode = uiPrefs.backgroundImageMode.flatMap(SquirrelBackgroundImageMode.init(rawValue:))
        ?? activeScheme?.backgroundImageMode
        ?? config.getString("style/background_image_mode").flatMap(SquirrelBackgroundImageMode.init(rawValue:)) ?? .original
      backgroundImageAlignment = uiPrefs.backgroundImageAlignment.flatMap(SquirrelBackgroundImageAlignment.init(rawValue:))
        ?? activeScheme?.backgroundImageAlignment
        ?? config.getString("style/background_image_alignment").flatMap(SquirrelBackgroundImageAlignment.init(rawValue:)) ?? .right
      backgroundImageOpacity = uiPrefs.backgroundImageOpacity
        ?? activeScheme?.backgroundImageOpacity
        ?? config.getDouble("style/background_image_opacity").map(Double.init) ?? 1.0
      cornerRadius = uiPrefs.cornerRadius ?? activeScheme?.cornerRadius ?? config.getDouble("style/corner_radius").map(Double.init) ?? 6
      shadowSize = uiPrefs.shadowSize ?? activeScheme?.shadowSize ?? config.getDouble("style/shadow_size").map(Double.init) ?? 0
      borderWidth = uiPrefs.borderWidth ?? activeScheme?.borderWidth ?? config.getDouble("style/border_width").map(Double.init) ?? 4
      borderHeight = uiPrefs.borderHeight ?? activeScheme?.borderHeight ?? config.getDouble("style/border_height").map(Double.init) ?? 2

      fontFace = uiPrefs.fontFace ?? activeScheme?.fontFace ?? config.getString("style/font_face") ?? ""
      fontPoint = uiPrefs.fontPoint ?? activeScheme?.fontPoint ?? config.getDouble("style/font_point").map(Double.init) ?? 16
      labelFontPoint = uiPrefs.labelFontPoint ?? activeScheme?.labelFontPoint ?? config.getDouble("style/label_font_point").map(Double.init) ?? 13
      commentFontPoint = uiPrefs.commentFontPoint ?? activeScheme?.commentFontPoint ?? config.getDouble("style/comment_font_point").map(Double.init) ?? 14

      showNotificationsWhen = uiPrefs.showNotificationsWhen ?? config.getString("show_notifications_when") ?? "appropriate"
      if let raw = uiPrefs.autoRestoreMode, let mode = SquirrelAutoRestoreMode(rawValue: raw) {
        autoRestoreMode = mode
      } else if uiPrefs.autoRestoreAfterPassword == false {
        autoRestoreMode = .off
      } else {
        autoRestoreMode = .alwaysLock
      }

      customColorsEnabled = uiPrefs.customColorsEnabled
      let palette = activeScheme?.palette ?? defaultPalette(dark: false)
      backColor = Color(nsColor: uiPrefs.backColorHex.flatMap(SquirrelUIPreferences.nsColor(fromHex:)) ?? palette.backColor)
      borderColor = Color(nsColor: uiPrefs.borderColorHex.flatMap(SquirrelUIPreferences.nsColor(fromHex:)) ?? palette.borderColor)
      candidateTextColor = Color(nsColor: uiPrefs.candidateTextColorHex.flatMap(SquirrelUIPreferences.nsColor(fromHex:)) ?? palette.candidateTextColor)
      hilitedTextColor = Color(nsColor: uiPrefs.hilitedTextColorHex.flatMap(SquirrelUIPreferences.nsColor(fromHex:)) ?? palette.hilitedTextColor)
      hilitedBackColor = Color(nsColor: uiPrefs.hilitedBackColorHex.flatMap(SquirrelUIPreferences.nsColor(fromHex:)) ?? palette.hilitedBackColor)
      labelColor = Color(nsColor: uiPrefs.labelColorHex.flatMap(SquirrelUIPreferences.nsColor(fromHex:)) ?? palette.labelColor)
      hilitedLabelColor = Color(nsColor: uiPrefs.hilitedLabelColorHex.flatMap(SquirrelUIPreferences.nsColor(fromHex:)) ?? palette.hilitedLabelColor)
      commentTextColor = Color(nsColor: uiPrefs.commentTextColorHex.flatMap(SquirrelUIPreferences.nsColor(fromHex:)) ?? palette.commentTextColor)

      loadAppRules(from: config, overrides: uiPrefs.appAsciiModeOverrides)
      config.close()
    }

    loadEngineSettings()
    reloadDictionaries()
    statusMessage = ""
    isErrorStatus = false
  }

  func schemeInfo(for id: String) -> SquirrelColorSchemeInfo? {
    availableSchemes.first { $0.id == id }
  }

  func effectivePreviewPalette(dark: Bool) -> SquirrelSchemePalette {
    if customColorsEnabled {
      return SquirrelSchemePalette(
        backColor: NSColor(backColor),
        borderColor: NSColor(borderColor),
        candidateTextColor: NSColor(candidateTextColor),
        hilitedTextColor: NSColor(hilitedTextColor),
        hilitedBackColor: NSColor(hilitedBackColor),
        labelColor: NSColor(labelColor),
        hilitedLabelColor: NSColor(hilitedLabelColor),
        commentTextColor: NSColor(commentTextColor)
      )
    }
    let schemeId = dark ? darkColorScheme : lightColorScheme
    return schemeInfo(for: schemeId)?.palette ?? defaultPalette(dark: dark)
  }

  func loadColorsFromSelectedScheme(dark: Bool) {
    let schemeId = dark ? darkColorScheme : lightColorScheme
    let palette = schemeInfo(for: schemeId)?.palette ?? defaultPalette(dark: dark)
    backColor = Color(nsColor: palette.backColor)
    borderColor = Color(nsColor: palette.borderColor)
    candidateTextColor = Color(nsColor: palette.candidateTextColor)
    hilitedTextColor = Color(nsColor: palette.hilitedTextColor)
    hilitedBackColor = Color(nsColor: palette.hilitedBackColor)
    labelColor = Color(nsColor: palette.labelColor)
    hilitedLabelColor = Color(nsColor: palette.hilitedLabelColor)
    commentTextColor = Color(nsColor: palette.commentTextColor)
  }

  func addOrEnableAppRule(bundleId: String) {
    let trimmed = bundleId.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    if let index = appRules.firstIndex(where: { $0.bundleId == trimmed }) {
      appRules[index].asciiMode = true
    } else {
      appRules.insert(makeAppRuleItem(bundleId: trimmed, asciiMode: true), at: 0)
    }
  }

  func toggleAppRule(bundleId: String, asciiMode: Bool) {
    guard let index = appRules.firstIndex(where: { $0.bundleId == bundleId }) else { return }
    appRules[index].asciiMode = asciiMode
  }

  func removeAppRule(bundleId: String) {
    if baseAppAsciiModes[bundleId] == true {
      if let index = appRules.firstIndex(where: { $0.bundleId == bundleId }) {
        appRules[index].asciiMode = false
      }
    } else {
      appRules.removeAll { $0.bundleId == bundleId }
    }
  }

  var backgroundImageDisplayName: String {
    if !backgroundImageEnabled { return "未启用" }
    if backgroundImagePath == SquirrelBackgroundImageHelper.builtinSogou {
      return "内置搜狗背景图"
    }
    return URL(fileURLWithPath: backgroundImagePath).lastPathComponent
  }

  func importBackgroundImage(from sourceURL: URL) {
    do {
      let bgDir = SquirrelApp.userDir.appendingPathComponent("backgrounds", isDirectory: true)
      let fileManager = FileManager.default
      if !fileManager.fileExists(atPath: bgDir.path()) {
        try fileManager.createDirectory(at: bgDir, withIntermediateDirectories: true)
      }
      let destURL = bgDir.appendingPathComponent(sourceURL.lastPathComponent)
      if fileManager.fileExists(atPath: destURL.path()) {
        try fileManager.removeItem(at: destURL)
      }
      try fileManager.copyItem(at: sourceURL, to: destURL)
      backgroundImagePath = destURL.path()
      backgroundImageEnabled = true
      statusMessage = "已选择背景图：\(destURL.lastPathComponent)"
      isErrorStatus = false
    } catch {
      isErrorStatus = true
      statusMessage = "导入背景图失败：\(error.localizedDescription)"
    }
  }

  func useBuiltinSogouBackground() {
    backgroundImagePath = SquirrelBackgroundImageHelper.builtinSogou
    backgroundImageMode = .original
    backgroundImageAlignment = .right
    backgroundImageOpacity = 1.0
    backgroundImageEnabled = true
  }

  func saveChanges() {
    isSaving = true
    statusMessage = ""
    isErrorStatus = false
    do {
      var prefs = SquirrelUIPreferences()
      prefs.lightColorScheme = lightColorScheme
      prefs.darkColorScheme = darkColorScheme
      prefs.customColorsEnabled = customColorsEnabled
      if customColorsEnabled {
        prefs.backColorHex = SquirrelUIPreferences.hexString(from: NSColor(backColor))
        prefs.borderColorHex = SquirrelUIPreferences.hexString(from: NSColor(borderColor))
        prefs.candidateTextColorHex = SquirrelUIPreferences.hexString(from: NSColor(candidateTextColor))
        prefs.hilitedTextColorHex = SquirrelUIPreferences.hexString(from: NSColor(hilitedTextColor))
        prefs.hilitedBackColorHex = SquirrelUIPreferences.hexString(from: NSColor(hilitedBackColor))
        prefs.labelColorHex = SquirrelUIPreferences.hexString(from: NSColor(labelColor))
        prefs.hilitedLabelColorHex = SquirrelUIPreferences.hexString(from: NSColor(hilitedLabelColor))
        prefs.commentTextColorHex = SquirrelUIPreferences.hexString(from: NSColor(commentTextColor))
      }
      prefs.candidateListLayout = candidateListLayout
      prefs.inlinePreedit = inlinePreedit
      prefs.translucency = translucency
      prefs.backgroundOpacity = backgroundOpacity
      prefs.blurStrength = blurStrength
      prefs.showPaging = showPaging
      prefs.backgroundImageEnabled = backgroundImageEnabled
      prefs.backgroundImagePath = backgroundImagePath
      prefs.backgroundImageMode = backgroundImageMode.rawValue
      prefs.backgroundImageAlignment = backgroundImageAlignment.rawValue
      prefs.backgroundImageOpacity = backgroundImageOpacity
      prefs.cornerRadius = cornerRadius
      prefs.shadowSize = shadowSize
      prefs.borderWidth = borderWidth
      prefs.borderHeight = borderHeight
      prefs.fontFace = fontFace.trimmingCharacters(in: .whitespacesAndNewlines)
      prefs.fontPoint = fontPoint
      prefs.labelFontPoint = labelFontPoint
      prefs.commentFontPoint = commentFontPoint
      prefs.showNotificationsWhen = showNotificationsWhen
      prefs.autoRestoreMode = autoRestoreMode.rawValue
      prefs.autoRestoreAfterPassword = (autoRestoreMode != .off)

      var overrides = [String: Bool]()
      for rule in appRules {
        let baseValue = baseAppAsciiModes[rule.bundleId] ?? false
        if rule.asciiMode != baseValue {
          overrides[rule.bundleId] = rule.asciiMode
        }
      }
      prefs.appAsciiModeOverrides = overrides
      try prefs.save()

      let engineChanged = engineSettings != initialEngineSettings
      if engineChanged {
        try RimeCustomYamlPatcher.applyEngineSettings(engineSettings)
        initialEngineSettings = engineSettings
        NSApp.squirrelAppDelegate.deploy()
        statusMessage = "已保存并触发重新部署"
      } else {
        NSApp.squirrelAppDelegate.loadSettings()
        statusMessage = "已保存并立即生效"
      }
      isSaving = false
    } catch {
      isSaving = false
      isErrorStatus = true
      statusMessage = "保存失败：\(error.localizedDescription)"
    }
  }

  func resetAppearanceToDefaults() {
    do {
      try SquirrelUIPreferences.resetFile()
      NSApp.squirrelAppDelegate.loadSettings()
      reload()
      statusMessage = "已恢复默认外观与规则"
      isErrorStatus = false
    } catch {
      isErrorStatus = true
      statusMessage = "重置失败：\(error.localizedDescription)"
    }
  }

  func reloadDictionaries() {
    userDictionaries = SquirrelDictionaryManager.loadEntries()
    dictionaryStatus = SquirrelDictionaryManager.inspectStatus()
  }

  func validateDictionaryFile(at url: URL) {
    pendingValidationResult = SquirrelDictionaryManager.validate(fileURL: url)
  }

  func confirmImportPendingDictionary() {
    guard let result = pendingValidationResult, result.isValid else { return }
    isSaving = true
    statusMessage = ""
    isErrorStatus = false
    do {
      let entry = try SquirrelDictionaryManager.importValidated(result)
      pendingValidationResult = nil
      reloadDictionaries()
      NSApp.squirrelAppDelegate.deploy()
      statusMessage = "已导入「\(entry.displayName)」（\(entry.wordCount) 词）并触发重新部署"
      isSaving = false
    } catch {
      isSaving = false
      isErrorStatus = true
      statusMessage = "导入词库失败：\(error.localizedDescription)"
    }
  }

  func toggleUserDictionary(id: String, enabled: Bool) {
    do {
      try SquirrelDictionaryManager.setEnabled(id: id, enabled: enabled)
      reloadDictionaries()
      NSApp.squirrelAppDelegate.deploy()
      statusMessage = enabled ? "已启用词库并重新部署" : "已停用词库并重新部署"
      isErrorStatus = false
    } catch {
      isErrorStatus = true
      statusMessage = "更新词库状态失败：\(error.localizedDescription)"
    }
  }

  func removeUserDictionary(id: String) {
    do {
      try SquirrelDictionaryManager.remove(id: id)
      reloadDictionaries()
      NSApp.squirrelAppDelegate.deploy()
      statusMessage = "已删除词库并重新部署"
      isErrorStatus = false
    } catch {
      isErrorStatus = true
      statusMessage = "删除词库失败：\(error.localizedDescription)"
    }
  }

  func syncUserDictionaryData() {
    NSApp.squirrelAppDelegate.syncUserData()
    statusMessage = "已触发个人词库同步导出（位于用户目录 sync/）"
    isErrorStatus = false
  }

  func validateGrammarFile(at url: URL) {
    pendingGrammarValidation = SquirrelDictionaryManager.validateGrammar(fileURL: url)
  }

  func confirmImportPendingGrammar() {
    guard let result = pendingGrammarValidation, result.isValid else { return }
    pendingGrammarValidation = nil
    isSaving = true
    let sizeText = ByteCountFormatter.string(fromByteCount: result.fileSizeBytes, countStyle: .file)
    statusMessage = "正在导入语法模型（\(sizeText)），请稍候…"
    isErrorStatus = false
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        let language = try SquirrelDictionaryManager.importValidatedGrammar(result)
        DispatchQueue.main.async {
          NSApp.squirrelAppDelegate.deploy()
          self.reloadDictionaries()
          self.statusMessage = "已导入语法模型「\(language).gram」并触发重新部署"
          self.isSaving = false
        }
      } catch {
        DispatchQueue.main.async {
          self.isSaving = false
          self.isErrorStatus = true
          self.statusMessage = "导入语法模型失败：\(error.localizedDescription)"
        }
      }
    }
  }

  func disableGrammarModel() {
    do {
      try SquirrelDictionaryManager.disableGrammar()
      NSApp.squirrelAppDelegate.deploy()
      reloadDictionaries()
      statusMessage = "已停用语言语法模型并重新部署"
      isErrorStatus = false
    } catch {
      isErrorStatus = true
      statusMessage = "停用语法模型失败：\(error.localizedDescription)"
    }
  }
}

private extension SquirrelPreferencesStore {
  func defaultPalette(dark: Bool) -> SquirrelSchemePalette {
    if dark {
      return SquirrelSchemePalette(
        backColor: NSColor(srgbRed: 0.16, green: 0.16, blue: 0.18, alpha: 1),
        borderColor: NSColor(srgbRed: 0.28, green: 0.28, blue: 0.30, alpha: 1),
        candidateTextColor: .white,
        hilitedTextColor: .white,
        hilitedBackColor: NSColor.controlAccentColor,
        labelColor: NSColor(srgbRed: 0.65, green: 0.65, blue: 0.68, alpha: 1),
        hilitedLabelColor: .white,
        commentTextColor: NSColor(srgbRed: 0.65, green: 0.65, blue: 0.68, alpha: 1)
      )
    }
    return SquirrelSchemePalette(
      backColor: .white,
      borderColor: NSColor(srgbRed: 0.85, green: 0.85, blue: 0.87, alpha: 1),
      candidateTextColor: NSColor(srgbRed: 0.15, green: 0.15, blue: 0.15, alpha: 1),
      hilitedTextColor: .white,
      hilitedBackColor: NSColor.controlAccentColor,
      labelColor: NSColor(srgbRed: 0.55, green: 0.55, blue: 0.58, alpha: 1),
      hilitedLabelColor: .white,
      commentTextColor: NSColor(srgbRed: 0.55, green: 0.55, blue: 0.58, alpha: 1)
    )
  }

  func loadSchemes(from config: SquirrelConfig) {
    var schemes = [
      SquirrelColorSchemeInfo(
        id: "native",
        name: "系统原生 (native)",
        palette: defaultPalette(dark: false),
        linear: nil,
        inlinePreedit: nil,
        translucency: nil,
        showPaging: nil,
        backgroundImage: nil,
        backgroundImageMode: nil,
        backgroundImageAlignment: nil,
        backgroundImageOpacity: nil,
        cornerRadius: nil,
        shadowSize: nil,
        borderWidth: nil,
        borderHeight: nil,
        fontFace: nil,
        fontPoint: nil,
        labelFontPoint: nil,
        commentFontPoint: nil
      )
    ]

    for key in config.getMapKeys("preset_color_schemes").sorted() {
      let prefix = "preset_color_schemes/\(key)"
      let colorSpace = SquirrelTheme.RimeColorSpace.from(name: config.getString("\(prefix)/color_space") ?? "")
      let displayName = config.getString("\(prefix)/name").map { "\($0) (\(key))" } ?? key
      let fallback = defaultPalette(dark: false)
      let back = config.getColor("\(prefix)/back_color", inSpace: colorSpace) ?? fallback.backColor
      let border = config.getColor("\(prefix)/border_color", inSpace: colorSpace) ?? back
      let text = config.getColor("\(prefix)/candidate_text_color", inSpace: colorSpace)
        ?? config.getColor("\(prefix)/text_color", inSpace: colorSpace)
        ?? fallback.candidateTextColor
      let hilitedText = config.getColor("\(prefix)/hilited_candidate_text_color", inSpace: colorSpace)
        ?? config.getColor("\(prefix)/hilited_text_color", inSpace: colorSpace)
        ?? text
      let hilitedBack = config.getColor("\(prefix)/hilited_candidate_back_color", inSpace: colorSpace)
        ?? config.getColor("\(prefix)/hilited_back_color", inSpace: colorSpace)
        ?? .clear
      let label = config.getColor("\(prefix)/label_color", inSpace: colorSpace) ?? fallback.labelColor
      let hilitedLabel = config.getColor("\(prefix)/hilited_candidate_label_color", inSpace: colorSpace) ?? hilitedText
      let comment = config.getColor("\(prefix)/comment_text_color", inSpace: colorSpace) ?? fallback.commentTextColor

      let palette = SquirrelSchemePalette(
        backColor: back,
        borderColor: border,
        candidateTextColor: text,
        hilitedTextColor: hilitedText,
        hilitedBackColor: hilitedBack,
        labelColor: label,
        hilitedLabelColor: hilitedLabel,
        commentTextColor: comment
      )
      let schemeBg: String? = if let explicit = config.getString("\(prefix)/background_image") {
        explicit.isEmpty ? nil : explicit
      } else if config.getBool("\(prefix)/show_sogou_watermark") ?? (key == "orange_ink") {
        SquirrelBackgroundImageHelper.builtinSogou
      } else {
        nil
      }
      schemes.append(SquirrelColorSchemeInfo(
        id: key,
        name: displayName,
        palette: palette,
        linear: config.getString("\(prefix)/candidate_list_layout").map { $0 == "linear" },
        inlinePreedit: config.getBool("\(prefix)/inline_preedit"),
        translucency: config.getBool("\(prefix)/translucency"),
        showPaging: config.getBool("\(prefix)/show_paging"),
        backgroundImage: schemeBg,
        backgroundImageMode: config.getString("\(prefix)/background_image_mode").flatMap(SquirrelBackgroundImageMode.init(rawValue:)),
        backgroundImageAlignment: config.getString("\(prefix)/background_image_alignment").flatMap(SquirrelBackgroundImageAlignment.init(rawValue:)),
        backgroundImageOpacity: config.getDouble("\(prefix)/background_image_opacity").map(Double.init),
        cornerRadius: config.getDouble("\(prefix)/corner_radius").map(Double.init),
        shadowSize: config.getDouble("\(prefix)/shadow_size").map(Double.init),
        borderWidth: config.getDouble("\(prefix)/border_width").map(Double.init),
        borderHeight: config.getDouble("\(prefix)/border_height").map(Double.init),
        fontFace: config.getString("\(prefix)/font_face"),
        fontPoint: config.getDouble("\(prefix)/font_point").map(Double.init),
        labelFontPoint: config.getDouble("\(prefix)/label_font_point").map(Double.init),
        commentFontPoint: config.getDouble("\(prefix)/comment_font_point").map(Double.init)
      ))
    }
    availableSchemes = schemes
  }

  func loadAppRules(from config: SquirrelConfig, overrides: [String: Bool]) {
    let allOptions = config.getAllAppOptions()
    var baseModes = [String: Bool]()
    for (bundleId, opts) in allOptions where opts["ascii_mode"] == true {
      baseModes[bundleId] = true
    }
    baseAppAsciiModes = baseModes

    var merged = baseModes
    for (bundleId, value) in overrides {
      merged[bundleId] = value
    }
    appRules = merged.keys.sorted().map { bundleId in
      makeAppRuleItem(bundleId: bundleId, asciiMode: merged[bundleId] ?? false)
    }
  }

  func makeAppRuleItem(bundleId: String, asciiMode: Bool) -> SquirrelAppRuleItem {
    let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)
    let displayName: String
    if let appURL {
      displayName = FileManager.default.displayName(atPath: appURL.path)
    } else if let known = Self.commonApps.first(where: { $0.bundleId == bundleId }) {
      displayName = known.label
    } else {
      displayName = bundleId
    }
    return SquirrelAppRuleItem(bundleId: bundleId, asciiMode: asciiMode, displayName: displayName, appURL: appURL)
  }

  func loadEngineSettings() {
    let rimeAPI: RimeApi_stdbool = rime_get_api_stdbool().pointee
    var loaded = SquirrelEngineSettings()
    var defaultCfg = RimeConfig()
    if rimeAPI.config_open("default", &defaultCfg) {
      var pageSize: Int32 = 6
      if rimeAPI.config_get_int(&defaultCfg, "menu/page_size", &pageSize) {
        loaded.pageSize = max(3, min(9, Int(pageSize)))
      }
      var goodOld = false
      if rimeAPI.config_get_bool(&defaultCfg, "ascii_composer/good_old_caps_lock", &goodOld) {
        loaded.goodOldCapsLock = goodOld
      }
      if let caps = rimeAPI.config_get_cstring(&defaultCfg, "ascii_composer/switch_key/Caps_Lock") {
        loaded.capsLockAction = String(cString: caps)
      }
      if let shiftL = rimeAPI.config_get_cstring(&defaultCfg, "ascii_composer/switch_key/Shift_L") {
        loaded.shiftLAction = String(cString: shiftL)
      }
      if let shiftR = rimeAPI.config_get_cstring(&defaultCfg, "ascii_composer/switch_key/Shift_R") {
        loaded.shiftRAction = String(cString: shiftR)
      }
      let paging = detectPagingBindings(rimeAPI: rimeAPI, config: &defaultCfg)
      loaded.pageWithMinusEqual = paging.minusEqual
      loaded.pageWithCommaPeriod = paging.commaPeriod
      _ = rimeAPI.config_close(&defaultCfg)
    }

    // 若 rime_ice 方案单独覆盖了 key_binder，则以方案生效状态为准。
    var schemaCfg = RimeConfig()
    if rimeAPI.schema_open("rime_ice", &schemaCfg) {
      let paging = detectPagingBindings(rimeAPI: rimeAPI, config: &schemaCfg)
      if paging.foundAny {
        loaded.pageWithMinusEqual = paging.minusEqual
        loaded.pageWithCommaPeriod = paging.commaPeriod
      }
      _ = rimeAPI.config_close(&schemaCfg)
    }

    engineSettings = loaded
    initialEngineSettings = loaded
  }

  func detectPagingBindings(rimeAPI: RimeApi_stdbool, config: inout RimeConfig) -> (foundAny: Bool, minusEqual: Bool, commaPeriod: Bool) {
    var iter = RimeConfigIterator()
    guard rimeAPI.config_begin_list(&iter, &config, "key_binder/bindings") else {
      return (false, true, false)
    }
    defer { rimeAPI.config_end(&iter) }
    var minusEqual = false
    var commaPeriod = false
    var count = 0
    while rimeAPI.config_next(&iter) {
      count += 1
      guard let pathPtr = iter.path else { continue }
      let basePath = String(cString: pathPtr)
      let accept = rimeAPI.config_get_cstring(&config, "\(basePath)/accept").map { String(cString: $0) }
      let send = rimeAPI.config_get_cstring(&config, "\(basePath)/send").map { String(cString: $0) }
      if (accept == "minus" || accept == "equal") && (send == "Page_Up" || send == "Page_Down") {
        minusEqual = true
      }
      if (accept == "comma" || accept == "period") && (send == "Page_Up" || send == "Page_Down") {
        commaPeriod = true
      }
    }
    return (count > 0, minusEqual, commaPeriod)
  }
}

enum RimeCustomYamlPatcher {
  static func applyEngineSettings(_ settings: SquirrelEngineSettings) throws {
    let defaultURL = try prepareEditableCustomFile(named: "default.custom.yaml")
    let defaultContent = (try? String(contentsOf: defaultURL, encoding: .utf8)) ?? "patch:\n"
    let updatedDefault = patchDefaultCustomYaml(content: defaultContent, settings: settings)
    try updatedDefault.write(to: defaultURL, atomically: true, encoding: .utf8)

    // 如果 rime_ice.custom.yaml 存在且自行覆盖了 key_binder/bindings，同步翻页键规则。
    let rimeIceURL = SquirrelApp.userDir.appendingPathComponent("rime_ice.custom.yaml")
    let sharedRimeIceURL = Bundle.main.sharedSupportURL?.appendingPathComponent("rime_ice.custom.yaml")
    let hasRimeIceCustom = FileManager.default.fileExists(atPath: rimeIceURL.path())
      || (sharedRimeIceURL.map { FileManager.default.fileExists(atPath: $0.path()) } ?? false)
    if hasRimeIceCustom {
      let editableURL = try prepareEditableCustomFile(named: "rime_ice.custom.yaml")
      let content = (try? String(contentsOf: editableURL, encoding: .utf8)) ?? ""
      if content.contains("key_binder/bindings") {
        let updated = patchKeyBinderOnly(content: content, settings: settings)
        try updated.write(to: editableURL, atomically: true, encoding: .utf8)
      }
    }
  }

  static func prepareEditableCustomFile(named fileName: String) throws -> URL {
    let fileManager = FileManager.default
    if !fileManager.fileExists(atPath: SquirrelApp.userDir.path()) {
      try fileManager.createDirectory(at: SquirrelApp.userDir, withIntermediateDirectories: true)
    }
    let userFileURL = SquirrelApp.userDir.appendingPathComponent(fileName)
    let attrs = try? fileManager.attributesOfItem(atPath: userFileURL.path())
    if let fileType = attrs?[.type] as? FileAttributeType, fileType == .typeSymbolicLink {
      // 复制符号链接目标为独立文件，避免改动外部配置仓库。
      let data = try Data(contentsOf: userFileURL)
      try fileManager.removeItem(at: userFileURL)
      try data.write(to: userFileURL, options: [.atomic])
    } else if !fileManager.fileExists(atPath: userFileURL.path()) {
      if let sharedURL = Bundle.main.sharedSupportURL?.appendingPathComponent(fileName),
         fileManager.fileExists(atPath: sharedURL.path()) {
        try fileManager.copyItem(at: sharedURL, to: userFileURL)
      } else {
        try "patch:\n".write(to: userFileURL, atomically: true, encoding: .utf8)
      }
    }
    return userFileURL
  }

  static func patchRimeIceDictionary(dictionaryName: String?) throws {
    let editableURL = try prepareEditableCustomFile(named: "rime_ice.custom.yaml")
    let content = (try? String(contentsOf: editableURL, encoding: .utf8)) ?? "patch:\n"
    let (header, originalEntries) = splitPatchYaml(content)
    let managedKeys = Set(["translator/dictionary", "translator/user_dict", "translator/prism"])
    var keptEntries = originalEntries.filter { entry in
      guard let key = entry.key else { return true }
      return !managedKeys.contains(key)
    }
    while let last = keptEntries.last, last.key == nil,
          last.lines.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
      keptEntries.removeLast()
    }
    if let dictionaryName {
      keptEntries.append(PatchEntry(key: "translator/dictionary", lines: ["  translator/dictionary: \(dictionaryName)"]))
      keptEntries.append(PatchEntry(key: "translator/user_dict", lines: ["  translator/user_dict: rime_ice"]))
      keptEntries.append(PatchEntry(key: "translator/prism", lines: ["  translator/prism: rime_ice"]))
    }
    let output = (header + keptEntries.flatMap { $0.lines }).joined(separator: "\n") + "\n"
    try output.write(to: editableURL, atomically: true, encoding: .utf8)
  }

  static func patchRimeIceGrammar(language: String?) throws {
    let editableURL = try prepareEditableCustomFile(named: "rime_ice.custom.yaml")
    let content = (try? String(contentsOf: editableURL, encoding: .utf8)) ?? "patch:\n"
    let (header, originalEntries) = splitPatchYaml(content)
    let managedKeys = Set(["grammar", "translator/contextual_suggestions", "translator/max_homophones"])
    var keptEntries = originalEntries.filter { entry in
      guard let key = entry.key else { return true }
      return !managedKeys.contains(key) && !key.hasPrefix("grammar/")
    }
    while let last = keptEntries.last, last.key == nil,
          last.lines.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
      keptEntries.removeLast()
    }
    if let language {
      keptEntries.append(PatchEntry(key: "grammar", lines: [
        "  grammar:",
        "    language: \(language)",
        "    collocation_max_length: 6",
        "    collocation_min_length: 2",
        "    collocation_penalty: -14",
        "    non_collocation_penalty: -6",
        "    weak_collocation_penalty: -100",
        "    rear_penalty: -18"
      ]))
      keptEntries.append(PatchEntry(key: "translator/contextual_suggestions", lines: ["  translator/contextual_suggestions: false"]))
      keptEntries.append(PatchEntry(key: "translator/max_homophones", lines: ["  translator/max_homophones: 8"]))
    }
    let output = (header + keptEntries.flatMap { $0.lines }).joined(separator: "\n") + "\n"
    try output.write(to: editableURL, atomically: true, encoding: .utf8)
  }

  private struct PatchEntry {
    let key: String?
    var lines: [String]
  }

  private static func splitPatchYaml(_ content: String) -> (header: [String], entries: [PatchEntry]) {
    let allLines = content.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    guard let patchIndex = allLines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "patch:" }) else {
      return (["patch:"], [])
    }
    let header = Array(allLines[...patchIndex])
    let bodyLines = Array(allLines[(patchIndex + 1)...])
    var entries = [PatchEntry]()
    var current: PatchEntry?

    for line in bodyLines {
      let isTopLevelKey = line.hasPrefix("  ") && !line.hasPrefix("   ")
        && !line.trimmingCharacters(in: .whitespaces).isEmpty
        && !line.trimmingCharacters(in: .whitespaces).hasPrefix("#")
        && !line.trimmingCharacters(in: .whitespaces).hasPrefix("-")
        && line.contains(":")
      if isTopLevelKey {
        if let existing = current {
          entries.append(existing)
        }
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let keyPart = String(trimmed.prefix(while: { $0 != ":" }))
          .trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
        current = PatchEntry(key: keyPart, lines: [line])
      } else if current != nil {
        current?.lines.append(line)
      } else {
        entries.append(PatchEntry(key: nil, lines: [line]))
      }
    }
    if let existing = current {
      entries.append(existing)
    }
    return (header, entries)
  }

  private static func patchDefaultCustomYaml(content: String, settings: SquirrelEngineSettings) -> String {
    let (header, originalEntries) = splitPatchYaml(content)
    var existingOtherBindings = [String]()
    for entry in originalEntries where entry.key == "key_binder/bindings" {
      existingOtherBindings = extractNonPagingBindings(from: entry.lines)
    }

    let managedPrefixes = ["menu/page_size", "ascii_composer", "key_binder/bindings"]
    var keptEntries = originalEntries.filter { entry in
      guard let key = entry.key else { return true }
      return !managedPrefixes.contains(where: { key == $0 || key.hasPrefix("\($0)/") })
    }

    // 清理尾部空行后附加更新的托管段。
    while let last = keptEntries.last, last.key == nil,
          last.lines.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
      keptEntries.removeLast()
    }

    let pageEntry = PatchEntry(key: "menu/page_size", lines: ["  menu/page_size: \(settings.pageSize)"])
    let asciiEntry = PatchEntry(key: "ascii_composer", lines: [
      "  ascii_composer:",
      "    good_old_caps_lock: \(settings.goodOldCapsLock ? "true" : "false")",
      "    switch_key:",
      "      Caps_Lock: \(settings.capsLockAction)",
      "      Shift_L: \(settings.shiftLAction)",
      "      Shift_R: \(settings.shiftRAction)",
      "      Control_L: noop",
      "      Control_R: noop"
    ])
    let bindingsLines = buildBindingsEntryLines(otherBindings: existingOtherBindings, settings: settings)
    let bindingsEntry = PatchEntry(key: "key_binder/bindings", lines: bindingsLines)

    keptEntries.append(pageEntry)
    keptEntries.append(asciiEntry)
    keptEntries.append(bindingsEntry)

    let outputLines = header + keptEntries.flatMap { $0.lines }
    return outputLines.joined(separator: "\n") + "\n"
  }

  private static func patchKeyBinderOnly(content: String, settings: SquirrelEngineSettings) -> String {
    let (header, originalEntries) = splitPatchYaml(content)
    var updatedEntries = [PatchEntry]()
    for entry in originalEntries {
      if entry.key == "key_binder/bindings" {
        let otherBindings = extractNonPagingBindings(from: entry.lines)
        updatedEntries.append(PatchEntry(
          key: "key_binder/bindings",
          lines: buildBindingsEntryLines(otherBindings: otherBindings, settings: settings)
        ))
      } else {
        updatedEntries.append(entry)
      }
    }
    return (header + updatedEntries.flatMap { $0.lines }).joined(separator: "\n") + "\n"
  }

  private static func extractNonPagingBindings(from lines: [String]) -> [String] {
    var result = [String]()
    for line in lines.dropFirst() {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      guard trimmed.hasPrefix("-") else { continue }
      let isPagingLine = (trimmed.contains("Page_Up") || trimmed.contains("Page_Down"))
        && (trimmed.contains("minus") || trimmed.contains("equal")
            || trimmed.contains("comma") || trimmed.contains("period"))
      if !isPagingLine {
        result.append("    \(trimmed)")
      }
    }
    return result
  }

  private static func buildBindingsEntryLines(otherBindings: [String], settings: SquirrelEngineSettings) -> [String] {
    var lines = ["  key_binder/bindings:"]
    lines.append(contentsOf: otherBindings)
    if settings.pageWithMinusEqual {
      lines.append("    - { when: paging, accept: minus, send: Page_Up }")
      lines.append("    - { when: has_menu, accept: equal, send: Page_Down }")
    }
    if settings.pageWithCommaPeriod {
      lines.append("    - { when: paging, accept: comma, send: Page_Up }")
      lines.append("    - { when: has_menu, accept: period, send: Page_Down }")
    }
    if lines.count == 1 {
      return ["  key_binder/bindings: []"]
    }
    return lines
  }
}
