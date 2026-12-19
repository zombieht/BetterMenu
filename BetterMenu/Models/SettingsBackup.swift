import CryptoKit
import Foundation

/// 共享设置只包含模板引用，备份则额外携带模板原文，不包含本机路径。
struct MenuSettings: Codable, Equatable, Sendable {
  let enabledFileTypes: [String]
  let customExtensions: [String]
  var menuOrder: [String]
  let terminalType: String
  let actions: [FinderAction]
  var templateIDs: [String: String]

  var enabledBuiltInCount: Int {
    Set(enabledFileTypes).intersection(BetterMenuShared.supportedFileTypes.map(\.id)).count
  }

  func write(to url: URL) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .xml
    try encoder.encode(self).write(to: url, options: .atomic)
  }

  /// 本地偏好与跨版本备份共用排序规则。只保留首次出现的有效项，再按默认顺序补齐。
  static func normalizedMenuOrder(_ order: [String], customExtensions: [String]) -> [String] {
    let allIDs =
      BetterMenuShared.supportedFileTypes.map(\.id)
      + customExtensions.map(BetterMenuShared.customMenuId(for:))
    var remaining = Set(allIDs)
    let retained = order.filter { remaining.remove($0) != nil }
    return retained + allIDs.filter { remaining.remove($0) != nil }
  }

  static func suffixError(_ suffix: String) -> String? {
    guard !suffix.isEmpty else { return "请输入文件后缀。" }
    guard suffix.count <= 24 else { return "后缀最多可输入 24 个字符。" }
    let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789_-+")
    guard
      suffix.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({
        !$0.isEmpty && $0.unicodeScalars.allSatisfy(allowed.contains)
      })
    else { return "请使用英文字母、数字、短横线、下划线或加号，可用点分隔。" }
    if let type = BetterMenuShared.supportedFileTypes.first(where: { $0.pathExtension == suffix }) {
      return "已内置 .\(suffix)，请在常用文件中选择 \(type.title)。"
    }
    return nil
  }
}

struct SettingsBackup: Codable, Sendable {
  let settings: MenuSettings
  let displayMode: String
  let templates: [String: FileTemplate]
  static let maxBytes = 64 * 1024 * 1024

  static let packageLimit = maxBytes + 1024 * 1024

  private struct Package: Codable {
    let version: Int
    let content: Data
    let checksum: Data
  }

  func encoded() throws -> Data {
    let backup = try validate()
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    let content = try encoder.encode(backup)
    let data = try encoder.encode(
      Package(
        version: 1, content: content,
        checksum: Data(SHA256.hash(data: content))))
    guard data.count <= Self.packageLimit else { throw TemplateError("配置备份不能超过 65 MB。") }
    return data
  }

  static func decode(_ data: Data) throws -> SettingsBackup {
    let decoder = PropertyListDecoder()
    guard data.count <= packageLimit, let package = try? decoder.decode(Package.self, from: data),
      package.version == 1, Data(SHA256.hash(data: package.content)) == package.checksum,
      let result = try? decoder.decode(Self.self, from: package.content)
    else { throw TemplateError("备份格式不支持或内容已损坏，请选择有效的 BetterMenu 备份。") }
    return try result.validate()
  }

  /// 先校验原始数据，再返回供预览、恢复和导出使用的当前版本备份。
  @discardableResult
  func validate() throws -> SettingsBackup {
    let types = BetterMenuShared.supportedFileTypes
    let builtIn = Set(types.map(\.id))
    let suffixes = settings.customExtensions
    let actions = settings.actions
    let ids = Set(actions.map(\.id))
    // 已下架的内置类型可能处于未启用状态，因此不能只依据 enabledFileTypes 判断。
    func isBuiltInOrLegacyID(_ id: String) -> Bool {
      builtIn.contains(id)
        || (!id.hasPrefix(BetterMenuShared.customMenuIdPrefix)
          && MenuSettings.suffixError(id) == nil)
    }
    guard settings.templateIDs.isEmpty,
      BetterMenuDisplayMode(rawValue: displayMode) != nil,
      TerminalApp.knownTerminals.contains(where: { $0.id == settings.terminalType }),
      settings.enabledFileTypes.allSatisfy(isBuiltInOrLegacyID),
      Set(settings.enabledFileTypes).count == settings.enabledFileTypes.count,
      Set(suffixes).count == suffixes.count,
      suffixes.allSatisfy({ MenuSettings.suffixError($0) == nil }),
      ids.count == actions.count, requiredSharedActions.allSatisfy({ ids.contains($0.id) }),
      actions.allSatisfy({
        !$0.id.isEmpty && !$0.title.isEmpty && !$0.iconName.isEmpty && $0.id.utf8.count <= 255
          && $0.title.utf8.count <= 1024 && $0.iconName.utf8.count <= 255
          && $0.id.utf8.allSatisfy { $0.isASCIIIdentifier }
      })
    else { throw TemplateError("备份中的菜单、文件后缀或应用设置无效。") }
    let definitions = types + suffixes.map(FileDefinition.custom)
    let known = Dictionary(uniqueKeysWithValues: definitions.map { ($0.id, $0) })
    // 只有内置类型集合可随版本变化。自定义项必须与备份声明逐一对应。
    let order = Set(settings.menuOrder)
    guard order.count == settings.menuOrder.count,
      suffixes.allSatisfy({ order.contains(BetterMenuShared.customMenuId(for: $0)) }),
      order.allSatisfy({ known[$0] != nil || isBuiltInOrLegacyID($0) })
    else { throw TemplateError("备份中的文件类型顺序包含重复项、无效类型或缺少自定义后缀。") }
    var total = 0
    for (id, template) in templates {
      guard let type = known[id] else { throw TemplateError("模板未关联到有效的文件类型。") }
      try template.validate(for: type)
      total += template.storageBytes
      guard total <= Self.maxBytes else { throw TemplateError("模板总大小超过 64 MB。") }
    }
    var normalized = settings
    normalized.menuOrder = MenuSettings.normalizedMenuOrder(
      settings.menuOrder, customExtensions: suffixes)
    return SettingsBackup(settings: normalized, displayMode: displayMode, templates: templates)
  }
}

extension UInt8 {
  fileprivate var isASCIIIdentifier: Bool {
    (48...57).contains(self) || (65...90).contains(self) || (97...122).contains(self)
      || [45, 46, 95].contains(self)
  }
}

extension FileTemplate {
  // 二进制 plist 对非 ASCII 字符串采用 UTF-16，容量预算同时覆盖两种表示。
  var storageBytes: Int {
    if case .text(let value) = self, !value.utf8.allSatisfy({ $0 < 128 }) {
      return max(byteCount, value.utf16.count * 2)
    }
    return byteCount
  }
}

struct TemplateSummary: Sendable {
  let bytes: Int
  let contentBytes: Int
  let title: String
  let failed: Bool

  init(_ template: FileTemplate?) {
    bytes = template?.storageBytes ?? 0
    contentBytes = template?.byteCount ?? 0
    failed = template == nil
    switch template {
    case .text: title = "文本模板"
    case .file: title = "文件模板"
    case nil: title = "模板不可用"
    }
  }
}

/// 在主线程取值，在后台读取不可变的模板文件。
struct SettingsSnapshot: Sendable, Equatable {
  let settings: MenuSettings
  let mode: String
  let url: URL
  var store: TemplateStore { TemplateStore(settingsURL: url) }
  var partialRollbackURL: URL { url.appendingPathExtension("partial.bettermenu") }
  var rollbackURL: URL { url.appendingPathExtension("previous.bettermenu") }
  var types: [FileDefinition] {
    BetterMenuShared.supportedFileTypes + settings.customExtensions.map(FileDefinition.custom)
  }

  func summaries() -> [String: TemplateSummary] {
    let definitions = types
    var result: [String: TemplateSummary] = [:]
    for (id, reference) in settings.templateIDs {
      do {
        guard let type = definitions.first(where: { $0.id == id }) else {
          throw TemplateError("未知类型")
        }
        let value = try store.load(reference)
        try value.validate(for: type)
        result[id] = TemplateSummary(value)
      } catch { result[id] = TemplateSummary(nil) }
    }
    return result
  }

  func backup() throws -> SettingsBackup { try backup(allowingMissing: [:]) }

  private func backup(allowingMissing: [String: String]) throws -> SettingsBackup {
    let definitions = types
    var portable = settings
    portable.templateIDs = [:]
    var files: [String: FileTemplate] = [:]
    var bytes = 0
    for (id, reference) in settings.templateIDs {
      let type = definitions.first { $0.id == id }
      do {
        let template = try store.load(reference)
        if let type { try template.validate(for: type) }
        files[id] = template
        bytes += template.storageBytes
      } catch {
        // 只跳过用户已确认的损坏引用。恢复期间新增的读取故障仍须中止。
        if allowingMissing[id] == reference { continue }
        throw TemplateError("「\(type?.title ?? id)」模板不可用，请在文件模板中重新导入或恢复默认。")
      }
      guard bytes <= SettingsBackup.maxBytes else { throw TemplateError("模板总大小超过 64 MB。") }
    }
    return SettingsBackup(settings: portable, displayMode: mode, templates: files)
  }

  struct StagedRestore: Sendable {
    let settings: MenuSettings
    let localCopy: URL?
    let skipped: Set<String>
  }

  func stage(
    _ backup: SettingsBackup, preserveCurrent: Bool, allowingMissing: [String: String] = [:]
  ) throws -> StagedRestore {
    var next = try backup.validate().settings
    let temporary = rollbackURL.appendingPathExtension(UUID().uuidString)
    do {
      for (id, value) in backup.templates { next.templateIDs[id] = try store.save(value) }
      var skipped = Set<String>()
      if preserveCurrent {
        let current = try self.backup(allowingMissing: allowingMissing)
        skipped = Set(settings.templateIDs.keys).subtracting(current.templates.keys)
        let data = try current.encoded()
        guard
          FileManager.default.createFile(
            atPath: temporary.path, contents: data,
            attributes: [.posixPermissions: 0o600])
        else {
          throw TemplateError("无法创建导入前的本地副本，已取消导入。")
        }
      }
      return StagedRestore(
        settings: next, localCopy: preserveCurrent ? temporary : nil, skipped: skipped)
    } catch {
      try? FileManager.default.removeItem(at: temporary)
      for reference in next.templateIDs.values { store.remove(reference) }
      throw error
    }
  }
}

extension SettingsSnapshot {
  func stageTemplate(_ template: FileTemplate?, for id: String) throws -> String? {
    guard let type = types.first(where: { $0.id == id }) else {
      throw TemplateError("该文件类型已移除。")
    }
    try template?.validate(for: type)
    if let template {
      var bytes = template.storageBytes
      for (key, reference) in settings.templateIDs where key != id {
        bytes += (try? store.load(reference).storageBytes) ?? 0
        guard bytes <= SettingsBackup.maxBytes else {
          throw TemplateError("模板总量将超过 64 MB，请先减少其他模板的大小。")
        }
      }
    }
    return try template.map(store.save)
  }
}
