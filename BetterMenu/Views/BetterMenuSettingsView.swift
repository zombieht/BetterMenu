import SwiftUI

// MARK: - 设置页分类

enum SettingsPage: String, CaseIterable, Identifiable {
  case general
  case fileTypes
  case permissions
  case about

  var id: String { rawValue }

  var title: String {
    switch self {
    case .general: return "通用"
    case .permissions: return "权限与扩展"
    case .fileTypes: return "新建文件类型"
    case .about: return "关于"
    }
  }

  var systemImage: String {
    switch self {
    case .general: return "gearshape"
    case .permissions: return "puzzlepiece.extension"
    case .fileTypes: return "doc.text"
    case .about: return "info.circle"
    }
  }
}

// MARK: - 设置主界面

struct BetterMenuSettingsView: View {
  @ObservedObject private var model: BetterMenuSettingsModel
  @State private var selection: SettingsPage?
  @State private var wideFileTypes = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private let sidebarWidth: CGFloat = 184
  private let detailMinWidth: CGFloat = 566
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
      ScrollView {
        selectedPage
          .padding(.horizontal, 28)
          .padding(.top, 38)
          .padding(.bottom, 28)
          .frame(maxWidth: detailMaxWidth, alignment: .leading)
          .frame(maxWidth: .infinity, alignment: .center)
      }
      .frame(minWidth: 0, maxWidth: .infinity)
      .id(selection)
      .transition(.opacity)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selection)
      .safeAreaInset(edge: .bottom) {
        if let removal = model.removal {
          HStack(spacing: 14) {
            Text("已移除「\(removal.title)」").lineLimit(1)
            Button("撤销") {
              removal.restore()
              model.removal = nil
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
            if !Task.isCancelled, model.removal?.id == removal.id { model.removal = nil }
          }
        }
      }
      .scrollIndicators(.automatic)
      .frame(
        minWidth: detailMinWidth,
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
    .frame(minWidth: sidebarWidth + detailMinWidth, minHeight: 550)
    .onGeometryChange(for: Bool.self) { geometry in
      // 以窗口可用宽度为准，避免双栏自身的最小宽度阻止布局收起。
      geometry.size.width - sidebarWidth - 56 >= 648
    } action: {
      wideFileTypes = $0
    }
    .ignoresSafeArea()
    .environmentObject(model)
    .background {
      ForEach(Array(SettingsPage.allCases.enumerated()), id: \.offset) { index, page in
        Button(page.title) { selection = page }
          .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
          .opacity(0)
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
          .frame(width: 38, height: 38)
          .accessibilityHidden(true)
        Text("BetterMenu")
          .font(.system(size: 18, weight: .bold))
      }
      .padding(.horizontal, 17)
      .padding(.top, 40)
      .padding(.bottom, 18)

      List(SettingsPage.allCases, selection: $selection) { page in
        Label(page.title, systemImage: page.systemImage)
          .font(.body.weight(selection == page ? .semibold : .regular))
          .padding(.vertical, 6)
          .tag(page)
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

  @ViewBuilder
  private var selectedPage: some View {
    switch selection ?? .general {
    case .general:
      GeneralSettingsPage()
    case .permissions:
      PermissionsPage()
    case .fileTypes:
      FileTypesPage(wide: wideFileTypes)
    case .about:
      AboutPage()
    }
  }
}
