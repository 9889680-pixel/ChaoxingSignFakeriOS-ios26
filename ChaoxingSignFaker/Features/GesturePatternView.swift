import SwiftUI

struct GesturePatternView: View {
    @Binding var input: String
    let hint: String

    private var hintOrder: [Int] {
        hint.compactMap { Int(String($0)) }.filter { (1...9).contains($0) }
    }

    private var inputOrder: [Int] {
        input.compactMap { Int(String($0)) }.filter { (1...9).contains($0) }
    }

    var body: some View {
        VStack(spacing: 14) {
            if !hintOrder.isEmpty {
                Text("老师设置的手势图案（按顺序连接）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                PatternGridView(order: hintOrder, lineColor: .blue, interactive: false, onTap: nil)
                    .frame(width: 152, height: 152)
            }

            Text(hintOrder.isEmpty ? "请按老师给出的手势顺序点击下方圆点" : "在下方按相同顺序点选一次以确认")
                .font(.caption)
                .foregroundStyle(.secondary)

            PatternGridView(order: inputOrder, lineColor: .accentColor, interactive: true) { digit in
                append(digit)
            }
            .frame(width: 216, height: 216)

            HStack(spacing: 12) {
                Text(input.isEmpty ? "尚未输入" : "已选顺序：\(input)")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(input.isEmpty ? .secondary : .primary)
                Spacer(minLength: 0)
                Button("重置") {
                    input = ""
                }
                .font(.footnote.weight(.medium))
                .disabled(input.isEmpty)
            }
            .padding(.horizontal, 4)
        }
    }

    private func append(_ digit: Int) {
        let s = String(digit)
        if input.contains(s) { return }
        if input.count >= 9 { return }
        input += s
    }
}

struct PatternGridView: View {
    let order: [Int]
    var lineColor: Color
    var interactive: Bool
    var onTap: ((Int) -> Void)?

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            ZStack {
                Path { path in
                    let points = order.compactMap { point(for: $0, size: size) }
                    if let first = points.first {
                        path.move(to: first)
                        for p in points.dropFirst() {
                            path.addLine(to: p)
                        }
                    }
                }
                .stroke(lineColor.opacity(0.85), style: StrokeStyle(lineWidth: max(4, size * 0.035), lineCap: .round, lineJoin: .round))

                ForEach(1...9, id: \.self) { n in
                    let p = point(for: n, size: size)
                    let selected = order.contains(n)
                    Circle()
                        .fill(selected ? lineColor.opacity(0.92) : Color.primary.opacity(0.10))
                        .frame(width: size * 0.17, height: size * 0.17)
                        .overlay(
                            Circle().stroke(selected ? Color.white.opacity(0.75) : Color.primary.opacity(0.18), lineWidth: 1.5)
                        )
                        .position(p)
                        .onTapGesture {
                            if interactive { onTap?(n) }
                        }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func point(for n: Int, size: CGFloat) -> CGPoint {
        let margin = size * 0.16
        let step = (size - margin * 2) / 2
        let row = (n - 1) / 3
        let col = (n - 1) % 3
        return CGPoint(x: margin + CGFloat(col) * step, y: margin + CGFloat(row) * step)
    }
}