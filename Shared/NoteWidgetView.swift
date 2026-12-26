import SwiftUI
import WidgetKit

/// Mặt widget ghi chú. Xưởng widget trong app dùng đúng view này để xem trước.
struct NoteWidgetView: View {
    var note: NoteSnapshot
    var level: FoldLevel
    var preset: WidgetPreset
    var family: WidgetFamily

    static func tinted(_ note: NoteSnapshot, by preset: WidgetPreset) -> NoteSnapshot {
        var copy = note
        copy.paper = preset.paper ?? note.paper
        return copy
    }

    private var limit: Int {
        let base = family == .systemSmall || family == .systemMedium ? 3 : 10
        return max(2, Int((Double(base) / preset.textScale).rounded()))
    }

    /// Biểu đồ trên widget thuộc Pro, hiện ở mức Ý chính.
    private var chart: NoteChart? {
        SharedStore.shared.isPro ? NoteChart.find(in: note.body, reference: note.updated) : nil
    }

    var body: some View {
        let shown = Self.tinted(note, by: preset)
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if level == .points, let chart {
                    ChartWidgetContent(chart: chart, title: preset.showsTitle ? shown.displayTitle : "",
                                       ink: ChartInk(paper: shown.paper, colored: SharedStore.shared.isChartColored),
                                       isSmall: family == .systemSmall, isLarge: family == .systemLarge, scale: min(preset.textScale, 1.15))
                        .foregroundStyle(shown.paper.ink)
                } else {
                    FoldedContent(note: shown, level: level, limit: limit, scale: preset.textScale,
                                  showsTitle: preset.showsTitle, interactive: true)
                }
            }
                .id(level)
                .transition(.scale(scale: 0.4, anchor: .top).combined(with: .opacity))
            Spacer(minLength: 0)
            HStack(alignment: .bottom) {
                if preset.showsDate {
                    Text(note.updated, format: .dateTime.day().month())
                        .font(.system(size: 13)).foregroundStyle(shown.paper.ink.opacity(0.65))
                }
                Spacer(minLength: 0)
                if preset.showsFoldButton {
                    Button(intent: CycleFoldIntent(note: note.id, to: level.next)) {
                        FoldGlyph(level: level)
                            .stroke(shown.paper.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                            .frame(width: 20, height: 14)
                            .padding(10).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .padding(-10)
                    .accessibilityLabel("Gấp ghi chú, đang ở mức \(level.name)")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
