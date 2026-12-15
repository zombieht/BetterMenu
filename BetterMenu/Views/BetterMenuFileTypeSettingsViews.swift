import Cocoa
import SwiftUI

// MARK: - 新建文件类型页面

struct FileTypesPage: View {
  let proxy: ScrollViewProxy
  @Binding var customExtension: String
  @Binding var adding: Bool
  @Binding var search: String
  @State private var wide = false
  @State private var editingTemplate: FileDefinition?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  nonisolated private static let formatsWidth: CGFloat = 344
  nonisolated private static let previewWidth: CGFloat = 290
  nonisolated private static let gap: CGFloat = 18

  private func jump(to section: SettingsScrollTarget) {
    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
      proxy.scrollTo(section, anchor: .top)
    }
  }

  var body: some View {
    let layout =
      wide
      ? AnyLayout(HStackLayout(alignment: .top, spacing: Self.gap))
      : AnyLayout(VStackLayout(alignment: .leading, spacing: Self.gap))
    VStack(alignment: .leading, spacing: 20) {
      HStack {
        PageHeader(title: "新建文件类型", subtitle: "选择格式，拖动预览项调整菜单顺序。")
        Spacer()
        if !wide {
          Button("查看预览", systemImage: "arrow.down") { jump(to: .menuPreview) }
            .fixedSize()
        }
      }
      layout {
        FileTypesCard(
          editingTemplate: $editingTemplate, customExtension: $customExtension, adding: $adding,
          search: $search
        )
        .frame(minWidth: wide ? Self.formatsWidth : nil, maxWidth: .infinity)
        MenuPreviewCard(backToFormats: wide ? nil : { jump(to: .top) })
          .frame(width: wide ? Self.previewWidth : nil)
          .id(SettingsScrollTarget.menuPreview)
          .visualEffect { [wide] content, geometry in
            let top = geometry.frame(in: .named("settingsDetail")).minY
            return content.offset(y: wide ? max(0, 36 - top) : 0)
          }
      }
    }
    .frame(minWidth: 0, maxWidth: .infinity)
    .sheet(item: $editingTemplate) { type in
      TemplateEditor(type: type)
    }
    .onGeometryChange(for: Bool.self) { geometry in
      geometry.size.width >= Self.formatsWidth + Self.gap + Self.previewWidth
    } action: {
      wide = $0
    }
  }
}

struct FileTypesCard: View {
  @Binding var editingTemplate: FileDefinition?
  @EnvironmentObject private var model: BetterMenuSettingsModel
  @Binding var customExtension: String
  @Binding var adding: Bool
  @FocusState private var editingSuffix: Bool
  @Binding var search: String
  private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var validationMessage: String? {
    customExtension.isEmpty ? nil : model.batchError(model.parseExtensions(customExtension))
  }

  var body: some View {
    let types = betterMenuFileTypes.filter {
      query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
        || ("." + ($0.pathExtension ?? "")).localizedCaseInsensitiveContains(query)
    }
    let suffixes = model.customExtensions.filter {
      query.isEmpty || ("." + $0).localizedCaseInsensitiveContains(query)
    }
    SettingsSection {
      SettingsSearchField(text: $search, prompt: "搜索格式或后缀")
      if types.isEmpty && suffixes.isEmpty {
        ContentUnavailableView {
          Label("没有匹配的格式", systemImage: "magnifyingglass")
        } actions: {
          Button("清除搜索") { search = "" }
        }
      }
      if !types.isEmpty {
        HStack {
          Text("常用格式")
            .font(.headline)
          Spacer()
          if query.isEmpty {
            Menu {
              Button("全部启用", action: model.enableAllFileTypes)
              Button("全部关闭", action: model.disableAllFileTypes)
              Divider()
              Button("恢复默认选择", action: model.restoreDefaultFileTypes)
              Button("恢复默认菜单顺序", action: model.restoreMenuOrder)
            } label: {
              Label("批量选择", systemImage: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .labelStyle(.iconOnly)
            .help("批量选择或恢复默认顺序")
            .fixedSize()
          }
        }

        LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 8)], spacing: 8) {
          ForEach(types) { type in
            FileTypeGridItem(
              type: type, hasTemplate: model.templateIDs[type.id] != nil,
              edit: { editingTemplate = type },
              isEnabled: Binding(
                get: { model.enabledFileTypes.contains(type.id) },
                set: { model.setFileType(type.id, enabled: $0) }
              )
            )
            .contextMenu {
              Button("编辑文件模板…") { editingTemplate = type }
            }
          }
        }

        if query.isEmpty || !suffixes.isEmpty || adding { Divider() }
      }
      if query.isEmpty || !suffixes.isEmpty || adding {
        HStack {
          Text("自定义后缀").font(.headline)
          Spacer()
          Button(adding ? "取消" : "添加后缀", systemImage: adding ? "xmark" : "plus") {
            adding.toggle()
            customExtension = ""
          }
          .buttonStyle(.plain).labelStyle(.iconOnly)
          .frame(width: 20, height: 20)
          .help(adding ? "取消添加" : "添加后缀")
        }
      }
      if adding {
        HStack(spacing: 8) {
          TextField("多个后缀用逗号或空格分隔", text: $customExtension)
            .textFieldStyle(.roundedBorder)
            .focused($editingSuffix)
            .onAppear { editingSuffix = true }
            .onSubmit(addCustomExtension)
            .accessibilityLabel("自定义文件扩展名")
          Button("添加", action: addCustomExtension)
            .buttonStyle(.borderedProminent)
            .disabled(customExtension.isEmpty || validationMessage != nil)
        }
        if let validationMessage {
          Label(validationMessage, systemImage: "exclamationmark.circle")
            .foregroundStyle(.secondary)
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
        }
      } else if model.customExtensions.isEmpty && query.isEmpty {
        Button("添加常用的文件后缀…") {
          adding = true
        }
        .buttonStyle(.plain).foregroundStyle(.secondary).font(.callout)
      }
      if !suffixes.isEmpty {
        FlowLayout(spacing: 8) {
          ForEach(suffixes, id: \.self) { fileExtension in
            CustomExtensionTag(fileExtension: fileExtension) {
              model.removeCustomExtension(fileExtension)
            }
            .contextMenu {
              Button("编辑文件模板…") { editingTemplate = .custom(fileExtension) }
            }
          }
        }
      }
    }
    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: model.customExtensions)
  }

  private func addCustomExtension() {
    guard !customExtension.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      model.addExtensions(model.parseExtensions(customExtension))
    else { return }
    customExtension = ""
    adding = false
    search = ""
  }
}

// MARK: - 文件类型紧凑网格项

struct FileTypeGridItem: View {
  let type: FileDefinition
  let hasTemplate: Bool
  let edit: () -> Void
  @Binding var isEnabled: Bool
  @State private var hovered = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Toggle(isOn: $isEnabled) {
      HStack(spacing: 8) {
        FileTypeIconView(fileTypeId: type.id)
          .frame(width: 20, height: 20)
          .opacity(hovered ? 0 : 1)
        VStack(alignment: .leading, spacing: 2) {
          Text(type.title)
            .font(.callout.weight(.semibold))
          HStack(spacing: 4) {
            Text(type.pathExtension.map { ".\($0)" } ?? "无扩展名")
            if hasTemplate { Image(systemName: "doc.text.fill").foregroundStyle(Color.accentColor) }
          }
          .font(.caption)
          .foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        Image(systemName: isEnabled ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(isEnabled ? Color.accentColor : Color.secondary)
          .accessibilityHidden(true)
      }
      .lineLimit(1)
      .padding(.horizontal, 10)
      .frame(height: 46)
      .background(
        isEnabled ? Color.accentColor.opacity(0.08) : Color.secondary.opacity(0.05),
        in: RoundedRectangle(cornerRadius: 8)
      )
      .overlay {
        RoundedRectangle(cornerRadius: 8)
          .strokeBorder(Color.accentColor.opacity(hovered ? 0.36 : isEnabled ? 0.18 : 0))
      }
      .contentShape(Rectangle())
      .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isEnabled)
    }
    .toggleStyle(.button)
    .buttonStyle(.plain)
    .overlay(alignment: .leading) {
      if hovered {
        Button(action: edit) {
          Image(systemName: "pencil")
            .foregroundStyle(Color.accentColor)
            .frame(width: 26, height: 26)
            .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, 7)
        .accessibilityLabel("编辑文件模板")
        .help("编辑文件模板")
      }
    }
    .onHover { hovered = $0 }
    .accessibilityLabel(type.title)
    .help(hasTemplate ? "已自定义模板，右键可编辑" : "右键编辑文件模板")
  }
}

// MARK: - 文件类型图标视图

struct FileTypeIconView: View {
  let fileTypeId: String

  var body: some View {
    if let image = BetterMenuIcon.icon(for: fileTypeId, size: BetterMenuShared.menuIconSize) {
      Image(nsImage: image)
        .resizable()
        .aspectRatio(contentMode: .fit)
    } else {
      Image(systemName: "doc")
        .foregroundStyle(.secondary)
    }
  }
}

// MARK: - 自定义后缀标签

struct CustomExtensionTag: View {
  let fileExtension: String
  let onRemove: () -> Void
  @EnvironmentObject private var model: BetterMenuSettingsModel
  @State private var editing = false
  @State private var draft = ""

  private func save() {
    if model.renameExtension(fileExtension, to: draft) { editing = false }
  }

  var body: some View {
    HStack(spacing: 4) {
      if model.templateIDs[BetterMenuShared.customMenuId(for: fileExtension)] != nil {
        Image(systemName: "doc.text.fill").font(.caption).foregroundStyle(Color.accentColor)
          .accessibilityLabel("已自定义模板")
      }
      Button(".\(fileExtension)") {
        draft = fileExtension
        editing = true
      }
      .font(.callout.weight(.medium))
      .buttonStyle(.plain)
      .help("编辑 .\(fileExtension)")
      .popover(isPresented: $editing) {
        VStack(alignment: .leading, spacing: 12) {
          Text("编辑后缀").font(.headline)
          TextField("新后缀", text: $draft).onSubmit(save)
          if draft != fileExtension, let error = model.customExtensionError(draft) {
            Text(error).font(.callout).foregroundStyle(.secondary)
          }
          HStack {
            Spacer()
            Button("取消") { editing = false }.keyboardShortcut(.cancelAction)
            Button("保存", action: save).buttonStyle(.borderedProminent)
              .disabled(model.customExtensionError(draft) != nil)
          }
        }
        .frame(width: 240).padding()
      }
      Button(action: onRemove) {
        Image(systemName: "xmark.circle.fill")
          .foregroundStyle(.secondary)
          .frame(width: 20, height: 20)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("移除 .\(fileExtension)")
      .help("移除 .\(fileExtension)")
    }
    .padding(.leading, 10)
    .padding(.trailing, 4)
    .padding(.vertical, 3)
    .background(.quaternary, in: Capsule())
  }
}

// MARK: - 菜单预览

struct MenuPreviewCard: View {
  let backToFormats: (() -> Void)?
  @EnvironmentObject private var model: BetterMenuSettingsModel
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var selection: String?
  @State private var highlighted: String?

  var body: some View {
    let items = model.menuPreviewItems
    let ids = items.map(\.id)
    SettingsSection {
      HStack {
        Text("菜单预览")
          .font(.headline)
        Text("\(items.count) 项")
          .foregroundStyle(.secondary)
        Spacer()
        if let backToFormats {
          Button("返回格式选择", systemImage: "arrow.up", action: backToFormats)
            .buttonStyle(.link)
        }
      }

      VStack(spacing: 4) {
        HStack(spacing: 8) {
          Image(systemName: "doc.badge.plus")
          Text("新建文件")
            .fontWeight(.medium)
          Spacer()
          Image(systemName: "chevron.right")
            .font(.caption)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))

        if items.isEmpty {
          Text("未启用新建文件类型")
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 42)
        } else {
          ScrollViewReader { proxy in
            ScrollView {
              ReorderList(
                items: { model.menuPreviewItems }, rowHeight: 32, proxy: proxy,
                selection: $selection,
                move: model.moveMenuPreviewItem
              ) { item in
                HStack(spacing: 8) {
                  FileTypeIconView(fileTypeId: item.id)
                    .frame(
                      width: BetterMenuShared.menuIconSize.width,
                      height: BetterMenuShared.menuIconSize.height)
                  Text(item.title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                  Spacer(minLength: 2)
                  ReorderHandle()
                }
                .padding(.horizontal, 9)
                .frame(height: 32)
                .background(
                  Color.accentColor.opacity(highlighted == item.id ? 0.12 : 0),
                  in: RoundedRectangle(cornerRadius: 7)
                )
                .help(item.title)
              }
            }
            .frame(height: CGFloat(min(items.count, backToFormats == nil ? 10 : 8)) * 32)
            .onChange(of: backToFormats != nil) {
              if let selection { proxy.scrollTo(selection) }
            }
            .task(id: highlighted) {
              guard let highlighted else { return }
              await Task.yield()
              guard !Task.isCancelled else { return }
              proxy.scrollTo(highlighted, anchor: .center)
              try? await Task.sleep(for: .milliseconds(1100))
              if !Task.isCancelled { self.highlighted = nil }
            }
          }
        }
      }
      Divider()
      HStack(spacing: 6) {
        Text(items.isEmpty ? "请选择文件类型" : "⌥↑ / ⌥↓ 排序")
          .font(.callout).foregroundStyle(.secondary)
        Spacer()
        Menu {
          Menu {
            if items.isEmpty {
              Text("未启用新建文件类型")
            }
            ForEach(items) { item in
              Button {
                selection = item.id
                highlighted = item.id
              } label: {
                Label {
                  Text(item.title)
                } icon: {
                  FileTypeIconView(fileTypeId: item.id)
                }
              }
            }
          } label: {
            Label("新建文件", systemImage: "doc.badge.plus")
          }
        } label: {
          Label("试用菜单", systemImage: "cursorarrow.click")
        }
        .fixedSize()
        .help("展开原生子菜单，点选文件类型可在预览中定位")
      }
    }
    .onChange(of: ids) { before, after in
      if let selection, !after.contains(selection) { self.selection = nil }
      highlighted = after.first { !before.contains($0) }
    }
    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: ids)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: highlighted)
  }
}
