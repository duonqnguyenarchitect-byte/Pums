import SwiftUI

/// Tờ giấy xếp nếp như đàn phong cầm. progress 0 là phẳng, 1 là khép hẳn.
struct PleatedSheet<Content: View>: View, Animatable {
    var progress: Double
    var size: CGSize
    var paper: Color
    var pleats = 6
    @ViewBuilder var content: Content

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let fold = min(max(progress, 0), 1)
        let angle = fold * .pi / 2
        let strip = size.height / CGFloat(pleats)
        let perspective = 0.35
        // Mép lùi xa bị thu nhỏ, nên chiều cao còn lại nhỏ hơn cos một chút. Tính đúng thì các nếp liền nhau.
        let depth = 1 + perspective * strip * sin(angle) / max(size.width, strip)
        let height = strip * cos(angle) / depth

        VStack(spacing: 0) {
            ForEach(0..<pleats, id: \.self) { index in
                let away = index.isMultiple(of: 2)
                content
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
                    .offset(y: -strip * CGFloat(index))
                    .frame(width: size.width, height: strip, alignment: .topLeading)
                    .background(paper)
                    .clipped()
                    .overlay {
                        LinearGradient(colors: away ? [.black.opacity(0.05), .black.opacity(0.55)] : [.white.opacity(0.02), .white.opacity(0.16)],
                                       startPoint: .top, endPoint: .bottom)
                            .opacity(sin(angle))
                    }
                    .rotation3DEffect(.radians(away ? -angle : angle), axis: (1, 0, 0),
                                      anchor: away ? .top : .bottom, perspective: perspective)
                    .frame(height: max(height, 0), alignment: away ? .top : .bottom)
            }
        }
        .frame(width: size.width)
        // Giấy phẳng thì liền với trang; càng gấp, góc càng tròn.
        .clipShape(.rect(cornerRadius: 28 * sin(angle)))
        .accessibilityHidden(true)
    }
}
