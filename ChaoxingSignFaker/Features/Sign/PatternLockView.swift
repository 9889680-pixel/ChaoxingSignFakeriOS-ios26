import SwiftUI

struct PatternLockView: View {
    @Binding var path: [Int]
    var isError: Bool = false
    var onComplete: (String) -> Void

    @State private var currentPoint: CGPoint?

    var body: some View {
        GeometryReader { proxy in
            let points: [CGPoint] = dotPoints(in: proxy.size)
            ZStack {
                Canvas { context, _ in
                    draw(context: &context, points: points)
                }
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(dragGesture(points: points))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel("手势图案输入")
        .accessibilityHint("在九个圆点之间拖动以绘制手势")
        .accessibilityValue(path.isEmpty ? "未绘制" : path.map { String($0 + 1) }.joined(separator: "、"))
    }

    private func dotPoints(in size: CGSize) -> [CGPoint] {
        let side: CGFloat = min(size.width, size.height)
        let step: CGFloat = side / 4
        let offsetX: CGFloat = (size.width - side) / 2
        let offsetY: CGFloat = (size.height - side) / 2
        var result: [CGPoint] = []
        result.reserveCapacity(9)
        for index in 0..<9 {
            let column: CGFloat = CGFloat(index % 3)
            let row: CGFloat = CGFloat(index / 3)
            result.append(CGPoint(
                x: offsetX + step * (column + 1),
                y: offsetY + step * (row + 1)
            ))
        }
        return result
    }

    private func draw(context: inout GraphicsContext, points: [CGPoint]) {
        for index in 0..<9 {
            let point: CGPoint = points[index]
            let isSelected: Bool = path.contains(index)
            let rect = CGRect(x: point.x - 22, y: point.y - 22, width: 44, height: 44)
            let color: Color = isError
                ? Color.appDanger
                : (isSelected ? Color.appTeal : Color.secondary.opacity(0.35))
            context.fill(
                Path(ellipseIn: rect),
                with: .color(color.opacity(isSelected ? 0.18 : 0.08))
            )
            context.stroke(
                Path(ellipseIn: rect.insetBy(dx: 1, dy: 1)),
                with: .color(color),
                lineWidth: isSelected ? 2.4 : 1.2
            )
            context.fill(
                Path(ellipseIn: rect.insetBy(dx: 17, dy: 17)),
                with: .color(color)
            )
        }

        guard let first = path.first else { return }
        var line = Path()
        line.move(to: points[first])
        for index in path.dropFirst() {
            line.addLine(to: points[index])
        }
        if let currentPoint {
            line.addLine(to: currentPoint)
        }
        context.stroke(
            line,
            with: .color(isError ? Color.appDanger : Color.appTeal.opacity(0.75)),
            style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
        )
    }

    private func dragGesture(points: [CGPoint]) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if currentPoint == nil {
                    path = []
                }
                handleDrag(value.location, points: points)
            }
            .onEnded { _ in
                currentPoint = nil
                guard !path.isEmpty else { return }
                let code: String = path.map { String($0 + 1) }.joined()
                onComplete(code)
            }
    }

    private func handleDrag(_ location: CGPoint, points: [CGPoint]) {
        currentPoint = location
        guard let index = hitIndex(location, points: points) else { return }
        if !path.contains(index) {
            path.append(index)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private func hitIndex(_ location: CGPoint, points: [CGPoint]) -> Int? {
        for (index, point) in points.enumerated() {
            if hypot(location.x - point.x, location.y - point.y) <= 32 {
                return index
            }
        }
        return nil
    }
}
