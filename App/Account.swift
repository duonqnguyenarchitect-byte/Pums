import AuthenticationServices
import CloudKit
import CoreData
import SwiftUI

/// Đăng nhập với Apple cho biết người dùng là ai; ghi chú đồng bộ qua iCloud của chính máy họ.
@MainActor @Observable
final class Account {
    static let shared = Account()

    enum Cloud { case checking, ready, signedOut, unavailable, off }

    private(set) var userID = UserDefaults.standard.string(forKey: "appleUserID")
    private(set) var name = UserDefaults.standard.string(forKey: "appleUserName") ?? ""
    private(set) var cloud = Cloud.checking
    private(set) var lastSync: Date?
    private(set) var syncFailed = false
    @ObservationIgnored private var observer: NSObjectProtocol?

    var isSignedIn: Bool { userID != nil }

    var cloudText: String {
        switch cloud {
        case .checking: String(localized: "Đang kiểm tra iCloud")
        case .signedOut: String(localized: "Đăng nhập iCloud trong Cài đặt để đồng bộ. Ghi chú vẫn lưu trên máy này.")
        case .unavailable: String(localized: "iCloud tạm thời chưa dùng được. Ghi chú vẫn lưu trên máy này.")
        case .off: String(localized: "Ghi chú chỉ lưu trên máy này.")
        case .ready where syncFailed: String(localized: "Lần đồng bộ gần nhất chưa xong. Hệ thống sẽ tự thử lại.")
        case .ready:
            if let lastSync { String(localized: "Đồng bộ iCloud lúc \(lastSync.formatted(date: .omitted, time: .shortened))") }
            else { String(localized: "iCloud đang bật") }
        }
    }

    func refresh() async {
        guard AppInfo.usesCloud else { cloud = .off; return }
        observe()
        do {
            cloud = switch try await CKContainer(identifier: AppInfo.cloudContainer).accountStatus() {
            case .available: .ready
            case .noAccount, .restricted: .signedOut
            default: .unavailable
            }
        } catch {
            cloud = .unavailable
        }
        // Người dùng có thể đã thu hồi quyền trong Cài đặt.
        if let userID, let state = try? await ASAuthorizationAppleIDProvider().credentialState(forUserID: userID), state == .revoked { signOut() }
    }

    /// true nếu đăng nhập xong.
    func finish(_ result: Result<ASAuthorization, Error>) -> Bool {
        guard case .success(let authorization) = result, let credential = authorization.credential as? ASAuthorizationAppleIDCredential else { return false }
        userID = credential.user
        UserDefaults.standard.set(credential.user, forKey: "appleUserID")
        // Apple chỉ gửi tên ở lần đăng nhập đầu tiên.
        if let parts = credential.fullName, let full = Optional(parts.formatted()), !full.isEmpty {
            name = full
            UserDefaults.standard.set(full, forKey: "appleUserName")
        }
        return true
    }

    func signOut() {
        userID = nil
        name = ""
        UserDefaults.standard.removeObject(forKey: "appleUserID")
        UserDefaults.standard.removeObject(forKey: "appleUserName")
    }

    private func observe() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main) { [weak self] notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey] as? NSPersistentCloudKitContainer.Event,
                  let end = event.endDate else { return }
            let succeeded = event.succeeded
            Task { @MainActor in
                self?.syncFailed = !succeeded
                if succeeded { self?.lastSync = end }
            }
        }
    }
}
