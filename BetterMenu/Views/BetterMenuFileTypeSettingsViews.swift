import Cocoa
import SwiftUI

// MARK: - 新建文件类型页面

struct FileTypesPage: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      PageHeader(title: "新建文件类型", subtitle: "选择在访达右键菜单中可以直接创建的文件。")
      FileTypesCard()
      MenuPreviewCard()
    }
  }
}

struct FileTypesCard: View {
  @EnvironmentObject private var model: BetterMenuSettingsModel
  @State private var customExtension = ""

  var body: some View {
    SettingsSection {
      HStack {
        Text("常用文件")
          .font(.headline)
        Spacer()
        Menu("批量选择") {
          Button("全部启用", action: model.enableAllFileTypes)
          Button("全部关闭", action: model.disableAllFileTypes)
          Divider()
          Button("恢复默认选择", action: model.restoreDefaultFileTypes)
        }
        .fixedSize()
      }

      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8)
      {
        ForEach(betterMenuFileTypes) { type in
          FileTypeGridItem(
            type: type,
            isEnabled: Binding(
              get: { model.enabledFileTypes.contains(type.id) },
              set: { model.setFileType(type.id, enabled: $0) }
            )
          )
        }
      }

      Divider()

      HStack(spacing: 10) {
        Text("自定义后缀")
          .font(.headline)
        Spacer()
        TextField("扩展名，如 js", text: $customExtension)
          .textFieldStyle(.roundedBorder)
          .frame(maxWidth: 180)
          .onSubmit(addCustomExtension)
          .accessibilityLabel("自定义文件扩展名")
        Button("添加", action: addCustomExtension)
          .disabled(customExtension.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }

      if !model.customExtensions.isEmpty {
        FlowLayout(spacing: 8) {
          ForEach(model.customExtensions, id: \.self) { fileExtension in
            CustomExtensionTag(fileExtension: fileExtension) {
              model.removeCustomExtension(fileExtension)
            }
          }
        }
      }
    }
  }

  private func addCustomExtension() {
    guard !customExtension.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      model.addCustomExtension(customExtension)
    else { return }
    customExtension = ""
  }
}

// MARK: - 文件类型紧凑网格项

struct FileTypeGridItem: View {
  let type: FileDefinition
  @Binding var isEnabled: Bool

  var body: some View {
    Toggle(isOn: $isEnabled) {
      HStack(spacing: 8) {
        FileTypeIconView(fileTypeId: type.id)
          .frame(width: 20, height: 20)
        VStack(alignment: .leading, spacing: 2) {
          Text(type.title)
            .font(.callout.weight(.semibold))
          Text(type.pathExtension.map { ".\($0)" } ?? "无扩展名")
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
      .contentShape(Rectangle())
    }
    .toggleStyle(.button)
    .buttonStyle(.plain)
    .accessibilityLabel(type.title)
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

  var body: some View {
    HStack(spacing: 4) {
      Text(".\(fileExtension)")
        .font(.callout.weight(.medium))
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
  @EnvironmentObject private var model: BetterMenuSettingsModel

  var body: some View {
    SettingsSection {
      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 6) {
          Text("菜单预览与排序")
            .font(.headline)
          Text("已启用 \(model.menuPreviewItems.count) 项，拖动行可调整新建文件的显示顺序。")
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }

        if model.menuPreviewItems.isEmpty {
          emptyPreview
        } else {
          previewList
        }
      }
    }
  }

  private var emptyPreview: some View {
    HStack {
      Spacer()
      VStack(spacing: 8) {
        Image(systemName: "doc.badge.plus")
          .font(.system(size: 24))
          .foregroundStyle(.secondary)
        Text("选择上方的文件类型，或添加自定义后缀。")
          .font(.callout)
          .foregroundStyle(.secondary)
      }
      Spacer()
    }
    .frame(minHeight: 88)
  }

  private var previewList: some View {
    List {
      ForEach(model.menuPreviewItems) { item in
        PreviewMenuRow(item: item)
          .listRowBackground(Color.clear)
          .listRowSeparator(.visible)
          .listRowInsets(EdgeInsets())
      }
      .onMove { source, destination in
        model.moveMenuPreviewItem(from: source, to: destination)
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .background(Color.clear)
    .scrollDisabled(true)
    .frame(height: CGFloat(model.menuPreviewItems.count) * 36)
  }
}

struct PreviewMenuRow: View {
  let item: MenuPreviewItem

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: "line.3.horizontal")
        .font(.caption)
        .foregroundStyle(.tertiary)
        .accessibilityHidden(true)
      FileTypeIconView(fileTypeId: item.id)
        .frame(
          width: BetterMenuShared.menuIconSize.width,
          height: BetterMenuShared.menuIconSize.height
        )

      Text(item.title)
        .font(.callout)
        .lineLimit(1)
        .foregroundStyle(.primary)

      Spacer()

    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .frame(height: 36)
    .padding(.horizontal, 14)
    .contentShape(Rectangle())
  }
}
