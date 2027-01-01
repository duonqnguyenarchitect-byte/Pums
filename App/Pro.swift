import StoreKit
import SwiftUI
import WidgetKit

@MainActor @Observable
final class Pro {
    static let shared = Pro()
    static let yearly = "pums.pro.yearly", lifetime = "pums.pro.lifetime"

    private(set) var isActive = SharedStore.shared.isPro
    private(set) var products: [Product] = []
    private(set) var problem: String?
    private(set) var hasPurchase = false
    private(set) var gift = Pro.savedGift
    private static let giftKey = "gift"
    private static var savedGift: Gift {
        UserDefaults.standard.data(forKey: giftKey).flatMap { try? JSONDecoder().decode(Gift.self, from: $0) } ?? Gift()
    }
    @ObservationIgnored private var updates: Task<Void, Never>?

    func start() async {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh()
            }
        }
        await refresh()
        await load()
    }

    func load() async {
        products = ((try? await Product.products(for: [Self.yearly, Self.lifetime])) ?? []).sorted { $0.price < $1.price }
    }

    func refresh() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.revocationDate == nil,
               [Self.yearly, Self.lifetime].contains(transaction.productID) { active = true }
        }
        hasPurchase = active
        isActive = active || gift.isActive()
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "testPro") { isActive = true }
        #endif
        guard SharedStore.shared.isPro != isActive else { return }
        SharedStore.shared.isPro = isActive
        // Widget có hay mất phần Pro ngay, không đợi lần sửa ghi chú sau.
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Hạn dùng để hiện trong app; nil khi Pro đến từ App Store.
    var giftText: String? {
        guard !hasPurchase, gift.isActive() else { return nil }
        if gift.isLifetime { return String(localized: "Trọn đời") }
        return gift.until.map { String(localized: "Đến \($0.formatted(date: .abbreviated, time: .omitted))") }
    }

    #if GIFT_CODES
    func redeem(_ code: String) async -> Gift.Outcome {
        var kind = GiftCode.find(code)
        #if DEBUG
        // Chỉ cho bài thử tự động, không có trong bản TestFlight hay App Store.
        if GiftCode.clean(code) == "PUMSTESTPUMSTEST" { kind = .year }
        #endif
        let outcome = gift.redeem(code, kind: kind)
        if outcome == .added {
            UserDefaults.standard.set(try? JSONEncoder().encode(gift), forKey: Self.giftKey)
            await refresh()
        }
        return outcome
    }
    #endif

    func buy(_ product: Product) async {
        problem = nil
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await refresh()
            case .success(.unverified): problem = String(localized: "App Store chưa xác nhận được giao dịch này.")
            case .pending: problem = String(localized: "Giao dịch đang chờ duyệt.")
            case .userCancelled: break
            @unknown default: break
            }
        } catch {
            problem = String(localized: "Chưa mua được. Thử lại nhé.")
        }
    }

    func restore() async {
        problem = nil
        do {
            try await AppStore.sync()
            await refresh()
            if !isActive { problem = String(localized: "Không thấy giao dịch Pro nào với Apple ID này.") }
        } catch {
            problem = String(localized: "Chưa khôi phục được. Thử lại nhé.")
        }
    }
}

struct ProView: View {
    @Environment(Pro.self) private var pro
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric private var iconWidth = 28.0
    @State private var opened = false
    @State private var choice: String?
    @State private var isBuying = false
    @State private var showsCode = false

    private let papers: [Paper] = [.lam, .luc, .vang, .cam]
    private let gains: [(symbol: String, text: LocalizedStringKey)] = (AppInfo.usesCloud ? [("icloud", "Đồng bộ iCloud giữa các máy của bạn")] : []) + [
        ("text.magnifyingglass", "Đọc sâu: AI tổng hợp từ nhiều ghi chú"),
        ("chart.bar.xaxis", "Biểu đồ màu, trên widget và xuất thành ảnh"),
        ("swatchpalette", "Giấy màu cho từng ghi chú"),
        ("square.on.square.dashed", "Kiểu widget do chính bạn thiết kế"),
    ]

    var body: some View {
        GeometryReader { area in
            // iPhone SE: bỏ hình trang trí, tên nằm cùng hàng nút Đóng, để thấy đủ quyền lợi và giá.
            let isShort = area.size.height < 700
            // Xoay ngang hoặc chữ rất to thì phần giá chiếm hết màn, nên để cuộn chung.
            let isPinned = area.size.height >= 520 && !textSize.isAccessibilitySize
            VStack(spacing: 14) {
                HStack {
                    if isShort { title.font(.title.bold()) }
                    Spacer()
                    Button("Đóng", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).buttonStyle(.glass)
                }
                GeometryReader { page in
                    ScrollView {
                        VStack(spacing: 14) {
                            Spacer(minLength: 0)
                            if !isShort {
                                fan(height: area.size.height < 900 ? 70 : 134)
                                title.font(.largeTitle.bold())
                            }
                            VStack(alignment: .leading, spacing: isShort ? 8 : 10) {
                                ForEach(gains, id: \.symbol) { gain in
                                    HStack(spacing: 14) {
                                        Image(systemName: gain.symbol).fontWeight(.semibold).frame(width: iconWidth).accessibilityHidden(true)
                                        Text(gain.text)
                                    }
                                }
                            }
                            .font(isShort ? .subheadline : .body)
                            .frame(maxWidth: 460, alignment: .leading)
                            Spacer(minLength: 0)
                            if !isPinned { actions }
                        }
                        .frame(maxWidth: .infinity, minHeight: page.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                // Giá và nút mua luôn ở trong tầm mắt.
                if isPinned { actions }
            }
            .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 12)
        }
        .background(.back)
        .presentationDragIndicator(.visible)
        .task { if pro.products.isEmpty { await pro.load() } }
        .redeemCode(isPresented: $showsCode)
    }

    private var title: Text { Text(pro.isActive ? "Bạn đang dùng Pro" : "\(AppInfo.name) Pro") }

    /// Bốn tờ giấy màu xoè ra như quạt.
    private func fan(height: Double) -> some View {
        ZStack {
            ForEach(Array(papers.enumerated()), id: \.offset) { index, paper in
                SheetBackground(paper: paper, pinned: index == papers.count - 1, radius: height * 0.12)
                    .frame(width: height * 0.75, height: height)
                    .rotationEffect(.degrees(opened ? Double(index) * 17 - 25 : 0), anchor: .bottom)
                    .shadow(color: .black.opacity(0.35), radius: 8, x: -3)
            }
        }
        .padding(.top, 8).padding(.bottom, 10)
        .accessibilityHidden(true)
        .onAppear { withAnimation(reduceMotion ? nil : .spring(duration: 0.9, bounce: 0.35).delay(0.2)) { opened = true } }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            if pro.isActive {
                Button("Xong") { dismiss() }.buttonStyle(.glassProminent).tint(.fore).foregroundStyle(.back).controlSize(.extraLarge)
            } else {
                offers
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var offers: some View {
        if pro.products.isEmpty {
            Text("Chưa tải được giá từ App Store.").foregroundStyle(.secondary)
            Button("Tải lại") { Task { await pro.load() } }.buttonStyle(.glass).controlSize(.large)
        } else {
            // Chọn sẵn gói mua một lần; thiếu gói đó thì lấy gói đầu tiên tải được.
            let selected = pro.products.first { $0.id == choice ?? Pro.lifetime } ?? pro.products[0]
            VStack(spacing: 10) {
                ForEach(pro.products) { product in
                    let isOn = product.id == selected.id
                    Button { withAnimation(.snappy) { choice = product.id } } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(product.id == Pro.lifetime ? "Mua một lần" : "Theo năm").font(.headline)
                                Text(product.id == Pro.lifetime ? "Trả một lần, dùng mãi" : "Tự gia hạn mỗi năm").font(.footnote).opacity(0.7)
                            }
                            Spacer()
                            Text(product.displayPrice).font(.headline).monospacedDigit()
                        }
                        .foregroundStyle(isOn ? .back : .fore)
                        .padding(.horizontal, 18).padding(.vertical, 13)
                        .background(isOn ? AnyShapeStyle(.fore) : AnyShapeStyle(.card), in: .rect(cornerRadius: 18))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            Button {
                Task { isBuying = true; await pro.buy(selected); isBuying = false }
            } label: {
                Text(selected.id == Pro.lifetime ? "Mua Pro" : "Đăng ký Pro").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent).tint(.fore).foregroundStyle(.back).controlSize(.extraLarge).disabled(isBuying)
            if selected.id == Pro.yearly {
                Text("Tự gia hạn mỗi năm. Huỷ bất cứ lúc nào trong Cài đặt.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        if let problem = pro.problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
        VStack(spacing: 0) {
            HStack(spacing: 28) {
                Button("Nhập mã") { showsCode = true }.frame(minHeight: 44)
                Button("Khôi phục giao dịch") { Task { await pro.restore() } }.frame(minHeight: 44)
            }
            HStack(spacing: 28) {
                Link("Điều khoản", destination: AppInfo.terms).frame(minHeight: 44)
                Link("Quyền riêng tư", destination: AppInfo.privacy).frame(minHeight: 44)
            }
        }
        .buttonStyle(.plain).font(.footnote).foregroundStyle(.secondary)
    }
}
