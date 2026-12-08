import SwiftUI

// MARK: - 设置页共享组件

struct PageHeader: View {
  let title: String
  let subtitle: String

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title)
        .font(.system(size: 26, weight: .bold))
        .accessibilityAddTraits(.isHeader)
      if !subtitle.isEmpty {
        Text(subtitle)
          .font(.callout)
          .foregroundStyle(.secondary)
      }
    }
  }
}

struct SettingsRowHeader: View {
  let title: String
  let subtitle: String

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title)
        .font(.headline)
      Text(subtitle)
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct SettingsSection<Content: View>: View {
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      content
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
    .overlay {
      RoundedRectangle(cornerRadius: 14)
        .strokeBorder(.quaternary, lineWidth: 1)
    }
  }
}

struct SettingsSymbol: View {
  let name: String
  var tint: Color = .accentColor

  var body: some View {
    Image(systemName: name)
      .font(.system(size: 16, weight: .medium))
      .foregroundStyle(tint)
      .frame(width: 34, height: 34)
      .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
      .accessibilityHidden(true)
  }
}

// MARK: - 自适应水平流式布局

/// 让自定义后缀标签以紧凑间距自动折行排布，避免传统网格布局造成过大间距。
struct FlowLayout: Layout {
  var spacing: CGFloat = 8

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let result = FlowResult(in: proposal.width ?? 0, subviews: subviews, spacing: spacing)
    return result.size
  }

  func placeSubviews(
    in bounds: CGRect,
    proposal: ProposedViewSize,
    subviews: Subviews,
    cache: inout ()
  ) {
    let result = FlowResult(in: bounds.width, subviews: subviews, spacing: spacing)
    for (index, subview) in subviews.enumerated() {
      let point = result.positions[index]
      subview.place(
        at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
        proposal: .unspecified
      )
    }
  }

  /// 内部辅助计算结构体，用于编排元素位置与换行高度。
  private struct FlowResult {
    var size: CGSize = .zero
    var positions: [CGPoint] = []

    init(in maxWidth: CGFloat, subviews: LayoutSubviews, spacing: CGFloat) {
      var currentX: CGFloat = 0
      var currentY: CGFloat = 0
      var lineHeight: CGFloat = 0
      var width: CGFloat = 0

      for subview in subviews {
        let size = subview.sizeThatFits(.unspecified)
        if currentX + size.width > maxWidth && currentX > 0 {
          currentX = 0
          currentY += lineHeight + spacing
          lineHeight = 0
        }
        positions.append(CGPoint(x: currentX, y: currentY))
        lineHeight = max(lineHeight, size.height)
        currentX += size.width + spacing
        width = max(width, currentX)
      }
      size = CGSize(width: max(0, width - spacing), height: currentY + lineHeight)
    }
  }
}
