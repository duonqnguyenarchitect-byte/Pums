import AVFoundation
import PDFKit
import PhotosUI
import Speech
import SwiftUI
import UniformTypeIdentifiers

struct ImportedText {
    var title: String
    var text: String
}

enum ImportProblem: LocalizedError {
    case unsupported, empty, noSpeech, noPermission

    var errorDescription: String? {
        switch self {
        case .unsupported: String(localized: "Chưa đọc được loại tệp này. Với Word đời cũ (.doc), hãy lưu lại thành .docx.")
        case .empty: String(localized: "Không thấy chữ nào trong tệp này.")
        case .noSpeech: String(localized: "Không nghe được lời nói trong tệp. Kiểm tra ngôn ngữ đã chọn.")
        case .noPermission: String(localized: "Cho phép Nhận dạng giọng nói trong Cài đặt để chép lời từ ghi âm và video.")
        }
    }
}

/// Lấy chữ từ mọi loại tệp, ngay trên máy khi có thể.
enum FileReader {
    static let types: [UTType] = [.image, .audio, .movie, .pdf, .plainText, .rtf, .html]
        + ["docx", "pptx", "md"].compactMap { UTType(filenameExtension: $0) }

    static func read(_ url: URL, language: AppLanguage, progress: @escaping @Sendable (Double) -> Void) async throws -> ImportedText {
        let title = url.deletingPathExtension().lastPathComponent
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        let text: String
        if type.conforms(to: .image) {
            guard let image = UIImage(contentsOfFile: url.path) else { throw ImportProblem.unsupported }
            text = PhotoReader.text(from: await PhotoReader.lines(in: image.upright(limit: 3000)))
        } else if type.conforms(to: .audiovisualContent) {
            text = try await transcribe(url, language: language, progress: progress)
        } else if type.conforms(to: .pdf) {
            text = try await pdf(url, progress: progress)
        } else if ["docx", "pptx"].contains(url.pathExtension.lowercased()) {
            guard let found = OfficeText.read(try Data(contentsOf: url)) else { throw ImportProblem.unsupported }
            text = found
        } else if type.conforms(to: .rtf) || type.conforms(to: .html) {
            let kind: NSAttributedString.DocumentType = type.conforms(to: .rtf) ? .rtf : .html
            let data = try Data(contentsOf: url)
            // Bộ đọc HTML của hệ thống chỉ chạy trên luồng chính.
            text = try await MainActor.run {
                try NSAttributedString(data: data, options: [.documentType: kind, .characterEncoding: String.Encoding.utf8.rawValue], documentAttributes: nil).string
            }
        } else if type.conforms(to: .text) {
            var encoding = String.Encoding.utf8
            text = try String(contentsOf: url, usedEncoding: &encoding)
        } else {
            throw ImportProblem.unsupported
        }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw type.conforms(to: .audiovisualContent) ? ImportProblem.noSpeech : ImportProblem.empty }
        return ImportedText(title: title, text: clean)
    }

    private static func pdf(_ url: URL, progress: @Sendable (Double) -> Void) async throws -> String {
        guard let document = PDFDocument(url: url), !document.isLocked else { throw ImportProblem.unsupported }
        var pages: [String] = []
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { continue }
            let text = (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.count > 20 {
                pages.append(NoteText.unwrapped(text))
            } else {
                // Trang scan không có lớp chữ thì quét như ảnh.
                let size = page.bounds(for: .mediaBox).size
                let scale = 2000 / max(size.width, size.height, 1)
                let image = page.thumbnail(of: CGSize(width: size.width * scale, height: size.height * scale), for: .mediaBox)
                pages.append(PhotoReader.text(from: await PhotoReader.lines(in: image)))
            }
            progress(Double(index + 1) / Double(document.pageCount))
        }
        return pages.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// Chia thành khúc 55 giây, vì nhận dạng qua máy chủ Apple giới hạn một phút mỗi lần.
    private static func transcribe(_ url: URL, language: AppLanguage, progress: @Sendable (Double) -> Void) async throws -> String {
        let allowed = await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
        }
        guard allowed else { throw ImportProblem.noPermission }
        guard let recognizer = SFSpeechRecognizer(locale: language.speechLocale), recognizer.isAvailable else { throw ImportProblem.noSpeech }

        let asset = AVURLAsset(url: url)
        guard try await !asset.loadTracks(withMediaType: .audio).isEmpty else { throw ImportProblem.noSpeech }
        let total = try await asset.load(.duration).seconds
        let step = 55.0
        var parts: [String] = []
        var start = 0.0
        while start < total {
            try Task.checkCancellation()
            guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { throw ImportProblem.unsupported }
            export.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), duration: CMTime(seconds: min(step, total - start), preferredTimescale: 600))
            let piece = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
            defer { try? FileManager.default.removeItem(at: piece) }
            try await export.export(to: piece, as: .m4a)
            if let text = await recognize(piece, with: recognizer) { parts.append(text) }
            start += step
            progress(min(start / total, 1))
        }
        return parts.joined(separator: " ")
    }

    /// nil cho khúc im lặng; các khúc khác vẫn tiếp tục.
    private static func recognize(_ url: URL, with recognizer: SFSpeechRecognizer) async -> String? {
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        let once = Once()
        return await withCheckedContinuation { done in
            recognizer.recognitionTask(with: request) { result, error in
                if error != nil {
                    if once.first() { done.resume(returning: nil) }
                } else if let result, result.isFinal, once.first() {
                    done.resume(returning: result.bestTranscription.formattedString)
                }
            }
        }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var used = false
        func first() -> Bool { lock.withLock { defer { used = true }; return !used } }
    }
}

struct ImportView: View {
    var finish: (ImportedText) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("speechLanguage") private var language = AppLanguage.current
    @State private var showsFiles = false
    @State private var picked: PhotosPickerItem?
    @State private var progress = 0.0
    @State private var isWorking = false
    @State private var problem: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                // Giấy khép dần theo tiến độ đọc.
                FoldGlyph(closed: isWorking ? progress : 0)
                    .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    .frame(width: 84, height: 62).padding(.bottom, 14)
                    .animation(.smooth, value: progress)
                if isWorking {
                    Text("Đang đọc tệp").font(.title3.weight(.medium))
                    ProgressView(value: progress).tint(.white).frame(width: 180)
                } else {
                    Text(problem ?? String(localized: "Ảnh, ghi âm, video, PDF, Word, PowerPoint hoặc tệp chữ. Pums lấy chữ ra rồi gấp lại thành ý chính."))
                        .foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.bottom, 8)
                    Button("Chọn tệp", systemImage: "folder") { showsFiles = true }
                        .buttonStyle(.glassProminent).foregroundStyle(.black)
                    PhotosPicker("Chọn từ Ảnh", selection: $picked, matching: .any(of: [.images, .videos])).buttonStyle(.glass)
                    Picker("Ngôn ngữ trong ghi âm và video", selection: $language) {
                        ForEach(AppLanguage.allCases) { Text(verbatim: $0.name).tag($0) }
                    }
                    .labelsHidden().controlSize(.regular)
                }
            }
            .controlSize(.extraLarge)
            .padding(.horizontal, 36)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black)
            .navigationTitle("Nhập tệp")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng", systemImage: "xmark") { dismiss() } } }
        }
        .fileImporter(isPresented: $showsFiles, allowedContentTypes: FileReader.types) { result in
            if case .success(let url) = result { read { try Self.copy(url) } }
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            read {
                guard let file = try await item.loadTransferable(type: PickedMedia.self) else { throw ImportProblem.unsupported }
                return file.url
            }
        }
        .onDisappear { task?.cancel() }
        #if DEBUG
        // Bài thử tự động đưa tệp vào thẳng, vì không bấm được trong app Tệp của hệ thống.
        .task { if let path = UserDefaults.standard.string(forKey: "testFile") { read { try Self.copy(URL(filePath: path)) } } }
        #endif
    }

    private func read(_ source: @escaping () async throws -> URL) {
        problem = nil
        progress = 0
        withAnimation(.smooth) { isWorking = true }
        task = Task {
            do {
                let url = try await source()
                defer { try? FileManager.default.removeItem(at: url) }
                let result = try await FileReader.read(url, language: language) { value in Task { @MainActor in progress = value } }
                try Task.checkCancellation()
                finish(result)
                dismiss()
            } catch {
                guard !Task.isCancelled else { return }
                problem = (error as? ImportProblem)?.errorDescription ?? String(localized: "Không đọc được tệp. Thử lại nhé.")
                withAnimation(.smooth) { isWorking = false }
            }
        }
    }

    /// Chép vào thư mục tạm, vì quyền đọc tệp gốc chỉ có trong chốc lát.
    private nonisolated static func copy(_ url: URL) throws -> URL {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(url.lastPathComponent)
        try FileManager.default.copyItem(at: url, to: target)
        return target
    }

    private struct PickedMedia: Transferable {
        var url: URL
        static var transferRepresentation: some TransferRepresentation {
            FileRepresentation(importedContentType: .movie) { PickedMedia(url: try ImportView.copy($0.file)) }
            FileRepresentation(importedContentType: .image) { PickedMedia(url: try ImportView.copy($0.file)) }
        }
    }
}
