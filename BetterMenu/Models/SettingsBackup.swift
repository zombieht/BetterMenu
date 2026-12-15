import CryptoKit
import Foundation

/// 共享设置只包含模板引用，备份则额外携带模板原文，不包含本机路径。
struct MenuSettings: Codable, Equatable, Sendable {
  let enabledFileTypes: [String]
  let customExtensions: [String]
  let menuOrder: [String]
  let terminalType: String
  let actions: [FinderAction]
  var templateIDs: [String: String]

  func write(to url: URL) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .xml
    try encoder.encode(self).write(to: url, options: .atomic)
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

  private struct Package: Codable {
    let version: Int
    let content: Data
    let checksum: Data
  }

  func encoded() throws -> Data {
    try validate()
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    let content = try encoder.encode(self)
    let data = try encoder.encode(
      Package(
        version: 1, content: content,
        checksum: Data(SHA256.hash(data: content))))
    guard data.count <= Self.maxBytes else { throw TemplateError("配置备份不能超过 64 MB。") }
    return data
  }

  static func decode(_ data: Data) throws -> SettingsBackup {
    let decoder = PropertyListDecoder()
    guard data.count <= maxBytes, let package = try? decoder.decode(Package.self, from: data),
      package.version == 1, Data(SHA256.hash(data: package.content)) == package.checksum,
      let result = try? decoder.decode(Self.self, from: package.content)
    else { throw TemplateError("备份格式不支持或内容已损坏，请选择有效的 BetterMenu 备份。") }
    try result.validate()
    return result
  }

  func validate() throws {
    let types = BetterMenuShared.supportedFileTypes
    let builtIn = Set(types.map(\.id))
    let suffixes = settings.customExtensions
    let actions = settings.actions
    let ids = Set(actions.map(\.id))
    guard settings.templateIDs.isEmpty,
      BetterMenuDisplayMode(rawValue: displayMode) != nil,
      TerminalApp.knownTerminals.contains(where: { $0.id == settings.terminalType }),
      // 历史版本可能启用了现已移除的格式（如 json）。保留标记，
      // 菜单和模板仍只接受当前定义与明确添加的自定义后缀。
      settings.enabledFileTypes.allSatisfy({
        builtIn.contains($0)
          || (!$0.hasPrefix(BetterMenuShared.customMenuIdPrefix)
            && MenuSettings.suffixError($0) == nil)
      }),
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
    guard Set(settings.menuOrder) == Set(known.keys), settings.menuOrder.count == known.count else {
      throw TemplateError("备份中的文件类型顺序不完整或包含重复项。")
    }
    var total = 0
    for (id, template) in templates {
      guard let type = known[id] else { throw TemplateError("模板未关联到有效的文件类型。") }
      try template.validate(for: type)
      total += template.byteCount
      guard total <= Self.maxBytes else { throw TemplateError("模板总大小超过 64 MB。") }
    }
  }
}

extension UInt8 {
  fileprivate var isASCIIIdentifier: Bool {
    (48...57).contains(self) || (65...90).contains(self) || (97...122).contains(self)
      || [45, 46, 95].contains(self)
  }
}
