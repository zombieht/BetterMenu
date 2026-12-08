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
  @State private var selection: SettingsPage? = .general
  private let sidebarWidth: CGFloat = 184
  private let detailMinWidth: CGFloat = 566
  private let detailMaxWidth: CGFloat = 920

  init(model: BetterMenuSettingsModel) {
    _model = ObservedObject(wrappedValue: model)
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
      .id(selection)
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
    .ignoresSafeArea()
    .environmentObject(model)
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
      FileTypesPage()
    case .about:
      AboutPage()
    }
  }
}
