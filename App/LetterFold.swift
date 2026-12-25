import SwiftUI

/// Tờ giấy gấp ba như lá thư rồi đóng dấu Vòm.
/// progress 0: phẳng, đầy trang. 1: nhấc lên khỏi bàn. 2: phần dưới gấp lên. 3: phần trên gấp xuống. 4: đóng dấu.
struct LetterFold: View, Animatable {
    var progress: Double
    var size: CGSize
    var paper: Paper
    /// Ảnh trang đang viết. nil: giấy trắng, dùng khi mở ra hoặc khi vẽ lá thư đã gấp sẵn.
    var page: UIImage?

    /// Lá thư đã gấp chiếm chừng này so với trang.
    static let lifted = 0.62

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private func phase(_ start: Double) -> Double { min(max(progress - start, 0), 1) }

    var body: some View {
        let lift = phase(0), seal = min(max(progress - 3, 0), 1.2)
        let width = size.width * (1 - (1 - Self.lifted) * lift)
        let height = size.height * (1 - (1 - Self.lifted) * lift)
        let strip = height / 3

        ZStack {
            panel(1, width, height).shadow(color: .black.opacity(0.45 * lift), radius: 18 * lift, y: 10 * lift)
            flap(2, width, height, turn: phase(1)).offset(y: strip)
            flap(0, width, height, turn: phase(2)).offset(y: -strip)
            Arch().stroke(paper.ink, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                .frame(width: 23, height: 20)
                .scaleEffect(2 - min(seal, 1.2))
                .opacity(min(seal * 2, 1))
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }

    /// Phần trên gập quanh cạnh dưới của nó, phần dưới gập quanh cạnh trên, cả hai đều lật về phía người xem.
    private func flap(_ index: Int, _ width: CGFloat, _ height: CGFloat, turn: Double) -> some View {
        let isTop = index == 0, angle = turn * 180
        return panel(index, width, height)
            // Quá nửa vòng thì thấy mặt sau của giấy.
            .overlay { if angle > 90 { back(index) } }
            // Giấy tối đi khi dựng đứng, sáng lại khi nằm xuống.
            .overlay { shape(index).fill(.black.opacity(0.4 * sin(turn * .pi))) }
            .rotation3DEffect(.degrees(isTop ? -angle : angle), axis: (1, 0, 0), anchor: isTop ? .bottom : .top, perspective: 0.35)
    }

    private func panel(_ index: Int, _ width: CGFloat, _ height: CGFloat) -> some View {
        let strip = height / 3
        return ZStack {
            Rectangle().fill(paper.color)
            if let page {
                Image(uiImage: page).resizable()
                    .frame(width: width, height: height)
                    .offset(y: strip * CGFloat(1 - index))
                    // Trang cùng màu với nền: chỉ giữ phần chữ, để thấy được tờ giấy trên nền.
                    .blendMode(paper != .den ? .normal : Theme.isLight ? .multiply : .screen)
            }
        }
        .frame(width: width, height: strip)
        .compositingGroup()
        .clipShape(shape(index))
        .overlay { shape(index).stroke(paper.ink.opacity(0.14 * phase(0)), lineWidth: 1) }
    }

    private func back(_ index: Int) -> some View {
        shape(index).fill(paper.color)
            .overlay { shape(index).fill(LinearGradient(colors: [paper.ink.opacity(0.10), .clear], startPoint: index == 0 ? .top : .bottom, endPoint: index == 0 ? .bottom : .top)) }
            .overlay { shape(index).stroke(paper.ink.opacity(0.14), lineWidth: 1) }
    }

    /// Bo các góc ngoài của tờ giấy. Góc ở nếp gấp bo dần khi phần đó gấp lại, để các lớp trùng mép nhau.
    private func shape(_ index: Int) -> UnevenRoundedRectangle {
        let outer = 22 * phase(0)
        let top = index == 0 ? outer : outer * phase(index == 1 ? 2 : 1)
        let bottom = index == 2 ? outer : outer * phase(index == 1 ? 1 : 2)
        return UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top)
    }
}

/// Chạy các bước gấp nối đuôi nhau, mỗi bước chạm một nhịp rung như giấy thật.
@MainActor @Observable
final class LetterFolder {
    private(set) var progress = 0.0
    private(set) var page: UIImage?
    private(set) var isShowing = false

    func fold(_ image: UIImage?) async {
        page = image
        progress = 0
        isShowing = true
        // Một khung hình để tờ giấy phẳng hiện ra trước khi chuyển động.
        try? await Task.sleep(for: .milliseconds(30))
        await step(to: 1, .smooth(duration: 0.4), wait: 0.32)
        await step(to: 2, .smooth(duration: 0.5), wait: 0.42, .light)
        await step(to: 3, .smooth(duration: 0.5), wait: 0.46, .medium)
        await step(to: 4, .spring(duration: 0.4, bounce: 0.4), wait: 0.45, .rigid)
        // Không giữ ảnh nội dung sau khi đã khoá.
        page = nil
    }

    func unfold() async {
        page = nil
        progress = 3
        isShowing = true
        try? await Task.sleep(for: .milliseconds(30))
        await step(to: 2, .smooth(duration: 0.4), wait: 0.3, .light)
        await step(to: 1, .smooth(duration: 0.4), wait: 0.3, .light)
        await step(to: 0, .smooth(duration: 0.45), wait: 0.4)
        hide()
    }

    func hide() { withAnimation(.smooth(duration: 0.3)) { isShowing = false } }

    private func step(to value: Double, _ animation: Animation, wait: Double, _ tap: UIImpactFeedbackGenerator.FeedbackStyle? = nil) async {
        withAnimation(animation) { progress = value }
        try? await Task.sleep(for: .seconds(wait))
        if let tap { UIImpactFeedbackGenerator(style: tap).impactOccurred() }
    }
}

// MARK: - Lắc máy

extension Notification.Name {
    static let shaken = Notification.Name("pums.shaken")
}

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        if motion == .motionShake { NotificationCenter.default.post(name: .shaken, object: nil) }
    }

    /// Ảnh một vùng của cửa sổ đang hiện.
    func picture(of area: CGRect) -> UIImage? {
        guard area.width > 1, area.height > 1 else { return nil }
        return UIGraphicsImageRenderer(bounds: area).image { _ in drawHierarchy(in: bounds, afterScreenUpdates: false) }
    }
}
