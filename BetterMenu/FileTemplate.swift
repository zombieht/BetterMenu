import Foundation
import zlib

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
        guard let entry, OfficePackage(data: data).containsDocument(entry)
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

/// 仅读取 OOXML 的内容类型表和主文档。限制解压大小，不将归档路径写入磁盘。
private struct OfficePackage {
  let data: Data

  private func number(_ offset: Int, bytes: Int = 2) -> Int {
    guard offset >= 0, offset + bytes <= data.count else { return -1 }
    return (0..<bytes).reduce(0) { $0 | Int(data[data.startIndex + offset + $1]) << (8 * $1) }
  }

  func containsDocument(_ name: String) -> Bool {
    guard data.count >= 22, number(0, bytes: 4) == 0x0403_4b50,
      let end = stride(from: data.count - 22, through: max(0, data.count - 65557), by: -1)
        .first(where: {
          number($0, bytes: 4) == 0x0605_4b50 && $0 + 22 + number($0 + 20) == data.count
        })
    else { return false }
    var offset = number(end + 16, bytes: 4)
    guard offset + number(end + 12, bytes: 4) == end else { return false }
    var required = Set(["[Content_Types].xml", name])
    for _ in 0..<number(end + 10) {
      guard offset + 46 <= end, number(offset, bytes: 4) == 0x0201_4b50 else { return false }
      let start = offset + 46
      let finish = start + number(offset + 28)
      let next = finish + number(offset + 30) + number(offset + 32)
      guard next <= end else { return false }
      let path = String(decoding: data.dropFirst(start).prefix(finish - start), as: UTF8.self)
      if required.remove(path) != nil {
        guard checkXML(at: offset, path: path, directory: number(end + 16, bytes: 4)) else {
          return false
        }
      }
      offset = next
    }
    return offset == end && required.isEmpty
  }

  private func checkXML(at index: Int, path: String, directory: Int) -> Bool {
    let local = number(index + 42, bytes: 4)
    let size = number(index + 24, bytes: 4)
    let method = number(index + 10)
    guard local + 30 <= directory, number(local, bytes: 4) == 0x0403_4b50,
      number(local + 8) == method, number(local + 6) & 1 == 0,
      size > 0, size <= 32 * 1024 * 1024
    else { return false }
    let length = number(local + 26)
    let start = local + 30 + length + number(local + 28)
    let compressed = number(index + 20, bytes: 4)
    guard start + compressed <= directory,
      data.dropFirst(local + 30).prefix(length).elementsEqual(path.utf8)
    else { return false }
    var xml = Data()
    switch method {
    case 0 where compressed == size:
      xml = Data(data.dropFirst(start).prefix(size))
    case 8:
      var stream = z_stream()
      guard
        inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
      else { return false }
      defer { inflateEnd(&stream) }
      xml = Data(count: size)
      let status = data.withUnsafeBytes { input in
        xml.withUnsafeMutableBytes { output in
          stream.next_in = UnsafeMutablePointer(
            mutating: input.bindMemory(to: UInt8.self).baseAddress?.advanced(by: start))
          stream.avail_in = uInt(compressed)
          stream.next_out = output.bindMemory(to: UInt8.self).baseAddress
          stream.avail_out = uInt(size)
          return inflate(&stream, Z_FINISH)
        }
      }
      guard status == Z_STREAM_END, stream.total_out == size, stream.total_in == compressed else {
        return false
      }
    default: return false
    }
    let checksum = xml.withUnsafeBytes {
      crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, uInt(size))
    }
    guard checksum == number(index + 16, bytes: 4) else { return false }
    let parser = XMLParser(data: xml)
    parser.shouldProcessNamespaces = true
    parser.shouldResolveExternalEntities = false
    let root = DocumentRoot()
    parser.delegate = root
    let expected = [
      "[Content_Types].xml": "Types", "word/document.xml": "document",
      "xl/workbook.xml": "workbook", "ppt/presentation.xml": "presentation",
    ]
    return parser.parse() && root.name == expected[path]
  }

  private final class DocumentRoot: NSObject, XMLParserDelegate {
    var name: String?
    func parser(
      _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
      qualifiedName qName: String?, attributes attributeDict: [String: String]
    ) {
      if name == nil { name = elementName }
    }
  }
}
