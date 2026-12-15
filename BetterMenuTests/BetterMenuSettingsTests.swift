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
