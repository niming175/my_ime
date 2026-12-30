//
//  SquirrelPreferencesView.swift
//  Squirrel
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class SquirrelPreferencesWindowController: NSWindowController {
  private let store = SquirrelPreferencesStore()

  init() {
    let rootView = SquirrelPreferencesView(store: store)
    let hosting = NSHostingController(rootView: rootView)
    let window = NSWindow(contentViewController: hosting)
    window.title = "鼠须管·展开版 偏好设置"
    window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
    window.setContentSize(NSSize(width: 660, height: 680))
    window.minSize = NSSize(width: 600, height: 580)
    window.center()
    window.isReleasedWhenClosed = false
    super.init(window: window)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func reloadAndShow() {
    store.reload()
    showWindow(nil)
    window?.orderFrontRegardless()
    window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
}

struct SquirrelPreferencesView: View {
  @ObservedObject var store: SquirrelPreferencesStore
  @State private var selectedTab = 0
  @State private var previewDarkMode = false

  var body: some View {
    VStack(spacing: 0) {
      Picker("", selection: $selectedTab) {
        Label("外观与主题", systemImage: "paintbrush").tag(0)
        Label("字体与字号", systemImage: "textformat.size").tag(1)
        Label("输入与按键", systemImage: "keyboard").tag(2)
        Label("应用默认英文", systemImage: "app.badge").tag(3)
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .padding(.horizontal, 16)
      .padding(.top, 12)
      .padding(.bottom, 8)

      Divider()

      if selectedTab == 0 || selectedTab == 1 {
        SquirrelCandidatePreviewCard(store: store, previewDarkMode: $previewDarkMode)
          .padding(.horizontal, 16)
          .padding(.top, 10)
          .padding(.bottom, 8)
      }

      Group {
        switch selectedTab {
        case 0:
          SquirrelAppearanceTab(store: store, previewDarkMode: $previewDarkMode)
        case 1:
          SquirrelFontTab(store: store)
        case 2:
          SquirrelInputTab(store: store)
        default:
          SquirrelAppRulesTab(store: store)
        }
      }
      .padding(.horizontal, 16)
      .padding(.top, 6)
      .frame(maxWidth: .infinity, maxHeight: .infinity)

      Divider()

      HStack(spacing: 10) {
        Button("打开配置目录") {
          NSApp.squirrelAppDelegate.openRimeFolder()
        }
        Button("恢复默认外观") {
          store.resetAppearanceToDefaults()
        }

        Spacer()

        if !store.statusMessage.isEmpty {
          Text(store.statusMessage)
            .font(.callout)
            .foregroundColor(store.isErrorStatus ? .red : .secondary)
            .lineLimit(1)
        }

        Button("保存并生效") {
          store.saveChanges()
        }
        .keyboardShortcut(.defaultAction)
        .disabled(store.isSaving)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
    }
    .frame(minWidth: 600, minHeight: 580)
  }
}

private struct SquirrelCandidatePreviewCard: View {
  @ObservedObject var store: SquirrelPreferencesStore
  @Binding var previewDarkMode: Bool
  @State private var previewExpanded = true

  private let sampleRows: [[String]] = [
    ["数", "术", "树", "🌳", "属", "叔", "书", "熟", "枢"],
    ["束", "舒", "输", "述", "殊", "鼠", "薯", "蔬", "抒"],
    ["🐭", "疏", "淑", "竖", "丨", "暑", "恕", "赎", "梳"],
    ["墅", "梳", "蜀", "恕", "倏", "署", "蔬", "戍", "塾"]
  ]

  var body: some View {
    let palette = store.effectivePreviewPalette(dark: previewDarkMode)
    let count = max(3, min(9, store.engineSettings.pageSize))
    let isLinear = store.candidateListLayout == "linear"
    let showExpanded = isLinear && previewExpanded
    let primaryFontName = store.fontFace
      .split(separator: ",")
      .first
      .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
    let bgInfo = store.backgroundImageEnabled
      ? SquirrelBackgroundImageHelper.loadImage(source: store.backgroundImagePath, backingScale: 2)
      : nil
    let reserveRightCorner = bgInfo != nil
      && store.backgroundImageMode == .original
      && store.backgroundImageAlignment == .right
      && (bgInfo?.pointSize.width ?? 0) <= 64

    VStack(spacing: 8) {
      HStack {
        Text("候选窗实时预览")
          .font(.caption)
          .foregroundColor(.secondary)
        Spacer()
        if isLinear {
          Picker("", selection: $previewExpanded) {
            Text("展开预览").tag(true)
            Text("单行预览").tag(false)
          }
          .pickerStyle(.segmented)
          .frame(width: 150)
        }
        Picker("", selection: $previewDarkMode) {
          Text("亮色预览").tag(false)
          Text("暗色预览").tag(true)
        }
        .pickerStyle(.segmented)
        .frame(width: 150)
      }

      ZStack {
        RoundedRectangle(cornerRadius: 10)
          .fill(previewDarkMode ? Color(white: 0.14) : Color(white: 0.94))
          .frame(minHeight: showExpanded ? 148 : (isLinear ? 78 : 148))

        VStack(alignment: .leading, spacing: 6) {
          if !store.inlinePreedit {
            Text("shurufa")
              .font(resolvedFont(name: primaryFontName, size: max(11, store.fontPoint - 1)))
              .foregroundColor(Color(nsColor: palette.candidateTextColor))
          }

          HStack(alignment: .top, spacing: 8) {
            if showExpanded {
              expandedGridView(columns: count, palette: palette, fontName: primaryFontName)
            } else if isLinear {
              HStack(spacing: 10) {
                ForEach(0..<count, id: \.self) { idx in
                  candidateItem(index: idx, word: sampleRows[1][idx], palette: palette,
                                fontName: primaryFontName, isActiveRow: true, isExpanded: false)
                }
              }
            } else {
              VStack(alignment: .leading, spacing: 4) {
                ForEach(0..<min(count, 5), id: \.self) { idx in
                  candidateItem(index: idx, word: sampleRows[1][idx], palette: palette,
                                fontName: primaryFontName, isActiveRow: true, isExpanded: false)
                }
              }
            }

            if store.showPaging && isLinear {
              pagingArrowsView
                .padding(.top, 2)
                .padding(.trailing, reserveRightCorner ? 14 : 2)
            } else if reserveRightCorner && isLinear {
              Spacer().frame(width: max(18, (bgInfo?.pointSize.width ?? 32) - 10))
            }
          }
        }
        .padding(.horizontal, max(8, 8 + store.borderWidth))
        .padding(.vertical, max(6, 6 + store.borderHeight))
        .background(
          ZStack {
            RoundedRectangle(cornerRadius: CGFloat(max(0, store.cornerRadius)))
              .fill(Color(nsColor: palette.backColor).opacity(store.translucency ? 0.85 : 1.0))
            if let bgInfo {
              GeometryReader { proxy in
                let rect = SquirrelBackgroundImageHelper.frame(
                  imageSize: bgInfo.pointSize,
                  in: CGRect(origin: .zero, size: proxy.size),
                  mode: store.backgroundImageMode,
                  alignment: store.backgroundImageAlignment
                )
                Image(nsImage: bgInfo.nsImage)
                  .resizable()
                  .frame(width: rect.width, height: rect.height)
                  .position(x: rect.midX, y: rect.midY)
                  .opacity(store.backgroundImageOpacity)
              }
              .clipShape(RoundedRectangle(cornerRadius: CGFloat(max(0, store.cornerRadius))))
            }
          }
        )
        .overlay(
          RoundedRectangle(cornerRadius: CGFloat(max(0, store.cornerRadius)))
            .stroke(Color(nsColor: palette.borderColor), lineWidth: 1)
        )
        .shadow(color: .black.opacity(store.shadowSize > 0 ? 0.18 : 0), radius: CGFloat(store.shadowSize))
        .padding(10)
      }
    }
  }

  private var pagingArrowsView: some View {
    VStack(spacing: 2) {
      Image(systemName: "chevron.up")
        .font(.system(size: 8, weight: .bold))
        .foregroundColor(Color(red: 1, green: 0x66 / 255.0, blue: 0x01 / 255.0))
      Image(systemName: "chevron.down")
        .font(.system(size: 8, weight: .bold))
        .foregroundColor(Color(red: 1, green: 0x66 / 255.0, blue: 0x01 / 255.0))
    }
    .frame(width: 14)
  }

  private func expandedGridView(columns: Int, palette: SquirrelSchemePalette, fontName: String) -> some View {
    let rowTint = Color(red: 1, green: 246 / 255.0, blue: 243 / 255.0)
    return Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 4) {
      ForEach(0..<sampleRows.count, id: \.self) { rowIndex in
        let isActiveRow = rowIndex == 1
        GridRow {
          ForEach(0..<columns, id: \.self) { colIndex in
            candidateItem(
              index: colIndex,
              word: sampleRows[rowIndex][colIndex],
              palette: palette,
              fontName: fontName,
              isActiveRow: isActiveRow,
              isExpanded: true
            )
            .padding(.horizontal, 4)
            .background(
              Group {
                if isActiveRow {
                  rowBandCell(isFirst: colIndex == 0, isLast: colIndex == columns - 1, color: rowTint)
                }
              }
            )
          }
        }
      }
    }
  }

  @ViewBuilder
  private func rowBandCell(isFirst: Bool, isLast: Bool, color: Color) -> some View {
    if isFirst && isLast {
      RoundedRectangle(cornerRadius: 6).fill(color)
    } else if isFirst {
      ZStack(alignment: .trailing) {
        RoundedRectangle(cornerRadius: 6).fill(color)
        Rectangle().fill(color).frame(width: 6)
      }
    } else if isLast {
      ZStack(alignment: .leading) {
        RoundedRectangle(cornerRadius: 6).fill(color)
        Rectangle().fill(color).frame(width: 6)
      }
    } else {
      Rectangle().fill(color)
    }
  }

  private func candidateItem(
    index: Int,
    word: String,
    palette: SquirrelSchemePalette,
    fontName: String,
    isActiveRow: Bool,
    isExpanded: Bool
  ) -> some View {
    let isHilited = isActiveRow && index == 0
    let activeCellTint = Color(red: 1, green: 236 / 255.0, blue: 230 / 255.0)
    let cellBackground: Color = if isHilited {
      palette.hilitedBackColor.alphaComponent > 0.01
        ? Color(nsColor: palette.hilitedBackColor)
        : (isExpanded ? activeCellTint : .clear)
    } else {
      .clear
    }
    return HStack(alignment: .firstTextBaseline, spacing: 3) {
      Text("\(index + 1)")
        .font(resolvedFont(name: "", size: store.labelFontPoint))
        .foregroundColor(Color(nsColor: isHilited ? palette.hilitedLabelColor : palette.labelColor))
        .opacity(isActiveRow ? 1 : 0)
      Text(word)
        .font(resolvedFont(name: fontName, size: store.fontPoint))
        .foregroundColor(Color(nsColor: isHilited ? palette.hilitedTextColor : palette.candidateTextColor))
    }
    .padding(.horizontal, 6)
    .padding(.vertical, 2)
    .background(
      RoundedRectangle(cornerRadius: 6)
        .fill(cellBackground)
    )
  }

  private func resolvedFont(name: String, size: Double) -> Font {
    let clamped = CGFloat(max(9, min(36, size)))
    if !name.isEmpty, NSFont(name: name, size: clamped) != nil {
      return .custom(name, size: clamped)
    }
    return .system(size: clamped)
  }
}

private struct SquirrelAppearanceTab: View {
  @ObservedObject var store: SquirrelPreferencesStore
  @Binding var previewDarkMode: Bool

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        GroupBox("预设主题") {
          VStack(spacing: 10) {
            HStack {
              Text("亮色模式主题")
              Spacer()
              Picker("", selection: $store.lightColorScheme) {
                ForEach(store.availableSchemes) { scheme in
                  Text(scheme.name).tag(scheme.id)
                }
              }
              .labelsHidden()
              .frame(width: 260)
            }
            HStack {
              Text("暗色模式主题")
              Spacer()
              Picker("", selection: $store.darkColorScheme) {
                ForEach(store.availableSchemes) { scheme in
                  Text(scheme.name).tag(scheme.id)
                }
              }
              .labelsHidden()
              .frame(width: 260)
            }
          }
          .padding(8)
        }

        GroupBox("布局与样式") {
          VStack(spacing: 10) {
            HStack {
              Text("候选词排列方向")
              Spacer()
              Picker("", selection: $store.candidateListLayout) {
                Text("横向线性（支持展开）").tag("linear")
                Text("纵向堆叠").tag("stacked")
              }
              .pickerStyle(.segmented)
              .frame(width: 260)
            }

            HStack(spacing: 24) {
              Toggle("行内显示拼音", isOn: $store.inlinePreedit)
              Toggle("磨砂透明", isOn: $store.translucency)
              Toggle("显示翻页箭头", isOn: $store.showPaging)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            sliderRow(title: "窗口圆角", value: $store.cornerRadius, range: 0...20, unit: "pt")
            sliderRow(title: "窗口阴影", value: $store.shadowSize, range: 0...16, unit: "pt")
            sliderRow(title: "水平边距", value: $store.borderWidth, range: -2...16, unit: "pt")
            sliderRow(title: "垂直边距", value: $store.borderHeight, range: -2...16, unit: "pt")
          }
          .padding(8)
        }

        GroupBox("背景图") {
          VStack(alignment: .leading, spacing: 10) {
            HStack {
              Toggle("启用背景图", isOn: $store.backgroundImageEnabled)
              Spacer()
              Text(store.backgroundImageDisplayName)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
            }

            HStack(spacing: 8) {
              Button("选择本地图片…") { pickBackgroundImage() }
              Button("默认搜狗背景图") { store.useBuiltinSogouBackground() }
              if store.backgroundImageEnabled {
                Button("清除") { store.backgroundImageEnabled = false }
              }
            }
            .controlSize(.small)

            if store.backgroundImageEnabled {
              HStack {
                Text("填充模式")
                Spacer()
                Picker("", selection: $store.backgroundImageMode) {
                  ForEach(SquirrelBackgroundImageMode.allCases, id: \.self) { mode in
                    Text(mode.displayName).tag(mode)
                  }
                }
                .pickerStyle(.segmented)
                .frame(width: 280)
              }

              HStack {
                Text("对齐方式")
                Spacer()
                Picker("", selection: $store.backgroundImageAlignment) {
                  ForEach(SquirrelBackgroundImageAlignment.allCases, id: \.self) { align in
                    Text(align.displayName).tag(align)
                  }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
                .disabled(store.backgroundImageMode == .stretch)
              }

              HStack {
                Text("不透明度")
                  .frame(width: 72, alignment: .leading)
                Slider(value: $store.backgroundImageOpacity, in: 0.1...1.0, step: 0.05)
                Text("\(Int(round(store.backgroundImageOpacity * 100)))%")
                  .monospacedDigit()
                  .frame(width: 48, alignment: .trailing)
              }
            }
          }
          .padding(8)
        }

        GroupBox("自定义配色") {
          VStack(alignment: .leading, spacing: 10) {
            HStack {
              Toggle("启用自定义配色（覆盖主题色）", isOn: $store.customColorsEnabled)
              Spacer()
              Button("从当前预览主题取色") {
                store.loadColorsFromSelectedScheme(dark: previewDarkMode)
                store.customColorsEnabled = true
              }
              .controlSize(.small)
            }

            if store.customColorsEnabled {
              LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ColorPicker("背景颜色", selection: $store.backColor, supportsOpacity: true)
                ColorPicker("边框颜色", selection: $store.borderColor, supportsOpacity: true)
                ColorPicker("候选词文字", selection: $store.candidateTextColor, supportsOpacity: true)
                ColorPicker("高亮文字", selection: $store.hilitedTextColor, supportsOpacity: true)
                ColorPicker("高亮背景", selection: $store.hilitedBackColor, supportsOpacity: true)
                ColorPicker("序号颜色", selection: $store.labelColor, supportsOpacity: true)
                ColorPicker("高亮序号", selection: $store.hilitedLabelColor, supportsOpacity: true)
                ColorPicker("注释文字", selection: $store.commentTextColor, supportsOpacity: true)
              }
            }
          }
          .padding(8)
        }
      }
      .padding(.vertical, 8)
    }
  }

  private func sliderRow(title: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String) -> some View {
    HStack {
      Text(title)
        .frame(width: 72, alignment: .leading)
      Slider(value: value, in: range, step: 1)
      Text("\(Int(value.wrappedValue)) \(unit)")
        .monospacedDigit()
        .frame(width: 48, alignment: .trailing)
    }
  }

  private func pickBackgroundImage() {
    let panel = NSOpenPanel()
    panel.title = "选择候选框背景图片"
    panel.allowedContentTypes = [.image]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    if panel.runModal() == .OK, let url = panel.url {
      store.importBackgroundImage(from: url)
    }
  }
}

private struct SquirrelFontTab: View {
  @ObservedObject var store: SquirrelPreferencesStore
  @State private var selectedFamily: String = ""

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        GroupBox("字体选择") {
          VStack(alignment: .leading, spacing: 10) {
            HStack {
              Text("快速选择系统字体")
              Spacer()
              Picker("", selection: $selectedFamily) {
                Text("跟随默认字体").tag("")
                ForEach(store.availableFonts, id: \.self) { family in
                  Text(family).tag(family)
                }
              }
              .labelsHidden()
              .frame(width: 260)
              .onChange(of: selectedFamily) { newValue in
                if !newValue.isEmpty {
                  store.fontFace = newValue
                }
              }
            }

            HStack {
              Text("字体名称 / 字体链")
              Spacer()
              TextField("留空使用系统默认，多个字体用逗号分隔", text: $store.fontFace)
                .textFieldStyle(.roundedBorder)
                .frame(width: 320)
            }
          }
          .padding(8)
        }

        GroupBox("字号设置") {
          VStack(spacing: 12) {
            fontSizeRow(title: "候选词字号", value: $store.fontPoint, range: 11...32)
            fontSizeRow(title: "序号字号", value: $store.labelFontPoint, range: 9...24)
            fontSizeRow(title: "注释字号", value: $store.commentFontPoint, range: 9...24)
          }
          .padding(8)
        }
      }
      .padding(.vertical, 8)
    }
    .onAppear {
      let primary = store.fontFace.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
      selectedFamily = store.availableFonts.contains(primary) ? primary : ""
    }
  }

  private func fontSizeRow(title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
    HStack {
      Text(title)
        .frame(width: 90, alignment: .leading)
      Slider(value: value, in: range, step: 1)
      Stepper("\(Int(value.wrappedValue)) pt", value: value, in: range, step: 1)
        .monospacedDigit()
        .frame(width: 96, alignment: .trailing)
    }
  }
}

private struct SquirrelInputTab: View {
  @ObservedObject var store: SquirrelPreferencesStore

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        GroupBox("候选词与提示") {
          VStack(spacing: 10) {
            HStack {
              Text("每页候选词数量")
              Spacer()
              Stepper("\(store.engineSettings.pageSize) 个", value: $store.engineSettings.pageSize, in: 3...9)
                .monospacedDigit()
            }
            HStack {
              Text("中英文状态切换提示")
              Spacer()
              Picker("", selection: $store.showNotificationsWhen) {
                ForEach(SquirrelPreferencesStore.notificationOptions, id: \.value) { option in
                  Text(option.label).tag(option.value)
                }
              }
              .labelsHidden()
              .frame(width: 220)
            }
            HStack {
              Text("密码框防掉线恢复")
              Spacer()
              Picker("", selection: $store.autoRestoreMode) {
                ForEach(SquirrelAutoRestoreMode.allCases, id: \.self) { mode in
                  Text(mode.displayName).tag(mode)
                }
              }
              .labelsHidden()
              .frame(width: 220)
            }
            if store.autoRestoreMode == .alwaysLock {
              Text("防掉线自动拉回：离开密码框或意外切到 ABC 时自动恢复回鼠须管（平时请在鼠须管内用 Caps Lock / Shift 切换中英文）。")
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
          }
          .padding(8)
        }

        GroupBox("中英文切换快捷键") {
          VStack(spacing: 10) {
            Toggle("Caps Lock 仅切换大小写（关闭则用于切换中英文）", isOn: $store.engineSettings.goodOldCapsLock)
              .frame(maxWidth: .infinity, alignment: .leading)

            switchKeyPicker(title: "Caps Lock 行为", selection: $store.engineSettings.capsLockAction)
            switchKeyPicker(title: "左 Shift 行为", selection: $store.engineSettings.shiftLAction)
            switchKeyPicker(title: "右 Shift 行为", selection: $store.engineSettings.shiftRAction)
          }
          .padding(8)
        }

        GroupBox("候选词翻页键") {
          VStack(alignment: .leading, spacing: 8) {
            Toggle("使用 - / = 键翻页（横向布局下 = 同时触发展开）", isOn: $store.engineSettings.pageWithMinusEqual)
            Toggle("使用 , / . 键翻页", isOn: $store.engineSettings.pageWithCommaPeriod)
            Text("修改候选词数量、中英切换键或翻页键后，点击「保存并生效」会自动写入配置并重新部署。")
              .font(.caption)
              .foregroundColor(.secondary)
          }
          .padding(8)
        }
      }
      .padding(.vertical, 8)
    }
  }

  private func switchKeyPicker(title: String, selection: Binding<String>) -> some View {
    HStack {
      Text(title)
      Spacer()
      Picker("", selection: selection) {
        ForEach(SquirrelPreferencesStore.switchKeyOptions, id: \.value) { option in
          Text(option.label).tag(option.value)
        }
      }
      .labelsHidden()
      .frame(width: 220)
    }
  }
}

private struct SquirrelAppRulesTab: View {
  @ObservedObject var store: SquirrelPreferencesStore
  @State private var manualBundleId = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 8) {
        Button("选择应用程序…") {
          pickApplication()
        }

        Menu("快速添加常用应用") {
          ForEach(SquirrelPreferencesStore.commonApps, id: \.bundleId) { app in
            Button(app.label) {
              store.addOrEnableAppRule(bundleId: app.bundleId)
            }
          }
        }
        .frame(width: 150)

        Spacer()
      }

      HStack(spacing: 8) {
        TextField("手动输入 Bundle ID，例如 com.microsoft.VSCode", text: $manualBundleId)
          .textFieldStyle(.roundedBorder)
        Button("添加") {
          store.addOrEnableAppRule(bundleId: manualBundleId)
          manualBundleId = ""
        }
        .disabled(manualBundleId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }

      List {
        ForEach(store.appRules) { rule in
          HStack(spacing: 10) {
            appIcon(for: rule)
              .resizable()
              .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
              Text(rule.displayName)
                .font(.body)
              Text(rule.bundleId)
                .font(.caption)
                .foregroundColor(.secondary)
            }
            Spacer()
            Toggle("默认英文", isOn: Binding(
              get: { rule.asciiMode },
              set: { store.toggleAppRule(bundleId: rule.bundleId, asciiMode: $0) }
            ))
            .toggleStyle(.switch)
            .labelsHidden()

            Button(role: .destructive) {
              store.removeAppRule(bundleId: rule.bundleId)
            } label: {
              Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("关闭或移除此规则")
          }
          .padding(.vertical, 2)
        }
      }
      .listStyle(.bordered(alternatesRowBackgrounds: true))

      Text("开启开关后，切换到对应应用时会自动默认使用英文状态；保存后立即生效。")
        .font(.caption)
        .foregroundColor(.secondary)
    }
    .padding(.vertical, 8)
  }

  private func appIcon(for rule: SquirrelAppRuleItem) -> Image {
    if let appURL = rule.appURL {
      return Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
    }
    return Image(systemName: "app")
  }

  private func pickApplication() {
    let panel = NSOpenPanel()
    panel.title = "选择要默认英文的应用程序"
    panel.allowedContentTypes = [.applicationBundle]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    if panel.runModal() == .OK,
       let url = panel.url,
       let bundleId = Bundle(url: url)?.bundleIdentifier {
      store.addOrEnableAppRule(bundleId: bundleId)
    }
  }
}
