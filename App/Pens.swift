import PencilKit
import SwiftUI

enum Pen: String, CaseIterable, Identifiable {
    case ball, fountain, pencil, highlighter, watercolor
    var id: String { rawValue }

    var name: String {
        switch self {
        case .ball: String(localized: "Bút bi")
        case .fountain: String(localized: "Bút máy")
        case .pencil: String(localized: "Bút chì")
        case .highlighter: String(localized: "Dạ quang")
        case .watercolor: String(localized: "Màu nước")
        }
    }

    var symbol: String {
        switch self {
        case .ball: "pencil.line"
        case .fountain: "pencil.tip"
        case .pencil: "pencil"
        case .highlighter: "highlighter"
        case .watercolor: "paintbrush.pointed"
        }
    }

    var ink: PKInkingTool.InkType {
        switch self {
        case .ball: .monoline
        case .fountain: .fountainPen
        case .pencil: .pencil
        case .highlighter: .marker
        case .watercolor: .watercolor
        }
    }
}

struct PenChoice: Equatable {
    var pen = Pen.ball
    var color = Color.white
    /// 0 mảnh nhất, 1 dày nhất trong khoảng cho phép của từng bút.
    var weight = 0.3
    var isErasing = false

    static let colors: [Color] = [
        .white, .black, Color(red: 1, green: 0.27, blue: 0.23), Paper.vang.color, Paper.luc.color, Paper.lam.color,
    ]

    /// PencilKit lưu màu theo nền sáng và tự đảo trên nền tối, nên phải đổi màu theo nền của khung vẽ.
    func tool(on style: UIUserInterfaceStyle) -> PKTool {
        if isErasing { return PKEraserTool(.vector) }
        let range = pen.ink.validWidthRange
        let width = range.lowerBound + (range.upperBound - range.lowerBound) * weight
        return PKInkingTool(pen.ink, color: PKInkingTool.convertColor(UIColor(color), from: style, to: .light), width: width)
    }
}

/// Năm bút, tẩy, màu và độ dày. Bút đang cầm nhô lên khỏi khay.
struct PenTray: View {
    @Binding var choice: PenChoice

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(Pen.allCases) { pen in
                    item(pen.name, pen.symbol, isOn: !choice.isErasing && choice.pen == pen) {
                        choice.pen = pen
                        choice.isErasing = false
                    }
                }
                item(String(localized: "Tẩy"), "eraser", isOn: choice.isErasing) { choice.isErasing = true }
            }
            HStack(spacing: 14) {
                ColorDots(color: $choice.color)
                Slider(value: $choice.weight).tint(Color.primary).accessibilityLabel("Độ dày nét")
            }
            .opacity(choice.isErasing ? 0.3 : 1).disabled(choice.isErasing)
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .sensoryFeedback(.selection, trigger: choice.pen)
    }

    private func item(_ name: String, _ symbol: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.spring(duration: 0.35, bounce: 0.45), action) } label: {
            Image(systemName: symbol)
                .font(.system(size: 22))
                .foregroundStyle(isOn ? Color.primary : Color.primary.opacity(0.55))
                .offset(y: isOn ? -5 : 0)
                .overlay(alignment: .bottom) { if isOn { Capsule().fill(Color.primary).frame(width: 16, height: 3).offset(y: 9) } }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct ColorDots: View {
    @Binding var color: Color
    private let names = [Paper.trang.name, String(localized: "Đen"), String(localized: "Đỏ"), Paper.vang.name, Paper.luc.name, Paper.lam.name]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(PenChoice.colors.enumerated()), id: \.offset) { index, item in
                Button { color = item } label: {
                    Circle().fill(item).frame(width: 22, height: 22)
                        .overlay { Circle().stroke(Color.primary.opacity(0.4), lineWidth: 1) }
                        .overlay { if color == item { Circle().stroke(Color.primary, lineWidth: 2).padding(-4) } }
                        .frame(width: 32, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(names[index])
                .accessibilityAddTraits(color == item ? .isSelected : [])
            }
        }
    }
}

struct PenCanvas: UIViewRepresentable {
    var initial: PKDrawing
    var choice: PenChoice
    var style: UIUserInterfaceStyle
    var changed: (PKDrawing) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(changed) }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.drawing = initial
        canvas.drawingPolicy = .anyInput
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.overrideUserInterfaceStyle = style
        canvas.tool = choice.tool(on: style)
        canvas.delegate = context.coordinator
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        context.coordinator.changed = changed
        canvas.tool = choice.tool(on: style)
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var changed: (PKDrawing) -> Void
        init(_ changed: @escaping (PKDrawing) -> Void) { self.changed = changed }
        func canvasViewDrawingDidChange(_ canvas: PKCanvasView) { changed(canvas.drawing) }
    }
}

extension PKDrawing {
    func image(in rect: CGRect, scale: CGFloat, style: UIUserInterfaceStyle) -> UIImage {
        var result = UIImage()
        UITraitCollection(userInterfaceStyle: style).performAsCurrent { result = image(from: rect, scale: scale) }
        return result
    }
}

/// Trang vẽ tay của ghi chú.
struct DrawView: View {
    @Binding var data: Data?
    @Environment(\.dismiss) private var dismiss
    @State private var history: [PKDrawing] = []
    @State private var drawing = PKDrawing()
    @State private var revision = 0
    @State private var choice = PenChoice(color: .fore)

    var body: some View {
        NavigationStack {
            PenCanvas(initial: drawing, choice: choice, style: Theme.isLight ? .light : .dark) { new in
                history.append(drawing)
                drawing = new
            }
            .id(revision)
            .background(.back)
            .safeAreaInset(edge: .bottom) { PenTray(choice: $choice).padding(.horizontal, 12).padding(.bottom, 8) }
            .navigationTitle("Vẽ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng", systemImage: "xmark") { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Hoàn tác", systemImage: "arrow.uturn.backward") {
                        if let last = history.popLast() { drawing = last; revision += 1 }
                    }
                    .disabled(history.isEmpty)
                    Button("Lưu", systemImage: "checkmark") {
                        data = drawing.strokes.isEmpty ? nil : drawing.dataRepresentation()
                        dismiss()
                    }
                }
            }
        }
        .interactiveDismissDisabled()
        .onAppear {
            if let data, let old = try? PKDrawing(data: data) { drawing = old; revision += 1 }
        }
    }

    static func image(_ data: Data, dark: Bool) -> UIImage? {
        guard let drawing = try? PKDrawing(data: data), !drawing.bounds.isEmpty else { return nil }
        return drawing.image(in: drawing.bounds.insetBy(dx: -12, dy: -12), scale: 2, style: dark ? .dark : .light)
    }
}
