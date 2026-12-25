import SwiftData
import SwiftUI
import WidgetKit

/// Tạo kiểu widget riêng. Xem trước đúng như trên màn hình chính, sửa tới đâu widget đổi tới đó.
struct WidgetStudioView: View {
    @Environment(Pro.self) private var pro
    @Query(filter: #Predicate<Note> { $0.trashedAt == nil && !$0.locked }, sort: \Note.updated, order: .reverse) private var notes: [Note]
    @State private var presets = SharedStore.shared.presets()
    @State private var draft = WidgetPreset()
    @State private var family = WidgetFamily.systemSmall
    @State private var level = FoldLevel.open
    @State private var saved = false
    @State private var showsPro = false

    private var sample: NoteSnapshot {
        notes.first?.snapshot ?? NoteSnapshot(
            id: UUID(), title: String(localized: "Cuối tuần"),
            body: [String(localized: "Mua cà phê"), String(localized: "Gọi cho mẹ")].map { NoteText.todo + $0 }.joined(separator: "\n"),
            paper: .den, points: [String(localized: "Mua cà phê")], gist: String(localized: "Gọi cho mẹ"), pinned: false, updated: .now)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                preview
                Picker("Cỡ widget", selection: $family.animation(.spring(duration: 0.5, bounce: 0.2))) {
                    Text("Nhỏ").tag(WidgetFamily.systemSmall)
                    Text("Vừa").tag(WidgetFamily.systemMedium)
                    Text("Lớn").tag(WidgetFamily.systemLarge)
                }
                .pickerStyle(.segmented)
                controls
                if !presets.isEmpty { list }
                Text("Đặt widget ra màn hình chính, chạm giữ, chọn Sửa widget rồi chọn ghi chú, mức gấp và kiểu này.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(20)
        }
        .background(.back)
        .navigationTitle("Xưởng widget")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Lưu kiểu", systemImage: "checkmark", action: save)
        }
        .sheet(isPresented: $showsPro) { ProView() }
        .sensoryFeedback(.success, trigger: saved)
    }

    private var preview: some View {
        let size = switch family {
        case .systemSmall: CGSize(width: 164, height: 164)
        case .systemMedium: CGSize(width: 338, height: 164)
        default: CGSize(width: 338, height: 354)
        }
        return NoteWidgetView(note: sample, level: level, preset: draft, family: family)
            .allowsHitTesting(false)
            .padding(16)
            .frame(width: size.width, height: size.height)
            .background(NoteWidgetView.tinted(sample, by: draft).paper.color, in: .rect(cornerRadius: 26))
            .clipShape(.rect(cornerRadius: 26))
            .onTapGesture { withAnimation(.spring(duration: 0.45, bounce: 0.2)) { level = level.next } }
            .frame(maxWidth: .infinity, minHeight: 370)
            .animation(.smooth, value: draft)
            .accessibilityLabel("Xem trước widget")
            .accessibilityHint("Chạm để đổi mức gấp")
    }

    private var controls: some View {
        VStack(spacing: 18) {
            HStack(spacing: 6) {
                swatch(nil)
                ForEach(Paper.allCases) { swatch($0) }
            }
            HStack(spacing: 14) {
                Image(systemName: "textformat.size.smaller")
                Slider(value: $draft.textScale, in: 0.8...1.5).accessibilityLabel("Cỡ chữ")
                Image(systemName: "textformat.size.larger")
            }
            Toggle("Tiêu đề", isOn: $draft.showsTitle).tint(.green)
            Toggle("Ngày sửa", isOn: $draft.showsDate).tint(.green)
            Toggle("Nút gấp", isOn: $draft.showsFoldButton).tint(.green)
            TextField("Tên kiểu", text: $draft.name).padding(14).background(Paper.den.color, in: .capsule)
        }
        .tint(.gray)
    }

    private func swatch(_ paper: Paper?) -> some View {
        Button { draft.paper = paper } label: {
            Group {
                if let paper {
                    Circle().fill(paper.color)
                } else {
                    Image(systemName: "note.text").frame(width: 32, height: 32)
                }
            }
            .frame(width: 32, height: 32)
            .overlay { Circle().stroke(.fore.opacity(draft.paper == paper ? 1 : 0.25), lineWidth: draft.paper == paper ? 2.5 : 1).padding(-4) }
            .frame(maxWidth: .infinity, minHeight: 48).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(paper?.name ?? String(localized: "Theo ghi chú"))
        .accessibilityAddTraits(draft.paper == paper ? .isSelected : [])
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Kiểu đã lưu").font(.headline).padding(.bottom, 6)
            ForEach(presets) { preset in
                HStack {
                    Button(preset.name) { withAnimation(.smooth) { draft = preset } }.buttonStyle(.plain)
                    Spacer()
                    Button("Xoá kiểu", systemImage: "trash") {
                        withAnimation(.smooth) { presets.removeAll { $0.id == preset.id } }
                        store()
                    }
                    .labelStyle(.iconOnly).foregroundStyle(.secondary).frame(width: 44, height: 44)
                }
                .frame(minHeight: 48)
            }
        }
    }

    private func save() {
        // Thử thoải mái, chỉ khi lưu mới cần Pro.
        guard pro.isActive else { showsPro = true; return }
        if draft.name.trimmingCharacters(in: .whitespaces).isEmpty { draft.name = WidgetPreset().name }
        withAnimation(.smooth) {
            if let index = presets.firstIndex(where: { $0.id == draft.id }) { presets[index] = draft } else { presets.append(draft) }
        }
        store()
        draft = WidgetPreset(paper: draft.paper, textScale: draft.textScale, showsTitle: draft.showsTitle, showsDate: draft.showsDate, showsFoldButton: draft.showsFoldButton)
        saved.toggle()
    }

    private func store() {
        SharedStore.shared.write(presets)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
