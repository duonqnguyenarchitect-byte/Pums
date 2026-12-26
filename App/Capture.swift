import AVFoundation
import Speech
import SwiftUI
import VisionKit

// MARK: - Chụp giấy tờ

struct DocumentCamera: UIViewControllerRepresentable {
    var finish: ([UIImage]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let finish: ([UIImage]) -> Void
        init(_ finish: @escaping ([UIImage]) -> Void) { self.finish = finish }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            finish((0..<scan.pageCount).map(scan.imageOfPage))
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { finish([]) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { finish([]) }
    }
}

// MARK: - Nói

@MainActor @Observable
final class Dictation {
    private(set) var text = ""
    private(set) var level = 0.0
    private(set) var isRunning = false
    private(set) var problem: String?

    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func start(_ language: AppLanguage) async {
        problem = nil
        text = ""
        #if DEBUG
        // iPhone ảo khi thử tự động không có ai nói, nên chữ mẫu hiện dần như đang nghe. Không có trong bản phát hành.
        if let sample = UserDefaults.standard.string(forKey: "testVoice") {
            isRunning = true
            level = 0.6
            for word in sample.split(separator: " ") where isRunning {
                text += (text.isEmpty ? "" : " ") + word
                try? await Task.sleep(for: .milliseconds(250))
            }
            return
        }
        #endif
        guard await Self.speechAllowed(), await AVAudioApplication.requestRecordPermission() else {
            problem = String(localized: "Cho phép Micrô và Nhận dạng giọng nói trong Cài đặt để dùng phần này.")
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: language.speechLocale), recognizer.isAvailable else {
            problem = String(localized: "Chưa nhận dạng được ngôn ngữ này. Kiểm tra kết nối mạng rồi thử lại.")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.addsPunctuation = true
            request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
            let engine = AVAudioEngine()
            // Không có micrô, hoặc cuộc gọi đang giữ micrô: định dạng rỗng làm installTap văng app.
            let format = engine.inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
            Self.tap(engine.inputNode, into: request) { [weak self] value in
                Task { @MainActor in withAnimation(.linear(duration: 0.1)) { self?.level = value } }
            }
            try engine.start()
            self.engine = engine
            self.request = request
            task = Self.recognize(recognizer, request) { [weak self] text, finished in
                Task { @MainActor in
                    if let text { self?.text = text }
                    if finished { self?.stop() }
                }
            }
            isRunning = true
        } catch {
            stop()
            problem = String(localized: "Không mở được micrô. Có thể app khác đang dùng.")
        }
    }

    func stop() {
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        engine = nil
        request = nil
        task = nil
        isRunning = false
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // Các hàm gọi lại chạy ngoài luồng chính nên phải được tạo ngoài MainActor.

    private nonisolated static func speechAllowed() async -> Bool {
        await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
        }
    }

    private nonisolated static func tap(_ node: AVAudioInputNode, into request: SFSpeechAudioBufferRecognitionRequest,
                                        level: @escaping @Sendable (Double) -> Void) {
        node.installTap(onBus: 0, bufferSize: 2048, format: node.outputFormat(forBus: 0)) { buffer, _ in
            request.append(buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
            let decibels = 10 * log10(max(sum / Float(buffer.frameLength), 1e-7))
            level(Double(min(max((decibels + 50) / 40, 0), 1)))
        }
    }

    private nonisolated static func recognize(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechRecognitionRequest,
                                              update: @escaping @Sendable (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            update(result?.bestTranscription.formattedString, error != nil || result?.isFinal == true)
        }
    }
}

struct SpeakView: View {
    var insert: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("speechLanguage") private var language = AppLanguage.current
    @State private var dictation = Dictation()

    var body: some View {
        VStack(spacing: 28) {
            Picker("Ngôn ngữ nói", selection: $language) {
                ForEach(AppLanguage.allCases) { Text(verbatim: $0.name).tag($0) }
            }
            .labelsHidden()
            ScrollView {
                Text(dictation.text.isEmpty ? (dictation.problem ?? String(localized: "Bạn cứ nói")) : dictation.text)
                    .font(.title2.weight(.medium))
                    .foregroundStyle(dictation.text.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentTransition(.opacity)
                    .animation(.smooth, value: dictation.text)
            }
            .defaultScrollAnchor(.bottom)

            // Tờ giấy phập phồng theo giọng nói.
            FoldGlyph(closed: 1 - dictation.level)
                .stroke(.fore, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .frame(width: 120, height: 84)
                .accessibilityHidden(true)

            Button(dictation.isRunning ? "Xong" : "Nói lại") {
                if dictation.isRunning {
                    let text = dictation.text
                    dictation.stop()
                    if !text.isEmpty { insert(text) }
                    dismiss()
                } else {
                    Task { await dictation.start(language) }
                }
            }
            .buttonStyle(.glassProminent).foregroundStyle(.back).controlSize(.extraLarge)
        }
        .padding(24)
        .presentationDetents([.medium, .large])
        .task(id: language) {
            dictation.stop()
            await dictation.start(language)
        }
        .onDisappear { dictation.stop() }
    }
}
