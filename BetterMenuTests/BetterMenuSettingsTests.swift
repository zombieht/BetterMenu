import CryptoKit
import Foundation
import XCTest

final class BetterMenuSettingsTests: XCTestCase {
  private let directory = FileManager.default.temporaryDirectory
    .appendingPathComponent("BetterMenuSettingsTests-\(UUID().uuidString)", isDirectory: true)

  func testReorderTracksScrolledRowsAndStopsAtEnds() {
    func position(top: CGFloat, pointer: CGFloat) -> ReorderPosition {
      ReorderPosition(
        count: 24, rowHeight: 32, y: top + pointer,
        visible: CGRect(x: 0, y: top, width: 250, height: 320))
    }
    XCTAssertEqual(position(top: 0, pointer: 312).destination, 9)
    XCTAssertEqual(position(top: 0, pointer: 312).scrollIndex, 10)
    XCTAssertEqual(position(top: 32, pointer: 312).destination, 10)
    XCTAssertEqual(position(top: 32, pointer: 312).scrollIndex, 11)
    XCTAssertEqual(position(top: 64, pointer: 10).scrollIndex, 1)
    XCTAssertNil(position(top: 64, pointer: 160).scrollIndex)
    XCTAssertEqual(position(top: 64, pointer: -90).destination, 2)
    XCTAssertEqual(position(top: 64, pointer: 410).destination, 11)
    XCTAssertEqual(position(top: 0, pointer: -50).destination, 0)
    XCTAssertNil(position(top: 0, pointer: -50).scrollIndex)
    XCTAssertEqual(position(top: 448, pointer: 400).destination, 23)
    XCTAssertNil(position(top: 448, pointer: 400).scrollIndex)
  }

  func testInsertionLineMatchesDropDirectionForBothRowHeights() {
    for height: CGFloat in [32, 54] {
      func insertion(_ row: Int, from source: Int) -> Int? {
        ReorderPosition(
          count: 5, rowHeight: height, y: (CGFloat(row) + 0.5) * height,
          visible: .zero
        ).insertionIndex(from: source)
      }
      XCTAssertNil(insertion(2, from: 2))
      XCTAssertEqual(insertion(0, from: 2), 0)
      XCTAssertEqual(insertion(1, from: 2), 1)
      XCTAssertEqual(insertion(3, from: 2), 4)
      XCTAssertEqual(insertion(4, from: 2), 5)
    }
  }

  func testPartlyVisibleActionScrollsIntoViewFirst() {
    let visible = CGRect(x: 0, y: 70, width: 440, height: 300)
    let up = ReorderPosition(count: 20, rowHeight: 54, y: 74, visible: visible)
    let down = ReorderPosition(count: 20, rowHeight: 54, y: 366, visible: visible)
    XCTAssertEqual(up.scrollIndex, 1)
    XCTAssertEqual(down.scrollIndex, 6)
  }

  @MainActor
  private func makeModel() throws -> BetterMenuSettingsModel {
    let suite = "BetterMenuSettingsTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    let directory = self.directory
    addTeardownBlock {
      UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: directory)
    }
    return BetterMenuSettingsModel(
      defaults: defaults, settingsUrl: directory.appendingPathComponent("settings.plist"),
      launchAtLogin: false, prewarmIcons: { _, _, _ in })
  }

  @MainActor
  func testBackupPreservesRetiredTypeFlagsWithoutInventingMenuItems() throws {
    let model = try makeModel()
    let preview = model.menuPreviewItems
    model.enabledFileTypes.insert("json")
    let backup = try SettingsBackup.decode(model.backup().encoded())
    model.disableAllFileTypes()
    try model.restore(backup)
    XCTAssertTrue(model.enabledFileTypes.contains("json"))
    XCTAssertEqual(model.menuPreviewItems, preview)
    XCTAssertTrue(model.settingsMatchDisk())
  }

  // 绕过当前版本的导出迁移，模拟旧版实际写入的 v1 包。
  private func versionOnePackage(_ backup: SettingsBackup) throws -> Data {
    let content = try PropertyListEncoder().encode(backup)
    return try PropertyListSerialization.data(
      fromPropertyList: [
        "version": 1, "content": content, "checksum": Data(SHA256.hash(data: content)),
      ], format: .binary, options: 0)
  }

  @MainActor
  func testLegacyMenuOrderMigratesBeforePreviewAndRestore() throws {
    let model = try makeModel()
    model.enabledFileTypes = ["md", "json"]
    XCTAssertTrue(model.addCustomExtension("js"))
    try model.setTemplate(.text("hello"), for: "custom.js")
    let source = try model.backup()
    var settings = source.settings
    settings.menuOrder = ["json", "custom.js", "txt", "xml", "md"]
    let legacy = SettingsBackup(
      settings: settings, displayMode: source.displayMode, templates: source.templates)
    let retained = ["custom.js", "txt", "md"]
    let expected = retained + betterMenuFileTypes.map(\.id).filter { !retained.contains($0) }
    let decoded = try SettingsBackup.decode(versionOnePackage(legacy))
    XCTAssertEqual(decoded.settings.menuOrder, expected)
    XCTAssertEqual(decoded.settings.enabledFileTypes, settings.enabledFileTypes)
    XCTAssertEqual(decoded.settings.enabledBuiltInCount, 1)
    XCTAssertEqual(try SettingsBackup.decode(decoded.encoded()).settings, decoded.settings)

    // 直接恢复也必须走迁移，不能依赖调用方预先解码。
    try model.restore(legacy)
    XCTAssertEqual(model.snapshot.settings.menuOrder, expected)
    XCTAssertEqual(model.menuPreviewItems.map(\.id), ["custom.js", "md"])
    XCTAssertEqual(try model.template(for: "custom.js"), .text("hello"))
    XCTAssertTrue(model.settingsMatchDisk())
    let rollback = try SettingsBackup.decode(Data(contentsOf: model.snapshot.rollbackURL))
    XCTAssertEqual(rollback.settings.menuOrder, source.settings.menuOrder)
  }

  @MainActor
  func testBackgroundRestoreAppendsNewBuiltInsWithoutEnablingThem() async throws {
    let model = try makeModel()
    model.enabledFileTypes = ["md"]
    let source = try model.backup()
    var settings = source.settings
    settings.menuOrder = ["md"]
    let old = SettingsBackup(
      settings: settings, displayMode: source.displayMode, templates: [:])
    let decoded = try SettingsBackup.decode(versionOnePackage(old))
    model.enableAllFileTypes()
    try await model.restoreInBackground(decoded)
    XCTAssertEqual(model.snapshot.settings.menuOrder, decoded.settings.menuOrder)
    XCTAssertEqual(model.enabledFileTypes, ["md"])
    XCTAssertEqual(model.menuPreviewItems.map(\.id), ["md"])
    XCTAssertTrue(model.settingsMatchDisk())
    XCTAssertEqual(try SettingsBackup.decode(model.backup().encoded()).settings, decoded.settings)
  }

  @MainActor
  func testMenuMigrationRejectsCorruptOrdersAndOrphanedTemplates() throws {
    let model = try makeModel()
    XCTAssertTrue(model.addCustomExtension("js"))
    try model.setTemplate(.text("keep"), for: "md")
    let original = model.snapshot
    let source = try model.backup()
    for order in [
      ["md", "md", "custom.js"], ["json", "json", "custom.js"], ["custom.js", "custom.js"],
      ["md"], ["custom.js", "custom.unknown"], ["custom.js", "../invalid"],
    ] {
      var settings = source.settings
      settings.menuOrder = order
      let invalid = SettingsBackup(
        settings: settings, displayMode: source.displayMode, templates: source.templates)
      let package = try versionOnePackage(invalid)
      XCTAssertThrowsError(try SettingsBackup.decode(package), "\(order)")
      XCTAssertThrowsError(try model.restore(invalid), "\(order)")
    }
    var settings = source.settings
    settings.menuOrder.append("json")
    let orphan = SettingsBackup(
      settings: settings, displayMode: source.displayMode, templates: ["json": .text("lost")])
    XCTAssertThrowsError(try model.restore(orphan))
    XCTAssertEqual(model.snapshot, original)
    XCTAssertFalse(FileManager.default.fileExists(atPath: original.rollbackURL.path))
    XCTAssertEqual(try model.template(for: "md"), .text("keep"))
    XCTAssertTrue(model.settingsMatchDisk())
  }

  @MainActor
  func testOfficeTemplatesRoundTripUsingBundledDocuments() throws {
    let model = try makeModel()
    let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("BetterMenuFinderSync/Resources/Templates")
    let types = betterMenuFileTypes.filter { $0.bundledTemplateExtension != nil }
    XCTAssertEqual(types.count, 3)
    for type in types {
      let url = resources.appendingPathComponent("blank.\(type.id)")
      try model.setTemplate(FileTemplate.imported(from: url, for: type), for: type.id)
    }
    let data = try model.backup().encoded()
    try model.restore(SettingsBackup.decode(data))
    for type in types {
      let source = resources.appendingPathComponent("blank.\(type.id)")
      let created = try FileCreator.createFile(
        from: type, at: directory, bundle: .main, template: model.template(for: type.id))
      XCTAssertEqual(try Data(contentsOf: created), try Data(contentsOf: source))
    }
  }

  @MainActor
  func testTextImportAndExpiredRemovalCleanUp() throws {
    let model = try makeModel()
    XCTAssertTrue(model.addCustomExtension("js"))
    let url = directory.appendingPathComponent("sample.js")
    try Data("// {{文件名}}".utf8).write(to: url)
    XCTAssertThrowsError(try FileTemplate.imported(from: url, for: .custom("css")))
    let template = try FileTemplate.imported(from: url, for: .custom("js"))
    XCTAssertEqual(template, .text("// {{文件名}}"))
    try model.setTemplate(template, for: "custom.js")
    try FileManager.default.removeItem(at: url)
    XCTAssertEqual(try model.template(for: "custom.js"), template)
    model.removeCustomExtension("js")
    model.flushPendingSettings()
    model.finishRemoval(id: try XCTUnwrap(model.removal).id, undo: false)
    XCTAssertTrue(
      try FileManager.default.contentsOfDirectory(
        atPath: directory.appendingPathComponent("Templates").path
      ).isEmpty)
  }

  @MainActor
  func testTemplateRendersResolvedFileNameAndKeepsCompoundSuffix() throws {
    let model = try makeModel()
    XCTAssertTrue(model.addCustomExtension("notes.md"))
    let type = FileDefinition.custom("notes.md")
    let template = FileTemplate.text("# {{文件名}}\n{{日期}} {{时间}} {{未知}}")
    try model.setTemplate(template, for: type.id)
    let settingsURL = directory.appendingPathComponent("settings.plist")
    let ref = try XCTUnwrap(readSharedSettings(from: settingsURL).templateIDs[type.id])
    let stored = try TemplateStore(settingsURL: settingsURL).load(ref)
    XCTAssertEqual(stored, template)
    for number in ["", " 2"] {
      let url = try FileCreator.createFile(
        from: type, at: directory, bundle: .main, template: stored)
      XCTAssertEqual(url.lastPathComponent, type.baseName + number + ".notes.md")
      let text = try String(contentsOf: url, encoding: .utf8)
      XCTAssertTrue(text.hasPrefix("# " + type.baseName + number + "\n"))
      XCTAssertNotNil(
        text.range(
          of: #"\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} \{\{未知\}\}"#, options: .regularExpression))
    }
  }

  @MainActor
  func testRenameRemoveUndoAndResetTemplate() throws {
    let model = try makeModel()
    XCTAssertTrue(model.addCustomExtension("js"))
    let template = FileTemplate.text("hello")
    try model.setTemplate(template, for: "custom.js")
    XCTAssertTrue(model.renameExtension("js", to: "ts"))
    XCTAssertNil(try model.template(for: "custom.js"))
    model.removeCustomExtension("ts")
    model.flushPendingSettings()
    XCTAssertNil(try model.template(for: "custom.ts"))
    model.finishRemoval(id: try XCTUnwrap(model.removal).id, undo: true)
    XCTAssertEqual(try model.template(for: "custom.ts"), template)
    model.flushPendingSettings()
    let reopened = try makeModel()
    XCTAssertEqual(try reopened.template(for: "custom.ts"), template)
    try reopened.setTemplate(nil, for: "custom.ts")
    XCTAssertTrue(try makeModel().templateIDs.isEmpty)
    XCTAssertTrue(
      try FileManager.default.contentsOfDirectory(
        atPath: directory.appendingPathComponent("Templates").path
      ).isEmpty)
  }

  @MainActor
  func testPortableBackupRestoresMenuAndBinaryDataWithoutSourceFiles() throws {
    let source = try makeModel()
    source.disableAllFileTypes()
    XCTAssertTrue(source.addExtensions(["bin", "js"]))
    source.moveMenuPreviewItem(from: [1], to: 0)
    source.moveAction(from: [2], to: 0)
    source.actions[0].isEnabled = false
    source.terminalType = "com.googlecode.iterm2"
    source.requestDisplayModeChange(.dockOnly)
    let bytes = Data([0, 255, 42]) + Data("{{日期}}".utf8)
    try source.setTemplate(.file(bytes), for: "custom.bin")
    try source.setTemplate(.text("# {{文件名}}"), for: "md")
    let data = try source.backup().encoded()
    try FileManager.default.removeItem(at: directory)
    let restored = try makeModel()
    try restored.restore(SettingsBackup.decode(data))
    XCTAssertTrue(restored.settingsMatchDisk())
    XCTAssertEqual(restored.displayMode, .dockOnly)
    XCTAssertEqual(restored.terminalType, source.terminalType)
    XCTAssertEqual(restored.actions, source.actions)
    XCTAssertEqual(restored.menuPreviewItems, source.menuPreviewItems)
    XCTAssertEqual(try restored.template(for: "md"), .text("# {{文件名}}"))
    let file = try FileCreator.createFile(
      from: .custom("bin"), at: directory, bundle: .main,
      template: restored.template(for: "custom.bin"))
    XCTAssertEqual(try Data(contentsOf: file), bytes)
  }

  @MainActor
  func testDamagedBackupAndInvalidTypesLeaveSettingsIntact() throws {
    let model = try makeModel()
    try model.setTemplate(.text("original"), for: "md")
    let backup = try model.backup()
    var bytes = try backup.encoded()
    bytes[bytes.count / 2] ^= 1
    XCTAssertThrowsError(try SettingsBackup.decode(bytes))
    XCTAssertThrowsError(
      try model.restore(
        SettingsBackup(
          settings: backup.settings,
          displayMode: backup.displayMode, templates: ["custom.unknown": .text("invalid")])))
    XCTAssertThrowsError(try model.setTemplate(.text("invalid"), for: "docx"))
    XCTAssertThrowsError(try model.setTemplate(.file(Data("invalid".utf8)), for: "xlsx"))
    XCTAssertThrowsError(try TemplateStore(settingsURL: directory).load("../settings"))
    XCTAssertEqual(try model.template(for: "md"), .text("original"))
    XCTAssertTrue(model.settingsMatchDisk())
  }

  @MainActor
  func testRestoreFailureDiscardsOnlyStagedTemplates() throws {
    let model = try makeModel()
    try model.setTemplate(.text("import"), for: "md")
    let backup = try model.backup()
    try model.setTemplate(.text("keep"), for: "md")
    let previous = try backup.encoded()
    try previous.write(to: model.snapshot.rollbackURL)
    let original = model.templateIDs
    let url = directory.appendingPathComponent("settings.plist")
    try FileManager.default.removeItem(at: url)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    XCTAssertThrowsError(try model.restore(backup))
    XCTAssertEqual(model.templateIDs, original)
    XCTAssertEqual(try Data(contentsOf: model.snapshot.rollbackURL), previous)
    XCTAssertEqual(try model.template(for: "md"), .text("keep"))
    XCTAssertEqual(
      try FileManager.default.contentsOfDirectory(
        atPath: directory.appendingPathComponent("Templates").path
      ).count, 1)
  }

  @MainActor
  func testFailedWriteCanRetryWithLatestSettings() throws {
    let model = try makeModel()
    let url = directory.appendingPathComponent("settings.plist")
    try FileManager.default.removeItem(at: url)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    XCTAssertTrue(model.addCustomExtension("js"))
    model.flushPendingSettings()
    XCTAssertNotNil(model.saveError)
    XCTAssertFalse(model.settingsMatchDisk())
    try FileManager.default.removeItem(at: url)
    XCTAssertTrue(model.addCustomExtension("yml"))
    model.retrySave()
    XCTAssertNil(model.saveError)
    XCTAssertFalse(model.hasPendingChanges)
    XCTAssertTrue(model.settingsMatchDisk())
    XCTAssertEqual(try makeModel().customExtensions, ["js", "yml"])
  }

  @MainActor
  func testBatchValidationAndRenamePreserveOrder() throws {
    let model = try makeModel()
    model.disableAllFileTypes()
    XCTAssertFalse(model.addExtensions(model.parseExtensions("css, .CSS")))
    XCTAssertFalse(model.addExtensions(model.parseExtensions("css、js; .txt")))
    XCTAssertTrue(model.customExtensions.isEmpty)
    XCTAssertTrue(model.addExtensions(model.parseExtensions(".CSS，JS、tar.gz\nyml")))
    model.moveMenuPreviewItem(from: IndexSet(integer: 1), to: 0)
    XCTAssertFalse(model.renameExtension("js", to: "CSS"))
    XCTAssertTrue(model.renameExtension("js", to: ".TS"))
    XCTAssertEqual(
      model.menuPreviewItems.map(\.id),
      ["ts", "css", "tar.gz", "yml"].map(BetterMenuShared.customMenuId(for:)))
    model.restoreMenuOrder()
    XCTAssertEqual(
      model.menuPreviewItems.map(\.id),
      ["css", "ts", "tar.gz", "yml"].map(BetterMenuShared.customMenuId(for:)))
    model.flushPendingSettings()
    XCTAssertTrue(model.settingsMatchDisk())
  }

  @MainActor
  func testFlushPersistsLatestChangesBeforeDebounce() throws {
    let model = try makeModel()
    XCTAssertTrue(model.addCustomExtension(".TAR.GZ"))
    model.setFileType("py", enabled: true)
    model.actions[0].isEnabled = false
    model.moveMenuPreviewItem(from: IndexSet(integer: 1), to: 0)
    model.flushPendingSettings()

    // 用独立的偏好域重新加载，只能从共享文件读回这些修改。
    let reopened = try makeModel()
    XCTAssertEqual(reopened.customExtensions, ["tar.gz"])
    XCTAssertEqual(reopened.menuPreviewItems, model.menuPreviewItems)
    XCTAssertEqual(reopened.actions, model.actions)
  }

  @MainActor
  func testUndoUsesVisibleNeighborAfterSortingWithHiddenTypes() throws {
    let model = try makeModel()
    model.disableAllFileTypes()
    for suffix in ["js", "css", "tar.gz", "yaml"] {
      XCTAssertTrue(model.addCustomExtension(suffix))
    }
    model.setFileType("txt", enabled: true)
    model.moveMenuPreviewItem(from: IndexSet(integer: 1), to: 0)
    model.setFileType("txt", enabled: false)
    model.removeCustomExtension("css")
    let removal = try XCTUnwrap(model.removal)
    model.moveMenuPreviewItem(from: IndexSet(integer: 2), to: 1)
    model.finishRemoval(id: removal.id, undo: true)
    XCTAssertEqual(
      model.menuPreviewItems.map(\.id),
      ["js", "css", "yaml", "tar.gz"].map(BetterMenuShared.customMenuId(for:)))
    XCTAssertNil(model.removal)
  }

  @MainActor
  func testUndoRestoresFirstActionBeforeOriginalSuccessor() throws {
    let model = try makeModel()
    let removedIndex = try XCTUnwrap(model.actions.firstIndex { $0.id == "vscode" })
    model.actions[removedIndex].isEnabled = false
    model.moveAction(from: IndexSet(integer: removedIndex), to: 0)
    let original = model.actions
    model.removeEditorAction(id: original[0].id)
    let removal = try XCTUnwrap(model.removal)
    model.moveAction(from: IndexSet(integer: 1), to: 0)
    model.finishRemoval(id: removal.id, undo: true)
    XCTAssertEqual(model.actions, [original[2], original[0], original[1], original[3]])
  }

  @MainActor
  func testReaddingSameSuffixInvalidatesOnlyMatchingUndo() throws {
    let model = try makeModel()
    XCTAssertTrue(model.addCustomExtension("js"))
    model.removeCustomExtension("js")
    let id = try XCTUnwrap(model.removal?.id)
    XCTAssertTrue(model.addCustomExtension("css"))
    XCTAssertEqual(model.removal?.id, id)
    XCTAssertTrue(model.addCustomExtension(" .JS "))
    XCTAssertNil(model.removal)
    model.finishRemoval(id: id, undo: true)
    XCTAssertEqual(model.customExtensions, ["css", "js"])
  }

  @MainActor
  func testImportFromDiskClearsUndoForSameRecommendedEditor() throws {
    let model = try makeModel()
    let app = directory.appendingPathComponent("Example.app")
    let contents = app.appendingPathComponent("Contents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    let info = try PropertyListSerialization.data(
      fromPropertyList: ["CFBundleIdentifier": "com.microsoft.VSCode"],
      format: .xml, options: 0)
    try info.write(to: contents.appendingPathComponent("Info.plist"))

    model.removeEditorAction(id: "vscode")
    XCTAssertNotNil(model.removal)
    XCTAssertTrue(model.addCustomApplicationAction(fromUrl: app))
    XCTAssertNil(model.removal)
    XCTAssertEqual(model.actions.last?.id, "com.microsoft.VSCode")
  }

  @MainActor
  func testReaddingEditorAndStaleTimeout() throws {
    let model = try makeModel()
    let editor = try XCTUnwrap(BetterMenuShared.supportedEditors.first { $0.id == "vscode" })
    model.removeEditorAction(id: editor.id)
    let oldId = try XCTUnwrap(model.removal?.id)
    model.addEditorAction(editor)
    XCTAssertNil(model.removal)
    model.removeEditorAction(id: editor.id)
    let currentId = try XCTUnwrap(model.removal?.id)
    model.finishRemoval(id: oldId, undo: false)
    XCTAssertEqual(model.removal?.id, currentId)
    model.finishRemoval(id: currentId, undo: false)
    XCTAssertNil(model.removal)
    XCTAssertFalse(model.actions.contains { $0.id == editor.id })
  }
}

extension BetterMenuSettingsTests {
  @MainActor
  func testDamagedSettingsPreserveTemplatesAndOriginal() throws {
    let model = try makeModel()
    try model.setTemplate(.text("keep"), for: "md")
    let url = model.snapshot.url
    try Data("broken".utf8).write(to: url)
    let recovered = try makeModel()
    XCTAssertNotNil(recovered.recoveryNotice)
    XCTAssertFalse(recovered.writesBlocked)
    XCTAssertEqual(try recovered.template(for: "md"), .text("keep"))
    XCTAssertTrue(recovered.settingsMatchDisk())
    let paths = try FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil)
    let damaged = try XCTUnwrap(paths.first { $0.lastPathComponent.contains(".damaged-") })
    XCTAssertEqual(try Data(contentsOf: damaged), Data("broken".utf8))
    try FileManager.default.removeItem(at: url)
    XCTAssertEqual(try makeModel().template(for: "md"), .text("keep"))
  }

  @MainActor
  func testRuntimeCorruptionPreservesOriginalBeforeSaving() throws {
    let model = try makeModel()
    let url = model.snapshot.url
    try Data("unreadable".utf8).write(to: url)
    try model.setTemplate(.text("current"), for: "md")
    XCTAssertTrue(model.settingsMatchDisk())
    XCTAssertNotNil(model.recoveryNotice)
    let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
    let name = try XCTUnwrap(names.first { $0.contains(".damaged-") })
    XCTAssertEqual(
      try Data(contentsOf: directory.appendingPathComponent(name)), Data("unreadable".utf8))
  }

  @MainActor
  func testUnreadableConfigurationRequiresExplicitRestore() throws {
    let model = try makeModel()
    let url = model.snapshot.url
    let valid = try model.backup()
    let malformed = try PropertyListSerialization.data(
      fromPropertyList: ["templateIDs": ["md": 15]], format: .binary, options: 0)
    try malformed.write(to: url)
    try FileManager.default.removeItem(at: url.appendingPathExtension("lastgood"))
    let locked = try makeModel()
    XCTAssertTrue(locked.writesBlocked)
    locked.disableAllFileTypes()
    locked.flushPendingSettings()
    XCTAssertThrowsError(try locked.setTemplate(.text("new"), for: "md"))
    XCTAssertEqual(try Data(contentsOf: url), malformed)
    try locked.restore(valid)
    XCTAssertFalse(locked.writesBlocked)
    XCTAssertTrue(locked.settingsMatchDisk())
  }

  @MainActor
  func testMissingTemplateIsReportedAndRepairable() throws {
    let model = try makeModel()
    try model.setTemplate(.text("keep"), for: "md")
    model.snapshot.store.remove(try XCTUnwrap(model.templateIDs["md"]))
    XCTAssertFalse(model.settingsMatchDisk())
    XCTAssertEqual(model.snapshot.summaries()["md"]?.failed, true)
    XCTAssertThrowsError(try model.backup()) { error in
      XCTAssertTrue(error.localizedDescription.contains("Markdown"))
    }
    try model.setTemplate(nil, for: "md")
    XCTAssertTrue(model.settingsMatchDisk())
  }

  @MainActor
  func testUndoImportFromLocalCopy() async throws {
    let model = try makeModel()
    try await model.saveTemplateInBackground(.text("before"), for: "md")
    let before = try model.backup()
    try await model.saveTemplateInBackground(.text("after"), for: "md")
    try await model.restoreInBackground(before)
    let url = model.snapshot.rollbackURL
    let saved = try SettingsBackup.decode(Data(contentsOf: url))
    XCTAssertEqual(saved.templates["md"], .text("after"))
    try await model.restoreInBackground(saved)
    XCTAssertEqual(try model.template(for: "md"), .text("after"))
    XCTAssertEqual(
      try SettingsBackup.decode(Data(contentsOf: url)).templates["md"], .text("before"))
  }

  @MainActor
  func testFourFullSizeTemplatesFitAndFifthIsRejected() throws {
    let model = try makeModel()
    let types = model.templateTypes.filter { $0.bundledTemplateExtension == nil }
    for (index, type) in types.prefix(4).enumerated() {
      try model.setTemplate(
        .file(Data(repeating: UInt8(index), count: FileTemplate.maxFileBytes)), for: type.id)
    }
    let data = try model.backup().encoded()
    XCTAssertLessThanOrEqual(data.count, SettingsBackup.packageLimit)
    XCTAssertEqual(try SettingsBackup.decode(data).templates.count, 4)
    XCTAssertThrowsError(try model.setTemplate(.text("extra"), for: types[4].id))
    XCTAssertEqual(model.templateIDs.count, 4)
  }

  func testMalformedOfficeArchiveAndLargeUTF8() throws {
    let word = try XCTUnwrap(BetterMenuShared.supportedFileTypes.first { $0.id == "docx" })
    let fake = Data([80, 75, 3, 4]) + Data("word/document.xml".utf8)
    XCTAssertThrowsError(try FileTemplate.file(fake).validate(for: word))
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("BetterMenuFinderSync/Resources/Templates")
    let files = try FileManager.default.contentsOfDirectory(
      at: url, includingPropertiesForKeys: nil)
    let original = try Data(contentsOf: XCTUnwrap(files.first { $0.pathExtension == "docx" }))
    XCTAssertThrowsError(try FileTemplate.file(original.dropLast()).validate(for: word))
    let text = Data("{{日期}}".utf8) + Data(repeating: 65, count: FileTemplate.maxTextBytes)
    let input = directory.appendingPathComponent("large.log")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try text.write(to: input)
    XCTAssertEqual(try FileTemplate.imported(from: input, for: .custom("log")), .file(text))
  }
}

extension BetterMenuSettingsTests {
  @MainActor
  func testFinderFallbackAndColdStartOnCorruptSettings() throws {
    let url = directory.appendingPathComponent("settings.plist")
    let type = try XCTUnwrap(betterMenuFileTypes.first { $0.id == "md" })
    let monitor = SettingsMonitor(settingsURL: url)
    XCTAssertNil(try monitor.template(for: type))
    let model = try makeModel()
    try model.setTemplate(.text("saved"), for: type.id)
    try Data("bad".utf8).write(to: url)
    XCTAssertEqual(try monitor.template(for: type), .text("saved"))
    try Data("bad".utf8).write(to: url.appendingPathExtension("lastgood"))
    XCTAssertEqual(try monitor.template(for: type), .text("saved"))
    let cold = SettingsMonitor(settingsURL: url)
    XCTAssertThrowsError(try cold.template(for: type))
    try model.setTemplate(.text("recovered"), for: type.id)
    XCTAssertEqual(try cold.template(for: type), .text("recovered"))
  }

  @MainActor
  func testFinderRefreshAfterReplacementDuringReattachment() throws {
    let model = try makeModel()
    try model.setTemplate(.text("first"), for: "md")
    let url = model.snapshot.url
    let monitor = SettingsMonitor(settingsURL: url)
    let old = monitor.getCurrentSnapshot().templateIDs
    let event = DispatchSemaphore(value: 0)
    monitor.onSettingsChanged = { [weak monitor] in
      _ = monitor?.getCurrentSnapshot()
      event.signal()
    }
    let moved = directory.appendingPathExtension("old")
    defer { try? FileManager.default.removeItem(at: moved) }
    try FileManager.default.moveItem(at: directory, to: moved)
    XCTAssertEqual(event.wait(timeout: .now() + 2), .success)
    XCTAssertEqual(monitor.getCurrentSnapshot().templateIDs, old)
    try model.setTemplate(.text("second"), for: "md")
    XCTAssertEqual(event.wait(timeout: .now() + 3), .success)
    XCTAssertEqual(monitor.getCurrentSnapshot().templateIDs, model.templateIDs)
  }

  @MainActor
  func testPartialRecoveryRequiresConfirmationAndKeepsFullCopy() async throws {
    let model = try makeModel()
    try model.setTemplate(.text("broken"), for: "md")
    try model.setTemplate(.text("available"), for: "txt")
    let backup = try model.backup()
    let full = try backup.encoded()
    try full.write(to: model.snapshot.rollbackURL)
    let missing = try XCTUnwrap(model.templateIDs["md"])
    model.snapshot.store.remove(missing)
    XCTAssertThrowsError(try model.backup())
    XCTAssertThrowsError(try model.restore(backup))
    let partial = try await model.restoreInBackground(backup, allowingMissing: ["md": missing])
    XCTAssertTrue(partial)
    XCTAssertEqual(try model.template(for: "md"), .text("broken"))
    XCTAssertEqual(try Data(contentsOf: model.snapshot.rollbackURL), full)
    let local = try SettingsBackup.decode(Data(contentsOf: model.snapshot.partialRollbackURL))
    XCTAssertEqual(local.templates, ["txt": .text("available")])
    XCTAssertTrue(model.settingsMatchDisk())
  }
}
