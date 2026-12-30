//
//  SquirrelAboutView.swift
//  Squirrel
//

import AppKit
import SwiftUI

final class SquirrelAboutWindowController: NSWindowController {
  init() {
    let hosting = NSHostingController(rootView: SquirrelAboutView())
    let window = NSWindow(contentViewController: hosting)
    window.title = "关于输入法"
    window.styleMask = [.titled, .closable]
    window.setContentSize(NSSize(width: 440, height: 390))
    window.center()
    window.isReleasedWhenClosed = false
    super.init(window: window)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func showAbout() {
    showWindow(nil)
    window?.orderFrontRegardless()
    window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
}

private struct SquirrelAboutView: View {
  @State private var copied = false

  private let upstreamURL = URL(string: "https://github.com/rime/squirrel")!

  var body: some View {
    VStack(spacing: 14) {
      Image(nsImage: NSApp.applicationIconImage)
        .resizable()
        .frame(width: 64, height: 64)
        .padding(.top, 6)

      VStack(spacing: 4) {
        Text("我的输入法（鼠须管·展开版）")
          .font(.title3)
          .fontWeight(.semibold)
        Text("版本 \(SquirrelApp.displayVersion)")
          .font(.callout)
          .foregroundColor(.secondary)
      }

      GroupBox {
        VStack(alignment: .leading, spacing: 6) {
          Text("二次开发声明")
            .font(.caption)
            .fontWeight(.semibold)
          Text("本输入法基于开源项目「鼠须管（Squirrel）」与 Rime 中州韵输入法引擎进行二次修改与增强，新增图形化偏好设置、自定义背景图、候选词多行展开、词库/语法模型合规导入及密码框防掉线恢复等功能，遵循 GPL v3 开源协议。")
            .font(.caption)
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(6)
      }

      GroupBox {
        VStack(spacing: 6) {
          infoRow(title: "当前版本", value: SquirrelApp.displayVersion)
          infoRow(title: "构建信息", value: "\(SquirrelApp.buildCommit) (\(SquirrelApp.buildDate))")
          infoRow(title: "上游基础", value: "Squirrel \(SquirrelApp.upstreamVersion) / librime \(SquirrelApp.rimeVersion)")
        }
        .padding(6)
      }

      HStack(spacing: 10) {
        if let repoURL = URL(string: SquirrelApp.repoURLString) {
          Button("打开本项目仓库") {
            NSWorkspace.shared.open(repoURL)
          }
        }
        Button("上游鼠须管仓库") {
          NSWorkspace.shared.open(upstreamURL)
        }
        Spacer()
        Button(copied ? "已复制" : "复制版本信息") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(SquirrelApp.versionSummary, forType: .string)
          copied = true
          DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            copied = false
          }
        }
      }
      .controlSize(.small)
    }
    .padding(18)
    .frame(width: 440, height: 390)
  }

  private func infoRow(title: String, value: String) -> some View {
    HStack {
      Text(title)
        .font(.caption)
        .foregroundColor(.secondary)
      Spacer()
      Text(value)
        .font(.system(.caption, design: .monospaced))
        .textSelection(.enabled)
    }
  }
}
