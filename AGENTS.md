# Repository Guidelines

## Project Structure & Module Organization

本项目基于鼠须管（Squirrel）开发，是支持候选词展开功能的 macOS Rime 输入法。

- `sources/` 存放 Swift 源码。
  - `Main.swift` 负责程序入口及命令行参数处理。
  - `SquirrelInputController.swift` 处理键盘事件、候选词展开及翻页。
  - `SquirrelPanel.swift` 负责候选窗口布局。
  - `SquirrelView.swift` 负责界面绘制及高亮显示。
  - `SquirrelConfig.swift` 和 `SquirrelTheme.swift` 管理配置及主题。
- `resources/` 存放应用配置、本地化文件及权限声明。
- `Assets.xcassets/` 和 `Rime.icon/` 存放图标资源。
- `librime/` 提供 Rime 引擎相关头文件。
- `build_expanded.py` 负责构建独立的展开版应用。
- `build/` 存放构建产物，禁止提交。

## Build, Test, and Development Commands

展开版依赖 Xcode、Python 3 和已安装的鼠须管 1.1.2。

- `python3 build_expanded.py` 编译、签名并验证展开版应用，当前目标架构为 x86_64。
- `build/SquirrelExpanded.app/Contents/MacOS/Squirrel --help` 验证程序启动及命令行入口。
- `swiftlint` 根据 `.swiftlint.yml` 检查 Swift 代码。
- `make debug` 和 `make release` 用于原版构建，需要完整的上游依赖。

展开版构建脚本要求 `build/SquirrelExpanded.app` 不存在。重新构建前应妥善处理已有产物，避免误删。

## Coding Style & Naming Conventions

- Swift 使用两个空格缩进，遵循现有代码风格。
- 类型使用 `UpperCamelCase`，变量和方法使用 `lowerCamelCase`。
- 文件名与主要类型名称保持一致，例如 `SquirrelPanel.swift`。
- Python 使用四个空格缩进，变量及函数采用 `snake_case`。
- 优先复用现有逻辑，避免无关重构及新增依赖。

## Testing Guidelines

当前仓库没有独立的自动化测试目标或覆盖率要求。修改后应进行编译检查和手动回归测试。

- 在横向线性布局下，验证 `=`、`↓` 展开候选词，`-` 向前翻页，`↑` 收起候选词。
- 验证数字键、空格选词、鼠标选择及候选词高亮是否一致。
- 检查候选词不足一页、最后一页以及切换输入方案等边界情况。
- 确保展开版继续使用独立配置目录 `~/Library/RimeExpanded/`，避免影响原版。

## Commit & Pull Request Guidelines

当前 Git 历史仅包含“初始化”提交，尚未形成固定规范。建议使用简短明确的中文提交信息，例如 `修复候选词展开后的高亮错位`。

PR 应说明修改目的、影响范围和验证结果，关联相关 Issue。涉及候选窗口或交互变化时，附上截图或录屏。
