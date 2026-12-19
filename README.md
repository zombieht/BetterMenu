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

<p align="center">
  <a href="https://github.com/zombieht/BetterMenu/releases/latest"><strong>下载最新版</strong></a> ·
  <a href="docs/USAGE.md">使用指南</a> ·
  <a href="docs/CHANGELOG.md">更新日志</a> ·
  <a href="DEVELOPMENT.md">开发指南</a>
</p>

<p align="center">
  <img src="docs/screenshots/screenshot_context_menu.png" alt="BetterMenu 右键菜单效果" width="45%" />
</p>

## 最近更新

**v2.1.1** · 2026-12-18 · [完整更新日志](docs/CHANGELOG.md)

- 修复添加文件类型时菜单预览滚动条短暂闪烁的问题。
- 自定义后缀输入框始终展开，添加成功后可直接继续输入。

## 安装

需要 macOS 15 或更高版本。

1. [下载安装包](https://github.com/zombieht/BetterMenu/releases/latest)，把 BetterMenu 拖到「应用程序」文件夹，打开应用。
2. 在 BetterMenu 的「权限与扩展」页面点击「打开扩展设置」。
3. 在系统设置的「登录项与扩展」里找到「访达」，打开 BetterMenu 的开关。

回到访达，右键点击文件夹，就能看到「新建文件」。

首次打开时若提示无法验证开发者，请先确认下载来源，再按[图文步骤](docs/USAGE.md#首次打开)操作。

## 右键菜单

- **新建文件**　在「新建文件类型」里勾选 Word、Excel、Markdown 等常用格式。「自定义后缀」里可以一次填多个后缀，用空格隔开，例如 `js yaml tar.gz`。
- **打开文件或文件夹**　在「右键菜单」里选好默认终端，也可以把 VS Code、Cursor 等应用加进来。拖动菜单项就能调整顺序。
- **复制路径**　复制当前目录或选中文件的绝对路径。
- **发送文件**　用隔空投送发送，或直接复制到移动硬盘、U 盘和网络共享卷。

如果每次新建文件都要写同样的内容，可以把现有文件存成[模板](docs/USAGE.md#文件模板)。比如把 `# {{文件名}}` 写进 Markdown 模板，新建 `周报.md` 时，第一行就是 `# 周报`。

<p align="center">
  <img src="docs/screenshots/screenshot_general_settings.png" alt="BetterMenu 通用设置" width="48%" />
  <img src="docs/screenshots/screenshot_new_file_types.png" alt="BetterMenu 新建文件类型" width="48%" />
</p>

更换设备时，可以在「配置备份」里把菜单设置和模板一起导出为 `.bettermenu` 文件。跨版本导入时，原有格式的相对顺序不变，新增格式排在末尾。导入会覆盖现有设置和模板，详见[备份与恢复](docs/USAGE.md#配置备份与恢复)。

## 右键看不到菜单？

打开「权限与扩展」，在「运行状态」中点击「重新检查」。如果扩展已启用、共享配置也已写入，但菜单仍未更新，可在该页重启访达。

## 本地开发

安装 Xcode 16 或更高版本后，在项目根目录运行以下命令。

```bash
./script/build_and_run.sh run
```

脚本会注销安装版的同名访达扩展，保留应用本体，然后注册开发版并重启访达。更多命令见[开发指南](DEVELOPMENT.md#本地开发命令)。

## 开源许可

BetterMenu 采用 [MIT 许可证](https://opensource.org/licenses/MIT)。
