//
//  SquirrelDictionaryManager.swift
//  Squirrel
//

import Foundation

enum SquirrelDictionaryFormat: String, Codable {
  case dictYaml = "dict.yaml"
  case plainText = "txt"
  case sogouScel = "scel"
  case unknown = "unknown"

  var displayName: String {
    switch self {
    case .dictYaml: return "Rime 词库 (.dict.yaml)"
    case .plainText: return "纯文本词表 (.txt)"
    case .sogouScel: return "搜狗细胞词库 (.scel)"
    case .unknown: return "未知格式"
    }
  }
}

struct SquirrelParsedWordEntry: Equatable {
  let word: String
  let pinyin: String?
  let weight: String?

  var formattedLine: String {
    if let pinyin, !pinyin.isEmpty, let weight, !weight.isEmpty {
      return "\(word)\t\(pinyin)\t\(weight)"
    }
    if let pinyin, !pinyin.isEmpty {
      return "\(word)\t\(pinyin)"
    }
    if let weight, !weight.isEmpty {
      return "\(word)\t\(weight)"
    }
    return word
  }
}

struct SquirrelDictValidationResult: Identifiable {
  let id = UUID()
  let sourceURL: URL
  let format: SquirrelDictionaryFormat
  let suggestedName: String
  let isValid: Bool
  let validEntryCount: Int
  let skippedLineCount: Int
  let duplicateCount: Int
  let errors: [String]
  let warnings: [String]
  let previewSamples: [SquirrelParsedWordEntry]
  let parsedEntries: [SquirrelParsedWordEntry]
}

struct SquirrelUserDictionaryEntry: Codable, Identifiable, Equatable {
  let id: String
  var displayName: String
  let sourceFormat: SquirrelDictionaryFormat
  let wordCount: Int
  let importedAt: Date
  var enabled: Bool
}

struct SquirrelGrammarValidationResult: Identifiable {
  let id = UUID()
  let sourceURL: URL
  let languageName: String
  let formatVersion: String
  let fileSizeBytes: Int64
  let isValid: Bool
  let errors: [String]
  let warnings: [String]
}

struct SquirrelDictionaryStatus: Equatable {
  var baseDictReady: Bool = false
  var grammarEnabled: Bool = false
  var grammarModelName: String = "未启用"
  var grammarModelSizeText: String = "-"
  var userDbSizeText: String = "-"
}

enum SquirrelDictionaryManager {
  static let maxFileSizeBytes = 50 * 1024 * 1024
  static let maxGrammarSizeBytes: Int64 = 2 * 1024 * 1024 * 1024
  static let wrapperDictName = "user_custom_ice"

  private static var userDictsDir: URL {
    SquirrelApp.userDir.appendingPathComponent("user_dicts", isDirectory: true)
  }

  private static var manifestURL: URL {
    userDictsDir.appendingPathComponent("manifest.json")
  }

  private static var wrapperDictURL: URL {
    SquirrelApp.userDir.appendingPathComponent("\(wrapperDictName).dict.yaml")
  }

  static func loadEntries() -> [SquirrelUserDictionaryEntry] {
    guard let data = try? Data(contentsOf: manifestURL),
          let entries = try? JSONDecoder().decode([SquirrelUserDictionaryEntry].self, from: data) else {
      return []
    }
    return entries.filter { entry in
      FileManager.default.fileExists(atPath: dictFileURL(for: entry.id).path())
    }
  }

  static func inspectStatus() -> SquirrelDictionaryStatus {
    let fileManager = FileManager.default
    var status = SquirrelDictionaryStatus()

    let baseCandidates = [
      SquirrelApp.userDir.appendingPathComponent("rime_ice.dict.yaml"),
      Bundle.main.sharedSupportURL?.appendingPathComponent("rime_ice.dict.yaml")
    ].compactMap { $0 }
    status.baseDictReady = baseCandidates.contains { fileManager.fileExists(atPath: $0.path()) }

    let rimeAPI: RimeApi_stdbool = rime_get_api_stdbool().pointee
    var activeLanguage: String?
    var schemaCfg = RimeConfig()
    if rimeAPI.schema_open("rime_ice", &schemaCfg) {
      if let lang = rimeAPI.config_get_cstring(&schemaCfg, "grammar/language") {
        let value = String(cString: lang).trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { activeLanguage = value }
      }
      _ = rimeAPI.config_close(&schemaCfg)
    }

    let gramDirs = [SquirrelApp.userDir, Bundle.main.sharedSupportURL].compactMap { $0 }
    if let activeLanguage {
      status.grammarEnabled = true
      status.grammarModelName = "\(activeLanguage).gram"
      for dir in gramDirs {
        let candidate = dir.appendingPathComponent("\(activeLanguage).gram")
        if fileManager.fileExists(atPath: candidate.path()) {
          let resolved = candidate.resolvingSymlinksInPath()
          if let attrs = try? fileManager.attributesOfItem(atPath: resolved.path()),
             let size = attrs[.size] as? Int64 {
            status.grammarModelSizeText = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
          }
          break
        }
      }
    } else {
      status.grammarEnabled = false
      status.grammarModelName = "未启用"
      status.grammarModelSizeText = "-"
    }

    let userDbDir = SquirrelApp.userDir.appendingPathComponent("rime_ice.userdb", isDirectory: true)
    if fileManager.fileExists(atPath: userDbDir.path()) {
      let totalSize = directorySize(at: userDbDir)
      status.userDbSizeText = ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file)
    } else {
      status.userDbSizeText = "尚未生成"
    }
    return status
  }

  static func validate(fileURL: URL) -> SquirrelDictValidationResult {
    let fileManager = FileManager.default
    let fileName = fileURL.lastPathComponent
    let lowerName = fileName.lowercased()
    let baseTitle = stripDictExtensions(from: fileName)

    guard fileManager.fileExists(atPath: fileURL.path()) else {
      return invalidResult(url: fileURL, format: .unknown, name: baseTitle, errors: ["文件不存在或无法访问。"])
    }
    if let attrs = try? fileManager.attributesOfItem(atPath: fileURL.path()),
       let size = attrs[.size] as? Int {
      if size == 0 {
        return invalidResult(url: fileURL, format: .unknown, name: baseTitle, errors: ["文件为空，未包含任何词条。"])
      }
      if size > maxFileSizeBytes {
        return invalidResult(url: fileURL, format: .unknown, name: baseTitle, errors: ["文件体积超过 50 MB 上限，请确认选择了正确的词库文件。"])
      }
    }

    guard let data = try? Data(contentsOf: fileURL) else {
      return invalidResult(url: fileURL, format: .unknown, name: baseTitle, errors: ["读取文件失败，请检查文件读取权限。"])
    }

    if lowerName.hasSuffix(".scel") {
      return validateScel(data: data, fileURL: fileURL, fallbackName: baseTitle)
    }
    if lowerName.hasSuffix(".dict.yaml") || lowerName.hasSuffix(".yaml") {
      return validateDictYaml(data: data, fileURL: fileURL, fallbackName: baseTitle)
    }
    if lowerName.hasSuffix(".txt") {
      return validatePlainText(data: data, fileURL: fileURL, fallbackName: baseTitle)
    }
    return invalidResult(
      url: fileURL,
      format: .unknown,
      name: baseTitle,
      errors: ["不支持的文件类型「.\(fileURL.pathExtension)」，仅支持 .dict.yaml、.txt 或搜狗 .scel 词库文件。"]
    )
  }

  static func importValidated(_ result: SquirrelDictValidationResult) throws -> SquirrelUserDictionaryEntry {
    guard result.isValid, !result.parsedEntries.isEmpty else {
      throw NSError(domain: "SquirrelDictionaryManager", code: 1, userInfo: [NSLocalizedDescriptionKey: "词库未通过合规校验，无法导入"])
    }
    let fileManager = FileManager.default
    if !fileManager.fileExists(atPath: userDictsDir.path()) {
      try fileManager.createDirectory(at: userDictsDir, withIntermediateDirectories: true)
    }

    var entries = loadEntries()
    let dictId = makeUniqueDictId(baseName: result.suggestedName, existing: Set(entries.map(\.id)))
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    let version = formatter.string(from: Date())

    var lines = [
      "# Rime dictionary (由鼠须管偏好设置导入)",
      "# encoding: utf-8",
      "---",
      "name: \(dictId)",
      "version: \"\(version)\"",
      "sort: by_weight",
      "..."
    ]
    lines.reserveCapacity(lines.count + result.parsedEntries.count)
    for item in result.parsedEntries {
      lines.append(item.formattedLine)
    }
    let output = lines.joined(separator: "\n") + "\n"
    try output.write(to: dictFileURL(for: dictId), atomically: true, encoding: .utf8)

    let entry = SquirrelUserDictionaryEntry(
      id: dictId,
      displayName: result.suggestedName,
      sourceFormat: result.format,
      wordCount: result.parsedEntries.count,
      importedAt: Date(),
      enabled: true
    )
    entries.insert(entry, at: 0)
    try saveEntriesAndSyncRime(entries)
    return entry
  }

  static func setEnabled(id: String, enabled: Bool) throws {
    var entries = loadEntries()
    guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
    entries[index].enabled = enabled
    try saveEntriesAndSyncRime(entries)
  }

  static func remove(id: String) throws {
    var entries = loadEntries()
    entries.removeAll { $0.id == id }
    let fileURL = dictFileURL(for: id)
    if FileManager.default.fileExists(atPath: fileURL.path()) {
      try FileManager.default.removeItem(at: fileURL)
    }
    try saveEntriesAndSyncRime(entries)
  }

  static func validateGrammar(fileURL: URL) -> SquirrelGrammarValidationResult {
    let fileManager = FileManager.default
    let fileName = fileURL.lastPathComponent
    let rawStem = (fileName as NSString).deletingPathExtension
    let safeStem = sanitizeGrammarLanguage(rawStem)

    func makeInvalid(_ message: String, size: Int64 = 0, version: String = "-") -> SquirrelGrammarValidationResult {
      SquirrelGrammarValidationResult(
        sourceURL: fileURL,
        languageName: safeStem,
        formatVersion: version,
        fileSizeBytes: size,
        isValid: false,
        errors: [message],
        warnings: []
      )
    }

    guard fileURL.pathExtension.lowercased() == "gram" else {
      return makeInvalid("文件扩展名必须为 .gram（例如 wanxiang-lts-zh-hans.gram）。")
    }
    guard fileManager.fileExists(atPath: fileURL.path()) else {
      return makeInvalid("文件不存在或无法访问。")
    }
    let resolvedURL = fileURL.resolvingSymlinksInPath()
    guard let attrs = try? fileManager.attributesOfItem(atPath: resolvedURL.path()),
          let fileSize = attrs[.size] as? Int64 else {
      return makeInvalid("无法读取文件大小，请检查权限。")
    }
    if fileSize < 64 {
      return makeInvalid("文件过小（\(fileSize) 字节），不是有效的 Rime 语法模型。", size: fileSize)
    }
    if fileSize > maxGrammarSizeBytes {
      return makeInvalid("文件体积超过 2 GB 上限，请确认选择了正确的语法模型文件。", size: fileSize)
    }

    guard let handle = try? FileHandle(forReadingFrom: resolvedURL) else {
      return makeInvalid("无法打开文件读取文件头，请检查权限。", size: fileSize)
    }
    defer { try? handle.close() }
    guard let headerData = try? handle.read(upToCount: 64), headerData.count >= 44 else {
      return makeInvalid("读取文件头失败，文件可能已损坏。", size: fileSize)
    }

    let bytes = [UInt8](headerData)
    let headerStrBytes = bytes[0..<32].prefix(while: { $0 != 0 })
    let formatHeader = String(bytes: headerStrBytes, encoding: .ascii) ?? ""
    guard formatHeader.hasPrefix("Rime::Grammar/") else {
      return makeInvalid("文件头魔数校验失败（需以 Rime::Grammar/ 开头），该文件不是有效的 librime-octagram 语法模型。", size: fileSize)
    }

    let keyTrieSize = UInt32(bytes[36])
      | (UInt32(bytes[37]) << 8)
      | (UInt32(bytes[38]) << 16)
      | (UInt32(bytes[39]) << 24)
    let trieBytes = Int64(keyTrieSize) * 4
    guard keyTrieSize > 0 && trieBytes < fileSize else {
      return makeInvalid("语法模型索引头校验异常（文件可能下载不完整或已截断）。", size: fileSize, version: formatHeader)
    }

    var warnings = [String]()
    if safeStem != rawStem {
      warnings.append("文件名包含特殊字符，导入后将自动规范化为 \(safeStem).gram。")
    }
    if fileSize < 100 * 1024 {
      warnings.append("模型体积较小（\(ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file))），请确认是完整的语法模型文件。")
    }
    return SquirrelGrammarValidationResult(
      sourceURL: fileURL,
      languageName: safeStem,
      formatVersion: formatHeader,
      fileSizeBytes: fileSize,
      isValid: true,
      errors: [],
      warnings: warnings
    )
  }

  static func importValidatedGrammar(_ result: SquirrelGrammarValidationResult) throws -> String {
    guard result.isValid else {
      throw NSError(domain: "SquirrelDictionaryManager", code: 2, userInfo: [NSLocalizedDescriptionKey: "语法模型未通过校验"])
    }
    let fileManager = FileManager.default
    if !fileManager.fileExists(atPath: SquirrelApp.userDir.path()) {
      try fileManager.createDirectory(at: SquirrelApp.userDir, withIntermediateDirectories: true)
    }
    let destURL = SquirrelApp.userDir.appendingPathComponent("\(result.languageName).gram")
    let srcResolved = result.sourceURL.resolvingSymlinksInPath().standardizedFileURL
    let dstResolved = destURL.resolvingSymlinksInPath().standardizedFileURL
    if srcResolved != dstResolved {
      if fileManager.fileExists(atPath: destURL.path()) {
        try fileManager.removeItem(at: destURL)
      }
      try fileManager.copyItem(at: srcResolved, to: destURL)
    }
    try RimeCustomYamlPatcher.patchRimeIceGrammar(language: result.languageName)
    return result.languageName
  }

  static func disableGrammar() throws {
    try RimeCustomYamlPatcher.patchRimeIceGrammar(language: nil)
  }

  private static func sanitizeGrammarLanguage(_ raw: String) -> String {
    let allowed = raw.map { char -> Character in
      if char.isASCII && (char.isLetter || char.isNumber || char == "-" || char == "_") {
        return char
      }
      return "_"
    }
    var cleaned = String(allowed).trimmingCharacters(in: CharacterSet(charactersIn: "_-"))
    while cleaned.contains("__") {
      cleaned = cleaned.replacingOccurrences(of: "__", with: "_")
    }
    return cleaned.isEmpty ? "custom_grammar" : cleaned
  }
}

private extension SquirrelDictionaryManager {
  static func dictFileURL(for id: String) -> URL {
    userDictsDir.appendingPathComponent("\(id).dict.yaml")
  }

  static func saveEntriesAndSyncRime(_ entries: [SquirrelUserDictionaryEntry]) throws {
    let fileManager = FileManager.default
    if !fileManager.fileExists(atPath: userDictsDir.path()) {
      try fileManager.createDirectory(at: userDictsDir, withIntermediateDirectories: true)
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(entries)
    try data.write(to: manifestURL, options: [.atomic])

    let enabledEntries = entries.filter(\.enabled)
    if enabledEntries.isEmpty {
      if fileManager.fileExists(atPath: wrapperDictURL.path()) {
        try? fileManager.removeItem(at: wrapperDictURL)
      }
      try RimeCustomYamlPatcher.patchRimeIceDictionary(dictionaryName: nil)
    } else {
      let formatter = DateFormatter()
      formatter.dateFormat = "yyyy-MM-dd"
      var lines = [
        "# Rime dictionary (由鼠须管偏好设置自动管理，请勿手动删除)",
        "# encoding: utf-8",
        "---",
        "name: \(wrapperDictName)",
        "version: \"\(formatter.string(from: Date()))\"",
        "sort: by_weight",
        "import_tables:",
        "  - rime_ice"
      ]
      for item in enabledEntries {
        lines.append("  - user_dicts/\(item.id)")
      }
      lines.append("...")
      let content = lines.joined(separator: "\n") + "\n"
      try content.write(to: wrapperDictURL, atomically: true, encoding: .utf8)
      try RimeCustomYamlPatcher.patchRimeIceDictionary(dictionaryName: wrapperDictName)
    }
  }

  static func invalidResult(url: URL, format: SquirrelDictionaryFormat, name: String, errors: [String], warnings: [String] = []) -> SquirrelDictValidationResult {
    SquirrelDictValidationResult(
      sourceURL: url,
      format: format,
      suggestedName: name,
      isValid: false,
      validEntryCount: 0,
      skippedLineCount: 0,
      duplicateCount: 0,
      errors: errors,
      warnings: warnings,
      previewSamples: [],
      parsedEntries: []
    )
  }

  static func decodeStrictUTF8(_ data: Data) -> (text: String?, error: String?) {
    if data.contains(0x00) {
      return (nil, "文件包含二进制空字节（\\0），请确认不是二进制文件修改后缀。")
    }
    guard var text = String(data: data, encoding: .utf8) else {
      return (nil, "文件不是合法的 UTF-8 编码，请先另存为 UTF-8 格式后再导入。")
    }
    if text.hasPrefix("\u{FEFF}") {
      text.removeFirst()
    }
    return (text, nil)
  }

  static func validateDictYaml(data: Data, fileURL: URL, fallbackName: String) -> SquirrelDictValidationResult {
    let decoded = decodeStrictUTF8(data)
    guard let text = decoded.text else {
      return invalidResult(url: fileURL, format: .dictYaml, name: fallbackName, errors: [decoded.error ?? "编码错误"])
    }
    let rawLines = text.replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
      .components(separatedBy: "\n")
    guard let startIdx = rawLines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }),
          let endIdx = rawLines[(startIdx + 1)...].firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "..." }) else {
      return invalidResult(
        url: fileURL,
        format: .dictYaml,
        name: fallbackName,
        errors: ["缺少标准的 Rime 词库头分隔符（需要以 --- 开始并以 ... 结束头部元信息）。"]
      )
    }
    var headerName: String?
    for line in rawLines[(startIdx + 1)..<endIdx] {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.hasPrefix("name:") {
        let val = trimmed.dropFirst("name:".count)
          .trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
        if !val.isEmpty { headerName = val }
      }
    }
    var headerErrors = [String]()
    if headerName == nil {
      headerErrors.append("词库头部缺少必填字段 name:（例如 name: my_words）。")
    }
    let bodyStartLine = endIdx + 2
    let bodyLines = Array(rawLines[(endIdx + 1)...])
    return parseTextBody(
      lines: bodyLines,
      startLineNumber: bodyStartLine,
      fileURL: fileURL,
      format: .dictYaml,
      suggestedName: headerName ?? fallbackName,
      initialErrors: headerErrors
    )
  }

  static func validatePlainText(data: Data, fileURL: URL, fallbackName: String) -> SquirrelDictValidationResult {
    let decoded = decodeStrictUTF8(data)
    guard let text = decoded.text else {
      return invalidResult(url: fileURL, format: .plainText, name: fallbackName, errors: [decoded.error ?? "编码错误"])
    }
    let rawLines = text.replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
      .components(separatedBy: "\n")
    return parseTextBody(
      lines: rawLines,
      startLineNumber: 1,
      fileURL: fileURL,
      format: .plainText,
      suggestedName: fallbackName,
      initialErrors: []
    )
  }

  static func parseTextBody(
    lines: [String],
    startLineNumber: Int,
    fileURL: URL,
    format: SquirrelDictionaryFormat,
    suggestedName: String,
    initialErrors: [String]
  ) -> SquirrelDictValidationResult {
    var errors = initialErrors
    var warnings = [String]()
    var entries = [SquirrelParsedWordEntry]()
    var seen = Set<String>()
    var skipped = 0
    var duplicates = 0
    let maxErrorRecords = 12

    for (offset, rawLine) in lines.enumerated() {
      let lineNumber = startLineNumber + offset
      let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty || trimmed.hasPrefix("#") {
        skipped += 1
        continue
      }

      if rawLine.unicodeScalars.contains(where: { $0.value < 0x20 && $0.value != 0x09 }) {
        if errors.count < maxErrorRecords {
          errors.append("第 \(lineNumber) 行包含非法控制字符。")
        }
        continue
      }

      let columns = rawLine.split(separator: "\t", omittingEmptySubsequences: false).map {
        $0.trimmingCharacters(in: .whitespaces)
      }
      if columns.count > 3 {
        if errors.count < maxErrorRecords {
          errors.append("第 \(lineNumber) 行超过 3 列（当前 \(columns.count) 列），请按「词汇<Tab>拼音<Tab>权重」整理。")
        }
        continue
      }

      let word = columns[0]
      if word.isEmpty {
        if errors.count < maxErrorRecords {
          errors.append("第 \(lineNumber) 行词汇列为空。")
        }
        continue
      }
      if word.count > 64 {
        if errors.count < maxErrorRecords {
          errors.append("第 \(lineNumber) 行词汇长度超过 64 个字符，疑似整段文本而非词条。")
        }
        continue
      }
      if columns.count == 1 && looksLikeSpaceSeparatedWordAndPinyin(word) {
        if errors.count < maxErrorRecords {
          errors.append("第 \(lineNumber) 行「\(word)」疑似使用空格而非 Tab 分隔词汇与拼音，请改用 Tab 分隔。")
        }
        continue
      }

      var pinyin: String?
      var weight: String?
      if columns.count == 2 {
        let second = columns[1]
        if second.isEmpty {
          // 忽略尾部多余的空 Tab 列
        } else if isValidWeight(second) {
          weight = second
        } else if isValidPinyin(second) {
          pinyin = second.lowercased()
        } else {
          if errors.count < maxErrorRecords {
            errors.append("第 \(lineNumber) 行第 2 列「\(second)」既不是合法拼音也不是合法权重。")
          }
          continue
        }
      } else if columns.count == 3 {
        let second = columns[1]
        let third = columns[2]
        if !second.isEmpty {
          guard isValidPinyin(second) else {
            if errors.count < maxErrorRecords {
              errors.append("第 \(lineNumber) 行拼音列「\(second)」格式不合规（仅允许英文字母与空格分隔音节）。")
            }
            continue
          }
          pinyin = second.lowercased()
        }
        if !third.isEmpty {
          guard isValidWeight(third) else {
            if errors.count < maxErrorRecords {
              errors.append("第 \(lineNumber) 行权重列「\(third)」不合规（需为非负整数或百分比，如 1000 或 50%）。")
            }
            continue
          }
          weight = third
        }
      }

      let dedupeKey = "\(word)\t\(pinyin ?? "")"
      if seen.contains(dedupeKey) {
        duplicates += 1
        continue
      }
      seen.insert(dedupeKey)
      entries.append(SquirrelParsedWordEntry(word: word, pinyin: pinyin, weight: weight))
    }

    if entries.isEmpty && errors.isEmpty {
      errors.append("未解析到任何有效词条，请检查文件内容是否全部为空行或注释。")
    }
    if duplicates > 0 {
      warnings.append("检测到 \(duplicates) 条重复词条，导入时已自动去重。")
    }
    if errors.count >= maxErrorRecords {
      warnings.append("错误较多，仅展示前 \(maxErrorRecords) 条不合规行。")
    }

    return SquirrelDictValidationResult(
      sourceURL: fileURL,
      format: format,
      suggestedName: suggestedName,
      isValid: errors.isEmpty && !entries.isEmpty,
      validEntryCount: entries.count,
      skippedLineCount: skipped,
      duplicateCount: duplicates,
      errors: errors,
      warnings: warnings,
      previewSamples: Array(entries.prefix(8)),
      parsedEntries: entries
    )
  }

  static func isValidWeight(_ text: String) -> Bool {
    (try? /^\d+%?$/.wholeMatch(in: text)) != nil
  }

  static func isValidPinyin(_ text: String) -> Bool {
    guard text.contains(where: { $0.isASCII && $0.isLetter }) else { return false }
    return (try? /^[A-Za-z0-9' -]+$/.wholeMatch(in: text)) != nil
  }

  static func looksLikeSpaceSeparatedWordAndPinyin(_ text: String) -> Bool {
    let parts = text.split(separator: " ", maxSplits: 1)
    guard parts.count == 2 else { return false }
    let leftHasCJK = parts[0].unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) })
    let right = String(parts[1])
    return leftHasCJK && (isValidPinyin(right) || isValidWeight(right))
  }

  static func validateScel(data: Data, fileURL: URL, fallbackName: String) -> SquirrelDictValidationResult {
    let bytes = [UInt8](data)
    guard bytes.count > 0x2628 else {
      return invalidResult(url: fileURL, format: .sogouScel, name: fallbackName, errors: ["文件长度过短，不是有效的搜狗细胞词库（.scel）。"])
    }
    let prefixValid = bytes[0] == 0x40 && bytes[1] == 0x15 && bytes[2] == 0x00 && bytes[3] == 0x00
      && (bytes[4] == 0x44 || bytes[4] == 0x45) && bytes[5] == 0x43 && bytes[6] == 0x53 && bytes[7] == 0x01
    guard prefixValid else {
      return invalidResult(url: fileURL, format: .sogouScel, name: fallbackName, errors: ["文件头签名校验失败，该文件不是标准的搜狗细胞词库（.scel）。"])
    }
    let pyMagicValid = bytes[0x1540] == 0x9D && bytes[0x1541] == 0x01 && bytes[0x1542] == 0x00 && bytes[0x1543] == 0x00
    guard pyMagicValid else {
      return invalidResult(url: fileURL, format: .sogouScel, name: fallbackName, errors: ["搜狗词库拼音表标识校验失败，文件可能已损坏。"])
    }

    let title = decodeUTF16LE(bytes: bytes, start: 0x130, maxLength: 0x338 - 0x130)
    let displayName = title.isEmpty ? fallbackName : title

    // 解析拼音表 (0x1544 ..< 0x2628)
    var pyTable = [UInt16: String]()
    var pos = 0x1544
    while pos + 4 <= 0x2628 {
      let pyIndex = readUInt16LE(bytes, at: pos)
      let pyLen = Int(readUInt16LE(bytes, at: pos + 2))
      pos += 4
      guard pyLen > 0, pos + pyLen <= 0x2628 else { break }
      let syllable = decodeUTF16LE(bytes: bytes, start: pos, maxLength: pyLen)
      if !syllable.isEmpty {
        pyTable[pyIndex] = syllable
      }
      pos += pyLen
    }
    guard !pyTable.isEmpty else {
      return invalidResult(url: fileURL, format: .sogouScel, name: displayName, errors: ["未能从 .scel 文件解析出有效拼音表。"])
    }

    // 解析词条表 (0x2628 ..< end)
    var entries = [SquirrelParsedWordEntry]()
    var seen = Set<String>()
    var duplicates = 0
    pos = 0x2628
    while pos + 4 <= bytes.count {
      let sameCount = Int(readUInt16LE(bytes, at: pos))
      let pyByteLen = Int(readUInt16LE(bytes, at: pos + 2))
      pos += 4
      guard sameCount > 0, pyByteLen >= 2, pyByteLen % 2 == 0, pos + pyByteLen <= bytes.count else {
        break
      }
      var syllables = [String]()
      syllables.reserveCapacity(pyByteLen / 2)
      for idx in stride(from: 0, to: pyByteLen, by: 2) {
        let pyId = readUInt16LE(bytes, at: pos + idx)
        if let syl = pyTable[pyId] {
          syllables.append(syl)
        }
      }
      pos += pyByteLen
      let pinyin = syllables.isEmpty ? nil : syllables.joined(separator: " ").lowercased()

      for _ in 0..<sameCount {
        guard pos + 2 <= bytes.count else { break }
        let wordByteLen = Int(readUInt16LE(bytes, at: pos))
        pos += 2
        guard wordByteLen > 0, pos + wordByteLen <= bytes.count else { break }
        let word = decodeUTF16LE(bytes: bytes, start: pos, maxLength: wordByteLen)
        pos += wordByteLen

        guard pos + 2 <= bytes.count else { break }
        let extLen = Int(readUInt16LE(bytes, at: pos))
        pos += 2
        guard pos + extLen <= bytes.count else { break }
        var weightStr: String?
        if extLen >= 2 {
          let freq = readUInt16LE(bytes, at: pos)
          if freq > 0 { weightStr = String(freq) }
        }
        pos += extLen

        guard !word.isEmpty, word.count <= 64 else { continue }
        let key = "\(word)\t\(pinyin ?? "")"
        if seen.contains(key) {
          duplicates += 1
          continue
        }
        seen.insert(key)
        entries.append(SquirrelParsedWordEntry(word: word, pinyin: pinyin, weight: weightStr))
      }
    }

    guard !entries.isEmpty else {
      return invalidResult(url: fileURL, format: .sogouScel, name: displayName, errors: ["未能从该 .scel 文件解析出任何有效词条。"])
    }
    var warnings = [String]()
    if duplicates > 0 {
      warnings.append("检测到 \(duplicates) 条重复词条，导入时已自动去重。")
    }
    return SquirrelDictValidationResult(
      sourceURL: fileURL,
      format: .sogouScel,
      suggestedName: displayName,
      isValid: true,
      validEntryCount: entries.count,
      skippedLineCount: 0,
      duplicateCount: duplicates,
      errors: [],
      warnings: warnings,
      previewSamples: Array(entries.prefix(8)),
      parsedEntries: entries
    )
  }

  static func readUInt16LE(_ bytes: [UInt8], at offset: Int) -> UInt16 {
    UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
  }

  static func decodeUTF16LE(bytes: [UInt8], start: Int, maxLength: Int) -> String {
    let end = min(bytes.count, start + maxLength)
    var units = [UInt16]()
    var offset = start
    while offset + 1 < end {
      let unit = readUInt16LE(bytes, at: offset)
      if unit == 0 { break }
      units.append(unit)
      offset += 2
    }
    return String(utf16CodeUnits: units, count: units.count).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  static func stripDictExtensions(from fileName: String) -> String {
    let lower = fileName.lowercased()
    if lower.hasSuffix(".dict.yaml") {
      return String(fileName.dropLast(".dict.yaml".count))
    }
    return (fileName as NSString).deletingPathExtension
  }

  static func makeUniqueDictId(baseName: String, existing: Set<String>) -> String {
    let ascii = baseName.lowercased().map { char -> Character in
      if char.isASCII && (char.isLetter || char.isNumber || char == "_") {
        return char
      }
      return "_"
    }
    var stem = String(ascii).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    while stem.contains("__") {
      stem = stem.replacingOccurrences(of: "__", with: "_")
    }
    if stem.isEmpty || stem == "rime_ice" || stem == wrapperDictName {
      stem = "user_dict_\(Int(Date().timeIntervalSince1970))"
    }
    var candidate = stem
    var suffix = 2
    while existing.contains(candidate) {
      candidate = "\(stem)_\(suffix)"
      suffix += 1
    }
    return candidate
  }

  static func directorySize(at url: URL) -> Int64 {
    guard let enumerator = FileManager.default.enumerator(
      at: url,
      includingPropertiesForKeys: [.fileSizeKey],
      options: [.skipsHiddenFiles]
    ) else {
      return 0
    }
    var total: Int64 = 0
    for case let fileURL as URL in enumerator {
      if let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
        total += Int64(size)
      }
    }
    return total
  }
}
