//
//  SquirrelApplicationDelegate.swift
//  Squirrel
//
//  Created by Leo Liu on 5/6/24.
//

import UserNotifications
import AppKit
import Carbon
import notify

final class SquirrelApplicationDelegate: NSObject, NSApplicationDelegate {
  static let rimeWikiURL = URL(string: "https://github.com/rime/home/wiki")!
  static let notificationIdentifier = "SquirrelNotification"

  let rimeAPI: RimeApi_stdbool = rime_get_api_stdbool().pointee
  var config: SquirrelConfig?
  var panel: SquirrelPanel?
  var enableNotifications = false
  var autoRestoreMode: SquirrelAutoRestoreMode = .alwaysLock
  private(set) var settingsVersion: Int = 0
  private let tmuxQueue = DispatchQueue(label: "SquirrelExpanded.tmux", qos: .utility)
  private var tmuxToken: Int32 = -1
  private var tmuxChinese: Bool?
  private var preferencesWindowController: SquirrelPreferencesWindowController?
  private var aboutWindowController: SquirrelAboutWindowController?
  private enum SecureInputPhase {
    case idle
    case probing
    case watching
    case restoring
    case waitingForFocusChange
  }

  private var lastSquirrelSourceID: String = SquirrelInstaller.InputMode.primary.rawValue
  private var wasUsingSquirrel = false
  private var secureInputPhase: SecureInputPhase = .idle
  private var secureInputWatchTimer: Timer?
  private var secureInputWatchStartedAt: Date = .distantPast
  private var secureInputWatchDeadline: Date = .distantPast
  private var restoreWorkItems: [DispatchWorkItem] = []
  private var restoreGraceUntil: Date = .distantPast
  private var mouseMonitor: Any?
  private var lastRestoreAttemptAt: Date = .distantPast

  func updateTmux(chinese: Bool, force: Bool = false) {
    guard force || tmuxChinese != chinese else { return }
    tmuxChinese = chinese
    // 串行发送，避免快速切换时旧状态覆盖新状态。
    tmuxQueue.async {
      let paths = ["/usr/local/bin/tmux", "/opt/homebrew/bin/tmux"]
      guard let path = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return }
      let task = Process()
      task.executableURL = URL(fileURLWithPath: path)
      task.arguments = ["-N", "set-option", "-gq", "@rime_zh", chinese ? "1" : "0"]
      task.standardError = FileHandle.nullDevice
      do {
        try task.run()
        task.waitUntilExit()
      } catch {
        return
      }
    }
  }

  func applicationWillFinishLaunching(_ notification: Notification) {
    panel = SquirrelPanel(position: .zero)
    addObservers()
    // tmux 启动或重载时，重新发送当前状态。
    notify_register_dispatch("im.rime.SquirrelExpanded.tmux.request", &tmuxToken, .main) { [weak self] _ in
      guard let self else { return }
      self.updateTmux(chinese: self.tmuxChinese ?? false, force: true)
    }
  }

  func applicationWillTerminate(_ notification: Notification) {
    // swiftlint:disable:next notification_center_detachment
    NotificationCenter.default.removeObserver(self)
    DistributedNotificationCenter.default().removeObserver(self)
    if tmuxToken >= 0 { notify_cancel(tmuxToken) }
    stopSecureInputWatcher()
    panel?.hide()
  }

  func deploy() {
    print("Start maintenance...")
    self.shutdownRime()
    self.startRime(fullCheck: true)
    self.loadSettings()
  }

  func syncUserData() {
    print("Sync user data")
    _ = rimeAPI.sync_user_data()
  }

  func openLogFolder() {
    NSWorkspace.shared.open(SquirrelApp.logDir)
  }

  func openRimeFolder() {
    NSWorkspace.shared.open(SquirrelApp.userDir)
  }

  func openPreferences() {
    if preferencesWindowController == nil {
      preferencesWindowController = SquirrelPreferencesWindowController()
    }
    preferencesWindowController?.reloadAndShow()
  }

  func openAbout() {
    if aboutWindowController == nil {
      aboutWindowController = SquirrelAboutWindowController()
    }
    aboutWindowController?.showAbout()
  }

  func openWiki() {
    NSWorkspace.shared.open(Self.rimeWikiURL)
  }

  static func showMessage(msgText: String?) {
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .provisional]) { _, error in
      if let error = error {
        print("User notification authorization error: \(error.localizedDescription)")
      }
    }
    center.getNotificationSettings { settings in
      if (settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional) && settings.alertSetting == .enabled {
        let content = UNMutableNotificationContent()
        content.title = NSLocalizedString("Squirrel", comment: "")
        if let msgText = msgText {
          content.subtitle = msgText
        }
        content.interruptionLevel = .active
        let request = UNNotificationRequest(identifier: Self.notificationIdentifier, content: content, trigger: nil)
        center.add(request) { error in
          if let error = error {
            print("User notification request error: \(error.localizedDescription)")
          }
        }
      }
    }
  }

  func setupRime() {
    createDirIfNotExist(path: SquirrelApp.userDir)
    #if !RELEASE_NO_LOGS
    createDirIfNotExist(path: SquirrelApp.logDir)
    #endif
    // swiftlint:disable identifier_name
    let notification_handler: @convention(c) (UnsafeMutableRawPointer?, RimeSessionId, UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Void = notificationHandler
    let context_object = Unmanaged.passUnretained(self).toOpaque()
    // swiftlint:enable identifier_name
    rimeAPI.set_notification_handler(notification_handler, context_object)

    var squirrelTraits = RimeTraits.rimeStructInit()
    squirrelTraits.setCString(Bundle.main.sharedSupportPath!, to: \.shared_data_dir)
    squirrelTraits.setCString(SquirrelApp.userDir.path(), to: \.user_data_dir)
    #if RELEASE_NO_LOGS
    squirrelTraits.min_log_level = 3
    #else
    squirrelTraits.setCString(SquirrelApp.logDir.path(), to: \.log_dir)
    #endif
    squirrelTraits.setCString("Squirrel", to: \.distribution_code_name)
    squirrelTraits.setCString("鼠鬚管", to: \.distribution_name)
    squirrelTraits.setCString(Bundle.main.object(forInfoDictionaryKey: kCFBundleVersionKey as String) as! String, to: \.distribution_version)
    squirrelTraits.setCString("rime.squirrel", to: \.app_name)
    rimeAPI.setup(&squirrelTraits)
  }

  func startRime(fullCheck: Bool) {
    print("Initializing la rime...")
    rimeAPI.initialize(nil)
    // check for configuration updates
    if rimeAPI.start_maintenance(fullCheck) {
      // update squirrel config
      // print("[DEBUG] maintenance suceeds")
      _ = rimeAPI.deploy_config_file("squirrel.yaml", "config_version")
    } else {
      // print("[DEBUG] maintenance fails")
    }
  }

  func loadSettings() {
    config = SquirrelConfig()
    if !config!.openBaseConfig() {
      return
    }

    let uiPrefs = SquirrelUIPreferences.load()
    let notificationMode = uiPrefs.showNotificationsWhen ?? config!.getString("show_notifications_when")
    enableNotifications = notificationMode != "never"
    if let raw = uiPrefs.autoRestoreMode, let mode = SquirrelAutoRestoreMode(rawValue: raw) {
      autoRestoreMode = mode
    } else if uiPrefs.autoRestoreAfterPassword == false {
      autoRestoreMode = .off
    } else {
      autoRestoreMode = .alwaysLock
    }
    if autoRestoreMode == .off {
      stopSecureInputWatcher()
    }
    if let panel = panel, let config = self.config {
      panel.load(config: config, forDarkMode: false)
      panel.load(config: config, forDarkMode: true)
    }
    settingsVersion &+= 1
  }

  func loadSettings(for schemaID: String) {
    if schemaID.count == 0 || schemaID.first == "." {
      return
    }
    let schema = SquirrelConfig()
    if let panel = panel, let config = self.config {
      if schema.open(schemaID: schemaID, baseConfig: config) && schema.has(section: "style") {
        panel.load(config: schema, forDarkMode: false)
        panel.load(config: schema, forDarkMode: true)
      } else {
        panel.load(config: config, forDarkMode: false)
        panel.load(config: config, forDarkMode: true)
      }
    }
    schema.close()
  }

  // prevent freezing the system
  func problematicLaunchDetected() -> Bool {
    var detected = false
    let logFile = FileManager.default.temporaryDirectory.appendingPathComponent("squirrel_expanded_launch.json", conformingTo: .json)
    // print("[DEBUG] archive: \(logFile)")
    do {
      let archive = try Data(contentsOf: logFile, options: [.uncached])
      let decoder = JSONDecoder()
      decoder.dateDecodingStrategy = .millisecondsSince1970
      let previousLaunch = try decoder.decode(Date.self, from: archive)
      if previousLaunch.timeIntervalSinceNow >= -2 {
        detected = true
      }
    } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {

    } catch {
      print("Error occurred during processing launch time archive: \(error.localizedDescription)")
      return detected
    }
    do {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .millisecondsSince1970
      let record = try encoder.encode(Date.now)
      try record.write(to: logFile)
    } catch {
      print("Error occurred during saving launch time to archive: \(error.localizedDescription)")
    }
    return detected
  }

  // add an awakeFromNib item so that we can set the action method.  Note that
  // any menuItems without an action will be disabled when displayed in the Text
  // Input Menu.
  func addObservers() {
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: nil, using: workspaceWillPowerOff)
    center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main, using: workspaceDidActivate)

    let notifCenter = DistributedNotificationCenter.default()
    notifCenter.addObserver(forName: .init("SquirrelExpandedReloadNotification"), object: nil, queue: nil, using: rimeNeedsReload)
    notifCenter.addObserver(forName: .init("SquirrelExpandedSyncNotification"), object: nil, queue: nil, using: rimeNeedsSync)
    let tisChanged = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)
    notifCenter.addObserver(forName: tisChanged, object: nil, queue: .main, using: inputSourceDidChange)
    if let info = currentInputSourceInfo(), isOwnInputSource(info.id) {
      lastSquirrelSourceID = info.id
      wasUsingSquirrel = true
    }
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    print("Squirrel is quitting.")
    rimeAPI.cleanup_all_sessions()
    return .terminateNow
  }

}

private func notificationHandler(contextObject: UnsafeMutableRawPointer?, sessionId: RimeSessionId, messageTypeC: UnsafePointer<CChar>?, messageValueC: UnsafePointer<CChar>?) {
  let delegate: SquirrelApplicationDelegate = Unmanaged<SquirrelApplicationDelegate>.fromOpaque(contextObject!).takeUnretainedValue()

  let messageType = messageTypeC.map { String(cString: $0) }
  let messageValue = messageValueC.map { String(cString: $0) }
  if messageType == "deploy" {
    switch messageValue {
    case "start":
      SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_start", comment: ""))
    case "success":
      SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_success", comment: ""))
    case "failure":
      SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_failure", comment: ""))
    default:
      break
    }
    return
  }
  // off
  if !delegate.enableNotifications {
    return
  }

  if messageType == "schema", let messageValue = messageValue, let schemaName = try? /^[^\/]*\/(.*)$/.firstMatch(in: messageValue)?.output.1 {
    delegate.showStatusMessage(msgTextLong: String(schemaName), msgTextShort: String(schemaName))
    return
  } else if messageType == "option" {
    let state = messageValue?.first != "!"
    let optionName = if state {
      messageValue
    } else {
      String(messageValue![messageValue!.index(after: messageValue!.startIndex)...])
    }
    if let optionName = optionName {
      optionName.withCString { name in
        let stateLabelLong = delegate.rimeAPI.get_state_label_abbreviated(sessionId, name, state, false)
        let stateLabelShort = delegate.rimeAPI.get_state_label_abbreviated(sessionId, name, state, true)
        let longLabel = stateLabelLong.str.map { String(cString: $0) }
        let shortLabel = stateLabelShort.str.map { String(cString: $0) }
        delegate.showStatusMessage(msgTextLong: longLabel, msgTextShort: shortLabel)
      }
    }
  }
}

private extension SquirrelApplicationDelegate {
  func showStatusMessage(msgTextLong: String?, msgTextShort: String?) {
    if !(msgTextLong ?? "").isEmpty || !(msgTextShort ?? "").isEmpty {
      panel?.updateStatus(long: msgTextLong ?? "", short: msgTextShort ?? "")
    }
  }

  func shutdownRime() {
    config?.close()
    rimeAPI.finalize()
  }

  func workspaceWillPowerOff(_: Notification) {
    print("Finalizing before logging out.")
    self.shutdownRime()
  }

  func rimeNeedsReload(_: Notification) {
    print("Reloading rime on demand.")
    self.deploy()
  }

  func rimeNeedsSync(_: Notification) {
    print("Sync rime on demand.")
    self.syncUserData()
  }

  func createDirIfNotExist(path: URL) {
    let fileManager = FileManager.default
    if !fileManager.fileExists(atPath: path.path()) {
      do {
        try fileManager.createDirectory(at: path, withIntermediateDirectories: true)
      } catch {
        print("Error creating user data directory: \(path.path())")
      }
    }
  }
}

extension SquirrelApplicationDelegate {
  func noteSquirrelActivated() {
    if let info = currentInputSourceInfo(), isOwnInputSource(info.id) {
      lastSquirrelSourceID = info.id
    }
    wasUsingSquirrel = true
    if secureInputPhase != .idle {
      logSecureRestore("activated -> back on \(lastSquirrelSourceID)")
      stopSecureInputWatcher()
    }
  }

  func noteSquirrelDeactivated() {
    guard autoRestoreMode != .off, wasUsingSquirrel else { return }
    if IsSecureEventInputEnabled() {
      enterWatchingSecureInput(reason: "deactivated_secure")
    } else if secureInputPhase == .idle {
      enterProbingSecureInput(reason: "deactivated")
    }
  }
}

private extension SquirrelApplicationDelegate {
  func isOwnInputSource(_ sourceId: String) -> Bool {
    guard let bundleId = Bundle.main.bundleIdentifier else { return false }
    return sourceId == bundleId || sourceId.hasPrefix("\(bundleId).")
  }

  func inputSourceDidChange(_: Notification) {
    guard let info = currentInputSourceInfo() else { return }
    if isOwnInputSource(info.id) {
      lastSquirrelSourceID = info.id
      wasUsingSquirrel = true
      if secureInputPhase != .idle {
        logSecureRestore("tisChanged -> back on \(info.id)")
        stopSecureInputWatcher()
      }
      return
    }
    guard autoRestoreMode != .off else {
      wasUsingSquirrel = false
      return
    }
    let isLayout = info.type == (kTISTypeKeyboardLayout as String)
    if IsSecureEventInputEnabled() && (wasUsingSquirrel || secureInputPhase != .idle) {
      enterWatchingSecureInput(reason: "tis_secure(\(info.id))")
      return
    }
    guard isLayout else {
      // 用户主动切到了其他第三方输入法（非键盘布局），不干预。
      wasUsingSquirrel = false
      stopSecureInputWatcher()
      return
    }

    if autoRestoreMode == .alwaysLock {
      if Date().timeIntervalSince(lastRestoreAttemptAt) < 0.8 {
        // 刚尝试拉回就被系统弹回 ABC，说明当前焦点正停留在禁止中文的密码框内，暂停重试待焦点变化。
        enterWaitingForFocusChange(reason: "bounced(\(info.id))")
      } else if secureInputPhase == .idle || secureInputPhase == .probing {
        scheduleAlwaysLockRestore(reason: "tis_layout(\(info.id))")
      } else if secureInputPhase == .restoring && Date() <= restoreGraceUntil {
        enterWaitingForFocusChange(reason: "restore_bounced(\(info.id))")
      }
    } else if wasUsingSquirrel || secureInputPhase != .idle {
      if secureInputPhase == .idle {
        enterProbingSecureInput(reason: "tis_layout(\(info.id))")
      } else if secureInputPhase == .restoring && Date() <= restoreGraceUntil {
        tryRestoreSquirrelIfNeeded(stage: "tis_bounce")
      }
    }
  }

  func workspaceDidActivate(_: Notification) {
    guard autoRestoreMode != .off else { return }
    if secureInputPhase == .watching && !IsSecureEventInputEnabled() {
      beginMultiStepRestore(reason: "workspace_activate")
    } else if secureInputPhase == .waitingForFocusChange {
      scheduleFocusChangeRestore(reason: "workspace_activate")
    } else if secureInputPhase == .restoring && Date() <= restoreGraceUntil && !IsSecureEventInputEnabled() {
      tryRestoreSquirrelIfNeeded(stage: "workspace_grace")
    } else if autoRestoreMode == .alwaysLock && secureInputPhase == .idle && !IsSecureEventInputEnabled() {
      if let info = currentInputSourceInfo(), !isOwnInputSource(info.id),
         info.type == (kTISTypeKeyboardLayout as String) {
        scheduleAlwaysLockRestore(reason: "workspace_layout(\(info.id))")
      }
    }
  }

  func enterProbingSecureInput(reason: String) {
    removeMouseMonitor()
    secureInputPhase = .probing
    secureInputWatchDeadline = Date().addingTimeInterval(2.0)
    logSecureRestore("probe_start reason=\(reason)")
    restartTimer(interval: 0.1)
  }

  func enterWatchingSecureInput(reason: String) {
    let wasWatching = secureInputPhase == .watching
    cancelPendingRestores()
    removeMouseMonitor()
    secureInputPhase = .watching
    if !wasWatching {
      secureInputWatchStartedAt = Date()
      logSecureRestore("secure_detected reason=\(reason)")
    }
    restartTimer(interval: 0.3)
  }

  func enterWaitingForFocusChange(reason: String) {
    cancelPendingRestores()
    secureInputWatchTimer?.invalidate()
    secureInputWatchTimer = nil
    let alreadyWaiting = secureInputPhase == .waitingForFocusChange
    secureInputPhase = .waitingForFocusChange
    if !alreadyWaiting {
      logSecureRestore("wait_focus_change reason=\(reason)")
    }
    installMouseMonitorIfNeeded()
  }

  func installMouseMonitorIfNeeded() {
    guard mouseMonitor == nil else { return }
    mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
      DispatchQueue.main.async {
        self?.handleGlobalMouseUp()
      }
    }
  }

  func removeMouseMonitor() {
    if let monitor = mouseMonitor {
      NSEvent.removeMonitor(monitor)
      mouseMonitor = nil
    }
  }

  func handleGlobalMouseUp() {
    guard autoRestoreMode == .alwaysLock, secureInputPhase == .waitingForFocusChange else { return }
    scheduleFocusChangeRestore(reason: "mouse_up")
  }

  func scheduleFocusChangeRestore(reason: String) {
    cancelPendingRestores()
    let work = DispatchWorkItem { [weak self] in
      guard let self, self.autoRestoreMode == .alwaysLock,
            self.secureInputPhase == .waitingForFocusChange else { return }
      if IsSecureEventInputEnabled() {
        self.enterWatchingSecureInput(reason: "focus_\(reason)_secure")
        return
      }
      guard let info = self.currentInputSourceInfo() else { return }
      if self.isOwnInputSource(info.id) {
        self.lastSquirrelSourceID = info.id
        self.wasUsingSquirrel = true
        self.logSecureRestore("already_back reason=\(reason)")
        self.stopSecureInputWatcher()
        return
      }
      if info.type == (kTISTypeKeyboardLayout as String) {
        self.lastRestoreAttemptAt = Date()
        self.selectInputSource(id: self.lastSquirrelSourceID, stage: "focus_\(reason)")
        let verify = DispatchWorkItem { [weak self] in
          guard let self, self.secureInputPhase == .waitingForFocusChange else { return }
          if let latest = self.currentInputSourceInfo(), self.isOwnInputSource(latest.id) {
            self.logSecureRestore("focus_restore_verified reason=\(reason)")
            self.stopSecureInputWatcher()
          }
        }
        self.restoreWorkItems.append(verify)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: verify)
      } else {
        self.wasUsingSquirrel = false
        self.stopSecureInputWatcher()
      }
    }
    restoreWorkItems.append(work)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
  }

  func scheduleAlwaysLockRestore(reason: String) {
    cancelPendingRestores()
    secureInputWatchTimer?.invalidate()
    secureInputWatchTimer = nil
    secureInputPhase = .restoring
    restoreGraceUntil = Date().addingTimeInterval(3.0)
    logSecureRestore("lock_schedule reason=\(reason)")

    let attempt = DispatchWorkItem { [weak self] in
      guard let self, self.autoRestoreMode == .alwaysLock, self.secureInputPhase == .restoring else { return }
      if IsSecureEventInputEnabled() {
        self.enterWatchingSecureInput(reason: "lock_became_secure")
        return
      }
      guard let info = self.currentInputSourceInfo() else { return }
      if self.isOwnInputSource(info.id) {
        self.stopSecureInputWatcher()
        return
      }
      guard info.type == (kTISTypeKeyboardLayout as String) else {
        self.wasUsingSquirrel = false
        self.stopSecureInputWatcher()
        return
      }
      self.lastRestoreAttemptAt = Date()
      self.selectInputSource(id: self.lastSquirrelSourceID, stage: "lock_once")

      let verify = DispatchWorkItem { [weak self] in
        guard let self, self.autoRestoreMode == .alwaysLock, self.secureInputPhase == .restoring else { return }
        if IsSecureEventInputEnabled() {
          self.enterWatchingSecureInput(reason: "lock_verify_secure")
          return
        }
        guard let latest = self.currentInputSourceInfo() else { return }
        if self.isOwnInputSource(latest.id) {
          self.logSecureRestore("lock_restore_verified")
          self.stopSecureInputWatcher()
        } else if latest.type == (kTISTypeKeyboardLayout as String) {
          self.enterWaitingForFocusChange(reason: "lock_verify_still_layout(\(latest.id))")
        } else {
          self.wasUsingSquirrel = false
          self.stopSecureInputWatcher()
        }
      }
      self.restoreWorkItems.append(verify)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: verify)
    }
    restoreWorkItems.append(attempt)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: attempt)
  }

  func restartTimer(interval: TimeInterval) {
    secureInputWatchTimer?.invalidate()
    secureInputWatchTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
      self?.handleSecureWatchTick()
    }
  }

  func handleSecureWatchTick() {
    guard autoRestoreMode != .off else {
      stopSecureInputWatcher()
      return
    }
    let secureNow = IsSecureEventInputEnabled()
    switch secureInputPhase {
    case .idle, .waitingForFocusChange:
      secureInputWatchTimer?.invalidate()
      secureInputWatchTimer = nil
    case .probing:
      if secureNow {
        enterWatchingSecureInput(reason: "probe_hit")
      } else if Date() > secureInputWatchDeadline {
        if let info = currentInputSourceInfo(), !isOwnInputSource(info.id) {
          if autoRestoreMode == .alwaysLock && info.type == (kTISTypeKeyboardLayout as String) {
            scheduleAlwaysLockRestore(reason: "probe_end_layout(\(info.id))")
          } else {
            wasUsingSquirrel = false
            logSecureRestore("probe_timeout -> manual(\(info.id))")
            stopSecureInputWatcher()
          }
        } else {
          stopSecureInputWatcher()
        }
      }
    case .watching:
      if !secureNow {
        beginMultiStepRestore(reason: "secure_ended")
      } else if Date().timeIntervalSince(secureInputWatchStartedAt) > 30,
                secureInputWatchTimer?.timeInterval != 1.5 {
        // 长时间停留密码/锁屏态时降低轮询频率，永不提前放弃。
        restartTimer(interval: 1.5)
      }
    case .restoring:
      if secureNow {
        enterWatchingSecureInput(reason: "reentered_secure")
      } else if Date() > restoreGraceUntil {
        if autoRestoreMode == .alwaysLock,
           let info = currentInputSourceInfo(), !isOwnInputSource(info.id),
           info.type == (kTISTypeKeyboardLayout as String) {
          enterWaitingForFocusChange(reason: "restore_grace_ended")
        } else {
          logSecureRestore("restore_window_finished")
          stopSecureInputWatcher()
        }
      }
    }
  }

  func beginMultiStepRestore(reason: String) {
    cancelPendingRestores()
    removeMouseMonitor()
    secureInputPhase = .restoring
    restoreGraceUntil = Date().addingTimeInterval(5.0)
    logSecureRestore("restore_begin reason=\(reason)")
    restartTimer(interval: 0.4)

    for delay in [0.15, 0.5, 1.0] {
      let work = DispatchWorkItem { [weak self] in
        self?.tryRestoreSquirrelIfNeeded(stage: "delay_\(delay)")
      }
      restoreWorkItems.append(work)
      DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
  }

  func cancelPendingRestores() {
    restoreWorkItems.forEach { $0.cancel() }
    restoreWorkItems.removeAll()
  }

  func stopSecureInputWatcher() {
    secureInputPhase = .idle
    secureInputWatchTimer?.invalidate()
    secureInputWatchTimer = nil
    removeMouseMonitor()
    cancelPendingRestores()
  }

  func tryRestoreSquirrelIfNeeded(stage: String) {
    guard autoRestoreMode != .off, secureInputPhase == .restoring else { return }
    if IsSecureEventInputEnabled() {
      enterWatchingSecureInput(reason: "still_secure_\(stage)")
      return
    }
    guard let info = currentInputSourceInfo() else { return }
    if isOwnInputSource(info.id) {
      lastSquirrelSourceID = info.id
      wasUsingSquirrel = true
      logSecureRestore("already_restored stage=\(stage) id=\(info.id)")
      stopSecureInputWatcher()
      return
    }
    if info.type == (kTISTypeKeyboardLayout as String) {
      lastRestoreAttemptAt = Date()
      selectInputSource(id: lastSquirrelSourceID, stage: stage)
    } else {
      wasUsingSquirrel = false
      logSecureRestore("skip_non_layout stage=\(stage) id=\(info.id) type=\(info.type)")
      stopSecureInputWatcher()
    }
  }

  func currentInputSourceInfo() -> (id: String, type: String)? {
    guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
    guard let idRef = TISGetInputSourceProperty(source, kTISPropertyInputSourceID),
          let sourceId = unsafeBitCast(idRef, to: CFString?.self) as String? else { return nil }
    let typeRef = TISGetInputSourceProperty(source, kTISPropertyInputSourceType)
    let sourceType = (typeRef.flatMap { unsafeBitCast($0, to: CFString?.self) as String? }) ?? ""
    return (sourceId, sourceType)
  }

  func selectInputSource(id targetId: String, stage: String) {
    let filter = [kTISPropertyInputSourceID: targetId] as CFDictionary
    guard let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource],
          let target = list.first else {
      logSecureRestore("restore_missing_source stage=\(stage) target=\(targetId)")
      return
    }
    let error = TISSelectInputSource(target)
    logSecureRestore("restore_call stage=\(stage) target=\(targetId) err=\(error)")
    if error == noErr {
      wasUsingSquirrel = true
    }
  }

  func logSecureRestore(_ message: String) {
    #if RELEASE_NO_LOGS
    return
    #else
    let logURL = SquirrelApp.logDir.appendingPathComponent("secure_input_restore.log")
    let timestamp = ISO8601DateFormatter().string(from: Date())
    let line = "[\(timestamp)] \(message)\n"
    guard let data = line.data(using: .utf8) else { return }
    let fileManager = FileManager.default
    if let attrs = try? fileManager.attributesOfItem(atPath: logURL.path()),
       let size = attrs[.size] as? UInt64, size > 65_536 {
      try? data.write(to: logURL, options: [.atomic])
      return
    }
    if let handle = try? FileHandle(forWritingTo: logURL) {
      defer { try? handle.close() }
      _ = try? handle.seekToEnd()
      try? handle.write(contentsOf: data)
    } else {
      try? data.write(to: logURL, options: [.atomic])
    }
    #endif
  }
}

extension NSApplication {
  var squirrelAppDelegate: SquirrelApplicationDelegate {
    self.delegate as! SquirrelApplicationDelegate
  }
}
