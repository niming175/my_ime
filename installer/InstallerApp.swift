import AppKit
import Carbon
import SwiftUI

final class InstallerAppDelegate: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.activate(ignoringOtherApps: true)
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    true
  }
}

@main
struct MyIMEInstallerApp: App {
  @NSApplicationDelegateAdaptor(InstallerAppDelegate.self) private var appDelegate
  @StateObject private var controller = InstallerController()

  var body: some Scene {
    WindowGroup {
      InstallerContentView(controller: controller)
        .frame(width: 490, height: 420)
    }
    .windowResizability(.contentSize)
    .windowStyle(.hiddenTitleBar)
  }
}

private enum StepState {
  case pending
  case active
  case done
  case warning
  case failed
}

private enum InstallPhase {
  case ready
  case installing
  case finished(autoSelected: Bool)
  case failed(String)
}

private enum VersionRelation {
  case notInstalled
  case older(local: String)
  case same(local: String)
  case newer(local: String)
}

@MainActor
private final class InstallerController: ObservableObject {
  nonisolated static let bundleID = "im.rime.inputmethod.SquirrelExpanded"
  nonisolated static let primaryModeID = "im.rime.inputmethod.SquirrelExpanded.Hans"
  nonisolated static let targetPath = "/Library/Input Methods/SquirrelExpanded.app"

  @Published var phase: InstallPhase = .ready
  @Published var steps: [StepState] = [.pending, .pending, .pending, .pending]
  @Published var noteText: String = ""
  @Published var testInput: String = ""
  @Published var installedVersion: String?
  private var overwriteConfirmed = false

  let stepTitles = [
    "安装到系统目录（/Library/Input Methods/）",
    "结束旧进程并准备用户配置",
    "向系统注册并启用「我的输入法」",
    "自动切换输入法，立即可用"
  ]

  var displayVersion: String {
    (Bundle.main.object(forInfoDictionaryKey: "SquirrelDisplayVersion") as? String) ?? "v0.00"
  }

  var archLabel: String {
    let raw = (Bundle.main.object(forInfoDictionaryKey: "SquirrelBuildArch") as? String) ?? "universal"
    switch raw {
    case "universal": return "Intel + Apple Silicon"
    case "arm64": return "Apple Silicon"
    case "x86_64": return "Intel"
    default: return raw
    }
  }

  var isAlreadyInstalled: Bool {
    FileManager.default.fileExists(atPath: Self.targetPath)
  }

  var versionRelation: VersionRelation {
    guard let local = installedVersion, !local.isEmpty else { return .notInstalled }
    switch Self.compareVersions(local, displayVersion) {
    case .orderedAscending: return .older(local: local)
    case .orderedSame: return .same(local: local)
    case .orderedDescending: return .newer(local: local)
    }
  }

  var primaryButtonTitle: String {
    switch versionRelation {
    case .notInstalled:
      return "一键安装"
    case .older:
      return "升级到 \(displayVersion)"
    case .same, .newer:
      return "强制覆盖安装"
    }
  }

  func checkInstalledVersionOnLaunch() {
    installedVersion = Self.detectInstalledVersion()
    guard !overwriteConfirmed else { return }
    switch versionRelation {
    case .same(let local):
      promptOverwriteOrQuit(
        message: "本地已安装了同版本「我的输入法」（\(local)），是否要继续？",
        detail: "选择「继续覆盖」将强制重新安装当前版本；选择「否」将退出安装程序。",
        isWarning: false
      )
    case .newer(let local):
      promptOverwriteOrQuit(
        message: "本地已安装了更新版本的「我的输入法」（本地 \(local)，安装包 \(displayVersion)），是否要继续？",
        detail: "继续将会用较旧版本强制覆盖本地输入法；选择「否」将退出安装程序。",
        isWarning: true
      )
    case .notInstalled, .older:
      break
    }
  }

  private func promptOverwriteOrQuit(message: String, detail: String, isWarning: Bool) {
    let alert = NSAlert()
    alert.alertStyle = isWarning ? .warning : .informational
    alert.messageText = message
    alert.informativeText = detail
    alert.addButton(withTitle: "否")
    alert.addButton(withTitle: "继续覆盖")
    let response = alert.runModal()
    if response == .alertFirstButtonReturn {
      NSApp.terminate(nil)
    } else {
      overwriteConfirmed = true
    }
  }

  func startInstall() {
    guard case .installing = phase else {
      if !overwriteConfirmed {
        checkInstalledVersionOnLaunch()
      }
      Task { await runInstall() }
      return
    }
  }

  nonisolated private static func detectInstalledVersion() -> String? {
    let fm = FileManager.default
    let candidates = [
      URL(fileURLWithPath: targetPath).appendingPathComponent("Contents/Info.plist"),
      fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Input Methods/SquirrelExpanded.app/Contents/Info.plist")
    ]
    for plistURL in candidates where fm.fileExists(atPath: plistURL.path) {
      guard let data = try? Data(contentsOf: plistURL),
            let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
        continue
      }
      if let display = dict["SquirrelDisplayVersion"] as? String, !display.isEmpty {
        return display
      }
      if let short = dict["CFBundleShortVersionString"] as? String, !short.isEmpty {
        return short.hasPrefix("v") ? short : "v\(short)"
      }
    }
    return nil
  }

  nonisolated private static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
    func parse(_ raw: String) -> (core: [Int], pre: [String]?) {
      var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      if text.hasPrefix("v") || text.hasPrefix("V") { text.removeFirst() }
      let parts = text.split(separator: "-", maxSplits: 1).map(String.init)
      let core = parts[0].split(separator: ".").map { Int($0.filter(\.isNumber)) ?? 0 }
      let pre = parts.count > 1 ? parts[1].split(separator: ".").map(String.init) : nil
      return (core, pre)
    }
    let a = parse(lhs)
    let b = parse(rhs)
    let maxCore = max(a.core.count, b.core.count)
    for idx in 0..<maxCore {
      let va = idx < a.core.count ? a.core[idx] : 0
      let vb = idx < b.core.count ? b.core[idx] : 0
      if va != vb { return va < vb ? .orderedAscending : .orderedDescending }
    }
    switch (a.pre, b.pre) {
    case (nil, nil): return .orderedSame
    case (nil, .some): return .orderedDescending
    case (.some, nil): return .orderedAscending
    case (.some(let pa), .some(let pb)):
      let maxPre = max(pa.count, pb.count)
      for idx in 0..<maxPre {
        if idx >= pa.count { return .orderedAscending }
        if idx >= pb.count { return .orderedDescending }
        if let ia = Int(pa[idx]), let ib = Int(pb[idx]) {
          if ia != ib { return ia < ib ? .orderedAscending : .orderedDescending }
        } else if pa[idx] != pb[idx] {
          return pa[idx] < pb[idx] ? .orderedAscending : .orderedDescending
        }
      }
      return .orderedSame
    }
  }

  func openKeyboardSettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
      NSWorkspace.shared.open(url)
    }
  }

  private func runInstall() async {
    phase = .installing
    noteText = ""
    steps = [.active, .pending, .pending, .pending]

    guard let payloadURL = Bundle.main.resourceURL?.appendingPathComponent("SquirrelExpanded.app"),
          FileManager.default.fileExists(atPath: payloadURL.path) else {
      steps[0] = .failed
      phase = .failed("安装包内缺少 SquirrelExpanded.app，请重新下载安装包。")
      return
    }

    // 第 1 步：提权原子拷贝到 /Library/Input Methods/（确保微信等沙盒软件可用）
    let copyResult = await Task.detached(priority: .userInitiated) {
      Self.privilegedInstallPayload(from: payloadURL.path)
    }.value

    switch copyResult {
    case .success:
      steps[0] = .done
    case .canceled:
      steps = [.pending, .pending, .pending, .pending]
      noteText = "已取消授权，未做任何修改。"
      phase = .ready
      return
    case .failure(let message):
      steps[0] = .failed
      phase = .failed("写入系统目录失败：\(message)")
      return
    }

    // 第 2 步：在当前用户会话清理旧副本、准备用户文件、结束旧进程
    steps[1] = .active
    await Task.detached(priority: .userInitiated) {
      Self.cleanupAndPrepareUserData()
    }.value
    steps[1] = .done

    // 第 3 步：在当前用户 GUI 会话内刷新 LaunchServices 并注册、启用输入法
    steps[2] = .active
    await Task.detached(priority: .userInitiated) {
      Self.refreshLaunchServices()
    }.value
    let activated = await registerEnableAndSelect()
    if activated.enabled {
      steps[2] = .done
    } else {
      steps[2] = .warning
    }

    // 第 4 步：切换并就绪
    steps[3] = activated.selected ? .done : .warning
    phase = .finished(autoSelected: activated.selected)
  }

  private enum CopyResult {
    case success
    case canceled
    case failure(String)
  }

  nonisolated private static func privilegedInstallPayload(from sourcePath: String) -> CopyResult {
    let script = """
    on run argv
      set srcPath to quoted form of (item 1 of argv)
      set cmd to "set -e; SRC=" & srcPath & "; TARGET='/Library/Input Methods/SquirrelExpanded.app'; NEW='/Library/Input Methods/SquirrelExpanded.app.new'; OLD='/Library/Input Methods/SquirrelExpanded.app.old'; /bin/rm -rf \\"$NEW\\" \\"$OLD\\"; /usr/bin/ditto \\"$SRC\\" \\"$NEW\\"; /usr/bin/xattr -cr \\"$NEW\\" >/dev/null 2>&1 || true; /usr/sbin/chown -R root:wheel \\"$NEW\\"; if [ -d \\"$TARGET\\" ]; then /bin/mv \\"$TARGET\\" \\"$OLD\\"; fi; /bin/mv \\"$NEW\\" \\"$TARGET\\"; /bin/rm -rf \\"$OLD\\""
      do shell script cmd with administrator privileges with prompt "安装「我的输入法」到系统输入法目录"
    end run
    """

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    process.arguments = ["-e", script, sourcePath]
    let stderrPipe = Pipe()
    process.standardError = stderrPipe
    process.standardOutput = Pipe()

    do {
      try process.run()
      process.waitUntilExit()
    } catch {
      return .failure(error.localizedDescription)
    }

    if process.terminationStatus == 0 {
      return .success
    }

    let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
    let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if errText.contains("-128") || errText.localizedCaseInsensitiveContains("canceled") || errText.contains("取消") {
      return .canceled
    }
    return .failure(errText.isEmpty ? "授权命令返回错误码 \(process.terminationStatus)" : errText)
  }

  nonisolated private static func cleanupAndPrepareUserData() {
    let fm = FileManager.default
    let home = fm.homeDirectoryForCurrentUser

    // 清理可能存在的用户目录重复副本，防止与系统目录冲突
    let userDup = home.appendingPathComponent("Library/Input Methods/SquirrelExpanded.app")
    if fm.fileExists(atPath: userDup.path) {
      try? fm.removeItem(at: userDup)
    }

    // 初始化农历数据库
    let lunarSrc = URL(fileURLWithPath: targetPath)
      .appendingPathComponent("Contents/SharedSupport/lua/lunar.db")
    let lunarDstDir = home.appendingPathComponent("Library/RimeExpanded/lua", isDirectory: true)
    let lunarDst = lunarDstDir.appendingPathComponent("lunar.db")
    if fm.fileExists(atPath: lunarSrc.path) && !fm.fileExists(atPath: lunarDst.path) {
      try? fm.createDirectory(at: lunarDstDir, withIntermediateDirectories: true)
      try? fm.copyItem(at: lunarSrc, to: lunarDst)
    }

    // 结束旧版本运行进程
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    running.forEach { $0.terminate() }
    runQuiet("/usr/bin/pkill", ["-f", "SquirrelExpanded\\.app/Contents/MacOS/Squirrel"])
  }

  nonisolated private static func refreshLaunchServices() {
    let lsreg = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    if FileManager.default.isExecutableFile(atPath: lsreg) {
      runQuiet(lsreg, ["-f", targetPath])
    }
  }

  private func registerEnableAndSelect() async -> (enabled: Bool, selected: Bool) {
    let appURL = URL(fileURLWithPath: Self.targetPath)
    _ = TISRegisterInputSource(appURL as CFURL)

    var targetSource: TISInputSource?
    var refreshedMenuAgent = false

    for attempt in 0..<8 {
      if let found = findInputSource(ids: [Self.primaryModeID, Self.bundleID]) {
        targetSource = found
        break
      }
      if attempt == 2 && !refreshedMenuAgent {
        refreshedMenuAgent = true
        await Task.detached(priority: .userInitiated) {
          Self.runQuiet("/usr/bin/pkill", ["-x", "TextInputMenuAgent"])
        }.value
        try? await Task.sleep(nanoseconds: 500_000_000)
        _ = TISRegisterInputSource(appURL as CFURL)
      } else {
        try? await Task.sleep(nanoseconds: 300_000_000)
      }
    }

    guard let source = targetSource else {
      return (false, false)
    }

    let enableErr = TISEnableInputSource(source)
    let isEnabled = (enableErr == noErr) || boolProperty(source, kTISPropertyInputSourceIsEnabled)
    try? await Task.sleep(nanoseconds: 200_000_000)

    let selectableSource = findInputSource(ids: [Self.primaryModeID]) ?? source
    let selectErr = TISSelectInputSource(selectableSource)
    let isSelected = (selectErr == noErr) || boolProperty(selectableSource, kTISPropertyInputSourceIsSelected)
    return (isEnabled, isSelected)
  }

  private func findInputSource(ids: [String]) -> TISInputSource? {
    guard let listRef = TISCreateInputSourceList(nil, true)?.takeRetainedValue() as? [TISInputSource] else {
      return nil
    }
    var byID = [String: TISInputSource]()
    for src in listRef {
      guard let raw = TISGetInputSourceProperty(src, kTISPropertyInputSourceID) else { continue }
      let sourceID = Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
      byID[sourceID] = src
    }
    for id in ids {
      if let match = byID[id] {
        return match
      }
    }
    return nil
  }

  private func boolProperty(_ source: TISInputSource, _ key: CFString) -> Bool {
    guard let raw = TISGetInputSourceProperty(source, key) else { return false }
    return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(raw).takeUnretainedValue())
  }

  nonisolated private static func runQuiet(_ executable: String, _ arguments: [String]) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardOutput = Pipe()
    process.standardError = Pipe()
    try? process.run()
    process.waitUntilExit()
  }
}

private struct InstallerContentView: View {
  @ObservedObject var controller: InstallerController
  @FocusState private var testFieldFocused: Bool

  var body: some View {
    VStack(spacing: 16) {
      headerView
      Divider()
      stepsView

      if case .finished(let autoSelected) = controller.phase {
        finishedSection(autoSelected: autoSelected)
      } else if case .failed(let message) = controller.phase {
        Text(message)
          .font(.caption)
          .foregroundColor(.red)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(10)
          .background(Color.red.opacity(0.08))
          .cornerRadius(8)
      } else if !controller.noteText.isEmpty {
        Text(controller.noteText)
          .font(.caption)
          .foregroundColor(.secondary)
      }

      Spacer(minLength: 4)
      footerButtons
    }
    .padding(22)
    .onAppear {
      DispatchQueue.main.async {
        controller.checkInstalledVersionOnLaunch()
      }
    }
    .onChange(of: isFinished) { done in
      if done {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
          testFieldFocused = true
        }
      }
    }
  }

  private var isFinished: Bool {
    if case .finished = controller.phase { return true }
    return false
  }

  private var headerView: some View {
    HStack(spacing: 14) {
      Image(nsImage: NSApp.applicationIconImage)
        .resizable()
        .frame(width: 58, height: 58)

      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 8) {
          Text("我的输入法")
            .font(.system(size: 17, weight: .semibold))
          Text(controller.displayVersion)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.accentColor.opacity(0.14))
            .foregroundColor(.accentColor)
            .cornerRadius(4)
        }
        Text("基于开源 Rime 鼠须管二次开发 · 开箱即用，独立配置不影响原版")
          .font(.caption)
          .foregroundColor(.secondary)
        Text("支持架构：\(controller.archLabel)\(controller.installedVersion.map { " · 本地已安装：\($0)" } ?? "") · 免注销直接生效")
          .font(.caption2)
          .foregroundColor(.secondary)
      }
      Spacer()
    }
  }

  private var stepsView: some View {
    VStack(alignment: .leading, spacing: 10) {
      ForEach(Array(controller.stepTitles.enumerated()), id: \.offset) { idx, title in
        HStack(spacing: 10) {
          stepIcon(for: controller.steps[idx])
            .frame(width: 18, height: 18)
          Text(title)
            .font(.system(size: 13))
            .foregroundColor(controller.steps[idx] == .pending ? .secondary : .primary)
          Spacer()
        }
      }
    }
    .padding(14)
    .background(Color(nsColor: .controlBackgroundColor))
    .cornerRadius(10)
  }

  @ViewBuilder
  private func stepIcon(for state: StepState) -> some View {
    switch state {
    case .pending:
      Image(systemName: "circle")
        .foregroundColor(.secondary.opacity(0.5))
    case .active:
      ProgressView()
        .controlSize(.small)
    case .done:
      Image(systemName: "checkmark.circle.fill")
        .foregroundColor(.green)
    case .warning:
      Image(systemName: "exclamationmark.circle.fill")
        .foregroundColor(.orange)
    case .failed:
      Image(systemName: "xmark.circle.fill")
        .foregroundColor(.red)
    }
  }

  private func finishedSection(autoSelected: Bool) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(autoSelected ? "安装成功！已自动切换到「我的输入法」，现在就能直接打字：" : "安装完成！如果菜单栏未自动切换，请在右上角输入法菜单或系统键盘设置中启用「我的输入法」。")
        .font(.caption)
        .foregroundColor(autoSelected ? .green : .orange)
      TextField("在这里试打几个字吧（按 = 可展开候选词）…", text: $controller.testInput)
        .textFieldStyle(.roundedBorder)
        .focused($testFieldFocused)
    }
  }

  private var footerButtons: some View {
    HStack {
      switch controller.phase {
      case .ready:
        Text("仅写入系统目录时需输入一次密码，无需注销")
          .font(.caption2)
          .foregroundColor(.secondary)
        Spacer()
        Button(controller.primaryButtonTitle) {
          controller.startInstall()
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)

      case .installing:
        Text("正在安装，请稍候…")
          .font(.caption)
          .foregroundColor(.secondary)
        Spacer()
        Button("安装中…") {}
          .disabled(true)

      case .finished:
        Button("打开键盘设置") {
          controller.openKeyboardSettings()
        }
        Spacer()
        Button("完成") {
          NSApp.terminate(nil)
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)

      case .failed:
        Button("关闭") {
          NSApp.terminate(nil)
        }
        Spacer()
        Button("重试安装") {
          controller.startInstall()
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
      }
    }
  }
}
