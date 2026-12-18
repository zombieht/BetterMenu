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

**v2.1.1** · 2026-12-18 · [查看完整更新日志](docs/CHANGELOG.md)

- 修复添加文件类型时菜单预览滚动条短暂闪烁的问题。
- 自定义后缀输入框始终展开，添加成功后可直接继续输入。

## 安装与启用

1. 在 **macOS 15 或更高版本**上，[下载安装包](https://github.com/zombieht/BetterMenu/releases/latest)，将 BetterMenu 拖入「应用程序」并打开。
2. 在 BetterMenu 的「权限与扩展」中点击「打开扩展设置」，进入系统设置的「登录项与扩展」，在「访达」扩展中启用 **BetterMenu**。
3. 在访达中右键单击文件夹，展开「新建文件」，选择一种格式试用。

首次打开时若提示无法验证开发者，请先确认下载来源，再按[图文步骤](docs/USAGE.md#首次打开)操作。

## 常用功能

| 想做什么 | 怎么做 |
| --- | --- |
| 新建文件 | 在「新建文件类型」中勾选 Word、Excel、Markdown 等格式，或输入 `js .yaml tar.gz` 批量添加后缀。 |
| 使用模板 | 在「文件模板」中导入现有文件，或用 `{{文件名}}`、`{{日期}}`、`{{时间}}` 编写文本模板。 |
| 打开目录或文件 | 在「右键菜单」中选择默认终端，添加 VS Code、Cursor 等本机应用，拖动调整顺序。 |
| 复制路径 | 在访达中右键复制当前目录或所选文件的绝对路径。 |
| 发送文件 | 通过隔空投送发送，或复制到移动硬盘、U 盘和网络共享卷。 |
| 迁移设置 | 在「配置备份」中导出或导入 `.bettermenu` 文件。[导入前请查看备份说明](docs/USAGE.md#配置备份与恢复)。 |

<p align="center">
  <img src="docs/screenshots/screenshot_general_settings.png" alt="BetterMenu 通用设置" width="48%" />
  <img src="docs/screenshots/screenshot_new_file_types.png" alt="BetterMenu 新建文件类型" width="48%" />
</p>

## 右键菜单没有出现？

打开「权限与扩展」，在「运行状态」中点击「重新检查」。如果扩展已启用、共享配置也已写入，但菜单仍未更新，可在该页重启访达。

## 本地开发

安装 Xcode 16 或更高版本后，在项目根目录运行以下命令。

```bash
./script/build_and_run.sh run
```

脚本会注销安装版的同名访达扩展，保留应用本体，然后注册开发版并重启访达。更多命令见[开发指南](DEVELOPMENT.md#本地开发命令)。

## 开源许可

BetterMenu 采用 [MIT 许可证](https://opensource.org/licenses/MIT)。
