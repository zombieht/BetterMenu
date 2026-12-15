import Cocoa
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

struct TemplatesPage: View {
  @EnvironmentObject private var model: BetterMenuSettingsModel
  @State private var selected: FileDefinition?
  @State private var search = ""
  @State private var onlyCustom = false
  @State private var hovered: String?

  var body: some View {
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
    let types = model.templateTypes.filter { type in
      (!onlyCustom || model.templateIDs[type.id] != nil)
        && (query.isEmpty || type.title.localizedCaseInsensitiveContains(query)
          || ("." + (type.pathExtension ?? "")).localizedCaseInsensitiveContains(query))
    }
    VStack(alignment: .leading, spacing: 20) {
      PageHeader(title: "文件模板", subtitle: "编辑新文件的初始内容，或导入本地文件作为模板。")
      SettingsSection {
        HStack(spacing: 12) {
          SettingsSearchField(text: $search, prompt: "搜索格式或后缀")
          Picker("模板范围", selection: $onlyCustom) {
            Text("全部").tag(false)
            Text("已自定义 \(model.templateIDs.count)").tag(true)
          }
          .pickerStyle(.segmented).labelsHidden().fixedSize()
        }
        if types.isEmpty {
          ContentUnavailableView {
            Label(query.isEmpty ? "暂无自定义模板" : "没有匹配的格式", systemImage: "doc.on.doc")
          } actions: {
            Button("显示全部格式") {
              onlyCustom = false
              search = ""
            }
          }
        } else {
          LazyVStack(spacing: 0) {
            ForEach(types) { type in
              let custom = model.templateIDs[type.id] != nil
              Button {
                selected = type
              } label: {
                HStack(spacing: 12) {
                  FileTypeIconView(fileTypeId: type.id).frame(width: 25, height: 25)
                  VStack(alignment: .leading, spacing: 2) {
                    Text(type.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Text(type.pathExtension.map { ".\($0)" } ?? "无扩展名")
                      .font(.caption).foregroundStyle(.secondary)
                  }
                  Spacer()
                  Text(
                    custom
                      ? "已自定义"
                      : type.bundledTemplateExtension != nil || type.text != nil ? "内置模板" : "空白文件"
                  )
                  .font(.callout).foregroundStyle(custom ? Color.accentColor : .secondary)
                  Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 6)
                .frame(height: 50)
                .background(
                  Color.primary.opacity(hovered == type.id ? 0.05 : 0),
                  in: RoundedRectangle(cornerRadius: 7)
                )
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .onHover { inside in
                if inside { hovered = type.id } else if hovered == type.id { hovered = nil }
              }
              .accessibilityHint("编辑文件模板")
              .overlay(alignment: .bottom) {
                if type.id != types.last?.id { Divider().padding(.leading, 43) }
              }
            }
          }
        }
      }
    }
    .sheet(item: $selected) { type in TemplateEditor(type: type) }
  }
}

struct TemplateEditor: View {
  let type: FileDefinition
  @EnvironmentObject private var model: BetterMenuSettingsModel
  @Environment(\.dismiss) private var dismiss
  @State private var draft: FileTemplate?
  @State private var original: FileTemplate?
  @State private var loadFailed = false
  @State private var preview = false
  @State private var selection: TextSelection?
  @FocusState private var editingText: Bool
  @State private var previewURL: URL?
  @State private var error: String?
  @State private var confirmReset = false
  @State private var confirmDiscard = false

  private var changed: Bool { draft != original || loadFailed }
  private var text: Binding<String> {
    Binding(
      get: {
        if case .text(let content) = draft { return content }
        return self.type.text ?? ""
      }, set: { draft = .text($0) })
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 10) {
        FileTypeIconView(fileTypeId: type.id).frame(width: 34, height: 34)
        VStack(alignment: .leading, spacing: 3) {
          Text("\(type.title) 模板").font(.title3.bold())
          Text(type.baseName + (type.pathExtension.map { "." + $0 } ?? ""))
            .font(.callout).foregroundStyle(.secondary)
        }
        Spacer()
        Button("导入文件…", systemImage: "square.and.arrow.down", action: chooseFile)
      }
      if case .file(let bytes) = draft {
        filePanel(size: bytes.count)
      } else if type.bundledTemplateExtension != nil {
        filePanel(size: nil)
      } else {
        textPanel
      }
      if let error {
        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
          .font(.callout).lineLimit(3).help(error)
      }
      Divider()
      HStack {
        Button("恢复默认", role: .destructive) { confirmReset = true }
          .disabled(model.templateIDs[type.id] == nil && draft == nil)
        Spacer()
        Button("取消") {
          if changed { confirmDiscard = true } else { dismiss() }
        }.keyboardShortcut(.cancelAction)
        Button("保存模板") { save(draft) }
          .keyboardShortcut(.defaultAction).disabled(!changed || draft == nil)
      }
    }
    .padding(22)
    .frame(width: 590)
    .interactiveDismissDisabled(changed)
    .onAppear {
      do {
        original = try model.template(for: type.id)
        draft = original
      } catch {
        loadFailed = true
        self.error = "无法载入模板，请重新导入或恢复默认。"
      }
    }
    .alert("恢复默认模板？", isPresented: $confirmReset) {
      Button("取消", role: .cancel) {}
      Button("恢复默认", role: .destructive) { save(nil) }
    } message: {
      Text("将删除此类型的自定义模板。已创建的文件不会改变。")
    }
    .alert("放弃未保存的修改？", isPresented: $confirmDiscard) {
      Button("继续编辑", role: .cancel) {}
      Button("放弃修改", role: .destructive) { dismiss() }
    }
    .quickLookPreview($previewURL)
    .onChange(of: previewURL) { previous, current in
      if let previous, previous != current { try? FileManager.default.removeItem(at: previous) }
    }
    .onDisappear {
      if let previewURL { try? FileManager.default.removeItem(at: previewURL) }
    }
  }

  private var textPanel: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Picker("内容", selection: $preview) {
          Text("编辑").tag(false)
          Text("预览").tag(true)
        }.pickerStyle(.segmented).labelsHidden().frame(width: 140)
        Spacer()
        ForEach(FileTemplate.variables, id: \.self) { variable in
          Button(variable) { insert(variable) }
            .controlSize(.small).disabled(preview).help("在光标处插入变量")
        }
      }
      Group {
        if preview {
          ScrollView {
            Text(
              String(
                decoding: FileTemplate.text(text.wrappedValue).render(fileName: type.baseName),
                as: UTF8.self)
            )
            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(5)
          }
        } else {
          TextEditor(text: text, selection: $selection).focused($editingText)
            .scrollContentBackground(.hidden)
            .autocorrectionDisabled().accessibilityLabel("模板正文")
        }
      }
      .font(.system(.body, design: .monospaced)).padding(8)
      .frame(height: 226).background(
        Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9)
      )
      .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.quaternary) }
      Text("新建时替换变量。文件名不含后缀，重名时包含自动编号。")
        .font(.callout).foregroundStyle(.secondary)
    }
  }

  private func insert(_ variable: String) {
    editingText = true
    var content = text.wrappedValue
    var range = content.endIndex..<content.endIndex
    if case .selection(let current) = selection?.indices { range = current }
    let offset = content.distance(from: content.startIndex, to: range.lowerBound)
    content.replaceSubrange(range, with: variable)
    text.wrappedValue = content
    selection = TextSelection(
      insertionPoint: content.index(
        content.startIndex, offsetBy: offset + variable.count, limitedBy: content.endIndex)
        ?? content.endIndex)
  }

  private func filePanel(size: Int?) -> some View {
    VStack(spacing: 12) {
      FileTypeIconView(fileTypeId: type.id).frame(width: 60, height: 60)
      Text(
        size.map {
          "已导入 · " + ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file)
        } ?? "内置空白文档"
      )
      .font(.headline)
      Text("新建时原样复制文件内容，无需保留源文件。").foregroundStyle(.secondary)
      Button("快速查看", action: showPreview)
    }
    .frame(maxWidth: .infinity, minHeight: 224)
    .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
  }

  private func chooseFile() {
    let panel = NSOpenPanel()
    panel.prompt = "导入"
    panel.message = "导入同格式文件，最大 16 MB。UTF-8 文本可编辑并使用变量。"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      let value = try FileTemplate.imported(from: url, for: type)
      selection = nil
      draft = value
      preview = false
      error = nil
    } catch { self.error = error.localizedDescription }
  }

  private func showPreview() {
    do {
      let data: Data
      if case .file(let bytes) = draft {
        data = bytes
      } else {
        guard
          let url = Bundle.main.builtInPlugInsURL?.appendingPathComponent(
            "BetterMenuFinderSync.appex"),
          let bundle = Bundle(url: url)
        else { throw CocoaError(.fileReadNoSuchFile) }
        data = try type.contents(in: bundle)
      }
      let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        .appendingPathExtension(type.pathExtension ?? "dat")
      try data.write(to: url, options: .withoutOverwriting)
      previewURL = url
    } catch { self.error = error.localizedDescription }
  }

  private func save(_ value: FileTemplate?) {
    do {
      try model.setTemplate(value, for: type.id)
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}

struct BackupPage: View {
  @EnvironmentObject private var model: BetterMenuSettingsModel
  @State private var pending: SettingsBackup?
  @State private var message: String?
  @State private var busy = false

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      PageHeader(title: "配置备份", subtitle: "保存当前配置，或从另一台 Mac 恢复。")
      SettingsSection {
        HStack(spacing: 12) {
          SettingsSymbol(name: "square.and.arrow.up")
          SettingsRowHeader(title: "导出配置", subtitle: "将菜单、文件模板和图标位置保存为 .bettermenu 文件。")
          Spacer()
          Button("导出…", action: exportBackup).buttonStyle(.borderedProminent).fixedSize()
        }
        Divider().padding(.leading, 46)
        HStack(spacing: 12) {
          SettingsSymbol(name: "square.and.arrow.down")
          SettingsRowHeader(title: "导入配置", subtitle: "先检查备份，确认后替换当前配置。")
          Spacer()
          Button("导入…", action: importBackup).fixedSize()
        }
      }
      .disabled(busy)
      if busy { ProgressView("正在处理备份…").controlSize(.small) }
      VStack(alignment: .leading, spacing: 10) {
        Text("当前配置").font(.headline)
        SettingsSection {
          HStack(spacing: 0) {
            summary("右键操作", count: model.actions.count)
            Divider()
            summary("自定义后缀", count: model.customExtensions.count)
            Divider()
            summary("自定义模板", count: model.templateIDs.count)
          }
          .fixedSize(horizontal: false, vertical: true)
        }
        Label("备份包含未加密的模板原文。登录启动和系统授权仅保留在本机。", systemImage: "info.circle")
          .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }
    .alert(
      "替换当前配置？", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
      presenting: pending
    ) { backup in
      Button("取消", role: .cancel) {}
      Button("替换配置", role: .destructive) {
        do {
          try model.restore(backup)
          message = "已恢复菜单设置和 \(backup.templates.count) 个模板。"
        } catch { message = "恢复失败：\(error.localizedDescription)" }
      }
    } message: { backup in
      let settings = backup.settings
      let missingTerminal = !model.installedTerminals.contains { $0.id == settings.terminalType }
      let hidden = backup.displayMode == BetterMenuDisplayMode.hiddenBoth.rawValue
      Text(
        "将替换右键操作（\(settings.actions.count) 项）、文件类型、排序、终端、图标位置和全部模板（\(backup.templates.count) 个）。登录启动及系统授权保持不变。请只导入可信备份，建议先导出现有配置。"
          + (missingTerminal ? "本机未检测到备份指定的终端，导入后可在右键菜单中更换。" : "")
          + (hidden ? "导入后菜单栏和 Dock 图标都会隐藏，可重新打开应用进入设置。" : ""))
    }
    .alert(
      "配置备份", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
    ) {
      Button("好") {}
    } message: {
      Text(message ?? "")
    }
  }

  private func summary(_ title: String, count: Int) -> some View {
    VStack(spacing: 4) {
      Text(count, format: .number).font(.title2.weight(.semibold).monospacedDigit())
      Text(title).font(.callout).foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .combine)
  }

  private func exportBackup() {
    let panel = NSSavePanel()
    if let type = UTType(filenameExtension: "bettermenu", conformingTo: .data) {
      panel.allowedContentTypes = [type]
    }
    panel.nameFieldStringValue = "BetterMenu.bettermenu"
    panel.message = "备份包含所有自定义模板的原始内容，请妥善保管。"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    busy = true
    Task {
      defer { busy = false }
      do {
        guard url.pathExtension.lowercased() == "bettermenu" else {
          throw TemplateError("请保留 .bettermenu 后缀。")
        }
        let backup = try model.backup()
        try await Task.detached(priority: .userInitiated) {
          try backup.encoded().write(to: url, options: .atomic)
        }.value
        message = "已导出到「\(url.lastPathComponent)」。"
      } catch { message = "导出失败：\(error.localizedDescription)" }
    }
  }

  private func importBackup() {
    let panel = NSOpenPanel()
    panel.prompt = "读取备份"
    panel.message = "选择 BetterMenu 导出的 .bettermenu 文件。"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    busy = true
    Task {
      defer { busy = false }
      do {
        pending = try await Task.detached(priority: .userInitiated) {
          try SettingsBackup.decode(
            FileTemplate.readRegularFile(url, limit: SettingsBackup.maxBytes))
        }.value
      } catch { message = "读取失败：\(error.localizedDescription)" }
    }
  }
}
