# BetterMenu 开发与架构指南

本页面详细记录了 **BetterMenu** 项目的系统架构、目录结构和开发维护规范。在您开始编写代码或提交 Pull Request 之前，请务必阅读本指南。

👈 [返回用户使用说明 (README.md)](./README.md)

---

## 本地开发命令

使用 Xcode 16 或更高版本，在项目根目录执行 `./script/build_and_run.sh [选项] [动作]`。默认执行 `run`，会注册开发版扩展并重启访达。

| 动作 | 用途 |
| --- | --- |
| `run` / `debug` | 增量编译并启动，或通过 LLDB 调试 |
| `register` | 编译、注册扩展并重启访达，不启动主应用 |
| `verify` | 检查扩展注册和启用状态，核对主应用与扩展的运行路径 |
| `logs` / `telemetry` | 查看实时日志，或按 BetterMenu 子系统过滤 |
| `format` / `lint` | 格式化 Swift 源码，或仅检查风格 |
| `clean` | 清理构建缓存和应用运行缓存，不启动应用 |

选项放在动作前。`--no-build` 复用现有产物，`--no-restart-finder` 跳过重启访达，`--clean` 清理构建缓存，`--clean-cache` 清理应用运行缓存。

```bash
./script/build_and_run.sh --no-build verify
./script/build_and_run.sh --clean --clean-cache run
./script/package.sh  # 生成 Release 版 DMG 和 ZIP
```

## 🏗 开发与架构规范

为了保持项目的可维护性，开发时请遵循以下规范：

### 项目结构

```text
BetterMenu/
  AppDelegate.swift              # 主应用生命周期、窗口和 URL Scheme 路由
  main.swift                     # 主应用入口点
  BetterMenuShared.swift         # 共享核心：统一 FileDefinition、全局 constants 与公共映射函数
  FileTemplate.swift             # 模板读写、校验、变量替换与自定义格式定义
  BetterMenuSecureRequest.swift  # 一次性安全请求的数据模型、原子写入、校验与消费（三 Target 共享的安全边界）
  Models/
    SettingsBackup.swift           # 共享配置序列化、便携备份格式及校验
    BetterMenuSettingsModel.swift  # 设置页 UI 状态绑定与业务分发
  Views/
    BetterMenuSettingsView.swift   # SwiftUI 设置界面容器与侧边栏导航
    BetterMenuGeneralSettingsViews.swift    # 通用设置与右键快捷操作页面
    TemplateSettingsViews.swift             # 模板编辑、预览和配置导入导出
    BetterMenuFileTypeSettingsViews.swift   # 新建文件类型、后缀标签与菜单预览
    BetterMenuPermissionAboutViews.swift    # 权限、Finder 重启与关于页面
    BetterMenuSettingsComponents.swift      # 设置分组、状态图标、页面标题与后缀流式布局
  Services/
    AppleScriptPathArgument.swift  # AppleScript 文件路径安全编码，防止路径改变脚本语法
    ExternalAppLauncher.swift      # 终端、VS Code 等外部应用一键拉起服务
    FileTransferService.swift      # 隔空投送与后台复制任务生命周期调度
    FileTransferOperations.swift   # copyfile 复制、字节进度、取消、重名与失败清理
    FileTransferProgressWindow.swift  # 文件传输进度和取消窗口
    TerminalApp.swift              # 可选终端应用定义列表
    SystemCommand.swift            # 底层命令行调用 Process 进程运行封装
    IconCacheManager.swift         # 专职后台图标渲染、预热与序列化磁盘缓存服务

BetterMenuFinderSync/
  FinderSync.swift               # Finder Sync 扩展入口、上下文交互与菜单组装（极简 Controller）
  SettingsMonitor.swift          # 共享偏好 plist 文件的加载、只读配置快照维护与变更作废
  MenuIconManager.swift          # 磁盘缓存图标加载、SF Symbol 深浅色重绘与内存渲染二级缓存
  DirectoryChangeMonitor.swift   # 目录级 DispatchSource 监听封装，供设置与图标缓存复用
  FileCreator.swift              # 物理文件落盘、防文件名冲突算法计算与可执行权限设置
  Resources/Templates/           # Word/Excel/PPTX 内置空白二进制模板文件

BetterMenuTests/
  BetterMenuSecurityTests.swift     # 一次性请求、URL 路由、AppleScript 路径与设置迁移测试
  BetterMenuCoreServiceTests.swift  # 文件创建、并发防重名、复制进度、取消与路径边界测试
  BetterMenuSettingsTests.swift     # 设置落盘、排序、撤销、文件模板与配置备份恢复测试
```

### 共享配置机制

主 App 与 FinderSync 扩展运行在不同的进程中，二者通过用户主目录下的 plist 文件共享偏好配置：
- **偏好设置路径**：`~/Library/Application Support/BetterMenu/settings.plist`（及同目录镜像 `settings.plist.lastgood`、导入前副本 `settings.plist.previous.bettermenu` / `settings.plist.partial.bettermenu`）
- **自定义模板目录**：`~/Library/Application Support/BetterMenu/Templates/`（按 `<UUID>.plist` 独立存放）
- **图标缓存路径**：`~/Library/Caches/BetterMenu/icon_cache.plist`
- **一次性请求目录**：`~/Library/Application Support/BetterMenu/Requests/`

共享数据模型 `FileDefinition`、`FinderAction` 和键名统一在 `BetterMenuShared.swift` 中管理。新增需要两个 Target 同时读取的数据定义时，必须直接归入共享层，禁止在调用方重复定义常量或硬编码字面量。自定义菜单 ID 只能通过 `BetterMenuShared.customMenuId(for:)` 与 `customExtension(fromMenuId:)` 构造与解析，菜单图标尺寸统一取 `BetterMenuShared.menuIconSize`（图标缓存按此尺寸预渲染，两侧取值不一致会导致缓存图标被系统再次缩放而模糊）。

设置模型将 300 毫秒内的连续修改合并写入共享配置。退出前 `applicationShouldTerminate` 会依次拦截进行中的配置备份任务、提示未保存的模板草稿、同步刷写最新待定设置（写入失败时允许返回设置页重试），最后交由文件传输服务检查进行中的复制任务。运行状态检查将当前模型与共享 plist 逐项比对，不推断 Finder 已读取文件。设置测试使用临时 plist 和独立的偏好域，跳过系统登录项查询与图标预热。

### 模板与配置迁移

- 共享配置成功提交后同步更新同目录的 `settings.plist.lastgood`，仅保存引用。启动时先检查字段类型和引用，恢复前保留 `.damaged-<UUID>`。两份都不可读时禁止自动写入，只允许显式导入。扩展缓存和变更回调共用锁，锁外执行回调，目录重连后重新失效。新建时强制刷新，配置不可读时回退到有效快照。读取模板失败时只追随发生变化的 UUID，最多尝试 6 次。
- 文件创建使用独占写入，碰到同名竞争时递增编号并重新渲染变量。只有文件已存在的错误允许重试，权限和存储错误直接返回。
- 导入前在后台准备新模板和权限为 0600 的 `settings.plist.previous.bettermenu`，主线程校验快照后再提交。失败时恢复原副本并清理暂存模板。用户明确确认后可跳过已知损坏的模板引用，将其余内容保存为 `settings.plist.partial.bettermenu`，保留完整副本。确认后新出现的读取错误仍会中止导入。模板容量预算 64 MiB，封装文件最多 65 MiB。文本按 UTF-8 与二进制 plist 字符串表示中较大的大小计算。
- Office 检查 ZIP 目录、内容类型表及主 XML 的压缩方式、CRC 和根元素。只支持存储与 Deflate，单个受检 XML 解压限制为 32 MiB，不等同于 Office 全量格式验证。

- `settings.plist` 中的 `templateIDs` 按菜单 ID 映射到随机 UUID，旧配置缺少此字段时使用默认模板。自定义内容单独存放在配置目录下的 `Templates/<UUID>.plist`。设置排序和开关不会重写模板。访达扩展仅在新建文件时读取对应模板，先确定无冲突文件名，再渲染文本。二进制文件不替换变量。
- `.bettermenu` 是版本 1 的二进制 plist，内含配置、模板内容和 SHA-256 校验值。备份不保存本机模板引用。校验值用于发现数据损坏，无法证明来源。恢复时先检查版本、菜单完整性、重复 ID、后缀、类型关联和大小，再为模板分配新 UUID。原子写入共享配置成功后才更新内存状态、本机偏好和图标缓存。提交失败只清理本次暂存的文件。
- v1 备份允许内置类型增减。先拒绝重复 ID、非法 ID、缺失或未声明的自定义项和无法关联的模板，再用 `MenuSettings.normalizedMenuOrder` 保留有效项的相对顺序，按当前默认顺序补齐缺少的内置项。历史内置 ID 沿用启用标记的后缀校验规则。已移除类型（如 `json`）的启用标记可以保留，但不参与排序、启用数量统计或模板关联。解码预览、恢复暂存和再导出均使用迁移后的顺序。
- 仅在共享配置成功写入且撤销窗口结束后清理不再引用的模板。回归测试覆盖复合后缀、自动编号、变量渲染、后缀改名及撤销、配置往返、损坏备份和恢复失败。Office 测试使用扩展内置的三个文档逐字节比对。

### 设置页与访达菜单预览

侧栏分为常规、管理和关于。通用设置展示启动偏好和菜单概览，右键菜单、文件模板、配置备份可独立访问。侧栏显示顺序由分组指定，快捷键沿用 `SettingsPage.allCases` 的声明顺序，保留 ⌘1–⌘4，新增 ⌘5–⌘7。文件类型卡片的悬浮按钮、右键菜单和模板列表共用 `TemplateEditor`。

文件类型页按内容区实测宽度切换布局。两张卡片与间距共需 652 点，并排时预览最多显示 10 行。空间不足时改为上下布局，预览最多显示 8 行，页头和预览可双向跳转。增删类型时预览高度直接更新，动画仅用于排序和行高亮，避免滚动条短暂出现。仅当列表超出可见行数时才滚动定位新增项。

预览和「试用菜单」共用 `menuPreviewItems`，内置类型使用与 Finder Sync 一致的 `FileDefinition.title`。试选仅定位预览行。右键操作与菜单预览共用 `ReorderList`。选中行使用浅色底纹，键盘焦点另加左侧短标记。插入线由临时手势状态驱动，向上移动时显示在目标行上沿，向下移动时显示在下沿，原位拖动不显示。拖动时根据列表相对窗口的位置和可见区域计算目标行，停在边缘时逐行滚动，松手后才更新模型。连续按键按稳定 ID 查询最新索引，避免使用旧行号。

批量添加先校验整批内容并检查归一化后的重复值，一项不合法则整批不写入。改名时替换原菜单 ID，恢复默认排序只改顺序，保留启用状态和自定义后缀。自定义后缀统一去除首尾空白和一个前导点，转换为小写，最长 24 个字符。各段允许英文字母、数字、下划线、短横线与加号，点号分隔的各段均须非空。输入提示和实际提交共用校验逻辑。移除操作保留最近一项的恢复信息。若期间调整了排序，撤销时优先放回原可见前一项之后，其次放在原后一项之前。重新添加同一项会清除对应的撤销提示。撤销和超时回调按操作 ID 匹配，避免处理过期操作。

### Finder 扩展监视目录

Finder Sync 的监视目录包括用户主目录、iCloud 目录、`/Volumes` 和各个已挂载的可见非系统根卷。卷根目录必须单独登记到 `directoryURLs`，不能仅依赖 `/Volumes` 父目录跨文件系统覆盖。扩展订阅 `NSWorkspace` 的挂载、卸载和卷重命名通知，发生变化后重新计算监视集合，使启动前已连接和运行中插入的移动硬盘、U 盘及网络共享卷均能显示右键菜单。

### Finder 扩展安全请求机制

Finder 扩展不得通过 URL Scheme 直接传递动作 ID、源文件路径或目标路径。扩展会先将请求写入权限为 `0600` 的一次性 plist 文件，再使用仅包含随机 UUID 的 `bettermenu://request?id=...` 链接唤起主应用。

主应用消费请求前会验证请求目录与文件所有者、POSIX 权限、文件类型、大小、协议版本、路径格式和 30 秒有效期。请求文件在读取时立即从目录移除，防止重放。旧版 `run-action`、`send-files` 和 `open-terminal` 明文参数路由不再接受。

该机制的数据模型与实现集中在 `BetterMenu/BetterMenuSecureRequest.swift`，与其余共享定义分离，便于单独审查这条安全边界。

### 结构维护规范

- **主应用入口保持轻量**：`AppDelegate` 仅处理生命周期分发、AppKit 激活策略以及 URL Scheme 路由。
- **ViewModel 高度内聚**：`BetterMenuSettingsModel` 只做数据和 UI 绑定，底层任务（如图标预热、System 进程命令）一律剥离成独立业务服务（如 `IconCacheManager`，`SystemCommand`）。
- **FinderSync 扩展轻量化**：`FinderSync` 类仅扮演控制器角色。偏好读取由 `SettingsMonitor` 托管，图标解析与渲染由 `MenuIconManager` 托管，文件生成由 `FileCreator` 托管。两者的目录监听统一复用 `DirectoryChangeMonitor`：主应用是先同步写 `settings.plist`、再异步预热 `icon_cache.plist`，因此设置目录与缓存目录必须各自独立监听，否则扩展会在新图标落盘前就重新加载缓存，菜单里持续显示 SF Symbol 占位图。共享文件均为原子写（临时文件 + rename），监听对象只能是父目录而非文件本身；缓存目录可能被系统或清理脚本删除，监听器必须在目录重建后自动恢复订阅。
- **复制冲突与退出**  每个项目在目标卷的独立临时目录中复制，完成后使用 `renamex_np(RENAME_EXCL)` 防止覆盖同名文件。每个项目最多尝试 8 次排他重命名，每次搜索名称至序号 10000。目标卷不支持时报告错误，不降级为覆盖写入。进度按各路径新增字节累计。退出确认后先取消复制，等最后一个任务清理完再回复 AppKit。完成回调需要同时支持普通和模态运行循环，避免 `terminateLater` 等待主队列时卡住。回归时在多任务复制中分别验证「继续传输」及「停止并退出」，检查临时目录清理以及已完成文件是否保留。
- **文件发送链路**：FinderSync 只负责读取当前选择、发现已挂载可写卷并构造菜单；隔空投送与文件复制通过 URL Scheme 交给主应用的 `FileTransferService` 执行，避免大文件任务依赖扩展进程生命周期。`FileTransferOperations` 使用系统 `copyfile` 回调提供字节进度和复制中取消，复制目标仅允许已挂载的非内部可写卷，发生重名时生成递增后缀，取消或失败时清理未完成项目，任务完成后由访达定位结果。统计目录体积同样必须响应取消（大目录枚举耗时很久），失败项目也要计入进度分子（否则部分失败时进度条永远到不了 100%），失败原因需经 `errorMessage(for:)` 转成中文。传输任务支持并发：`FileTransferService` 按任务 id 分别持有隔空投送的 `NSSharingService` 与其 delegate（面板异步关闭前不能提前释放），进度窗口按 `show(cascadeIndex:)` 阶梯错开。复制任务由扩展以 `activates: false` 唤起，进度窗口只能 `orderFrontRegardless()`，不得调用 `NSApp.activate()` 抢占前台。
- **Swift 6 Concurrency 并发安全**：编写异步或跨 Target 通信的工具类时，必须按照 Swift 6 安全规范进行严格类型隔离，或使用锁机制辅以 `nonisolated(unsafe)` 消除编译警告。
- **Xcode 项目同步**：新增 Swift 源文件后，必须同步注册在 `BetterMenu.xcodeproj/project.pbxproj` 对应的 Target 编译阶段。
- **代码风格由 `swift-format` 门禁**：规则见仓库根目录 `.swift-format`（2 空格缩进、100 列、导入按字典序）。`swift-format` 随 Xcode 提供，无需额外安装依赖。提交前执行 `./script/build_and_run.sh format` 自动修正，或用 `lint` 动作只做检查；CI 会以 `--strict` 校验，任何风格告警都会让流水线失败。
- **文档维护**：更改项目行为、扩展逻辑或业务边界时，必须同步修改本指南及 `README.md`。

---

## ✅ 自动化测试

运行全部单元测试：

```bash
xcodebuild \
  -project BetterMenu.xcodeproj \
  -scheme BetterMenu \
  -configuration Debug \
  -destination 'platform=macOS' \
  test
```

`BetterMenuTests` 是无宿主单元测试 Target。共享 Scheme 在测试动作中只构建测试 Target，不构建或注册 `BetterMenu.app` 与 Finder Sync 扩展。不要重新启用主 App 或扩展的 `buildForTesting`，否则本地测试产物会出现在“登录项与扩展”中。

构建主 App 或 Finder Sync 扩展时必须固定复用项目 `DerivedData` 或 Xcode 默认路径中的一种，不得混用或为同一工作区创建多个临时 DerivedData 路径。`build_and_run.sh` 默认增量编译以复用该 `DerivedData`，需要全量重建时显式传入 `--clean`（`--clean-cache` 另行清空运行缓存）。`build_and_run.sh` 会在重新构建或清理当前项目的固定 DerivedData 前注销其中的开发扩展；注销必须在 `xcodebuild` 覆盖旧 `.appex` 前完成，否则旧插件 UUID 会残留在系统扩展列表中。

开发脚本在注册开发版扩展前按完整路径注销 `/Applications/BetterMenu.app` 内已注册的同名扩展，保留应用本体。注册后检查是否仅有当前开发版扩展处于启用状态，并核对扩展进程路径。其他 DerivedData 或临时目录中的重复注册会触发报错，脚本不会自动注销它们。未检测到扩展进程时，普通运行会提示警告，`verify` 会返回失败。使用 `--no-build verify` 可以检查现有构建，无需重新注册扩展。

`package.sh` 会在打包结束后注销临时 Release 产物。

GitHub Actions 会在打包前执行代码风格检查与同一组测试，并检查测试产物中没有 `BetterMenu.app` 或 `BetterMenuFinderSync.appex`，防止 Scheme 配置回退。仅修改 Markdown 文档（`**/*.md`）、`docs/**` 或 `LICENSE` 的分支推送和 PR 会通过 `paths-ignore` 自动跳过编译，推送 `v*` 标签不受路径过滤影响，仍会触发完整发布流程。安全通信或 AppleScript 路径处理发生变化时，必须同步补充 `BetterMenuSecurityTests`；文件创建、复制、进度或取消逻辑发生变化时，必须同步补充 `BetterMenuCoreServiceTests`；设置持久化、排序、撤销、文件模板或配置备份恢复逻辑发生变化时，必须同步补充 `BetterMenuSettingsTests`。

测试结果会以 `.xcresult` 包上传为 `BetterMenu-TestResults` 工件（无论成败），打包日志上传为 `BetterMenu-BuildLog`，均保留 14 天。打包失败时，Build and Package 步骤会先列出前 20 条匹配的错误或链接器诊断，再显示最后 200 行日志。需要完整上下文时下载对应工件。


---

## 🔁 软件更新与自动化发布 (Sparkle)

本项目集成了 **Sparkle 2** 自动更新框架。在您正式发布软件前，需要在本地生成一对 Ed25519 密钥：

### 1. 零依赖生成密钥对
您可以使用以下任意一种无需下载额外依赖包的命令在终端生成密钥：

* **使用 Swift & CryptoKit（推荐，macOS 自带）**：

  ```bash
  swift -e '
  import CryptoKit
  import Foundation
  let privateKey = Curve25519.Signing.PrivateKey()
  print("SUPublicEDKey (写入 Info.plist):\n\(privateKey.publicKey.rawRepresentation.base64EncodedString())")
  print("\nSUPrivateEDKey (写入 GitHub Secrets):\n\(privateKey.rawRepresentation.base64EncodedString())")
  '
  ```
* **使用 OpenSSL（macOS 自带）**：
  ```bash
  openssl genpkey -algorithm ED25519 -out private.pem && \
  echo "SUPublicEDKey (写入 Info.plist):" && \
  openssl pkey -in private.pem -pubout -outform DER | tail -c 32 | base64 && \
  echo "SUPrivateEDKey (写入 GitHub Secrets):" && \
  openssl pkey -in private.pem -outform DER | tail -c 32 | base64 && \
  rm private.pem
  ```

### 2. 配置与发布步骤
1. **配置公钥**：将生成的 **`SUPublicEDKey`（公钥）** 填入项目中的 `BetterMenu/Info.plist` 的 `SUPublicEDKey` 键值中。
2. **配置私钥**：将生成的 **`SUPrivateEDKey`（私钥）** 配置到您的 GitHub 仓库的 Secrets 中，变量名设置为 `SPARKLE_PRIVATE_KEY`。
3. **触发自动化部署**：每次推送以 `v` 开头的 Tag（如 `v1.0.1`），GitHub Actions 工作流将自动使用此私钥对应用包进行签名，生成描述文件 `appcast.xml`，并随 Release 一同分发。客户端将通过 `https://github.com/zombieht/BetterMenu/releases/latest/download/appcast.xml` 获取最新的更新信息并下载安全的更新包。
