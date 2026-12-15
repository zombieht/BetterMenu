import Foundation
import os

/// 负责从共享存储中加载 BetterMenu 偏好设置快照，并监控设置 plist 目录变化以自动刷新缓存。
final class SettingsMonitor: @unchecked Sendable {
  private let logger = Logger(subsystem: "com.zombie.BetterMenu", category: "SettingsMonitor")
  private let settingsURL: URL
  private let directoryMonitor: DirectoryChangeMonitor

  // 跨线程读写的缓存状态用 lock 保护
  private struct State {
    var lastValid: SettingsSnapshot?
    var needsRefresh = true
    var callback: (@Sendable () -> Void)?
  }
  private let stateLock = NSLock()
  private var state = State()

  /// 偏好设置快照定义，代表某一时点下的只读配置 Snap
  struct SettingsSnapshot: Sendable {
    let enabledFileTypes: Set<String>
    let customExtensions: [String]
    let menuOrder: [String]?
    let actions: [FinderAction]
    let templateIDs: [String: String]
    let unavailable: Bool
  }

  /// 偏好设置发生变化时的回调
  var onSettingsChanged: (@Sendable () -> Void)? {
    get { stateLock.withLock { state.callback } }
    set { stateLock.withLock { state.callback = newValue } }
  }

  init(settingsURL: URL = BetterMenuShared.sharedSettingsUrl) {
    self.settingsURL = settingsURL
    directoryMonitor = DirectoryChangeMonitor(
      directoryUrl: settingsURL.deletingLastPathComponent(),
      queueLabel: "com.zombie.BetterMenu.settingsMonitorQueue")

    startMonitoring()
  }

  deinit {
    stopMonitoring()
  }

  /// 获取最新的偏好设置快照，如果缓存有效直接返回，否则重新读取。
  func getCurrentSnapshot(refresh: Bool = false) -> SettingsSnapshot {
    // 读取与失效串行化，防止已失效的读取结果重新进入缓存。
    stateLock.lock()
    defer { stateLock.unlock() }
    if !refresh, !state.needsRefresh, let cached = state.lastValid { return cached }
    do {
      let snapshot = makeSnapshot(try checkedSettings(from: settingsURL))
      state.lastValid = snapshot
      state.needsRefresh = false
      return snapshot
    } catch {
      state.needsRefresh = true
      let missing = (error as? CocoaError)?.code == .fileReadNoSuchFile
      do {
        let mirror = try checkedSettings(from: settingsURL.appendingPathExtension("lastgood"))
        let snapshot = makeSnapshot(mirror)
        state.lastValid = snapshot
        return snapshot
      } catch {
        if let lastValid = state.lastValid { return lastValid }
        // 全新安装允许使用内置默认值，但损坏的配置不能当作空模板。
        let firstRun = missing && (error as? CocoaError)?.code == .fileReadNoSuchFile
        return makeSnapshot(.empty, unavailable: !firstRun)
      }
    }
  }

  func template(for definition: FileDefinition) throws -> FileTemplate? {
    let store = TemplateStore(settingsURL: settingsURL)
    // 每次保存生成新 UUID。仅在引用已变化时追随新版本，避免重复读取损坏文件。
    var failedReference: String?
    for _ in 0..<6 {
      let snapshot = getCurrentSnapshot(refresh: true)
      guard !snapshot.unavailable else {
        throw TemplateError("无法读取配置，请打开 BetterMenu 恢复配置后再试。")
      }
      if let suffix = BetterMenuShared.customExtension(fromMenuId: definition.id),
        !snapshot.customExtensions.contains(suffix)
      {
        throw TemplateError("文件类型已更改，请重新打开右键菜单。")
      }
      guard let reference = snapshot.templateIDs[definition.id] else { return nil }
      if reference == failedReference { break }
      do {
        return try store.load(reference)
      } catch {
        failedReference = reference
      }
    }
    throw TemplateError("「\(definition.title)」模板不可用，请在文件模板中重新导入或恢复默认。")
  }

  private func makeSnapshot(_ shared: SharedSettingsPayload, unavailable: Bool = false)
    -> SettingsSnapshot
  {
    // 默认启用列表从共享定义中动态计算，确保与主程序保持一致
    let defaultEnabledFileTypeIds = Set(
      BetterMenuShared.supportedFileTypes.filter(\.enabledByDefault).map(\.id))
    let enabledIds = Set(
      shared.enabledFileTypes ?? UserDefaults.standard.stringArray(
        forKey: BetterMenuShared.enabledFileTypesKey) ?? Array(defaultEnabledFileTypeIds))
    let customExts =
      shared.customExtensions ?? UserDefaults.standard.stringArray(
        forKey: BetterMenuShared.customExtensionsKey) ?? []

    let finalActions: [FinderAction]
    if let actionsList = shared.actions {
      finalActions = actionsAddingMissingRequiredActions(actionsList)
    } else {
      // 兼容以前的布尔设置键
      var acts = defaultSharedActions
      let terminalVal =
        shared.oldTerminalDirectEnabled
        ?? (UserDefaults.standard.object(forKey: BetterMenuShared.oldTerminalDirectEnabledKey)
          as? Bool ?? true)
      let pathVal =
        shared.oldPathCopyEnabled
        ?? (UserDefaults.standard.object(forKey: BetterMenuShared.oldPathCopyEnabledKey) as? Bool
          ?? true)

      if let idx = acts.firstIndex(where: { $0.id == "terminal" }) {
        acts[idx] = FinderAction(
          id: "terminal", title: "在终端中打开", iconName: "terminal", isEnabled: terminalVal)
      }
      if let idx = acts.firstIndex(where: { $0.id == "copyPath" }) {
        acts[idx] = FinderAction(
          id: "copyPath", title: "复制当前路径", iconName: "doc.on.doc", isEnabled: pathVal)
      }
      finalActions = actionsAddingMissingRequiredActions(acts)
    }

    return SettingsSnapshot(
      enabledFileTypes: enabledIds,
      customExtensions: customExts,
      menuOrder: shared.menuOrder,
      actions: finalActions, templateIDs: shared.templateIDs, unavailable: unavailable
    )
  }

  /// 开始监控偏好设置所在的目录变化
  private func startMonitoring() {
    directoryMonitor.start { [weak self] in
      guard let self = self else { return }
      self.logger.info("Settings directory changed, invalidating cached configuration")

      let callback = self.stateLock.withLock {
        self.state.needsRefresh = true
        return self.state.callback
      }
      callback?()
    }
  }

  /// 停止文件监听
  private func stopMonitoring() {
    directoryMonitor.stop()
  }
}
