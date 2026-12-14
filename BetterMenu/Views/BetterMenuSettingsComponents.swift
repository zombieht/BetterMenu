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
  @Environment(\.colorScheme) private var scheme
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      content
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      scheme == .dark ? Color.white.opacity(0.055) : Color(nsColor: .controlBackgroundColor),
      in: RoundedRectangle(cornerRadius: 14)
    )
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

// MARK: - 列表排序

struct ReorderHandle: View {
  var body: some View {
    Image(systemName: "line.3.horizontal")
      .font(.system(size: 12, weight: .medium))
      .foregroundStyle(.secondary)
      .frame(width: 18, height: 24)
      .contentShape(Rectangle())
      .onHover { inside in
        if inside { NSCursor.openHand.set() } else { NSCursor.arrow.set() }
      }
      .accessibilityHidden(true)
  }
}

struct ReorderRow: ViewModifier {
  let id: String
  let ids: [String]
  let rowHeight: CGFloat
  @Binding var target: String?
  let move: (IndexSet, Int) -> Void
  @GestureState private var dragging = false

  private func destination(from index: Int, translation: CGFloat) -> Int {
    let offset = Int((translation / rowHeight).rounded())
    return min(ids.count - 1, max(0, index + offset))
  }

  @Binding var selection: String?
  @FocusState private var focused: Bool

  func body(content: Content) -> some View {
    content
      .contentShape(Rectangle())
      .background(
        Color.accentColor.opacity(selection == id ? 0.19 : 0),
        in: RoundedRectangle(cornerRadius: 7)
      )
      .overlay {
        if target == id {
          RoundedRectangle(cornerRadius: 7).strokeBorder(Color.accentColor, lineWidth: 2)
            .allowsHitTesting(false)
        }
      }
      .focusable()
      .focused($focused)
      .onTapGesture {
        focused = true
        selection = id
      }
      .onChange(of: focused) { if focused { selection = id } }
      .onChange(of: selection) { if selection == id { focused = true } }
      .onKeyPress(keys: [.upArrow, .downArrow]) { press in
        guard let index = ids.firstIndex(of: id) else { return .ignored }
        let next = index + (press.key == .upArrow ? -1 : 1)
        if ids.indices.contains(next) {
          if press.modifiers.contains(.option) {
            move(IndexSet(integer: index), next > index ? next + 1 : next)
          } else {
            selection = ids[next]
          }
        }
        return .handled
      }
      .gesture(
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
          .updating($dragging) { _, active, _ in active = true }
          .onChanged { value in
            guard let index = ids.firstIndex(of: id) else { return }
            target = ids[destination(from: index, translation: value.translation.height)]
            NSCursor.closedHand.set()
          }
          .onEnded { value in
            guard let index = ids.firstIndex(of: id) else { return }
            let next = destination(from: index, translation: value.translation.height)
            guard index != next else { return }
            selection = id
            move(IndexSet(integer: index), next > index ? next + 1 : next)
          }
      )
      .onChange(of: dragging) {
        if !dragging {
          target = nil
          NSCursor.arrow.set()
        }
      }
  }
}
