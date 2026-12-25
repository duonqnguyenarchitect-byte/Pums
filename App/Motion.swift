import SwiftUI

/// Mọi chuyển động dùng chung vài nhịp, để cả app cử động như cùng một chất liệu.
enum Motion {
    /// Chạm, chọn, đổi trạng thái nhỏ.
    static let quick = Animation.snappy(duration: 0.3, extraBounce: 0.05)
    /// Giấy gấp và mở.
    static let fold = Animation.spring(duration: 0.5, bounce: 0.22)
    /// Đổi màn.
    static let page = Animation.smooth(duration: 0.5)
    /// Nội dung lần lượt hiện vào.
    static func arrive(_ index: Int) -> Animation { .spring(duration: 0.55, bounce: 0.18).delay(Double(min(index, 9)) * 0.05) }
}

private struct Arrive: ViewModifier {
    var index: Int
    @State private var isHere = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isHere ? 1 : 0)
            .offset(y: isHere || reduceMotion ? 0 : 26)
            .scaleEffect(isHere || reduceMotion ? 1 : 0.96, anchor: .top)
            .onAppear { withAnimation(reduceMotion ? .smooth(duration: 0.2) : Motion.arrive(index)) { isHere = true } }
    }
}

extension View {
    /// Hiện vào nối đuôi nhau theo thứ tự.
    func arrive(_ index: Int) -> some View { modifier(Arrive(index: index)) }
}

// MARK: - Chụm tay

extension EnvironmentValues {
    /// Độ chụm hiện tại. Chỉ các tờ giấy đọc giá trị này, nên cả thư viện không phải tính lại ở mỗi khung hình.
    @Entry var squash = 1.0
}

struct PinchToFold: ViewModifier {
    var ended: (Double) -> Void
    @GestureState(resetTransaction: Transaction(animation: Motion.fold)) private var pinch = 1.0

    func body(content: Content) -> some View {
        content
            .environment(\.squash, pinch)
            .simultaneousGesture(MagnifyGesture()
                .updating($pinch) { value, state, _ in state = value.magnification }
                .onEnded { ended($0.magnification) })
    }
}

/// Giấy ép xuống theo hai ngón tay.
struct Squash: ViewModifier {
    @Environment(\.squash) private var squash
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.scaleEffect(y: reduceMotion ? 1 : min(max(1 - (1 - squash) * 0.35, 0.8), 1.06), anchor: .top)
    }
}

// MARK: - Dấu Vòm

/// Cùng hình với icon của app.
struct Arch: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.width / 2
        return Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
            path.addArc(center: CGPoint(x: rect.midX, y: rect.minY + radius), radius: radius,
                        startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }
    }
}

/// Mỗi lần mở app: dấu Vòm tự vẽ bằng một nét rồi nhường chỗ. Chạm để bỏ qua.
struct ArchIntro: View {
    /// App đã hiện hẳn và không bị màn khoá che. Vẽ sớm hơn thì phần đầu nét vẽ trôi qua khi chưa ai thấy.
    var isReady: Bool
    var done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = 0.0
    @State private var hasStarted = false

    var body: some View {
        let stroke = StrokeStyle(lineWidth: 27, lineCap: .round, lineJoin: .round)
        ZStack {
            // Luôn đen và trùng khít với màn khởi động của iOS, nên nét trắng như chạy tiếp trên dấu mờ.
            Color.black
            ZStack {
                Arch().stroke(Color(white: 0.28), style: stroke)
                Arch().trim(from: 0, to: drawn).stroke(.white, style: stroke)
                    // Đầu nét tròn vẫn hiện một chấm khi độ dài bằng 0.
                    .opacity(drawn > 0 ? 1 : 0)
            }
            .frame(width: 85, height: 72)
        }
        .ignoresSafeArea()
        .contentShape(.rect)
        .onTapGesture(perform: done)
        .accessibilityHidden(true)
        .onChange(of: isReady, initial: true) { if isReady, !hasStarted { hasStarted = true; draw() } }
    }

    private func draw() {
        Task {
            if reduceMotion {
                drawn = 1
                try? await Task.sleep(for: .seconds(1.2))
            } else {
                try? await Task.sleep(for: .seconds(0.5))
                withAnimation(.smooth(duration: 1.8)) { drawn = 1 }
                // Vẽ xong thì đứng yên một nhịp cho mắt kịp nhìn.
                try? await Task.sleep(for: .seconds(2.4))
            }
            done()
        }
    }
}
