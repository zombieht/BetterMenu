import Cocoa
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

struct TemplatesPage: View {
  @EnvironmentObject private var model: BetterMenuSettingsModel
  @State private var selected: FileDefinition?
  @Binding var search: String
  @Binding var onlyCustom: Bool
  @State private var summaries: [String: TemplateSummary] = [:]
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
              let info = summaries[type.id]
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
                  if custom, let info {
                    if info.failed {
                      Label("模板不可用 · 修复", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange).font(.callout)
                    } else {
                      Text(info.title + " · " + formatBytes(info.contentBytes))
                        .font(.callout).foregroundStyle(Color.accentColor)
                    }
                  } else {
                    Text(custom ? "正在检查…" : "系统默认").font(.callout).foregroundStyle(.secondary)
                  }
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
    .task(id: model.templateIDs) {
      let source = model.snapshot
      let result = await Task.detached(priority: .utility) { source.summaries() }.value
      if !Task.isCancelled { summaries = result }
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

  @State private var replacement: FileTemplate?
  @State private var working = true
  private var changed: Bool { draft != original }
  private var textBytes: Int { text.wrappedValue.utf8.count }
  private var tooLarge: Bool { textBytes > FileTemplate.maxTextBytes }
  private var text: Binding<String> {
    Binding(
      get: {
        if case .text(let content) = draft { return content }
        return self.type.text ?? ""
      },
      set: { draft = original == nil && !loadFailed && $0 == (type.text ?? "") ? nil : .text($0) })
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
          .keyboardShortcut(.defaultAction).disabled(!changed || draft == nil || tooLarge)
      }
    }
    .padding(22)
    .frame(width: 590)
    .disabled(working)
    .overlay { if working { ProgressView().controlSize(.small) } }
    .interactiveDismissDisabled(changed || working)
    .onChange(of: changed) { model.hasTemplateDraft = changed }
    .task {
      defer { working = false }
      let source = model.snapshot
      let type = type
      do {
        original = try await Task.detached(priority: .userInitiated) {
          guard let reference = source.settings.templateIDs[type.id] else {
            return nil as FileTemplate?
          }
          let template = try source.store.load(reference)
          try template.validate(for: type)
          return template
        }.value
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
    .alert(
      "替换未保存的修改？",
      isPresented: Binding(
        get: { replacement != nil },
        set: { if !$0 { replacement = nil } }), presenting: replacement
    ) { value in
      Button("继续编辑", role: .cancel) {}
      Button("替换草稿", role: .destructive) { replaceDraft(value) }
    } message: { _ in
      Text("导入文件会覆盖编辑中的内容，保存后才会更新模板。")
    }
    .quickLookPreview($previewURL)
    .onChange(of: previewURL) { previous, current in
      if let previous, previous != current { try? FileManager.default.removeItem(at: previous) }
    }
    .onDisappear {
      model.hasTemplateDraft = false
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
      HStack {
        Text("文件名不含后缀，重名时包含自动编号。")
        Spacer()
        Text(
          formatBytes(textBytes)
            + (tooLarge
              ? " · 已超出 1 MB" : " · 剩余 " + formatBytes(FileTemplate.maxTextBytes - textBytes))
        )
        .monospacedDigit().foregroundStyle(tooLarge ? Color.orange : .secondary)
      }.font(.callout).foregroundStyle(.secondary)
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
      Text("原样复制，不替换变量。保存后无需保留源文件。").foregroundStyle(.secondary)
      Button("快速查看", action: showPreview)
    }
    .frame(maxWidth: .infinity, minHeight: 224)
    .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
  }

  private func chooseFile() {
    let panel = NSOpenPanel()
    panel.prompt = "导入"
    panel.message = "最大 16 MB。仅 1 MB 以内的 UTF-8 文本支持编辑和变量，其他文件原样复制。"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    working = true
    let type = type
    Task {
      defer { working = false }
      do {
        let value = try await Task.detached(priority: .userInitiated) {
          try FileTemplate.imported(from: url, for: type)
        }.value
        if changed && draft != value { replacement = value } else { replaceDraft(value) }
      } catch { self.error = error.localizedDescription }
    }
  }

  private func replaceDraft(_ value: FileTemplate) {
    selection = nil
    draft = value
    preview = false
    error = nil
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
    working = true
    Task {
      defer { working = false }
      do {
        try await model.saveTemplateInBackground(value, for: type.id)
        dismiss()
      } catch { self.error = error.localizedDescription }
    }
  }
}

private func formatBytes(_ bytes: Int) -> String {
  if bytes < 1024 { return "\(bytes) B" }
  return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .binary)
}

struct BackupPage: View {
  @EnvironmentObject private var model: BetterMenuSettingsModel
  @State private var pending: SettingsBackup?
  @State private var templateChanges = ""
  @State private var missingReferences: [String: String] = [:]
  @State private var hasPartial = false
  private var recoveryMessage: String {
    if model.writesBlocked { return "当前配置不可读，无法生成完整副本。" }
    if missingReferences.isEmpty { return "将自动保留一份导入前的本地副本。" }
    let names = model.templateTypes.filter { missingReferences[$0.id] != nil }.map(\.title)
    return "以下模板不可读：\(names.joined(separator: "、"))。继续将只备份可读取的内容，保留上一份完整副本，并替换当前配置。"
  }
  @State private var message: String?
  @State private var exported: URL?
  @State private var usage: Int?
  @State private var broken = false
  @State private var hasRollback = false
  private var busy: Bool { model.processingBackup }

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      PageHeader(title: "配置备份", subtitle: "保存当前配置，或从另一台 Mac 恢复。")
      SettingsSection {
        HStack(spacing: 12) {
          SettingsSymbol(name: "square.and.arrow.up")
          SettingsRowHeader(title: "导出配置", subtitle: "将菜单、文件模板和图标位置保存为 .bettermenu 文件。")
          Spacer()
          Button("导出…", action: exportBackup).buttonStyle(.borderedProminent).fixedSize().disabled(
            model.writesBlocked || broken)
        }
        Divider().padding(.leading, 46)
        HStack(spacing: 12) {
          SettingsSymbol(name: "square.and.arrow.down")
          SettingsRowHeader(title: "导入配置", subtitle: "先检查备份，确认后替换当前配置。")
          Spacer()
          Button("导入…", action: importBackup).fixedSize()
        }
        if hasRollback {
          Divider().padding(.leading, 46)
          HStack(spacing: 12) {
            SettingsSymbol(name: "clock.arrow.circlepath")
            SettingsRowHeader(title: "导入前的副本", subtitle: "仅在本机保留最近一份，包含原有模板。")
            Spacer()
            Button("恢复…") { readBackup(model.snapshot.rollbackURL) }.fixedSize()
          }
        }
      }
      .disabled(busy)
      if hasPartial {
        Button("在访达中显示最近的部分副本") {
          NSWorkspace.shared.activateFileViewerSelecting([model.snapshot.partialRollbackURL])
        }.buttonStyle(.link)
      }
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
          Divider()
          if broken {
            Label("模板不可用，请到文件模板页修复后再备份。", systemImage: "exclamationmark.triangle")
              .foregroundStyle(.orange)
          } else if let usage {
            let fraction = Double(usage) / Double(SettingsBackup.maxBytes)
            VStack(spacing: 7) {
              HStack {
                Text("模板容量")
                Spacer()
                Text(formatBytes(usage) + " / 64 MB").monospacedDigit()
              }
              ProgressView(value: min(1, fraction)).tint(
                fraction >= 0.9 ? Color.orange : .accentColor)
              if fraction >= 0.9 {
                Text(fraction > 1 ? "已超出容量，请先精简模板。" : "容量即将用完，请留意新模板大小。").foregroundStyle(.orange)
              }
            }.font(.callout)
          }
          HStack {
            Text("最近导出")
            Spacer()
            Text(model.lastExport?.formatted(date: .abbreviated, time: .shortened) ?? "尚未导出")
          }.font(.callout).foregroundStyle(.secondary)
        }
        Label("备份包含未加密的模板原文。登录启动和系统授权仅保留在本机。", systemImage: "info.circle")
          .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }
    .task(id: model.templateIDs) {
      let source = model.snapshot
      hasRollback = FileManager.default.fileExists(atPath: source.rollbackURL.path)
      hasPartial = FileManager.default.fileExists(atPath: source.partialRollbackURL.path)
      let details = await Task.detached(priority: .utility) { source.summaries() }.value
      guard !Task.isCancelled else { return }
      usage = details.values.reduce(0) { $0 + $1.bytes }
      broken = details.values.contains(where: \.failed)
    }
    .alert(
      "替换当前配置？", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
      presenting: pending
    ) { backup in
      Button("取消", role: .cancel) {}
      Button("替换配置", role: .destructive) {
        model.processingBackup = true
        Task {
          defer { model.processingBackup = false }
          do {
            let partial = try await model.restoreInBackground(
              backup, allowingMissing: missingReferences)
            if partial { hasPartial = true }
            hasRollback = FileManager.default.fileExists(atPath: model.snapshot.rollbackURL.path)
            message =
              "已恢复菜单设置和 \(backup.templates.count) 个模板。" + (partial ? "导入前可读取的内容已另存为部分副本。" : "")
          } catch { message = "恢复失败：\(error.localizedDescription)" }
        }
      }
    } message: { backup in
      Text(verbatim: confirmationMessage(for: backup))
    }
    .alert(
      "配置备份", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
    ) {
      if let url = exported {
        Button("在访达中显示") {
          NSWorkspace.shared.activateFileViewerSelecting([url])
          exported = nil
        }
      }
      Button("好") { exported = nil }
    } message: {
      Text(message ?? "")
    }
  }

  private func confirmationMessage(for backup: SettingsBackup) -> String {
    let settings = backup.settings
    let missingTerminal = !model.installedTerminals.contains { $0.id == settings.terminalType }
    let hidden = backup.displayMode == BetterMenuDisplayMode.hiddenBoth.rawValue
    let current = model.snapshot.settings
    let changes: [String] = [
      current.actions == settings.actions
        ? "右键操作不变" : "右键操作、开关或顺序将更新（\(current.actions.count) → \(settings.actions.count) 项）",
      "已启用格式  \(current.enabledFileTypes.count) → \(settings.enabledFileTypes.count)",
      "自定义后缀  \(current.customExtensions.count) → \(settings.customExtensions.count)",
      "自定义模板  \(current.templateIDs.count) → \(backup.templates.count)",
      templateChanges,
      current.menuOrder == settings.menuOrder ? "文件排序不变" : "文件排序将更新",
      "终端  \(current.terminalType) → \(settings.terminalType)",
      "图标  \(model.displayMode.title) → \(BetterMenuDisplayMode(rawValue: backup.displayMode)?.title ?? "")",
    ]
    var notice = recoveryMessage
    notice += "请只导入可信备份。"
    if missingTerminal {
      notice += "本机未检测到备份指定的终端，导入后可在右键菜单中更换。"
    }
    if hidden {
      notice += "导入后菜单栏和 Dock 图标都会隐藏，可重新打开应用进入设置。"
    }
    return changes.joined(separator: "\n") + "\n\n" + notice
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
    model.processingBackup = true
    Task {
      defer { model.processingBackup = false }
      do {
        guard url.pathExtension.lowercased() == "bettermenu" else {
          throw TemplateError("请保留 .bettermenu 后缀。")
        }
        let source = model.snapshot
        try await Task.detached(priority: .userInitiated) {
          try source.backup().encoded().write(to: url, options: .atomic)
        }.value
        model.lastExport = Date()
        exported = url
        message = "已导出到「\(url.lastPathComponent)」。"
      } catch { message = "导出失败：\(error.localizedDescription)" }
    }
  }

  private func importBackup() {
    let panel = NSOpenPanel()
    panel.prompt = "读取备份"
    panel.message = "选择 BetterMenu 导出的 .bettermenu 文件。"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    readBackup(url)
  }

  private func readBackup(_ url: URL) {
    model.processingBackup = true
    Task {
      defer { model.processingBackup = false }
      do {
        let source = model.snapshot
        let (backup, changes, missing) = try await Task.detached(priority: .userInitiated) {
          let backup = try SettingsBackup.decode(
            FileTemplate.readRegularFile(url, limit: SettingsBackup.packageLimit))
          let oldIDs = Set(source.settings.templateIDs.keys)
          let newIDs = Set(backup.templates.keys)
          let replaced = oldIDs.intersection(newIDs).filter { id in
            guard let ref = source.settings.templateIDs[id] else { return false }
            return (try? source.store.load(ref)) != backup.templates[id]
          }
          let changes =
            "新增 \(newIDs.subtracting(oldIDs).count) · 替换 \(replaced.count) · 移除 \(oldIDs.subtracting(newIDs).count)"
          let summaries = source.summaries()
          let missing = source.settings.templateIDs.filter { summaries[$0.key]?.failed == true }
          return (backup, changes, missing)
        }.value
        missingReferences = missing
        templateChanges = changes
        pending = backup
      } catch { message = "读取失败：\(error.localizedDescription)" }
    }
  }
}
