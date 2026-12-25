import SwiftUI
import UIKit

/// Cầu nối để thanh công cụ SwiftUI điều khiển UITextView.
@MainActor @Observable
final class TextController {
    fileprivate(set) var isEditing = false
    @ObservationIgnored fileprivate weak var view: UITextView?
    @ObservationIgnored fileprivate var changed: () -> Void = {}

    func focus() { view?.becomeFirstResponder() }
    func resign() { view?.resignFirstResponder() }

    func insert(_ text: String) {
        guard let view, let range = view.selectedTextRange else { return }
        view.replace(range, withText: text)
        changed()
    }

    /// Bật hoặc tắt kiểu dòng tại con trỏ.
    func togglePrefix(_ prefix: String) {
        guard let view else { return }
        let text = view.text as NSString
        let cursor = view.selectedRange
        let line = text.lineRange(for: NSRange(location: cursor.location, length: 0))
        let content = text.substring(with: line)
        let current = [NoteText.todo, NoteText.done, NoteText.bullet, NoteText.heading].first(where: content.hasPrefix) ?? ""
        let next = current == prefix ? "" : prefix
        replace(NSRange(location: line.location, length: current.utf16.count), with: next)
        view.selectedRange = NSRange(location: max(line.location, cursor.location + next.utf16.count - current.utf16.count), length: 0)
        changed()
    }

    fileprivate func replace(_ range: NSRange, with text: String) {
        guard let view,
              let start = view.position(from: view.beginningOfDocument, offset: range.location),
              let end = view.position(from: start, offset: range.length),
              let target = view.textRange(from: start, to: end) else { return }
        view.replace(target, withText: text)
    }

    /// Ảnh phần đang thấy, để xếp nếp.
    func image() -> UIImage? {
        guard let view, view.bounds.width > 0, view.bounds.height > 0 else { return nil }
        return UIGraphicsImageRenderer(bounds: view.bounds).image { _ in
            view.drawHierarchy(in: view.bounds, afterScreenUpdates: false)
        }
    }
}

/// Trình soạn thảo: chữ thuần, định kiểu ngay khi gõ, chạm để đánh dấu việc hoặc mở liên kết.
struct NoteTextView: UIViewRepresentable {
    @Binding var text: String
    var ink: UIColor
    var controller: TextController
    var openLink: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 8, left: 19, bottom: 40, right: 19)
        view.alwaysBounceVertical = true
        view.keyboardDismissMode = .interactive
        view.adjustsFontForContentSizeCategory = true
        view.accessibilityLabel = String(localized: "Nội dung ghi chú")
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        controller.view = view
        view.text = text
        context.coordinator.style(view)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let inkChanged = context.coordinator.parent.ink != ink
        context.coordinator.parent = self
        controller.view = view
        controller.changed = { [weak view, weak coordinator = context.coordinator] in
            if let view { coordinator?.textViewDidChange(view) }
        }
        if view.text != text {
            let cursor = view.selectedRange
            view.text = text
            view.selectedRange = NSRange(location: min(cursor.location, text.utf16.count), length: 0)
            context.coordinator.style(view)
        } else if inkChanged {
            context.coordinator.style(view)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        var parent: NoteTextView
        init(_ parent: NoteTextView) { self.parent = parent }

        func textViewDidBeginEditing(_ view: UITextView) { withAnimation(.snappy) { parent.controller.isEditing = true } }
        func textViewDidEndEditing(_ view: UITextView) { withAnimation(.snappy) { parent.controller.isEditing = false } }

        func textViewDidChange(_ view: UITextView) {
            parent.text = view.text
            // Đừng đụng vào chữ đang được bộ gõ ghép dấu.
            if view.markedTextRange == nil { style(view) }
        }

        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText new: String) -> Bool {
            guard range.length == 0, new == "\n" || new == " " else { return true }
            let text = view.text as NSString
            let line = text.lineRange(for: NSRange(location: range.location, length: 0))
            let before = text.substring(with: NSRange(location: line.location, length: range.location - line.location))

            if new == " " {
                // "- " thành gạch đầu dòng, "[] " thành việc cần làm.
                let shortcuts = ["-": NoteText.bullet, "*": NoteText.bullet, "[]": NoteText.todo]
                guard let prefix = shortcuts[before] else { return true }
                parent.controller.replace(NSRange(location: line.location, length: before.utf16.count), with: prefix)
                textViewDidChange(view)
                return false
            }
            guard let prefix = [NoteText.todo, NoteText.done, NoteText.bullet].first(where: before.hasPrefix) else { return true }
            if before == prefix {
                // Dòng trống: xuống dòng lần nữa để thoát danh sách.
                parent.controller.replace(NSRange(location: line.location, length: prefix.utf16.count), with: "")
            } else {
                parent.controller.insert("\n" + (prefix == NoteText.done ? NoteText.todo : prefix))
            }
            textViewDidChange(view)
            return false
        }

        // MARK: Chạm

        private enum Target { case todo(NSRange, done: Bool), link(String) }

        private func target(at point: CGPoint, in view: UITextView) -> Target? {
            guard let position = view.closestPosition(to: point) else { return nil }
            let index = view.offset(from: view.beginningOfDocument, to: position)
            let text = view.text as NSString
            guard text.length > 0, index <= text.length else { return nil }
            // Chạm vào khoảng trống dưới bài thì chỉ đặt con trỏ.
            let caret = view.caretRect(for: position)
            guard caret.insetBy(dx: 0, dy: -8).minY...caret.insetBy(dx: 0, dy: -8).maxY ~= point.y else { return nil }

            let line = text.lineRange(for: NSRange(location: index, length: 0))
            let content = text.substring(with: line)
            let isTodo = content.hasPrefix(NoteText.todo), isDone = content.hasPrefix(NoteText.done)
            if isTodo || isDone, point.x < view.textContainerInset.left + 34 {
                return .todo(NSRange(location: line.location, length: 2), done: isDone)
            }
            for match in Self.link.matches(in: content, range: NSRange(location: 0, length: content.utf16.count)) {
                let range = NSRange(location: line.location + match.range.location, length: match.range.length)
                if index > range.location, index < range.upperBound {
                    return .link((content as NSString).substring(with: match.range(at: 1)))
                }
            }
            return nil
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let view = gesture.view as? UITextView else { return false }
            return target(at: gesture.location(in: view), in: view) != nil
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UITapGestureRecognizer
        }

        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? UITextView else { return }
            switch target(at: gesture.location(in: view), in: view) {
            case .todo(let range, let done):
                let cursor = view.selectedRange
                parent.controller.replace(range, with: done ? NoteText.todo : NoteText.done)
                view.selectedRange = cursor
                textViewDidChange(view)
                UIImpactFeedbackGenerator(style: done ? .light : .medium).impactOccurred()
            case .link(let title): parent.openLink(title)
            case nil: break
            }
        }

        // MARK: Định kiểu

        private static let link = try! NSRegularExpression(pattern: #"\[\[([^\[\]\n]+)\]\]"#)
        private static let tag = try! NSRegularExpression(pattern: #"(?<![\p{L}\p{N}#])#[\p{L}\p{N}_-]+"#)

        func style(_ view: UITextView) {
            let ink = parent.ink
            let body = UIFont.preferredFont(forTextStyle: .body)
            let bold = UIFont.systemFont(ofSize: body.pointSize, weight: .semibold)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 4
            paragraph.paragraphSpacing = 6
            let base: [NSAttributedString.Key: Any] = [.font: body, .foregroundColor: ink, .paragraphStyle: paragraph]

            let storage = view.textStorage
            let text = storage.string as NSString
            storage.beginEditing()
            storage.setAttributes(base, range: NSRange(location: 0, length: text.length))

            text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: .byParagraphs) { line, range, _, _ in
                guard let line, let marker = [NoteText.todo, NoteText.done, NoteText.bullet, NoteText.heading].first(where: line.hasPrefix)
                else { return }
                let mark = NSRange(location: range.location, length: marker.utf16.count)
                let rest = NSRange(location: mark.upperBound, length: range.length - mark.length)
                if marker == NoteText.heading {
                    storage.addAttribute(.font, value: UIFont.systemFont(ofSize: body.pointSize * 1.25, weight: .bold), range: range)
                    storage.addAttribute(.foregroundColor, value: ink.withAlphaComponent(0.3), range: mark)
                    return
                }
                let hanging = paragraph.mutableCopy() as! NSMutableParagraphStyle
                hanging.headIndent = (marker as NSString).size(withAttributes: [.font: bold]).width
                storage.addAttributes([.paragraphStyle: hanging, .font: bold], range: mark)
                storage.addAttribute(.paragraphStyle, value: hanging, range: rest)
                if marker == NoteText.done {
                    storage.addAttributes([.foregroundColor: ink.withAlphaComponent(0.5),
                                           .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                                           .strikethroughColor: ink.withAlphaComponent(0.5)], range: rest)
                }
            }
            let whole = NSRange(location: 0, length: text.length)
            for match in Self.tag.matches(in: storage.string, range: whole) {
                storage.addAttribute(.foregroundColor, value: ink.withAlphaComponent(0.6), range: match.range)
            }
            for match in Self.link.matches(in: storage.string, range: whole) {
                storage.addAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue, .font: bold], range: match.range(at: 1))
                for edge in [match.range.location, match.range.upperBound - 2] {
                    storage.addAttribute(.foregroundColor, value: ink.withAlphaComponent(0.3), range: NSRange(location: edge, length: 2))
                }
            }
            storage.endEditing()
            view.typingAttributes = base
            view.tintColor = ink
        }
    }
}
