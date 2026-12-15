import Cocoa
import Foundation

/// 负责实际物理文件的创建、防文件名冲突算法计算以及 POSIX 执行权限设置。
enum FileCreator {
  /// 封装一次 Finder 新建文件动作，集中处理文件名冲突、模板内容和执行权限。
  struct FileCreationRequest {
    let directory: URL
    let definition: FileDefinition
    let bundle: Bundle
    let template: FileTemplate?
    private let fileManager = FileManager.default

    /// 执行物理文件的创建
    /// - Returns: 返回最终成功创建的文件路径 URL
    func create() throws -> URL {
      try template?.validate(for: definition)
      for attempt in 1...999 {
        let suffix = attempt == 1 ? "" : " \(attempt)"
        let stem = definition.baseName + suffix
        let destination = makeDestinationUrl(fileName: stem)
        // 预检查只用来跳过已存在的编号，最终以独占写入结果为准。
        if fileManager.fileExists(atPath: destination.path) { continue }
        let data = try template?.render(fileName: stem) ?? definition.contents(in: bundle)
        do {
          try data.write(to: destination, options: .withoutOverwriting)
        } catch CocoaError.fileWriteFileExists {
          continue
        }
        if definition.shouldBeExecutable {
          try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destination.path)
        }
        return destination
      }
      throw CocoaError(.fileWriteFileExists)
    }

    private func makeDestinationUrl(fileName: String) -> URL {
      var url = directory.appendingPathComponent(fileName)
      if let pathExtension = definition.pathExtension {
        url.appendPathExtension(pathExtension)
      }
      return url
    }
  }

  /// 创建物理文件的静态便利方法
  /// - Parameters:
  ///   - definition: 新建文件类型的具体定义描述
  ///   - directory: 新建文件要存放的所在目录 URL
  /// - Returns: 返回创建完成后的文件路径 URL
  static func createFile(
    from definition: FileDefinition,
    at directory: URL,
    bundle: Bundle, template: FileTemplate? = nil
  ) throws -> URL {
    let request = FileCreationRequest(
      directory: directory,
      definition: definition,
      bundle: bundle, template: template
    )
    return try request.create()
  }
}
