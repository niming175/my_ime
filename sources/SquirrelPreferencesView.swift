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
    window.title = "我的输入法 偏好设置 (\(SquirrelApp.displayVersion))"
    window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
    window.setContentSize(NSSize(width: 700, height: 690))
    window.minSize = NSSize(width: 640, height: 580)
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
        Label("词库管理", systemImage: "books.vertical").tag(4)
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
        case 3:
          SquirrelAppRulesTab(store: store)
        default:
          SquirrelDictionaryTab(store: store)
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
        Button("关于 (\(SquirrelApp.displayVersion))") {
          NSApp.squirrelAppDelegate.openAbout()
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
    .frame(minWidth: 640, minHeight: 580)
    .sheet(item: $store.pendingValidationResult) { result in
      SquirrelDictValidationSheet(result: result, store: store)
    }
    .sheet(item: $store.pendingGrammarValidation) { result in
      SquirrelGrammarValidationSheet(result: result, store: store)
    }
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
          .fill(
            store.translucency
              ? AnyShapeStyle(LinearGradient(
                  colors: previewDarkMode
                    ? [.indigo.opacity(0.45), .teal.opacity(0.35), .purple.opacity(0.4)]
                    : [.orange.opacity(0.22), .blue.opacity(0.2), .pink.opacity(0.2)],
                  startPoint: .topLeading, endPoint: .bottomTrailing))
              : AnyShapeStyle(previewDarkMode ? Color(white: 0.14) : Color(white: 0.94))
          )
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
            if store.translucency && store.blurStrength > 0.01 {
              RoundedRectangle(cornerRadius: CGFloat(max(0, store.cornerRadius)))
                .fill(.ultraThinMaterial)
                .opacity(store.blurStrength)
            }
            RoundedRectangle(cornerRadius: CGFloat(max(0, store.cornerRadius)))
              .fill(Color(nsColor: palette.backColor).opacity(store.translucency ? store.backgroundOpacity : 1.0))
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
            if store.translucency {
              HStack {
                Text("背景透明度").frame(width: 96, alignment: .leading)
                Slider(value: Binding(get: { 1.0 - store.backgroundOpacity }, set: { store.backgroundOpacity = max(0, min(1, 1.0 - $0)) }), in: 0...1, step: 0.05)
                Text("\(Int(round((1.0 - store.backgroundOpacity) * 100)))%")
                  .font(.system(.caption, design: .monospaced)).frame(width: 48, alignment: .trailing)
              }
              HStack {
                Text("磨砂度").frame(width: 96, alignment: .leading)
                Slider(value: $store.blurStrength, in: 0...1, step: 0.05)
                Text("\(Int(round(store.blurStrength * 100)))%")
                  .font(.system(.caption, design: .monospaced)).frame(width: 48, alignment: .trailing)
              }
            }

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
              Text("防掉线自动拉回：离开密码框或意外切到 ABC 时自动恢复回我的输入法（平时请在输入法内用 Caps Lock / Shift 切换中英文）。")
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

private struct SquirrelDictionaryTab: View {
  @ObservedObject var store: SquirrelPreferencesStore

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        GroupBox("当前生效词库与模型") {
          VStack(spacing: 8) {
            statusRow(title: "内置基础词库", value: store.dictionaryStatus.baseDictReady ? "雾凇拼音 (rime_ice) 已就绪" : "未检测到")
            statusRow(
              title: "语言语法模型",
              value: store.dictionaryStatus.grammarEnabled
                ? "\(store.dictionaryStatus.grammarModelName) (\(store.dictionaryStatus.grammarModelSizeText))"
                : "未启用（可按需下载 .gram 导入）"
            )
            statusRow(title: "个人词频记忆 (rime_ice.userdb)", value: store.dictionaryStatus.userDbSizeText)

            HStack(spacing: 8) {
              Button("同步导出个人词库") {
                store.syncUserDictionaryData()
              }
              Button("打开配置目录") {
                NSApp.squirrelAppDelegate.openRimeFolder()
              }
              Spacer()
            }
            .controlSize(.small)
            .padding(.top, 2)
          }
          .padding(8)
        }

        GroupBox("导入语言语法模型（.gram）") {
          VStack(alignment: .leading, spacing: 8) {
            Text("语法模型用于大幅提升长句整句准确度，因体积较大（通常几十～数百 MB）不内置在安装包中，可自行下载后导入：")
              .font(.caption)
              .foregroundColor(.secondary)

            Text("格式规范：仅支持 Rime 八股文 / 万象语言模型（.gram 扩展名，文件头需为 Rime::Grammar/，体积 ≤ 2 GB），导入前会自动校验文件头与索引完整性。")
              .font(.caption)
              .foregroundColor(.secondary)

            HStack(spacing: 8) {
              Button("选择 .gram 模型导入…") {
                pickGrammarFile()
              }
              .disabled(store.isSaving)

              if store.dictionaryStatus.grammarEnabled {
                Button("停用当前模型") {
                  store.disableGrammarModel()
                }
                .disabled(store.isSaving)
              }
              Spacer()
            }
            .padding(.top, 2)
          }
          .padding(8)
        }

        GroupBox("导入词库（格式与内容规范）") {
          VStack(alignment: .leading, spacing: 8) {
            Text("支持以下 3 种格式（单文件 ≤ 50 MB），导入前会自动执行编码、结构与逐行合规校验：")
              .font(.callout)
              .fontWeight(.medium)

            VStack(alignment: .leading, spacing: 5) {
              Text("1. Rime 标准词库（.dict.yaml，UTF-8 编码）")
                .font(.caption).fontWeight(.semibold)
              Text("   需包含 --- / name: 词库名 / ... 头部；正文以 Tab 分隔：词汇<Tab>拼音<Tab>权重（拼音与权重可省略）。")
                .font(.caption).foregroundColor(.secondary)

              Text("2. 纯文本词表（.txt，UTF-8 编码）")
                .font(.caption).fontWeight(.semibold)
              Text("   支持每行 1 个词（自动注音），或 Tab 分隔：词汇<Tab>拼音<Tab>权重 / 词汇<Tab>权重；# 开头为注释。")
                .font(.caption).foregroundColor(.secondary)

              Text("3. 搜狗细胞词库（.scel）")
                .font(.caption).fontWeight(.semibold)
              Text("   原生校验文件头与拼音表，自动转换为标准 Rime .dict.yaml 词库。")
                .font(.caption).foregroundColor(.secondary)
            }

            HStack {
              Text("示例：鼠须管[Tab]shu xu guan[Tab]1000   或   开箱即用[Tab]500")
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.secondary)
              Spacer()
              Button("选择词库文件导入…") {
                pickDictionaryFile()
              }
            }
            .padding(.top, 4)
          }
          .padding(8)
        }

        GroupBox("已导入的自定义词库（\(store.userDictionaries.count)）") {
          if store.userDictionaries.isEmpty {
            Text("暂未导入自定义词库。导入后的词库会安全挂载在雾凇词库之外，并完整保留你的个人词频。")
              .font(.caption)
              .foregroundColor(.secondary)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(8)
          } else {
            VStack(spacing: 8) {
              ForEach(store.userDictionaries) { item in
                HStack(spacing: 10) {
                  VStack(alignment: .leading, spacing: 2) {
                    Text(item.displayName)
                      .font(.body)
                    Text("\(item.sourceFormat.displayName) · \(item.wordCount) 条词汇 · user_dicts/\(item.id).dict.yaml")
                      .font(.caption)
                      .foregroundColor(.secondary)
                  }
                  Spacer()
                  Toggle("", isOn: Binding(
                    get: { item.enabled },
                    set: { store.toggleUserDictionary(id: item.id, enabled: $0) }
                  ))
                  .toggleStyle(.switch)
                  .labelsHidden()

                  Button(role: .destructive) {
                    store.removeUserDictionary(id: item.id)
                  } label: {
                    Image(systemName: "trash")
                  }
                  .buttonStyle(.borderless)
                  .help("删除此导入词库")
                }
                .padding(.vertical, 2)
                if item.id != store.userDictionaries.last?.id {
                  Divider()
                }
              }
            }
            .padding(8)
          }
        }
      }
      .padding(.vertical, 8)
    }
  }

  private func statusRow(title: String, value: String) -> some View {
    HStack {
      Text(title)
      Spacer()
      Text(value)
        .foregroundColor(.secondary)
    }
  }

  private func pickDictionaryFile() {
    let panel = NSOpenPanel()
    panel.title = "选择要导入的词库文件（.dict.yaml / .txt / .scel）"
    let yamlType = UTType(filenameExtension: "yaml") ?? .plainText
    let scelType = UTType(filenameExtension: "scel") ?? .data
    panel.allowedContentTypes = [yamlType, .plainText, scelType]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    if panel.runModal() == .OK, let url = panel.url {
      store.validateDictionaryFile(at: url)
    }
  }

  private func pickGrammarFile() {
    let panel = NSOpenPanel()
    panel.title = "选择要导入的语言语法模型（.gram）"
    let gramType = UTType(filenameExtension: "gram") ?? .data
    panel.allowedContentTypes = [gramType]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    if panel.runModal() == .OK, let url = panel.url {
      store.validateGrammarFile(at: url)
    }
  }
}

private struct SquirrelDictValidationSheet: View {
  let result: SquirrelDictValidationResult
  @ObservedObject var store: SquirrelPreferencesStore

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 8) {
        Image(systemName: result.isValid ? "checkmark.seal.fill" : "xmark.octagon.fill")
          .font(.title2)
          .foregroundColor(result.isValid ? .green : .red)
        VStack(alignment: .leading, spacing: 2) {
          Text(result.isValid ? "词库合规校验通过" : "词库文件不合规，已拦截导入")
            .font(.headline)
          Text("\(result.sourceURL.lastPathComponent) · \(result.format.displayName)")
            .font(.caption)
            .foregroundColor(.secondary)
        }
        Spacer()
      }

      Divider()

      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          if result.isValid {
            HStack(spacing: 16) {
              Label("词库名称：\(result.suggestedName)", systemImage: "tag")
              Label("有效词条：\(result.validEntryCount) 条", systemImage: "text.word.spacing")
            }
            .font(.callout)
          }

          if !result.errors.isEmpty {
            GroupBox("不合规错误（共 \(result.errors.count) 项）") {
              VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(result.errors.enumerated()), id: \.offset) { _, err in
                  Text("• \(err)")
                    .font(.caption)
                    .foregroundColor(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
              }
              .padding(6)
            }
          }

          if !result.warnings.isEmpty {
            GroupBox("提示信息") {
              VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(result.warnings.enumerated()), id: \.offset) { _, warn in
                  Text("• \(warn)")
                    .font(.caption)
                    .foregroundColor(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
              }
              .padding(6)
            }
          }

          if !result.previewSamples.isEmpty {
            GroupBox("解析词条预览（前 \(result.previewSamples.count) 条）") {
              VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(result.previewSamples.enumerated()), id: \.offset) { idx, item in
                  HStack {
                    Text("\(idx + 1).")
                      .foregroundColor(.secondary)
                      .frame(width: 22, alignment: .trailing)
                    Text(item.word)
                      .fontWeight(.medium)
                    if let pinyin = item.pinyin {
                      Text(pinyin)
                        .foregroundColor(.secondary)
                    } else {
                      Text("（自动注音）")
                        .foregroundColor(.secondary)
                    }
                    Spacer()
                    if let weight = item.weight {
                      Text("权重 \(weight)")
                        .foregroundColor(.secondary)
                    }
                  }
                  .font(.system(.caption, design: .monospaced))
                }
              }
              .padding(6)
            }
          }
        }
      }

      Divider()

      HStack {
        Button("取消") {
          store.pendingValidationResult = nil
        }
        Spacer()
        if result.isValid {
          Button("确认导入并重新部署") {
            store.confirmImportPendingDictionary()
          }
          .keyboardShortcut(.defaultAction)
          .disabled(store.isSaving)
        }
      }
    }
    .padding(16)
    .frame(width: 520, height: 420)
  }
}

private struct SquirrelGrammarValidationSheet: View {
  let result: SquirrelGrammarValidationResult
  @ObservedObject var store: SquirrelPreferencesStore

  var body: some View {
    let sizeText = ByteCountFormatter.string(fromByteCount: result.fileSizeBytes, countStyle: .file)
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 8) {
        Image(systemName: result.isValid ? "checkmark.seal.fill" : "xmark.octagon.fill")
          .font(.title2)
          .foregroundColor(result.isValid ? .green : .red)
        VStack(alignment: .leading, spacing: 2) {
          Text(result.isValid ? "语法模型合规校验通过" : "语法模型文件不合规，已拦截导入")
            .font(.headline)
          Text(result.sourceURL.lastPathComponent)
            .font(.caption)
            .foregroundColor(.secondary)
        }
        Spacer()
      }

      Divider()

      VStack(alignment: .leading, spacing: 10) {
        if result.isValid {
          GroupBox("模型信息") {
            VStack(spacing: 6) {
              infoRow(title: "文件头格式", value: result.formatVersion)
              infoRow(title: "模型标识", value: result.languageName)
              infoRow(title: "文件大小", value: sizeText)
              infoRow(title: "安装位置", value: "~/Library/RimeExpanded/\(result.languageName).gram")
            }
            .padding(6)
          }
        }

        if !result.errors.isEmpty {
          GroupBox("不合规错误") {
            VStack(alignment: .leading, spacing: 4) {
              ForEach(Array(result.errors.enumerated()), id: \.offset) { _, err in
                Text("• \(err)")
                  .font(.caption)
                  .foregroundColor(.red)
                  .frame(maxWidth: .infinity, alignment: .leading)
              }
            }
            .padding(6)
          }
        }

        if !result.warnings.isEmpty {
          GroupBox("提示信息") {
            VStack(alignment: .leading, spacing: 4) {
              ForEach(Array(result.warnings.enumerated()), id: \.offset) { _, warn in
                Text("• \(warn)")
                  .font(.caption)
                  .foregroundColor(.orange)
                  .frame(maxWidth: .infinity, alignment: .leading)
              }
            }
            .padding(6)
          }
        }
      }

      Spacer()
      Divider()

      HStack {
        Button("取消") {
          store.pendingGrammarValidation = nil
        }
        Spacer()
        if result.isValid {
          Button("确认导入并重新部署") {
            store.confirmImportPendingGrammar()
          }
          .keyboardShortcut(.defaultAction)
          .disabled(store.isSaving)
        }
      }
    }
    .padding(16)
    .frame(width: 480, height: 340)
  }

  private func infoRow(title: String, value: String) -> some View {
    HStack {
      Text(title)
        .font(.caption)
      Spacer()
      Text(value)
        .font(.system(.caption, design: .monospaced))
        .foregroundColor(.secondary)
    }
  }
}
