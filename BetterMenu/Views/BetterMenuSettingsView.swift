import SwiftUI

// MARK: - 设置页分类

enum SettingsPage: String, CaseIterable, Identifiable {
  case general
  case fileTypes
  case permissions
  case about
  // 追加页面以保留原有的 ⌘1–⌘4 快捷键。
  case actions
  case templates
  case backup

  var id: String { rawValue }

  var title: String {
    switch self {
    case .general: return "通用设置"
    case .actions: return "右键菜单"
    case .templates: return "文件模板"
    case .backup: return "配置备份"
    case .permissions: return "权限与扩展"
    case .fileTypes: return "新建文件类型"
    case .about: return "关于"
    }
  }

  var systemImage: String {
    switch self {
    case .general: return "gearshape"
    case .actions: return "menubar.rectangle"
    case .templates: return "doc.on.doc"
    case .backup: return "externaldrive"
    case .permissions: return "puzzlepiece.extension"
    case .fileTypes: return "doc.text"
    case .about: return "info.circle"
    }
  }
}

// MARK: - 设置主界面

enum SettingsScrollTarget {
  case top
  case menuPreview
}

struct BetterMenuSettingsView: View {
  @ObservedObject private var model: BetterMenuSettingsModel
  @State private var selection: SettingsPage?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private let sidebarWidth: CGFloat = 184
  private let detailMaxWidth: CGFloat = 920

  init(model: BetterMenuSettingsModel) {
    _model = ObservedObject(wrappedValue: model)
    _selection = State(initialValue: model.extensionStatus.isConfirmed ? .general : .permissions)
  }

  var body: some View {
    HStack(spacing: 0) {
      sidebar
        .frame(width: sidebarWidth)
        .fixedSize(horizontal: true, vertical: false)
      Divider()
      ScrollViewReader { proxy in
        ScrollView {
          selectedPage(proxy)
            .padding(.horizontal, 28)
            .padding(.top, 38)
            .padding(.bottom, 28)
            .id(SettingsScrollTarget.top)
            .frame(maxWidth: detailMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .coordinateSpace(name: "settingsDetail")
      }
      .frame(minWidth: 0, maxWidth: .infinity)
      .id(selection)
      .transition(.opacity)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selection)
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if let error = model.saveError {
          HStack {
            Label("设置未保存", systemImage: "exclamationmark.triangle.fill")
              .foregroundStyle(.orange)
            Text(error).font(.callout).lineLimit(2).help(error)
            Spacer()
            Button("重试", action: model.retrySave)
          }
          .padding(12)
          .background(.regularMaterial)
        }
      }
      .safeAreaInset(edge: .bottom) {
        if let removal = model.removal {
          HStack(spacing: 14) {
            Text("已移除「\(removal.title)」").lineLimit(1)
            Button("撤销") {
              model.finishRemoval(id: removal.id, undo: true)
            }
            .buttonStyle(.link)
          }
          .padding(.horizontal, 16)
          .padding(.vertical, 10)
          .background(.regularMaterial, in: Capsule())
          .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
          .padding(.bottom, 12)
          .task(id: removal.id) {
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { model.finishRemoval(id: removal.id, undo: false) }
          }
        }
      }
      .scrollIndicators(.automatic)
      .frame(
        maxWidth: .infinity,
        maxHeight: .infinity,
        alignment: .topLeading
      )
      .scrollContentBackground(.hidden)
      .background {
        Color(nsColor: .windowBackgroundColor)
          .overlay(Color.secondary.opacity(0.035))
          .gesture(WindowDragGesture())
      }
    }
    .frame(minWidth: 750, minHeight: 550)
    .ignoresSafeArea()
    .environmentObject(model)
    .background {
      ForEach(Array(SettingsPage.allCases.enumerated()), id: \.offset) { index, page in
        Button(page.title) { selection = page }
          .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
          .opacity(0)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
    }
  }

  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 9) {
        Image("AppLogo")
          .resizable()
          .scaledToFit()
          .frame(width: 34, height: 34)
          .accessibilityHidden(true)
        Text("BetterMenu")
          .font(.system(size: 17, weight: .semibold))
      }
      .padding(.horizontal, 17)
      .padding(.top, 40)
      .padding(.bottom, 10)

      List(selection: $selection) {
        Section("常规") {
          navigationRows([.general, .actions, .fileTypes])
        }
        Section("管理") {
          navigationRows([.templates, .backup, .permissions])
        }
        Section {
          navigationRows([.about])
        }
      }
      .listStyle(.sidebar)
      .scrollContentBackground(.hidden)
      .padding(.horizontal, 4)

      Divider()
        .padding(.horizontal, 16)
      Button {
        selection = .permissions
      } label: {
        HStack(spacing: 8) {
          Image(
            systemName: model.extensionStatus.isConfirmed
              ? "checkmark.circle.fill" : "exclamationmark.circle"
          )
          .foregroundStyle(model.extensionStatus.tint)
          Text(model.extensionStatus.isConfirmed ? "扩展已启用" : "扩展待启用")
          Spacer()
          Image(systemName: "chevron.right")
            .font(.caption2)
        }
        .font(.callout)
        .padding(16)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help("查看访达扩展状态")
    }
    .background(.regularMaterial)
  }

  private func navigationRows(_ pages: [SettingsPage]) -> some View {
    ForEach(pages) { page in
      Label(page.title, systemImage: page.systemImage)
        .font(.body.weight(selection == page ? .semibold : .regular))
        .padding(.vertical, 5)
        .tag(page)
    }
  }

  @ViewBuilder
  private func selectedPage(_ proxy: ScrollViewProxy) -> some View {
    switch selection ?? .general {
    case .general:
      GeneralSettingsPage { selection = $0 }
    case .actions:
      ActionsPage(proxy: proxy)
    case .templates:
      TemplatesPage()
    case .backup:
      BackupPage()
    case .permissions:
      PermissionsPage()
    case .fileTypes:
      FileTypesPage(proxy: proxy)
    case .about:
      AboutPage()
    }
  }
}
