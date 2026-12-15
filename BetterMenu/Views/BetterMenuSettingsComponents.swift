import SwiftUI

// MARK: - 设置页共享组件

struct PageHeader: View {
  let title: String
  let subtitle: String

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title)
        .font(.system(size: 24, weight: .bold))
        .accessibilityAddTraits(.isHeader)
      if !subtitle.isEmpty {
        Text(subtitle)
          .font(.callout)
          .foregroundStyle(.secondary)
      }
    }
  }
}

struct SettingsSearchField: View {
  @Binding var text: String
  let prompt: String

  var body: some View {
    HStack(spacing: 7) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField(prompt, text: $text).textFieldStyle(.plain)
      if !text.isEmpty {
        Button("清除搜索", systemImage: "xmark.circle.fill") { text = "" }
          .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
      }
    }
    .padding(.horizontal, 10)
    .frame(height: 30)
    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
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
      in: RoundedRectangle(cornerRadius: 12)
    )
    .overlay {
      RoundedRectangle(cornerRadius: 12)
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

/// 所有坐标都以列表顶部为原点，滚动时指针即使不动也会对应到新行。
struct ReorderPosition: Equatable {
  let count: Int
  let rowHeight: CGFloat
  let y: CGFloat
  let visible: CGRect

  var destination: Int {
    // 指针拖出视口时，落点停在可见边缘，不跳过尚未滚入的行。
    let clamped = visible.isEmpty ? y : max(visible.minY, min(y, visible.maxY.nextDown))
    return max(0, min(count - 1, Int(floor(clamped / rowHeight))))
  }

  /// 向下移动时插在目标行之后，向上移动时插在目标行之前。
  func insertionIndex(from source: Int) -> Int? {
    guard (0..<count).contains(source), source != destination else { return nil }
    return destination > source ? destination + 1 : destination
  }

  /// 每次只露出下一行，由滚动后的可见区域触发下一步。
  var scrollIndex: Int? {
    guard count > 0, visible.height > 0, visible.maxY > 0,
      visible.minY < CGFloat(count) * rowHeight
    else { return nil }
    let edge = min(24, visible.height / 3)
    if y < visible.minY + edge, visible.minY > 0.5 {
      return max(0, Int(ceil(visible.minY / rowHeight)) - 1)
    }
    if y > visible.maxY - edge, visible.maxY < CGFloat(count) * rowHeight - 0.5 {
      return min(count - 1, Int(floor(visible.maxY / rowHeight)))
    }
    return nil
  }
}

private struct ReorderLayoutInfo: Equatable {
  var top: CGFloat = 0
  var visible: CGRect = .zero
}

struct ReorderList<Item: Identifiable, Row: View>: View where Item.ID == String {
  let items: () -> [Item]
  let rowHeight: CGFloat
  let proxy: ScrollViewProxy
  @Binding var selection: String?
  let move: (IndexSet, Int) -> Void
  @ViewBuilder let row: (Item) -> Row

  @State private var layout = ReorderLayoutInfo()
  private struct DragState {
    let id: String
    let y: CGFloat
  }

  @GestureState private var drag: DragState?
  @State private var hovered: String?
  @State private var keyboardFocus = false
  @Environment(\.colorSchemeContrast) private var contrast
  @FocusState private var focused: String?

  private func background(for id: String) -> Color {
    if (drag?.id ?? selection) == id {
      return .accentColor.opacity(contrast == .increased ? 0.22 : 0.12)
    }
    return drag == nil && hovered == id ? .primary.opacity(0.045) : .clear
  }

  private func position(at y: CGFloat, count: Int) -> ReorderPosition {
    ReorderPosition(
      count: count, rowHeight: rowHeight, y: y - layout.top,
      visible: layout.visible)
  }

  var body: some View {
    let rows = items()
    let ids = rows.map(\.id)
    let target = drag.map { position(at: $0.y, count: ids.count) }
    let insertion = drag.flatMap { ids.firstIndex(of: $0.id) }.flatMap {
      target?.insertionIndex(from: $0)
    }
    let scrollID = target?.scrollIndex.map { ids[$0] }
    VStack(spacing: 0) {
      ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
        row(item)
          .frame(height: rowHeight)
          .contentShape(Rectangle())
          .background(background(for: item.id), in: RoundedRectangle(cornerRadius: 7))
          .overlay(alignment: .leading) {
            if keyboardFocus && focused == item.id && drag == nil {
              Capsule().fill(Color.accentColor)
                .frame(width: 3, height: rowHeight * 0.5)
                .padding(.leading, 2)
                .allowsHitTesting(false)
            }
          }
          .onHover { inside in
            if inside { hovered = item.id } else if hovered == item.id { hovered = nil }
          }
          .focusable()
          .focusEffectDisabled()
          .focused($focused, equals: item.id)
          .accessibilityAddTraits(selection == item.id ? .isSelected : [])
          .onTapGesture {
            keyboardFocus = false
            focused = item.id
            selection = item.id
          }
          .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
            // macOS 连续按键可能复用上一次的处理闭包，按稳定 ID 查询实时位置。
            let ids = items().map(\.id)
            guard let index = ids.firstIndex(of: item.id) else { return .ignored }
            keyboardFocus = true
            let step = press.key == .upArrow ? -1 : 1
            let next =
              press.modifiers.contains(.command)
              ? (step < 0 ? 0 : ids.count - 1) : index + step
            guard ids.indices.contains(next), drag == nil else { return .handled }
            if press.modifiers.contains(.option) {
              reorder(item.id, to: next)
            } else {
              selection = ids[next]
            }
            return .handled
          }
          .contextMenu {
            Button("移到顶部") { reorder(item.id, to: 0) }.disabled(index == 0)
            Button("移到底部") { reorder(item.id, to: items().count - 1) }.disabled(
              index == ids.count - 1)
          }
          .gesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .global)
              .updating($drag) { value, state, _ in
                state = DragState(id: item.id, y: value.location.y)
              }
              .onEnded { value in
                reorder(item.id, to: position(at: value.location.y, count: ids.count).destination)
              }
          )
          .id(item.id)
      }
    }
    .overlay(alignment: .top) {
      if let insertion {
        let y = CGFloat(insertion) * rowHeight
        Capsule().fill(Color.accentColor)
          .frame(height: 2)
          .padding(.horizontal, 3)
          .offset(y: min(max(0, y - 1), CGFloat(ids.count) * rowHeight - 2))
          .allowsHitTesting(false)
          .accessibilityHidden(true)
          .transition(.identity)
      }
    }
    .onGeometryChange(for: ReorderLayoutInfo.self) { geometry in
      let frame = geometry.frame(in: .global)
      let viewport = geometry.bounds(of: .scrollView) ?? CGRect(origin: .zero, size: frame.size)
      let detail = geometry.bounds(of: .named("settingsDetail")) ?? viewport
      return ReorderLayoutInfo(top: frame.minY, visible: viewport.intersection(detail))
    } action: {
      layout = $0
    }
    .task(id: scrollID) {
      guard let scrollID else { return }
      do {
        try await Task.sleep(for: .milliseconds(105))
        proxy.scrollTo(scrollID)
      } catch { return }
    }
    .onChange(of: drag != nil) {
      if drag != nil {
        keyboardFocus = false
        NSCursor.closedHand.set()
      } else {
        NSCursor.arrow.set()
      }
    }
    .onChange(of: focused) {
      if let focused {
        if NSApp.currentEvent?.type == .keyDown { keyboardFocus = true }
        selection = focused
      } else {
        keyboardFocus = false
      }
    }
    .onChange(of: selection) {
      if let selection {
        focused = selection
        proxy.scrollTo(selection)
      }
    }
    .onChange(of: ids) { before, after in
      if let hovered, !after.contains(hovered) { self.hovered = nil }
      guard let selection else { return }
      guard after.contains(selection) else {
        self.selection = nil
        return
      }
      if before.count == after.count { proxy.scrollTo(selection) }
    }
  }

  private func reorder(_ id: String, to next: Int) {
    let current = items()
    guard let index = current.firstIndex(where: { $0.id == id }), current.indices.contains(next)
    else { return }
    selection = id
    guard index != next else { return }
    move(IndexSet(integer: index), next > index ? next + 1 : next)
  }
}
