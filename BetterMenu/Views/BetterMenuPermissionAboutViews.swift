import SwiftUI

// MARK: - 权限与扩展管理页面

struct PermissionsPage: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      PageHeader(title: "权限与扩展", subtitle: "管理访达扩展，并在需要时重新载入右键菜单。")
      PermissionStatusCard()
      FinderRestartCard()
    }
  }
}

struct PermissionStatusCard: View {
  @State private var lastCheck: Date?
  @EnvironmentObject private var model: BetterMenuSettingsModel

  var body: some View {
    let status = model.extensionStatus

    SettingsSection {
      HStack {
        SettingsSymbol(name: "puzzlepiece.extension", tint: status.tint)
        Text("访达扩展")
          .font(.headline)
        Spacer()
        Label(
          status.badgeTitle,
          systemImage: status.isConfirmed ? "checkmark.circle" : "exclamationmark.circle"
        )
        .font(.callout.weight(.medium))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(status.backgroundTint, in: Capsule())
      }

      if status.isConfirmed {
        Text(status.description)
          .foregroundStyle(.secondary)
      } else {
        VStack(alignment: .leading, spacing: 9) {
          Label("打开系统设置中的「登录项与扩展」。", systemImage: "1.circle")
          Label("找到「访达」扩展，打开 BetterMenu。", systemImage: "2.circle")
          Label("返回这里确认状态，再到访达中右键试用。", systemImage: "3.circle")
        }
      }

      Divider()
      HStack(spacing: 10) {
        if status.isConfirmed {
          Button("打开扩展设置", action: model.openExtensionSettings)
        } else {
          Button("打开扩展设置", action: model.openExtensionSettings)
            .buttonStyle(.borderedProminent)
        }
        Button("重新检查") {
          model.refreshExtensionStatus()
          lastCheck = Date()
        }
        if let lastCheck {
          Spacer()
          Text("已检查 \(lastCheck.formatted(date: .omitted, time: .standard))")
            .font(.callout.monospacedDigit())
            .foregroundStyle(.secondary)
        }
      }
    }
  }
}

struct FinderRestartCard: View {
  @EnvironmentObject private var model: BetterMenuSettingsModel

  var body: some View {
    SettingsSection {
      HStack(spacing: 12) {
        SettingsSymbol(name: "arrow.clockwise")
        SettingsRowHeader(title: "重新载入菜单", subtitle: "如果右键菜单未更新，可重启访达以载入扩展。")
        Spacer()
        Button(model.isRestartingFinder ? "正在重启…" : "重启访达", action: model.restartFinder)
          .disabled(model.isRestartingFinder)
      }
    }
  }
}

// MARK: - 关于页面

struct AboutPage: View {
  @EnvironmentObject private var model: BetterMenuSettingsModel
  private let projectUrl = URL(string: "https://github.com/zombieht/BetterMenu")

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      PageHeader(title: "关于", subtitle: "")
      VStack(spacing: 10) {
        Image("AppLogo")
          .resizable()
          .scaledToFit()
          .frame(width: 80, height: 80)
          .accessibilityHidden(true)
        Text("BetterMenu")
          .font(.system(size: 28, weight: .bold))
        Text("访达右键菜单增强工具")
          .foregroundStyle(.secondary)
        HStack(spacing: 12) {
          Text("版本 \(model.appVersion)")
            .foregroundStyle(.secondary)
          Button("检查更新") {
            AppDelegate.shared?.checkForUpdates()
          }
        }
        .padding(.top, 6)
      }
      .padding(.vertical, 28)
      .frame(maxWidth: .infinity)
      .background(
        LinearGradient(
          colors: [.accentColor.opacity(0.13), .accentColor.opacity(0.03)],
          startPoint: .topLeading, endPoint: .bottomTrailing
        ), in: RoundedRectangle(cornerRadius: 16)
      )

      SettingsSection {
        HStack(spacing: 12) {
          SettingsSymbol(name: "chevron.left.forwardslash.chevron.right")
          SettingsRowHeader(title: "开源项目", subtitle: "在 GitHub 查看源码、版本记录和已知问题。")
          Spacer()
          if let projectUrl {
            Link(destination: projectUrl) {
              Label("开源主页", systemImage: "arrow.up.right")
            }
          }
        }
        Divider()
        SettingsRowHeader(
          title: "使用声明", subtitle: "BetterMenu 是免费开源项目，请在遵守相关法律法规与开源协议的前提下使用。")
      }
    }
  }
}
