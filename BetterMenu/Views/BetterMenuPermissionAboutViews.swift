import SwiftUI

// MARK: - 权限与扩展管理页面

struct PermissionsPage: View {
  let repair: () -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      PageHeader(title: "权限与扩展", subtitle: "管理访达扩展，并在需要时重新载入右键菜单。")
      PermissionStatusCard()
      SettingsDiagnosticsCard(repair: repair)
      FinderRestartCard()
    }
  }
}

struct PermissionStatusCard: View {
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
      }
    }
  }
}

private struct SettingsDiagnosticsCard: View {
  let repair: () -> Void
  @State private var broken: [String] = []
  @EnvironmentObject private var model: BetterMenuSettingsModel
  @State private var matchesDisk = false
  @State private var cacheReady = false
  @State private var checking = true
  @State private var checkID = UUID()
  @State private var lastCheck: Date?

  var body: some View {
    SettingsSection {
      HStack {
        Text("运行状态").font(.headline)
        Spacer()
        if let lastCheck {
          Text("已检查 \(lastCheck.formatted(date: .omitted, time: .standard))")
            .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }
        Button(checking ? "检查中…" : "重新检查") {
          checkID = UUID()
        }.disabled(checking)
      }
      Group {
        HStack {
          Label("共享配置", systemImage: "doc.text")
          Spacer()
          if checking {
            Text("检查中…").foregroundStyle(.secondary)
          } else if model.saveError != nil || model.hasPendingChanges {
            Text(model.saveError == nil ? "等待保存" : "保存失败").foregroundStyle(.orange)
          } else if !broken.isEmpty {
            Text("模板异常 · " + broken.joined(separator: "、")).foregroundStyle(.orange).lineLimit(2)
            Button("修复模板", action: repair)
          } else if matchesDisk {
            Text("与当前设置一致").foregroundStyle(.secondary)
          } else {
            Text("缺失或不一致").foregroundStyle(.orange)
            Button("重新保存") {
              model.retrySave()
              checkID = UUID()
            }
          }
        }
        HStack {
          Label("菜单图标缓存", systemImage: "photo")
          Spacer()
          Text(checking ? "检查中…" : cacheReady ? "可读取" : "未找到可用缓存").foregroundStyle(.secondary)
          if !cacheReady && !checking {
            Button("重建") {
              model.rebuildIcons()
              checkID = UUID()
            }
          }
        }
        HStack {
          Label("登录时启动", systemImage: "power")
          Spacer()
          Text(model.launchAtLogin ? "已开启" : "已关闭").foregroundStyle(.secondary)
        }
      }
      .disabled(checking)
      .opacity(checking ? 0.45 : 1)
      Text("共享配置检查会对比磁盘内容，无法确认访达是否已载入最新菜单。")
        .font(.callout).foregroundStyle(.secondary)
    }
    .task(id: checkID) {
      checking = true
      model.refreshExtensionStatus()
      let snapshot = model.snapshot
      broken = await Task.detached(priority: .utility) {
        let summaries = snapshot.summaries()
        return snapshot.types.filter { summaries[$0.id]?.failed == true }.map(\.title)
      }.value
      for attempt in 0..<4 {
        if attempt > 0 { try? await Task.sleep(for: .milliseconds(350)) }
        guard !Task.isCancelled else { return }
        matchesDisk = model.metadataMatchesDisk()
        let readable = await Task.detached(priority: .utility) {
          guard let data = try? Data(contentsOf: BetterMenuShared.iconCacheUrl),
            let icons = try? PropertyListDecoder().decode([String: Data].self, from: data)
          else { return false }
          return icons.values.contains { !$0.isEmpty }
        }.value
        guard !Task.isCancelled else { return }
        cacheReady = readable
        if cacheReady && !model.hasPendingChanges { break }
      }
      lastCheck = Date()
      checking = false
    }
    .onChange(of: model.hasPendingChanges) {
      if !model.hasPendingChanges { checkID = UUID() }
    }
    .onChange(of: model.saveError) {
      if model.saveError == nil { checkID = UUID() }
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
