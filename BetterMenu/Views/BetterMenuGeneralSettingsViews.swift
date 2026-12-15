import Cocoa
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 通用设置页面

struct GeneralSettingsPage: View {
  let navigate: (SettingsPage) -> Void
  @EnvironmentObject private var model: BetterMenuSettingsModel

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      PageHeader(title: "通用设置", subtitle: "设置启动方式和应用图标的位置。")

      SettingsSection {
        HStack(spacing: 12) {
          SettingsSymbol(name: "power")
          SettingsRowHeader(title: "登录时启动", subtitle: "登录 Mac 时自动打开 BetterMenu。")
          Spacer()
          Toggle("登录时启动", isOn: $model.launchAtLogin)
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        Divider()
        DisplayModeSettingsRow()
      }

      VStack(alignment: .leading, spacing: 10) {
        Text("访达菜单").font(.headline)
        SettingsSection {
          shortcut(.actions, detail: "已启用 \(model.actions.filter(\.isEnabled).count) 项操作")
          Divider().padding(.leading, 46)
          shortcut(.fileTypes, detail: "\(model.menuPreviewItems.count) 种格式")
          Divider().padding(.leading, 46)
          shortcut(.templates, detail: "\(model.templateIDs.count) 个自定义模板")
        }
      }
    }
  }

  private func shortcut(_ page: SettingsPage, detail: String) -> some View {
    Button {
      navigate(page)
    } label: {
      HStack(spacing: 12) {
        SettingsSymbol(name: page.systemImage, tint: .secondary)
        Text(page.title).fontWeight(.medium)
        Spacer()
        Text(detail).foregroundStyle(.secondary)
        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(
          .tertiary)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

// MARK: - 显示模式设置行

struct DisplayModeSettingsRow: View {
  @EnvironmentObject private var model: BetterMenuSettingsModel

  var body: some View {
    HStack(spacing: 12) {
      SettingsSymbol(name: "menubar.rectangle")
      SettingsRowHeader(title: "图标位置", subtitle: "从菜单栏或程序坞打开设置。")
      Spacer()
      Picker("图标位置", selection: displayModeBinding) {
        ForEach(BetterMenuDisplayMode.allCases) { mode in
          Text(mode.title).tag(mode)
        }
      }
      .labelsHidden()
      .pickerStyle(.menu)
      .fixedSize()
    }
  }

  private var displayModeBinding: Binding<BetterMenuDisplayMode> {
    Binding(
      get: { model.displayMode },
      set: { model.requestDisplayModeChange($0) }
    )
  }
}

// MARK: - 右键快捷操作设置

struct ActionsPage: View {
  @State private var selectedAction: String?
  let proxy: ScrollViewProxy
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @EnvironmentObject private var model: BetterMenuSettingsModel

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack(spacing: 10) {
        PageHeader(
          title: "右键菜单", subtitle: "已启用 \(model.actions.filter(\.isEnabled).count) 项，拖动可调整顺序。")
        Spacer(minLength: 8)
        Menu {
          Menu("新建文件", systemImage: "doc.badge.plus") {
            if model.menuPreviewItems.isEmpty { Text("未启用新建文件类型") }
            ForEach(model.menuPreviewItems) { item in
              Label {
                Text(item.title)
              } icon: {
                FileTypeIconView(fileTypeId: item.id)
              }
            }
          }
          ForEach(model.actions.filter(\.isEnabled)) { action in
            if action.id == "sendFile" {
              Menu(action.title, systemImage: action.iconName) {
                Text("隔空投送")
                Text("其他目标取决于已连接的设备")
              }
            } else {
              Button {
                selectedAction = action.id
                proxy.scrollTo(action.id)
              } label: {
                Label {
                  Text(action.title)
                } icon: {
                  ActionIconView(action: action, isInstalled: model.isActionInstalled(action.id))
                }
              }
            }
          }
        } label: {
          Label("预览菜单", systemImage: "eye")
        }
        .fixedSize()
        .help("预览选中文件时的菜单。点选快捷操作可定位设置，不会执行操作。")
        addActionMenu
      }

      SettingsSection {
        ReorderList(
          items: { model.actions }, rowHeight: 54, proxy: proxy, selection: $selectedAction,
          move: model.moveAction
        ) { action in
          FinderActionSettingsRow(
            action: action,
            isEnabled: actionEnabledBinding(for: action),
            isInstalled: model.isActionInstalled(action.id),
            onRemove: canRemove(action)
              ? {
                model.removeEditorAction(id: action.id)
              } : nil
          )
          .overlay(alignment: .bottom) {
            if action.id != model.actions.last?.id { Divider().padding(.leading, 64) }
          }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: model.actions.map(\.id))

      }
      Label("选中后按 ⌥↑ 或 ⌥↓ 排序，右键可移到首尾。", systemImage: "keyboard")
        .font(.callout).foregroundStyle(.secondary)
    }
  }

  private var addActionMenu: some View {
    Menu {
      if !model.installedEditorsToImport.isEmpty {
        Section("推荐工具（已安装）") {
          ForEach(model.installedEditorsToImport, id: \.idString) { editor in
            Button(editor.name) {
              model.addEditorAction(editor)
            }
          }
        }
      }

      if !model.uninstalledEditorsToImport.isEmpty {
        Section("推荐工具（未检测到）") {
          ForEach(model.uninstalledEditorsToImport, id: \.idString) { editor in
            Button("\(editor.name) (未检测到)") {
              model.addEditorAction(editor)
            }
          }
        }
      }

      Divider()

      Button {
        selectCustomAppFromDisk()
      } label: {
        Label("从磁盘手动选择...", systemImage: "folder")
      }
    } label: {
      Label("添加应用", systemImage: "plus")
        .font(.callout.weight(.medium))
    }
    .menuStyle(.button)
    .buttonStyle(.borderedProminent)
    .fixedSize()
  }

  private func actionEnabledBinding(for action: FinderAction) -> Binding<Bool> {
    Binding(
      get: { model.actions.first(where: { $0.id == action.id })?.isEnabled ?? false },
      set: { newValue in
        guard let index = model.actions.firstIndex(where: { $0.id == action.id }) else { return }
        model.actions[index].isEnabled = newValue
      }
    )
  }

  private func canRemove(_ action: FinderAction) -> Bool {
    !requiredSharedActions.contains(where: { $0.id == action.id })
  }

  /// 弹出原生打开面板让用户手动选择可添加到 Finder 右键菜单的应用程序。
  private func selectCustomAppFromDisk() {
    let openPanel = NSOpenPanel()
    openPanel.title = "选择应用程序"
    openPanel.allowedContentTypes = [.application]
    openPanel.allowsMultipleSelection = false
    openPanel.canChooseDirectories = false
    openPanel.canChooseFiles = true
    openPanel.directoryURL = URL(fileURLWithPath: "/Applications")

    openPanel.begin { response in
      guard response == .OK, let url = openPanel.url else { return }
      _ = model.addCustomApplicationAction(fromUrl: url)
    }
  }
}

// MARK: - 动态快捷操作图标组件

struct ActionIconView: View {
  let action: FinderAction
  let isInstalled: Bool

  var body: some View {
    if requiredSharedActions.contains(where: { $0.id == action.id }) {
      Image(systemName: action.iconName)
        .font(.system(size: 15, weight: .regular))
        .symbolRenderingMode(.monochrome)
        .foregroundStyle(
          action.id == "terminal" ? Color.indigo : action.id == "copyPath" ? .teal : .blue
        )
        .frame(width: 24, height: 30)
    } else if let image = getAppIcon(for: action.id) {
      Image(nsImage: image)
        .resizable()
        .aspectRatio(contentMode: .fit)
        .frame(width: 22, height: 22)
        .opacity(isInstalled ? 1.0 : 0.5)
        .frame(width: 24, height: 30)
    } else {
      Image(systemName: action.iconName)
        .font(.system(size: 15, weight: .regular))
        .symbolRenderingMode(.monochrome)
        .foregroundStyle(isInstalled ? .primary : .secondary)
        .frame(width: 24, height: 30)
    }
  }

  private func getAppIcon(for id: String) -> NSImage? {
    let appUrl: URL?
    if let editor = BetterMenuShared.supportedEditors.first(where: { $0.idString == id }) {
      appUrl =
        editor.bundleIds.lazy.compactMap {
          NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
        }.first
    } else {
      appUrl = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
    }

    guard let appUrl else { return nil }
    return NSWorkspace.shared.icon(forFile: appUrl.path)
  }
}

// MARK: - Finder 快捷操作行

struct FinderActionSettingsRow: View {
  @EnvironmentObject private var model: BetterMenuSettingsModel
  let action: FinderAction
  @Binding var isEnabled: Bool
  let isInstalled: Bool
  var onRemove: (() -> Void)? = nil

  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      ReorderHandle()
      ActionIconView(action: action, isInstalled: isInstalled)
        .opacity(isEnabled ? 1 : 0.5)

      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(action.title)
            .font(.callout.weight(.medium))
            .foregroundStyle(isInstalled && isEnabled ? .primary : .secondary)
            .lineLimit(1)
          if !isInstalled {
            Text("未检测到")
              .font(.system(size: 10))
              .foregroundStyle(.secondary)
              .padding(.horizontal, 4)
              .padding(.vertical, 1)
              .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
          }
        }
        Text(description)
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .help(description)
      }

      Spacer(minLength: 12)

      if let onRemove {
        Button(action: onRemove) {
          Image(systemName: "trash")
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("移除\(action.title)")
        .help("移除此应用")
      }

      if action.id == "terminal" && isEnabled {
        let installed = model.installedTerminals
        Picker("默认终端", selection: $model.terminalType) {
          if !installed.contains(where: { $0.id == model.terminalType }) {
            let name =
              TerminalApp.knownTerminals.first { $0.id == model.terminalType }?.name ?? "终端"
            Text("\(name)（未检测到）").tag(model.terminalType)
          }
          ForEach(installed) { app in
            Text(app.name).tag(app.id)
          }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
      }

      Toggle(action.title, isOn: $isEnabled)
        .labelsHidden()
        .toggleStyle(.switch)
        .controlSize(.small)

    }
    .frame(height: 54)
    .padding(.horizontal, 4)
    .contentShape(Rectangle())
    .accessibilityElement(children: .contain)
  }

  private var description: String {
    switch action.id {
    case "terminal":
      return "在当前 Finder 目录启动终端。"
    case "copyPath":
      return "复制当前目录或选中项目路径。"
    case "sendFile":
      return "发送到隔空投送、移动硬盘、U 盘或网络共享卷。"
    default:
      return editorDescription ?? "在当前 Finder 目录中打开。"
    }
  }

  private var editorDescription: String? {
    if let editor = BetterMenuShared.supportedEditors.first(where: { $0.idString == action.id }) {
      return "用 \(editor.name) 打开当前位置。"
    }

    guard
      let appUrl = NSWorkspace.shared.urlForApplication(withBundleIdentifier: action.id),
      let bundle = Bundle(url: appUrl)
    else {
      return nil
    }

    let name =
      bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
      ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
      ?? appUrl.deletingPathExtension().lastPathComponent
    return "用 \(name) 打开当前位置。"
  }
}
