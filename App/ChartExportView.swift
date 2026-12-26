import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// Biểu đồ thành một tấm ảnh để gửi đi. Ảnh được vẽ xong trước khi mở bảng chia sẻ, để bảng đó không phải chờ luồng chính.
struct ChartExportView: View {
    var title: String
    var chart: NoteChart
    var ink: ChartInk
    @Environment(\.dismiss) private var dismiss
    @State private var picture: ChartPicture?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let picture, let image = UIImage(data: picture.data) {
                    Image(uiImage: image).resizable().scaledToFit()
                        .clipShape(.rect(cornerRadius: 24))
                        .overlay { RoundedRectangle(cornerRadius: 24).stroke(.fore.opacity(0.15)) }
                        .padding(24)
                        .accessibilityLabel("\(chart.headline). \(chart.caption())")
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom) {
                if let picture {
                    ShareLink(item: picture, preview: SharePreview(title.isEmpty ? AppInfo.name : title)) {
                        Label("Chia sẻ", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass).controlSize(.extraLarge).padding(24)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng", systemImage: "xmark") { dismiss() } } }
        }
        .foregroundStyle(.fore).tint(.fore)
        .onAppear(perform: draw)
    }

    private func draw() {
        let renderer = ImageRenderer(content: VStack(alignment: .leading, spacing: 14) {
            if !title.isEmpty { Text(title).font(.title2.bold()) }
            NoteChartView(chart: chart, ink: ink, isStill: true)
        }
        .foregroundStyle(ink.paper.ink)
        .padding(32).frame(width: 420, alignment: .leading)
        .background(ink.paper.page)
        .environment(\.colorScheme, ink.paper.scheme))
        renderer.scale = 3
        picture = renderer.uiImage?.pngData().map(ChartPicture.init)
    }
}

struct ChartPicture: Transferable {
    var data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.data }.suggestedFileName("Pums.png")
    }
}
