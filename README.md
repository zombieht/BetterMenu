<p align="center">
  <img src="BetterMenu/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" alt="BetterMenu 图标" width="128" />
</p>

<h1 align="center">BetterMenu</h1>

<p align="center">
  <strong>BetterMenu 是一款功能强大的 macOS 右键菜单增强工具，让 macOS 的右键菜单像 Windows 一样高效好用。</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Platform-macOS%2015.0%2B-555555?logo=apple&logoColor=white" alt="Platform: macOS 15.0+" />
  <img src="https://img.shields.io/badge/Language-Swift%206.0-F05138?logo=swift&logoColor=white" alt="Language: Swift 6.0" />
  <img src="https://img.shields.io/badge/License-MIT-4CAF00" alt="License: MIT" />
  <a href="https://github.com/zombieht/BetterMenu/releases"><img src="https://img.shields.io/github/downloads/zombieht/BetterMenu/total.svg" alt="Downloads" /></a>
</p>

---

<p align="center">
  <img src="docs/screenshots/screenshot_context_menu.png" alt="BetterMenu 右键菜单效果" width="45%" />
</p>

<p align="center">
  <img src="docs/screenshots/screenshot_general_settings.png" alt="BetterMenu 通用设置" width="48%" />
  <img src="docs/screenshots/screenshot_new_file_types.png" alt="BetterMenu 新建文件类型" width="48%" />
</p>

---

## ✨ 核心功能

- 📂 **快速新建文件**：
  - 支持快捷新建 `docx`、`xlsx`、`pptx`、`txt`、`md`、无扩展名空白文件以及 `py`、`html`、`sh` 等内置类型。
  - 支持自定义新建文件的后缀扩展名（含 `tar.gz` 等复合后缀），并支持为内置格式与自定义后缀配置专属文件模板及动态变量。
- 💻 **快速在终端/编辑器中打开**：
  - 支持常用终端一键拉起：系统自带 **Terminal**、**iTerm2**、**Ghostty**、**cmux**（含 Nightly）、**Warp**、**WezTerm**、**Alacritty**、**Hyper**、**Kitty**。
  - 支持主流开发工具一键拉起：**VS Code**（含 Insiders）、**Cursor**、**Antigravity**、**Codex**、**Xcode**、**Sublime Text**、**IntelliJ IDEA**、**WebStorm**、**PyCharm**、**Android Studio**、**CotEditor**，也可从磁盘手动选择任意本地应用程序（`.app`）加入菜单，支持对当前目录或单个文件直接打开。
- 📋 **一键复制路径**：
  - 快速复制当前访达目录或选中文件的绝对路径。
- 📤 **发送文件到其他设备**：
  - 右键选中的文件或文件夹，可通过隔空投送发送到附近的 Mac、iPhone 或 iPad。
  - 支持直接复制到已挂载且可写的移动硬盘、U 盘和网络共享卷，并支持一次发送多个项目。
  - 复制时显示文件数量、字节进度并支持随时取消；目标位置存在同名项目时自动生成不冲突的文件名，完成后在访达中定位结果。
  - 复制时会逐项报告失败。隔空投送前若部分文件已不可用，可选择跳过或取消。传输中退出会先确认，选择停止后会等待复制任务清理临时文件。
  - 目标卷需支持排他重命名。若设备不支持，应用会提示改用其他磁盘。
- ⚙️ **SwiftUI 设置面板与状态栏菜单**：
  - 「通用设置」管理登录启动和图标位置。进入「右键菜单」可添加应用、选择终端和拖动排序。点击「预览菜单」可查看选中文件时的菜单结构，试选快捷操作只会定位对应设置。
  - 「新建文件类型」左侧选择格式，右侧实时预览「新建文件」子菜单。窄窗口自动切换为上下布局，可通过「查看预览」和「返回格式选择」快速跳转。点击「试用菜单」可展开原生菜单，选择其中一项会定位到预览中的对应行。
  - 在「自定义后缀」下方直接输入后缀，按回车或点击「添加」即可。输入框会保持展开，方便连续添加。自定义后缀支持 `js`、`.yaml` 和 `tar.gz` 等写法，输入时会提示重复或无效内容。可用空格、逗号、顿号或分号分隔，一次添加多个后缀。点击后缀标签可改名，保留原菜单位置。搜索框可查找格式和后缀，清空搜索后可从「常用格式」旁的 **⋯** 菜单恢复默认顺序。自定义类型默认创建空白文件，也可以为它指定模板。
  - 右键操作和文件类型预览均支持拖动排序，停在列表上、下边缘可自动滚动。选中一行后，按 **⌥↑** 或 **⌥↓** 逐行移动，按 **⌘⌥↑** 或 **⌘⌥↓** 移到首尾，也可右键选择「移到顶部」或「移到底部」。
  - 移除应用或自定义后缀后，可在 6 秒内撤销最近一次移除。手动加回同一项后，撤销提示会自动消失。
  - 使用 **⌘1** 到 **⌘4** 依次切换通用设置、新建文件类型、权限与扩展、关于。**⌘5**、**⌘6**、**⌘7** 分别打开右键菜单、文件模板、配置备份。正常退出应用时会保存最后一次修改。如果保存失败，设置页底部会显示原因和「重试」按钮。
  - 侧栏底部显示访达扩展状态，点击即可进入「权限与扩展」。
  - 支持通过系统状态栏菜单快速打开设置、切换图标显示方式、开关开机自启动、重启访达、打开扩展设置或退出软件；「关于」页面支持一键检查更新。


---

## 🧩 文件模板与配置备份

在侧栏打开 **文件模板**，搜索格式或切换到「已自定义」，点击对应行编辑。在「新建文件类型」中也可将鼠标移到格式卡片上，点击左侧铅笔，或右键点击格式卡片和后缀标签。每种格式可保存一个模板。编辑模板不会自动启用该格式。

- 编辑文本时，可在光标处插入 `{{文件名}}`、`{{日期}}`、`{{时间}}`，切换到「预览」查看替换结果。文件名不含后缀，包含重名时自动添加的编号。日期和时间使用本机时间，格式为 `yyyy-MM-dd` 和 `HH:mm:ss`。
- 「导入文件」接受同后缀文件，单个最大 16 MB。1 MB 以内且不含空字符的 UTF-8 文本可编辑，其他文件按原始字节复制。Word、Excel、PowerPoint 使用对应格式的文档，支持「快速查看」。保存后无需保留源文件。Office 主文档 XML 解压后须在 32 MB 以内。
- 「恢复默认」删除当前格式的自定义模板，不影响已创建的文件。修改后缀会保留模板，撤销删除后缀时也会恢复模板。

例如，Markdown 模板可以写成

```markdown
# {{文件名}}

创建于 {{日期}} {{时间}}
```

在侧栏的 **配置备份** 页面导出或导入 `.bettermenu` 文件。模板容量上限为 64 MB，另预留 1 MB 给配置和封装信息。含非 ASCII 字符的文本按 UTF-8 与 UTF-16 两者中较大的字节数计入容量。备份包含右键操作及顺序、文件类型和自定义后缀、菜单排序、默认终端、图标位置以及所有自定义模板。备份不包含应用程序本体、登录启动状态或系统授权。

**导入会替换现有配置和模板。** 确认前可查看操作、格式、模板和图标位置等变化。正常导入会自动保存一份「导入前的副本」，可在配置备份页恢复。副本只保留最近一次，跨设备或长期保存仍需手动导出。备份包含未加密的模板原文，请妥善保管，只导入可信来源的文件。

如果共享配置损坏，应用会尝试从最近保存的本地配置恢复，并保留损坏的原文件。没有可用副本时会暂停保存，此时可在「配置备份」导入可信备份恢复，无法生成导入前的完整副本。若只是某个模板不可用，在「权限与扩展」重新检查，点击「修复模板」，为标记异常的格式重新导入或恢复默认后再备份。

也可以直接导入有效备份修复丢失的模板。确认窗口会列出当前不可读的格式。继续后，应用会将可读取的配置和模板保存为单独的部分副本，保留之前的完整副本。可在「配置备份」点击「在访达中显示最近的部分副本」查看。

---

## 🚀 安装与启用

### 1. 下载应用
您可以前往 [GitHub Releases](https://github.com/zombieht/BetterMenu/releases) 页面下载最新版本的安装包（或直接点击 [最新版本下载](https://github.com/zombieht/BetterMenu/releases/latest)）。

### 2. 解决隔离属性问题

下载安装包后，若遇到“无法打开，因为无法确认开发者身份”或“无法验证”提示，请按以下方式解决：

#### 💡 常规方法（图形界面操作）：

1. 首次打开时，若弹出“未打开 BetterMenu”对话框，点击 **完成** 按钮关闭弹窗：
   <br/><img src="docs/screenshots/gatekeeper_unopened_alert.png" alt="未打开 BetterMenu 提示" width="400" /><br/><br/>

2. 前往 **系统设置 (System Settings)** -> **隐私与安全性 (Privacy & Security)**，滑动到下方“安全性”一栏，点击 **仍要打开 (Open Anyway)** 按钮：
   <br/><img src="docs/screenshots/gatekeeper_settings_allow.png" alt="系统设置允许仍要打开" width="550" /><br/><br/>

3. 随后系统会弹出二次确认弹窗，点击 **仍要打开** 即可正常运行软件：
   <br/><img src="docs/screenshots/gatekeeper_open_anyway_alert.png" alt="确认仍要打开对话框" width="400" /><br/><br/>

#### 💻 快捷命令（终端操作）：

直接在终端运行以下命令移除隔离属性：

```bash
xattr -cr /Applications/BetterMenu.app
```

### 3. 启用 Finder 扩展（关键步骤）
打开设置窗口时，若访达扩展尚未启用，BetterMenu 会显示「权限与扩展」引导。

1. 点击 **打开扩展设置**，在系统设置的「登录项与扩展」中找到访达扩展。
2. 打开 **BetterMenu** 并返回应用。在「权限与扩展」的「运行状态」中点击 **重新检查**，可核对扩展、共享配置、菜单图标缓存和登录启动状态。共享配置一致表示当前设置已写入磁盘，访达仍可能需要重新载入菜单。
3. 在访达中右键单击文件夹，展开「新建文件」查看已启用的类型。

右键菜单支持已挂载的移动硬盘、U 盘和网络共享卷；运行期间插拔或重命名磁盘后，扩展会自动更新监视目录。

---

## 📦 系统要求

- **操作系统**：macOS 15.0 或更高版本
- **开发工具**：Xcode 16.0+
- **Swift 语言模式**：Swift 6.0+

---

## 🛠 本地开发与构建

在本地克隆代码后，可通过项目内提供的脚本进行便捷的构建与管理。

### 本地开发运行
编译、运行主 App 并自动注册 Finder Sync 扩展：
```bash
./script/build_and_run.sh run
```

开发脚本在注册开发版前会自动注销 `/Applications/BetterMenu.app` 中的同名访达扩展，保留安装版应用本体。运行 `./script/build_and_run.sh verify` 可检查是否只启用了开发版扩展，并核对主程序和扩展的运行路径。

该脚本默认使用增量编译，日常改动只重新编译受影响的文件。需要全量重建时追加 `--clean`，需要一并清空运行缓存时追加 `--clean-cache`；`./script/build_and_run.sh clean` 会同时清理两者。

清理 App 运行缓存后启动：
```bash
./script/build_and_run.sh --clean-cache run
```

同时清理 DerivedData 构建缓存和 App 运行缓存后启动：
```bash
./script/build_and_run.sh --clean --clean-cache run
```

只清理两类缓存、不启动 App：
```bash
./script/build_and_run.sh clean
```

### 仅构建并注册扩展
如果只需重新注册 Finder Sync 扩展，可执行：
```bash
./script/build_and_run.sh register
```

### 调试与日志诊断
脚本还内置了常用的本地调试与状态校验动作（可配合 `-n/--no-build` 跳过编译、`-f/--no-restart-finder` 跳过重启访达）：
```bash
./script/build_and_run.sh debug      # 编译并在 LLDB 调试器中启动主程序
./script/build_and_run.sh logs       # 启动并实时查看主应用与扩展进程日志
./script/build_and_run.sh telemetry  # 启动并过滤 com.zombie.BetterMenu 子系统日志
./script/build_and_run.sh verify     # 校验主程序运行状态与 FinderSync 扩展激活状态
```

### 代码风格
提交前统一代码排版（规则见 `.swift-format`，`swift-format` 随 Xcode 提供）：
```bash
./script/build_and_run.sh format   # 就地格式化
./script/build_and_run.sh lint     # 仅检查，CI 使用同一规则
```

### Release 打包
生成生产环境发布包（DMG/ZIP）：
```bash
./script/package.sh
```

单元测试使用无宿主测试 Target，不会构建或注册 Finder Sync 扩展。开发脚本会在重新构建或清理当前项目的固定 DerivedData 前注销其中的开发扩展，`package.sh` 会在打包完成时注销对应的临时 Release 产物；脚本不会处理其他 DerivedData 或临时目录中的 BetterMenu 注册。

---

## 📖 开发者架构文档

如果您打算贡献代码或想深入了解 BetterMenu 的内部机制，请参阅：
👉 [BetterMenu 开发与架构指南 (DEVELOPMENT.md)](./DEVELOPMENT.md)

---

## 📝 更新日志

### v2.1.1 (2026-12-18)
- 修复添加文件类型时菜单预览滚动条短暂闪烁的问题。
- 自定义后缀输入框始终展开，添加成功后可直接继续输入。

### v2.1.0 (2026-12-15)
- **文件模板**：支持自定义文本与二进制文件模板，提供 `{{文件名}}`、`{{日期}}`、`{{时间}}` 变量替换预览、Office 文档结构校验，以及模板异常诊断与修复入口。
- **配置备份与恢复**：支持 `.bettermenu` 便携备份导入导出、导入前变更对比与自动保存副本；共享配置或模板损坏时可从本地镜像或有效备份恢复。
- **设置与交互体验**：重构侧栏分组并独立拆分右键菜单、文件模板与配置备份页面（新增 **⌘5**–**⌘7**）；支持格式搜索、批量添加与点击重命名自定义后缀、6 秒内撤销移除、键盘快捷键排序、窄窗口自适应布局与跨页滚动位置保留。
- **稳定性修复**：修复访达并发新建文件时的重名冲突、配置监听竞争与目录重连后的缓存失效问题。

<details>
<summary>查看历史更新记录（v2.0.9 及更早版本）</summary>

### v2.0.9 (2026-11-06)
- **稳定性修复**：修复移动硬盘、U 盘和网络共享卷中不显示 BetterMenu 右键菜单的问题，逐个登记已挂载卷的监视目录。
- **动态更新**：磁盘挂载、卸载或重命名后自动刷新监视目录，无需重启扩展。

### v2.0.8 (2026-07-26)
- **传输体验**：复制文件到移动硬盘、U 盘或网络共享卷时显示实时字节进度、项目数量和当前文件，并支持复制过程中取消任务。
- **复制可靠性**：取消或失败后自动清理未完成的目标文件，同时保留已经成功复制的项目。
- **测试完善**：新增文件创建与传输核心服务测试，覆盖内容写入、可执行权限、重名处理、目录复制、进度回调、取消和路径边界。
- **开发环境**：单元测试不再构建 Finder Sync 扩展，开发清理与 Release 打包会自动注销临时扩展，避免系统设置积累重复条目。

### v2.0.7 (2026-06-09)
- **结构重构**：整理并优化项目的文件组织结构，将源文件分类整理至 Models、Services 和 Views 目录中，提升代码可读性与可维护性。
- **稳定性修复**：修复了系统重启后会自动打开主界面的问题。

### v2.0.6 (2026-06-06)
- **功能增强**：全面支持第三方终端一键拉起，包括 **iTerm2**、**Ghostty**、**cmux**、**Warp**、**WezTerm**、**Alacritty**、**Hyper**、**Kitty**。
- **缓存优化**：优化应用启动加载顺序，修复由于图标加载可能导致的启动卡顿问题。

### v2.0.5 (2026-06-06)
- **UI 优化**：修复设置页面右侧滚动条外侧异常白边问题，使 GlassBackground 毛玻璃背景完美贴合窗口边缘。

### v2.0.4 (2026-06-06)
- **功能增强**：支持右键直接对单个文件执行“在外部应用中打开”操作。
- **稳定性修复**：优化终端拉起 AppleScript 脚本逻辑，解决在终端未启动时会偶发开启两个窗口（一个默认窗口、一个执行 `cd` 窗口）的问题。
- **线程安全**：修复 `ExternalAppLauncher` 中拉起外部应用时的并发线程安全隐患，将 App 激活逻辑分发至主线程执行。

### v2.0.3 (2026-06-06)
- **多语言**：添加 English 与 简体中文（Info.plist）多语言本地化支持。
- **构建优化**：优化 CI 自动化构建脚本，整合 Sparkle 自动更新框架。

</details>

---


## 🤝 鸣谢

本项目在设计与开发过程中借鉴了以下优秀开源项目，在此表示衷心的感谢：

- [QuickDoc](https://github.com/SkyImplied/QuickDoc)：为本项目提供了菜单构建与功能设计上的灵感与借鉴。

## 📄 开源许可证

本项目基于 [MIT License](https://opensource.org/licenses/MIT) 许可协议开源。
