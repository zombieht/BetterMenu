import Foundation

struct TemplateError: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

extension FileDefinition {
  static func custom(_ suffix: String) -> FileDefinition {
    let name = "新建 \(suffix.uppercased()) 文件"
    return FileDefinition(
      id: BetterMenuShared.customMenuId(for: suffix), title: name,
      menuTitle: name, baseName: name, pathExtension: suffix, enabledByDefault: false)
  }
}

/// 原样文件不作字符串转换，避免破坏 Office 文档和其他二进制格式。
enum FileTemplate: Codable, Equatable, Sendable {
  case text(String)
  case file(Data)

  static let maxFileBytes = 16 * 1024 * 1024
  static let maxTextBytes = 1024 * 1024
  static let variables = ["{{文件名}}", "{{日期}}", "{{时间}}"]

  var byteCount: Int {
    switch self {
    case .text(let text): return text.utf8.count
    case .file(let data): return data.count
    }
  }

  func validate(for type: FileDefinition) throws {
    switch self {
    case .text(let text):
      guard type.bundledTemplateExtension == nil, !text.utf8.contains(0),
        byteCount <= Self.maxTextBytes
      else {
        throw TemplateError("文本模板须为不超过 1 MB 的 UTF-8 文本，Office 类型请导入同格式文档。")
      }
    case .file(let data):
      guard data.count <= Self.maxFileBytes else { throw TemplateError("单个模板不能超过 16 MB。") }
      if let ext = type.bundledTemplateExtension {
        let entry = [
          "docx": "word/document.xml", "xlsx": "xl/workbook.xml", "pptx": "ppt/presentation.xml",
        ][ext]
        guard data.starts(with: [0x50, 0x4b, 3, 4]), let entry,
          data.range(of: Data(entry.utf8)) != nil
        else {
          throw TemplateError("请选择有效的 .\(ext) 文档。")
        }
      }
    }
  }

  func render(fileName: String, date: Date = Date()) -> Data {
    switch self {
    case .file(let data): return data
    case .text(let text):
      let formatter = DateFormatter()
      formatter.locale = Locale(identifier: "en_US_POSIX")
      formatter.dateFormat = "yyyy-MM-dd"
      let day = formatter.string(from: date)
      formatter.dateFormat = "HH:mm:ss"
      return Data(
        text.replacingOccurrences(of: "{{日期}}", with: day)
          .replacingOccurrences(of: "{{时间}}", with: formatter.string(from: date))
          .replacingOccurrences(of: "{{文件名}}", with: fileName).utf8)
    }
  }

  static func imported(from url: URL, for type: FileDefinition) throws -> FileTemplate {
    if let ext = type.pathExtension,
      !url.lastPathComponent.lowercased().hasSuffix("." + ext.lowercased())
    {
      throw TemplateError("请选择 .\(ext) 文件。")
    }
    let data = try readRegularFile(url, limit: maxFileBytes)
    let value: FileTemplate
    if type.bundledTemplateExtension == nil, data.count <= maxTextBytes,
      !data.contains(0), let content = String(data: data, encoding: .utf8)
    {
      value = .text(content)
    } else {
      value = .file(data)
    }
    try value.validate(for: type)
    return value
  }

  static func readRegularFile(_ url: URL, limit: Int) throws -> Data {
    let values = try url.resourceValues(forKeys: [
      .isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey,
    ])
    guard values.isRegularFile == true, values.isSymbolicLink != true,
      let size = values.fileSize, size <= limit
    else {
      throw TemplateError("请选择不超过 \(limit / 1024 / 1024) MB 的普通文件。")
    }
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    let data = try file.read(upToCount: limit + 1) ?? Data()
    guard data.count == size else { throw TemplateError("读取时文件已变化，请重试。") }
    return data
  }
}

/// 配置只保存随机标识。先写入新模板，再原子替换配置，避免访达读到半份内容。
struct TemplateStore {
  let settingsURL: URL
  private var directory: URL {
    settingsURL.deletingLastPathComponent().appendingPathComponent("Templates", isDirectory: true)
  }

  private func url(_ id: String) throws -> URL {
    guard let uuid = UUID(uuidString: id), uuid.uuidString == id else {
      throw TemplateError("模板标识无效，请重新选择模板。")
    }
    return directory.appendingPathComponent(id + ".plist")
  }

  func save(_ template: FileTemplate) throws -> String {
    let id = UUID().uuidString
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    try encoder.encode(template).write(to: url(id), options: .withoutOverwriting)
    return id
  }

  func load(_ id: String) throws -> FileTemplate {
    let data = try FileTemplate.readRegularFile(url(id), limit: FileTemplate.maxFileBytes + 4096)
    return try PropertyListDecoder().decode(FileTemplate.self, from: data)
  }

  func remove(_ id: String) {
    try? FileManager.default.removeItem(at: url(id))
  }
}
