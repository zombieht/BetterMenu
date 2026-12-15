import Cocoa
import FinderSync
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import os

// MARK: - 数据模型定义

/// 菜单预览中每一项的数据表示
struct MenuPreviewItem: Identifiable, Hashable {
  let id: String
  let title: String
}

/// 菜单显示模式的枚举
enum BetterMenuDisplayMode: String, CaseIterable, Identifiable {
  case menuBarOnly
  case hiddenBoth
  case dockOnly
  case menuBarAndDock

  var id: String { rawValue }

  var title: String {
    switch self {
    case .menuBarOnly: return "仅在菜单栏显示"
    case .hiddenBoth: return "隐藏菜单栏和 Dock"
    case .dockOnly: return "仅在 Dock 栏显示"
    case .menuBarAndDock: return "菜单栏和 Dock 同时显示"
    }
  }

  var activationPolicy: NSApplication.ActivationPolicy {
    switch self {
    case .menuBarOnly, .hiddenBoth: return .accessory
    case .dockOnly, .menuBarAndDock: return .regular
    }
  }

}

// MARK: - 图标管理器

/// 用于为主应用界面提供合适尺寸的 PNG 或 SF Symbol 图标
enum BetterMenuIcon {
  @MainActor
  static func icon(for id: String, size: NSSize) -> NSImage? {
    let pathExtension = cleanExtension(for: id)

    // 使用 macOS 15+ 推荐的 UTType 现代化获取图标方法
    let type = UTType(filenameExtension: pathExtension) ?? .item
    let image = NSWorkspace.shared.icon(for: type)
    image.size = size
    image.isTemplate = false
    return image
  }
}

// MARK: - 内置常量

/// 内置的文件类型列表
let betterMenuFileTypes: [FileDefinition] = BetterMenuShared.supportedFileTypes

// MARK: - ViewModel

/// 线程安全的通知监听器容器包装，用于规避 Swift 6 deinit 非隔离上下文下的并发警告
final class NotificationObserversBox: @unchecked Sendable {
  private let lock = NSLock()
  private var observers: [NSObjectProtocol] = []

  func append(_ observer: NSObjectProtocol) {
    lock.lock()
    defer { lock.unlock() }
    observers.append(observer)
  }

  func cleanUp() {
    lock.lock()
    let current = observers
    observers.removeAll()
    lock.unlock()

    for observer in current {
      NotificationCenter.default.removeObserver(observer)
    }
  }
}

/// 应用的设置与业务逻辑 ViewModel，负责数据读写、服务状态监控与进程通信
@MainActor
final class BetterMenuSettingsModel: ObservableObject {
  private let logger = Logger(
    subsystem: "com.zombie.BetterMenu", category: "BetterMenuSettingsModel")

  /// 设置页弹窗的统一描述，避免业务流程直接拼装 NSAlert。
  struct UserFacingAlert {
    let title: String
    let message: String
    let style: NSAlert.Style
  }

  /// Finder Sync 扩展在设置页展示的权限状态。
  struct ExtensionStatus {
    enum State {
      case enabled
      case needsManualEnable
    }

    let state: State

    init(isConfirmed: Bool) {
      state = isConfirmed ? .enabled : .needsManualEnable
    }

    var isConfirmed: Bool {
      state == .enabled
    }

    var badgeTitle: String {
      switch state {
      case .enabled:
        return "扩展已启用"
      case .needsManualEnable:
        return "待启用"
      }
    }

    var description: String {
      switch state {
      case .enabled:
        return "在访达中右键单击文件或文件夹，即可使用已启用的菜单项。"
      case .needsManualEnable:
        return "请在“系统设置 > 登录项与扩展”中启用 BetterMenu 扩展。"
      }
    }

    var tint: Color {
      switch state {
      case .enabled:
        return .green
      case .needsManualEnable:
        return .red
      }
    }

    var backgroundTint: Color {
      tint.opacity(0.12)
    }
  }

  // MARK: - 发布属性

  @Published var launchAtLogin: Bool {
    didSet {
      guard !isSynchronizingLaunchAtLogin else { return }
      updateLaunchAtLoginPreference(to: launchAtLogin)
    }
  }

  @Published private(set) var displayMode: BetterMenuDisplayMode {
    didSet {
      defaults.set(displayMode.rawValue, forKey: Self.displayModeKey)
      onDisplayModeDidChange?(displayMode)
    }
  }

  /// 只跟踪删除时可见的邻居，避免隐藏的文件类型影响撤销位置。
  private struct RemovalPosition {
    let previous: String?
    let next: String?
    let index: Int

    init(in ids: [String], at index: Int) {
      self.index = index
      previous = index > 0 ? ids[index - 1] : nil
      next = index + 1 < ids.count ? ids[index + 1] : nil
    }

    func insertionIndex(in ids: [String]) -> Int {
      if let previous, let position = ids.firstIndex(of: previous) { return position + 1 }
      if let next, let position = ids.firstIndex(of: next) { return position }
      return min(index, ids.count)
    }
  }

  struct Removal: Identifiable {
    enum Item: Equatable {
      case fileExtension(String)
      case application(String)
    }

    let item: Item
    let id = UUID()
    let title: String
    var templateID: String? = nil
    fileprivate let restore: @MainActor () -> Void
  }

  @Published private(set) var removal: Removal? {
    didSet { if !hasPendingChanges { cleanRetiredTemplates() } }
  }
  @Published private(set) var templateIDs: [String: String]
  @Published private(set) var recoveryNotice: String?
  @Published private(set) var writesBlocked = false
  @Published var processingBackup = false
  var hasTemplateDraft = false
  var lastExport: Date? {
    get { defaults.object(forKey: "lastExport") as? Date }
    set { defaults.set(newValue, forKey: "lastExport") }
  }
  var snapshot: SettingsSnapshot {
    SettingsSnapshot(settings: currentSettings, mode: displayMode.rawValue, url: settingsUrl)
  }
  private var retiredTemplates = Set<String>()
  private var templateStore: TemplateStore { TemplateStore(settingsURL: settingsUrl) }
  @Published private(set) var saveError: String?
  @Published private(set) var hasPendingChanges = false

  func finishRemoval(id: UUID, undo: Bool) {
    guard let removal, removal.id == id else { return }
    if undo { removal.restore() }
    self.removal = nil
  }

  @Published private(set) var extensionStatus = ExtensionStatus(isConfirmed: false)
  @Published private(set) var isRestartingFinder = false

  @Published var enabledFileTypes: Set<String> {
    didSet {
      persistEnabledFileTypes()
    }
  }

  @Published var customExtensions: [String] {
    didSet {
      persistCustomExtensions()
    }
  }

  @Published var actions: [FinderAction] {
    didSet {
      scheduleWriteSharedSettings()
    }
  }

  @Published var terminalType: String {
    didSet {
      defaults.set(terminalType, forKey: Self.terminalTypeKey)
      scheduleWriteSharedSettings()
    }
  }

  @Published private var menuOrder: [String] {
    didSet {
      defaults.set(menuOrder, forKey: Self.menuOrderKey)
      scheduleWriteSharedSettings()
    }
  }

  let appVersion: String
  var onDisplayModeDidChange: ((BetterMenuDisplayMode) -> Void)?
  private let notificationObservers = NotificationObserversBox()
  private var isSynchronizingLaunchAtLogin = false
  private var writeDebounceWorkItem: DispatchWorkItem?
  private let defaults: UserDefaults
  private let settingsUrl: URL
  private let prewarmIcons: ([FileDefinition], [String], [FinderAction]) -> Void

  // MARK: - 存储 Keys

  private static let displayModeKey = "displayMode"
  private static let terminalTypeKey = BetterMenuShared.terminalTypeKey
  private static let enabledFileTypesKey = BetterMenuShared.enabledFileTypesKey
  private static let customExtensionsKey = BetterMenuShared.customExtensionsKey
  private static let menuOrderKey = BetterMenuShared.menuOrderKey

  // 向后兼容保留老版本的键
  private static let oldTerminalDirectEnabledKey = BetterMenuShared.oldTerminalDirectEnabledKey
  private static let oldPathCopyEnabledKey = BetterMenuShared.oldPathCopyEnabledKey
  private static let didMigrateTerminalBundleIdsKey = "didMigrateTerminalBundleIds"

  // MARK: - 初始化

  convenience init() {
    self.init(
      defaults: .standard, settingsUrl: BetterMenuShared.sharedSettingsUrl,
      launchAtLogin: SMAppService.mainApp.status == .enabled, prewarmIcons: IconCacheManager.prewarm
    )
    refreshExtensionStatus()
    observeAppActivation()
  }

  init(
    defaults: UserDefaults, settingsUrl: URL, launchAtLogin: Bool,
    prewarmIcons: @escaping ([FileDefinition], [String], [FinderAction]) -> Void
  ) {
    self.defaults = defaults
    self.settingsUrl = settingsUrl
    self.prewarmIcons = prewarmIcons
    let defaultTypes = betterMenuFileTypes.filter(\.enabledByDefault).map(\.id)
    defaults.register(defaults: [
      Self.displayModeKey: BetterMenuDisplayMode.menuBarOnly.rawValue,
      Self.enabledFileTypesKey: defaultTypes,
      Self.customExtensionsKey: [],
      Self.menuOrderKey: defaultTypes,
      Self.terminalTypeKey: "com.apple.Terminal",
      Self.oldTerminalDirectEnabledKey: true,
      Self.oldPathCopyEnabledKey: true,
    ])

    let mirror = settingsUrl.appendingPathExtension("lastgood")
    let sharedSettings: SharedSettingsPayload
    var blocked = false
    var notice: String?
    do {
      sharedSettings = try checkedSettings(from: settingsUrl)
    } catch {
      let missing = (error as? CocoaError)?.code == .fileReadNoSuchFile
      if let saved = try? checkedSettings(from: mirror) {
        sharedSettings = saved
        notice = "已从最近一次保存恢复配置。请检查文件模板。"
      } else {
        sharedSettings = .empty
        blocked = !missing || FileManager.default.fileExists(atPath: mirror.path)
      }
    }

    templateIDs = sharedSettings.templateIDs
    self.launchAtLogin = launchAtLogin
    displayMode =
      BetterMenuDisplayMode(
        rawValue: defaults.string(forKey: Self.displayModeKey)
          ?? BetterMenuDisplayMode.menuBarOnly.rawValue
      ) ?? .menuBarOnly

    if let storedActions = sharedSettings.actions {
      self.actions = actionsAddingMissingRequiredActions(storedActions)
    } else {
      // 兼容以前的硬编码布尔值
      var acts = defaultSharedActions
      let oldTerminalEnabled =
        sharedSettings.oldTerminalDirectEnabled
        ?? (defaults.object(forKey: Self.oldTerminalDirectEnabledKey) as? Bool ?? true)
      let oldPathEnabled =
        sharedSettings.oldPathCopyEnabled
        ?? (defaults.object(forKey: Self.oldPathCopyEnabledKey) as? Bool ?? true)

      if let idx = acts.firstIndex(where: { $0.id == "terminal" }) {
        acts[idx].isEnabled = oldTerminalEnabled
      }
      if let idx = acts.firstIndex(where: { $0.id == "copyPath" }) {
        acts[idx].isEnabled = oldPathEnabled
      }
      // vscode 默认启用
      self.actions = actionsAddingMissingRequiredActions(acts)
    }

    let storedTerminalType =
      sharedSettings.terminalType ?? defaults.string(forKey: Self.terminalTypeKey)
      ?? "com.apple.Terminal"
    terminalType = Self.migrateTerminalTypeIfNeeded(storedTerminalType, defaults: defaults)

    let storedCustomExtensions =
      sharedSettings.customExtensions ?? defaults.stringArray(
        forKey: Self.customExtensionsKey) ?? []
    enabledFileTypes = Set(
      sharedSettings.enabledFileTypes ?? defaults.stringArray(
        forKey: Self.enabledFileTypesKey) ?? defaultTypes)
    customExtensions = storedCustomExtensions

    let finalDefaultOrder =
      defaultTypes + storedCustomExtensions.map { BetterMenuShared.customMenuId(for: $0) }
    menuOrder = Self.normalizedMenuOrder(
      sharedSettings.menuOrder ?? defaults.stringArray(forKey: Self.menuOrderKey)
        ?? finalDefaultOrder,
      customExtensions: storedCustomExtensions
    )

    appVersion =
      Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    writesBlocked = blocked
    recoveryNotice = blocked ? "无法读取配置，已暂停保存。请从配置备份恢复。" : notice
    reconcileMenuOrder()
    if !blocked { writeSharedSettings() }
  }

  deinit {
    notificationObservers.cleanUp()
  }

  // MARK: - 终端支持列表

  var installedTerminals: [TerminalApp] {
    TerminalApp.knownTerminals.filter { terminal in
      if terminal.bundleId == "com.apple.Terminal" {
        return true
      }
      return NSWorkspace.shared.urlForApplication(withBundleIdentifier: terminal.bundleId) != nil
    }
  }

  // MARK: - 菜单预览

  var menuPreviewItems: [MenuPreviewItem] {
    menuOrder.compactMap { id in
      guard
        enabledFileTypes.contains(id) || id.hasPrefix(BetterMenuShared.customMenuIdPrefix)
      else {
        return nil
      }
      return menuItem(for: id)
    }
  }

  // MARK: - 业务操作方法

  func setFileType(_ id: String, enabled: Bool) {
    if enabled {
      enabledFileTypes.insert(id)
    } else {
      enabledFileTypes.remove(id)
    }
    reconcileMenuOrder()
  }

  /// 一次性启用全部内置新建文件类型，避免用户逐个勾选造成重复操作。
  func enableAllFileTypes() {
    enabledFileTypes = Set(betterMenuFileTypes.map(\.id))
    reconcileMenuOrder()
  }

  /// 一次性关闭全部内置新建文件类型，自定义后缀仍保留在配置中便于后续恢复。
  func disableAllFileTypes() {
    enabledFileTypes.removeAll()
    reconcileMenuOrder()
  }

  /// 恢复内置文件类型的默认启用状态，常用于用户试错后快速回到推荐配置。
  func restoreDefaultFileTypes() {
    enabledFileTypes = Set(betterMenuFileTypes.filter(\.enabledByDefault).map(\.id))
    reconcileMenuOrder()
  }

  func customExtensionError(_ value: String) -> String? {
    let suffix = normalizedExtension(value)
    if let error = MenuSettings.suffixError(suffix) { return error }
    return customExtensions.contains(suffix) ? ".\(suffix) 已添加。" : nil
  }

  func addCustomExtension(_ value: String) -> Bool {
    addExtensions([value])
  }

  /// 批量操作整体校验，避免粘贴时只保存部分后缀。
  func parseExtensions(_ text: String) -> [String] {
    text.split { $0.isWhitespace || ",，、;；".contains($0) }.map(String.init)
  }

  func batchError(_ values: [String]) -> String? {
    guard !values.isEmpty else { return "请输入文件后缀。" }
    var seen = Set<String>()
    for value in values {
      if let error = customExtensionError(value) {
        return values.count == 1 ? error : "「\(value)」\(error)"
      }
      guard seen.insert(normalizedExtension(value)).inserted else { return "「\(value)」重复。" }
    }
    return nil
  }

  func addExtensions(_ values: [String]) -> Bool {
    guard batchError(values) == nil else { return false }
    let suffixes = values.map(normalizedExtension)
    customExtensions.append(contentsOf: suffixes)
    if case .fileExtension(let value) = removal?.item, suffixes.contains(value) { removal = nil }
    return true
  }

  func renameExtension(_ old: String, to value: String) -> Bool {
    guard let index = customExtensions.firstIndex(of: old), customExtensionError(value) == nil
    else { return false }
    let suffix = normalizedExtension(value)
    let oldId = BetterMenuShared.customMenuId(for: old)
    let newId = BetterMenuShared.customMenuId(for: suffix)
    let updated = menuOrder.map { $0 == oldId ? newId : $0 }
    if let template = templateIDs.removeValue(forKey: oldId) { templateIDs[newId] = template }
    customExtensions[index] = suffix
    menuOrder = updated
    if removal?.item == .fileExtension(suffix) { removal = nil }
    return true
  }

  func restoreMenuOrder() {
    menuOrder = Self.defaultMenuOrder + customExtensions.map(BetterMenuShared.customMenuId(for:))
  }

  func removeCustomExtension(_ value: String) {
    let id = BetterMenuShared.customMenuId(for: value)
    let visible = menuPreviewItems.map(\.id)
    guard let index = customExtensions.firstIndex(of: value),
      let visibleIndex = visible.firstIndex(of: id),
      let originalIndex = menuOrder.firstIndex(of: id)
    else { return }
    let position = RemovalPosition(in: visible, at: visibleIndex)
    let template = templateIDs.removeValue(forKey: id)
    if let template { retiredTemplates.insert(template) }
    customExtensions.remove(at: index)
    let remainingOrder = menuOrder
    removal = Removal(item: .fileExtension(value), title: ".\(value)", templateID: template) {
      [weak self] in
      guard let self, !customExtensions.contains(value) else { return }
      var order = menuOrder
      // 没有重新排序时连同隐藏项的相对位置一起恢复。
      let insertion: Int
      if order.starts(with: remainingOrder) {
        insertion = originalIndex
      } else {
        let currentVisible = menuPreviewItems.map(\.id)
        let slot = position.insertionIndex(in: currentVisible)
        if slot < currentVisible.count {
          insertion = order.firstIndex(of: currentVisible[slot]) ?? order.count
        } else {
          insertion = order.count
        }
      }
      order.insert(id, at: insertion)
      if let template {
        retiredTemplates.remove(template)
        templateIDs[id] = template
      }
      customExtensions.insert(value, at: min(index, customExtensions.count))
      menuOrder = order
    }
  }

  /// 在设置界面的菜单预览列表中进行拖拽排序时，更新完整的菜单排布顺序
  /// - Parameters:
  ///   - source: 被移动的预览项源索引集合
  ///   - destination: 目标插入位置索引
  func moveMenuPreviewItem(from source: IndexSet, to destination: Int) {
    // 1. 获取当前可见（已启用）的预览项 ID 列表
    var currentPreviewIds = menuPreviewItems.map(\.id)

    // 2. 在可见项列表中执行移动操作
    currentPreviewIds.move(fromOffsets: source, toOffset: destination)

    // 3. 将移动后的新顺序应用到完整的菜单顺序中
    // 保持未启用的项在后面，已启用的项排在前面并应用新顺序
    let visibleIDSet = Set(currentPreviewIds)
    let hiddenOrderedIDs = menuOrder.filter { !visibleIDSet.contains($0) }

    // 4. 重构并保存排序
    menuOrder = Self.normalizedMenuOrder(
      currentPreviewIds + hiddenOrderedIDs, customExtensions: customExtensions)
  }

  /// 调整 Finder 一级菜单中快捷操作的显示顺序。
  /// - Parameters:
  ///   - source: 被移动的快捷操作源索引集合
  ///   - destination: 目标插入位置索引
  func moveAction(from source: IndexSet, to destination: Int) {
    actions.move(fromOffsets: source, toOffset: destination)
  }

  func openExtensionSettings() {
    refreshExtensionStatus()

    guard
      let preferencesUrl = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences")
    else {
      showAlert(title: "无法打开系统设置", message: "未能生成扩展设置页面链接。")
      return
    }

    NSWorkspace.shared.open(preferencesUrl)
  }

  func refreshExtensionStatus() {
    synchronizeLaunchAtLoginFromSystem()
    let isEnabled = FIFinderSyncController.isExtensionEnabled
    extensionStatus = ExtensionStatus(isConfirmed: isEnabled)
  }

  func requestDisplayModeChange(_ newMode: BetterMenuDisplayMode) {
    guard newMode != displayMode else { return }
    guard alertForDisplayModeChange(newMode) else { return }

    displayMode = newMode
  }

  func restartFinder() {
    guard !isRestartingFinder else { return }
    isRestartingFinder = true

    Task {
      let alert = await makeFinderRestartAlert()
      isRestartingFinder = false
      showAlert(alert)
    }
  }

  func showTerminalAppNotInstalled(appName: String) {
    showAlert(
      title: "未检测到应用",
      message: "系统未检测到已配置的 \(appName)，请检查是否已正常安装该应用。"
    )
  }

  // MARK: - 外部应用调用

  /// 在选定终端中打开目录
  func openTerminal(atPath path: String) {
    makeExternalAppLauncher().openTerminal(atPath: path)
  }

  /// 在 VS Code 中打开目标目录
  func openInVSCode(atPath path: String) {
    makeExternalAppLauncher().openInVSCode(atPath: path)
  }

  /// 获取系统中尚未添加到 actions 中的编辑器列表
  var availableEditorsToImport: [BetterMenuShared.EditorAppInfo] {
    BetterMenuShared.supportedEditors.filter { editor in
      return !actions.contains { $0.id == editor.idString }
    }
  }

  /// 当前系统已安装、且尚未添加到 Finder 右键操作中的推荐编辑器。
  var installedEditorsToImport: [BetterMenuShared.EditorAppInfo] {
    availableEditorsToImport.filter { editor in
      isActionInstalled(editor.idString)
    }
  }

  /// 尚未检测到安装，但可以先加入菜单配置中的推荐编辑器。
  var uninstalledEditorsToImport: [BetterMenuShared.EditorAppInfo] {
    availableEditorsToImport.filter { editor in
      !isActionInstalled(editor.idString)
    }
  }

  /// 检查某一个 action 是否在系统中已安装
  func isActionInstalled(_ actionId: String) -> Bool {
    if requiredSharedActions.contains(where: { $0.id == actionId }) {
      return true
    }
    if let editor = BetterMenuShared.supportedEditors.first(where: { $0.idString == actionId }) {
      return editor.bundleIds.contains { bid in
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) != nil
      }
    }
    // 对于自定义的 actionId（即 bundleId），直接查询系统
    return NSWorkspace.shared.urlForApplication(withBundleIdentifier: actionId) != nil
  }

  /// 添加一个编辑器的 FinderAction
  func addEditorAction(_ editor: BetterMenuShared.EditorAppInfo) {
    guard !actions.contains(where: { $0.id == editor.idString }) else { return }
    let newAction = FinderAction(
      id: editor.idString,
      title: editor.title,
      iconName: editor.iconName,
      isEnabled: true
    )
    appendApplication(newAction)
  }

  /// 推荐列表使用编辑器 ID，手动导入使用应用的 Bundle Identifier。
  private func applicationKey(_ id: String) -> String {
    BetterMenuShared.supportedEditors.first { $0.bundleIds.contains(id) }?.idString ?? id
  }

  private func appendApplication(_ action: FinderAction) {
    actions.append(action)
    if removal?.item == .application(applicationKey(action.id)) { removal = nil }
  }

  /// 移除一个编辑器的 FinderAction
  func removeEditorAction(id: String) {
    guard let index = actions.firstIndex(where: { $0.id == id }) else { return }
    let position = RemovalPosition(in: actions.map(\.id), at: index)
    let action = actions.remove(at: index)
    removal = Removal(item: .application(applicationKey(id)), title: action.title) { [weak self] in
      guard let self, !actions.contains(where: { $0.id == id }) else { return }
      let insertion = position.insertionIndex(in: actions.map(\.id))
      actions.insert(action, at: insertion)
    }
  }

  /// 在外部编辑器中打开目录
  func openInEditor(actionId: String, atPath path: String) {
    if let editor = BetterMenuShared.supportedEditors.first(where: { $0.idString == actionId }) {
      makeExternalAppLauncher().openInApplication(
        atPath: path, bundleIdentifiers: editor.bundleIds, appName: editor.name)
    } else {
      // 检查 actionId 是否是已安装应用程序的 Bundle ID
      if let appUrl = NSWorkspace.shared.urlForApplication(withBundleIdentifier: actionId) {
        // 动态读取应用程序名称
        var appName = "外部应用程序"
        if let bundle = Bundle(url: appUrl) {
          appName =
            bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? appUrl.deletingPathExtension().lastPathComponent
        }
        makeExternalAppLauncher().openInApplication(
          atPath: path, bundleIdentifiers: [actionId], appName: appName)
      } else {
        logger.error("Unknown editor action ID: \(actionId)")
      }
    }
  }

  private func makeExternalAppLauncher() -> ExternalAppLauncher {
    ExternalAppLauncher(
      terminalType: terminalType,
      missingApplicationHandler: { [weak self] appName in
        self?.showTerminalAppNotInstalled(appName: appName)
      }
    )
  }

  /// 导入用户从文件选择器选择的自定义应用程序
  func addCustomApplicationAction(fromUrl url: URL) -> Bool {
    guard let bundle = Bundle(url: url),
      let bundleId = bundle.bundleIdentifier
    else {
      showAlert(title: "无效的应用程序", message: "无法读取选中的应用程序信息。")
      return false
    }

    let name =
      bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
      ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
      ?? url.deletingPathExtension().lastPathComponent

    guard !actions.contains(where: { $0.id == bundleId }) else {
      showAlert(title: "程序已添加", message: "\(name) 已经存在于列表中。")
      return false
    }

    let newAction = FinderAction(
      id: bundleId,
      title: "在 \(name) 中打开",
      iconName: "square.and.arrow.up",
      isEnabled: true
    )
    appendApplication(newAction)
    return true
  }

  // MARK: - 内部私有处理方法

  private func persistEnabledFileTypes() {
    defaults.set(Array(enabledFileTypes), forKey: Self.enabledFileTypesKey)
    scheduleWriteSharedSettings()
  }

  private func persistCustomExtensions() {
    defaults.set(customExtensions, forKey: Self.customExtensionsKey)
    reconcileMenuOrder()
    scheduleWriteSharedSettings()
  }

  private func updateLaunchAtLoginPreference(to enabled: Bool) {
    do {
      if enabled {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
    } catch {
      synchronizeLaunchAtLoginFromSystem()
      showAlert(title: "开机自启动设置失败", message: error.localizedDescription)
    }
  }

  /// 从系统服务状态回填开机启动开关，避免注册失败后 UI 与系统状态不一致。
  private func synchronizeLaunchAtLoginFromSystem() {
    isSynchronizingLaunchAtLogin = true
    launchAtLogin = SMAppService.mainApp.status == .enabled
    isSynchronizingLaunchAtLogin = false
  }

  private func observeAppActivation() {
    let notificationCenter = NotificationCenter.default
    let observer = notificationCenter.addObserver(
      forName: NSApplication.didBecomeActiveNotification,
      object: NSApp,
      queue: .main
    ) { [weak self] _ in
      Task { @MainActor [weak self] in
        self?.refreshExtensionStatus()
      }
    }
    notificationObservers.append(observer)
  }

  /// 重新加载 Finder 进程，并将每一步的执行结果转换成设置页可直接展示的弹窗文案。
  private func makeFinderRestartAlert() async -> UserFacingAlert {
    let finderBundleId = "com.apple.finder"
    let shouldWaitForRelaunch = isRunningApplication(bundleIdentifier: finderBundleId)

    let killallResult = await SystemCommand.run(path: "/usr/bin/killall", arguments: ["Finder"])
    guard killallResult.succeeded else {
      return UserFacingAlert(
        title: "重启 Finder 失败",
        message: killallResult.userMessage
          ?? "Finder 进程结束命令返回了退出码 \(killallResult.exitCode)。",
        style: .warning
      )
    }

    if shouldWaitForRelaunch {
      try? await Task.sleep(for: .milliseconds(250))
    }

    guard await waitUntilApplicationRuns(bundleIdentifier: finderBundleId) else {
      return UserFacingAlert(
        title: "重启 Finder 失败",
        message: "Finder 已退出，但未能自动重新启动，请手动打开访达后重试。",
        style: .warning
      )
    }

    return UserFacingAlert(
      title: "重启 Finder 成功",
      message: "访达已经重新启动，扩展刷新应已生效。",
      style: .informational
    )
  }

  /// 按固定短间隔轮询应用运行状态，用于等待 Finder 被系统自动拉起。
  private func waitUntilApplicationRuns(bundleIdentifier: String) async -> Bool {
    let maximumChecks = 40
    for _ in 0..<maximumChecks {
      if isRunningApplication(bundleIdentifier: bundleIdentifier) {
        return true
      }
      try? await Task.sleep(for: .milliseconds(100))
    }
    return false
  }

  private func isRunningApplication(bundleIdentifier: String) -> Bool {
    let runningApplications = NSRunningApplication.runningApplications(
      withBundleIdentifier: bundleIdentifier)
    return !runningApplications.isEmpty
  }

  private func alertForDisplayModeChange(_ newMode: BetterMenuDisplayMode) -> Bool {
    guard newMode == .hiddenBoth else { return true }

    let alert = NSAlert()
    alert.messageText = "确认隐藏菜单栏与 Dock"
    alert.informativeText = "切换后 BetterMenu 将不在菜单栏和 Dock 中显示，只会在后台运行。你仍可通过再次启动应用重新打开设置界面。"
    alert.alertStyle = .warning
    alert.addButton(withTitle: "继续切换")
    alert.addButton(withTitle: "取消")

    return alert.runModal() == .alertFirstButtonReturn
  }

  private func normalizedExtension(_ value: String) -> String {
    let suffix = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return suffix.hasPrefix(".") ? String(suffix.dropFirst()) : suffix
  }

  /// 节流写入共享设置，合并 300ms 内的多次调用为一次实际磁盘写入，
  /// 避免批量操作时的重复 I/O 和图标预热。
  private func scheduleWriteSharedSettings() {
    if !hasPendingChanges { hasPendingChanges = true }
    writeDebounceWorkItem?.cancel()
    let workItem = DispatchWorkItem { [weak self] in
      self?.writeSharedSettings()
    }
    writeDebounceWorkItem = workItem
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: workItem)
  }

  /// 正常退出前在主线程完成尚未落盘的修改。
  func flushPendingSettings() {
    guard hasPendingChanges || saveError != nil else { return }
    retrySave()
  }

  func retrySave() {
    writeDebounceWorkItem?.cancel()
    writeSharedSettings()
  }

  func settingsMatchDisk() -> Bool {
    guard !snapshot.summaries().values.contains(where: \.failed) else { return false }
    return metadataMatchesDisk()
  }

  func metadataMatchesDisk() -> Bool {
    guard let stored = try? checkedSettings(from: settingsUrl) else { return false }
    guard let types = stored.enabledFileTypes else { return false }
    return Set(types) == enabledFileTypes && stored.customExtensions == customExtensions
      && stored.actions == actions && stored.menuOrder == menuOrder
      && stored.terminalType == terminalType && stored.templateIDs == templateIDs
  }

  func rebuildIcons() {
    prewarmIcons(betterMenuFileTypes, customExtensions, actions.filter(\.isEnabled))
  }

  func dismissRecoveryNotice() { recoveryNotice = nil }

  private func updateMirror() {
    do { try currentSettings.write(to: settingsUrl.appendingPathExtension("lastgood")) } catch {
      recoveryNotice = "配置已保存，但无法更新恢复副本。请导出备份。"
    }
  }

  /// 也保护运行中被破坏的文件。保留原件失败时不继续覆盖。
  private func persist(_ settings: MenuSettings) throws {
    do {
      _ = try checkedSettings(from: settingsUrl)
    } catch  where (error as? CocoaError)?.code != .fileReadNoSuchFile {
      let attributes = try settingsUrl.resourceValues(forKeys: [
        .isRegularFileKey, .isSymbolicLinkKey,
      ])
      guard attributes.isRegularFile == true, attributes.isSymbolicLink != true else { throw error }
      try FileManager.default.copyItem(
        at: settingsUrl,
        to: settingsUrl.appendingPathExtension("damaged-" + UUID().uuidString))
      if recoveryNotice == nil { recoveryNotice = "已保留损坏的文件，并从当前设置恢复配置。" }
    } catch {
      // 首次启动或配置已被移走。
    }
    try settings.write(to: settingsUrl)
  }

  private func writeSharedSettings() {
    guard !writesBlocked else { return }
    writeDebounceWorkItem = nil
    do {
      try persist(currentSettings)
      updateMirror()
      cleanRetiredTemplates()
      if saveError != nil { saveError = nil }
      if hasPendingChanges { hasPendingChanges = false }
      rebuildIcons()
    } catch {
      saveError = error.localizedDescription
      logger.error(
        "BetterMenu shared settings write failed: \(error.localizedDescription, privacy: .public)")
    }
  }

  // MARK: - 文件模板与可移植备份

  var templateTypes: [FileDefinition] {
    betterMenuFileTypes + customExtensions.map(FileDefinition.custom)
  }

  private var currentSettings: MenuSettings {
    MenuSettings(
      enabledFileTypes: enabledFileTypes.sorted(), customExtensions: customExtensions,
      menuOrder: menuOrder, terminalType: terminalType, actions: actions, templateIDs: templateIDs)
  }

  private func cleanRetiredTemplates() {
    let keep = Set(templateIDs.values).union([removal?.templateID].compactMap { $0 })
    for id in retiredTemplates.subtracting(keep) {
      templateStore.remove(id)
      retiredTemplates.remove(id)
    }
  }

  func template(for id: String) throws -> FileTemplate? {
    guard let reference = templateIDs[id] else { return nil }
    let value = try templateStore.load(reference)
    if let type = templateTypes.first(where: { $0.id == id }) { try value.validate(for: type) }
    return value
  }

  func setTemplate(_ template: FileTemplate?, for id: String) throws {
    guard !writesBlocked else { throw TemplateError("请先恢复配置。") }
    try commitTemplate(snapshot.stageTemplate(template, for: id), for: id)
  }

  func saveTemplateInBackground(_ template: FileTemplate?, for id: String) async throws {
    guard !writesBlocked else { throw TemplateError("请先恢复配置。") }
    let source = snapshot
    let newID = try await Task.detached(priority: .userInitiated) {
      try source.stageTemplate(template, for: id)
    }.value
    guard source.settings.templateIDs == templateIDs, templateTypes.contains(where: { $0.id == id })
    else {
      if let newID { templateStore.remove(newID) }
      throw TemplateError("文件类型或模板已变化，请重试。")
    }
    try commitTemplate(newID, for: id)
  }

  private func commitTemplate(_ newID: String?, for id: String) throws {
    var next = currentSettings
    next.templateIDs[id] = newID
    do {
      try persist(next)
    } catch {
      if let newID { templateStore.remove(newID) }
      throw error
    }
    if let old = templateIDs[id] { retiredTemplates.insert(old) }
    templateIDs = next.templateIDs
    finishCommit()
  }

  func backup() throws -> SettingsBackup { try snapshot.backup() }

  func restore(_ backup: SettingsBackup) throws {
    let source = snapshot
    try commit(
      source.stage(backup, preserveCurrent: !writesBlocked), from: source, mode: backup.displayMode)
  }

  @discardableResult
  func restoreInBackground(_ backup: SettingsBackup, allowingMissing: [String: String] = [:])
    async throws -> Bool
  {
    let source = snapshot
    let preserve = !writesBlocked
    let next = try await Task.detached(priority: .userInitiated) {
      try source.stage(backup, preserveCurrent: preserve, allowingMissing: allowingMissing)
    }.value
    try commit(next, from: source, mode: backup.displayMode)
    return !next.skipped.isEmpty
  }

  private func commit(
    _ staged: SettingsSnapshot.StagedRestore, from source: SettingsSnapshot, mode raw: String
  ) throws {
    let next = staged.settings
    let manager = FileManager.default
    let destination = staged.skipped.isEmpty ? source.rollbackURL : source.partialRollbackURL
    let previous = destination.appendingPathExtension(UUID().uuidString)
    var installed = false
    var savedPrevious = false
    defer {
      if let url = staged.localCopy { try? manager.removeItem(at: url) }
    }
    guard let mode = BetterMenuDisplayMode(rawValue: raw) else { throw TemplateError("图标位置无效。") }
    do {
      guard source == snapshot else { throw TemplateError("当前配置已变化，请重试。") }
      if let url = staged.localCopy {
        if manager.fileExists(atPath: destination.path) {
          try manager.moveItem(at: destination, to: previous)
          savedPrevious = true
        }
        try manager.moveItem(at: url, to: destination)
        installed = true
      }
      try persist(next)
      if savedPrevious { try? manager.removeItem(at: previous) }
    } catch {
      if installed { try? manager.removeItem(at: destination) }
      if savedPrevious { try? manager.moveItem(at: previous, to: destination) }
      for reference in next.templateIDs.values { templateStore.remove(reference) }
      throw error
    }
    writesBlocked = false
    recoveryNotice = nil
    // 无法读取的原件保留在磁盘上，不随可恢复模板一同清理。
    retiredTemplates.formUnion(templateIDs.filter { !staged.skipped.contains($0.key) }.values)
    templateIDs = next.templateIDs
    enabledFileTypes = Set(next.enabledFileTypes)
    customExtensions = next.customExtensions
    menuOrder = next.menuOrder
    actions = next.actions
    terminalType = next.terminalType
    displayMode = mode
    removal = nil
    finishCommit()
  }

  private func finishCommit() {
    updateMirror()
    writeDebounceWorkItem?.cancel()
    writeDebounceWorkItem = nil
    hasPendingChanges = false
    saveError = nil
    cleanRetiredTemplates()
    rebuildIcons()
  }

  private static var defaultMenuOrder: [String] {
    betterMenuFileTypes.map(\.id)
  }

  private static func normalizedMenuOrder(_ order: [String], customExtensions: [String]) -> [String]
  {
    let allIDs = defaultMenuOrder + customExtensions.map(BetterMenuShared.customMenuId(for:))
    let allowedIDs = Set(allIDs)
    let orderedKnownIDs = uniqueMenuIds(from: order.filter { allowedIDs.contains($0) })
    let missingIDs = allIDs.filter { !orderedKnownIDs.contains($0) }
    return orderedKnownIDs + missingIDs
  }

  private static func uniqueMenuIds(from ids: [String]) -> [String] {
    var acceptedIDs: [String] = []
    var acceptedSet: Set<String> = []
    for id in ids where !acceptedSet.contains(id) {
      acceptedIDs.append(id)
      acceptedSet.insert(id)
    }
    return acceptedIDs
  }

  private func reconcileMenuOrder() {
    let normalized = Self.normalizedMenuOrder(menuOrder, customExtensions: customExtensions)
    if normalized != menuOrder {
      menuOrder = normalized
    }
  }

  private func menuItem(for id: String) -> MenuPreviewItem? {
    if let builtIn = betterMenuFileTypes.first(where: { $0.id == id }) {
      return MenuPreviewItem(id: id, title: builtIn.title)
    }

    guard let fileExtension = BetterMenuShared.customExtension(fromMenuId: id) else { return nil }
    guard customExtensions.contains(fileExtension) else { return nil }
    return MenuPreviewItem(id: id, title: "新建 \(fileExtension.uppercased()) 文件")
  }

  private func showAlert(_ content: UserFacingAlert) {
    let alert = NSAlert()
    alert.messageText = content.title
    alert.informativeText = content.message
    alert.alertStyle = content.style
    alert.runModal()
  }

  private func showAlert(title: String, message: String) {
    showAlert(UserFacingAlert(title: title, message: message, style: .informational))
  }

  // MARK: - 一次性数据迁移

  /// 旧版本使用短名称（如 "terminal"、"iterm2"）保存终端偏好，
  /// 新版本统一使用 Bundle Identifier。此方法在首次启动时将旧值映射为新值，
  /// 并写入迁移标记避免后续重复执行。
  private static func migrateTerminalTypeIfNeeded(_ stored: String, defaults: UserDefaults)
    -> String
  {
    guard !defaults.bool(forKey: didMigrateTerminalBundleIdsKey) else {
      return stored
    }

    let legacyMapping: [String: String] = [
      "terminal": "com.apple.Terminal",
      "iterm2": "com.googlecode.iterm2",
      "ghostty": "com.mitchellh.ghostty",
      "cmux": "com.cmuxterm.app",
      "cmux-nightly": "com.cmuxterm.app.nightly",
    ]

    let migrated = legacyMapping[stored] ?? stored
    defaults.set(true, forKey: didMigrateTerminalBundleIdsKey)
    return migrated
  }
}
