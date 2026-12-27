import CryptoKit
import Foundation

/// Pro nhận từ mã tặng, lưu trên máy. Bản App Store vẫn đọc phần này, để người thử đã có Pro không bị mất.
struct Gift: Codable, Equatable {
    var isLifetime = false
    var until: Date?
    /// Dấu vân tay các mã đã dùng trên máy này.
    var used: [String] = []

    func isActive(at date: Date = .now) -> Bool { isLifetime || (until ?? .distantPast) > date }
}

#if GIFT_CODES || SWIFT_PACKAGE
/// Mã tặng Pro cho bản thử nội bộ. Kho mã nguồn công khai, nên ở đây chỉ có dấu vân tay SHA-256, không có mã thật.
/// Bản App Store không có phần này trong mã máy (cờ GIFT_CODES đặt ở Config.xcconfig): Apple chỉ cho mở khoá bằng mã do App Store phát.
enum GiftCode: Equatable {
    case year, lifetime

    static let length = 16

    /// Bỏ gạch, khoảng trắng và phân biệt hoa thường.
    static func clean(_ text: String) -> String {
        String(text.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(length))
    }

    /// Chia nhóm bốn ký tự cho dễ đọc.
    static func grouped(_ text: String) -> String {
        let code = Array(clean(text))
        return stride(from: 0, to: code.count, by: 4).map { String(code[$0..<min($0 + 4, code.count)]) }.joined(separator: "-")
    }

    static func fingerprint(_ text: String) -> String {
        SHA256.hash(data: Data(("pums.redeem.v1:" + clean(text)).utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func find(_ text: String, years: Set<String> = Self.years, lifetimes: Set<String> = Self.lifetimes) -> GiftCode? {
        let print = fingerprint(text)
        return lifetimes.contains(print) ? .lifetime : years.contains(print) ? .year : nil
    }

    static let years: Set<String> = [
        "00ab0a833922a65d2a589216002ab9648f8b420ae855de239612741ca3e6136d",
        "0136f990ff0d0af2f94bafffe2b0ff006d781d275e935158762cd342f84b9218",
        "02d6965662eb0670a5a203a0b5284dc7ad35ae1133f37fb84753ac4b68193983",
        "0314d03dbd3dc072d31686b8a627adacbd9fbcc2f74419d85b9cfdfd33e18a68",
        "09b79152097f5eef814634af278dfc1056f2a03b5f05747922d73254ad35a063",
        "0f33ecd643f768c58bd8755d10d8260745c2c80b37f152b3e6eda125c065afbe",
        "1092ea0eb707f6148099316a59d3012a8cd1ffbfa80d48fcae853a55874797be",
        "1155e15889221e977ac92473e6e8638d03c024edb6ce12f8aedf1b89575288cc",
        "13dcb1a10a47ab87500c729889d9306c3a6993c3c60eba28118869f2ef5ad9fd",
        "1509a84e00330fa6594a1ad9a01c8fac4832764679b3f0d3e885f68e704ad6b2",
        "177306c042a63e0f37498b76e714ca45cb7a63f013245f0017e89feaa869cf85",
        "1cc05fde139323fb51f0ce5ffa109b5b492c757b40f7557f12b82a0ce6414022",
        "2275eb78eb5a8a2b2b71532548bfcb2abc64ea117149d4a27222cd87995e8699",
        "2363c29ab96f8f6fb0f1b3f0f9b34653108b4a00d1fa555f537a79acd050ba8d",
        "263e374e9ed6756dc723c62c29f0c3b66a3de6ccfb0e6a1f6d29eaf1d5364d8c",
        "2646393e6f44fc67381d970d45e1be8a8f5252fe06f543421efb47bb85f8266a",
        "2bc19dd8fd1ce8deebfc473e8a3174f39704d8836ef9a1d5d4c488751da4079b",
        "322f5e06a3e90708f9b4e118ed382e906010ef8c644d410fab6f22abae31a472",
        "35451bd4d977acd5865f946d4e648e126f33ce644e21a208ab3b481c6a9f274d",
        "3682a4dac0064510514d12c31f9d82ba0c133a52ff21f5955b05a12ea2a841eb",
        "42fb0c4fc0466b3ba175e6276e3a1dac922745a4d40128210aa2c5a808e4826c",
        "515f8b2c47204b3e2f241e69536a3e4d4e1ea95f37d79ae13dd2d322145173d5",
        "5e44e306f1c9d919fb2b2e89b60a93f074fb11f4613e4950bc4f038868d69fd9",
        "5ff1c2e124a5b8e7becccf0e90e2f114b7d01e920649ad6a5c21ae40264ff7e4",
        "68e9af7f49f27f60a4ebbe20556d0f20feca81e187d84daf5cf883186c9f42c8",
        "6a51b56f88364f98323564d7f8e36cc8ca6e6aa40a8cef657e8eee761ad9fef2",
        "7d902cb5b62a15ebf05707eb05f218866dc091c94a35911fe5a0599e7c2ada1c",
        "7dfb3e1ec2eae6b917c90896fc5911a1b5214ae3d9726a7f30d1dfdb15af1613",
        "7f65bc60e185b19d65860fb7090088aa7f033d392d008349a00abfa9cafebbae",
        "803cc74df19480b35ee6daa19bbbed9be35d69288ef05109d6d7f258f992f7c2",
        "808b0c035468f6a0805ec3c867c97aa89ffc62f958633e0ca53254b74e5f05bd",
        "82082ef183b58ef14bc4d4fa7455fa6279d0e7efa07e257149be7a62534b743c",
        "8745413cfcecaca7661590ecc3dd1b83dc834fc92742ab2ea0c8cea8302ca8bd",
        "8a5f9c468be5b24511dff145334678579a8cbba7736d92544c5b18098207cdff",
        "8e6576d4e42c2ff8517dcf796f63a5bc730759d293dbae511e832ad1731b4539",
        "9dbde3276819bbdf11c5ec3a4d5465bfe5daee2ee738d78c04b77fc57ba905e9",
        "a046cd3c15c979bc55ccaf3b0d78ed5bff49cd42f3ab95e8ecb38f634093a3a6",
        "a6a70a300c46e62663e3cf3161f2878a95426ea579b886f988cc54567d4a4763",
        "a6ebd857187f4e2b331ca91080afc9238e9ef852134220feda0f6499cdf7339c",
        "a8d0b4be72a264079727f1f540824761ba6f79e71fe293dd3a96a5d890fe4e0e",
        "ae804d43558fc35d973af92d3d85edf2701d802b8020a8d179fc55bc1e4e6ebd",
        "c70191f54828b09f01c5059514625c0ba4705ab47520dbe29e480c4b1107bfc5",
        "d1fbcc50c8b5cefab8edc13ce043f21e7daf2dbb32a3c4481246ccd6d236aae9",
        "da03cc35a1852113c5fd95dafbbe8ded0a890dcd781ad8b7ee814ac73b3e77f3",
        "dae8ebd625affe382a6b2f345bc74edb348db330b3713396f851c50bb80e038d",
        "dbf5a2da944cbabf951e14bbf64d0b339dfead9c90e6e7e7700f5f05fc77da09",
        "e71cb825b55d37905b752b55eba5d27c6952e0ca6d67657a2f25031d029e4594",
        "edc13c88031df6126b69975a2f72d42bf86ba27f4bb705860dc6de2b7f1c3dd2",
        "f93777c0b639add9f1e7f1ddc9507d655e3bac86079198befe9eb260a3023fcf",
        "fc06cf4c3fdc944d1c9deb27034fe18d6d2d90e0d1ca7a52226ce3c8b123a676"
    ]
    static let lifetimes: Set<String> = [
        "01ae26961a313ddcc04cdc44b5b0541e6bd73c435d7317ff0659fb246a8e8db3",
        "0220ecf4acd9c581e4787a20c6edc55e1badf4a45c92373342ae3bba98f47561",
        "0caf5ca0efb79f453bf70eac29ffbabbb914c8d728c0734865f1ade6a515c444",
        "0ed82058f949bcfe99e1af36f3661120b8e1be17a22ca40c8401b32d0a1bcc06",
        "121d6dc2e7f58c0297ebb3d95c57a0508b594c44f82dddb12699b351899ad10c",
        "15cb39a00132106dda7698ae9bdb99714d5115686eb776e6813af2f6acd10e3a",
        "1b2d6ed3052d3c3fb6b4be65fdf70c14fc4353a77d767df6792fd64b6310908a",
        "2346ec991c9832c3342b5d275755caf5f2e005101bd8c4de4f99159125122bb6",
        "32418ef9d119f2d8ea6d2cc1082e9ee70323b5e6fade888ac833bd20778ddfee",
        "351a7a8208572378b871e88eabebb20566a43e34b4f24e797a964e8607dd0643",
        "4e57ae3352e835bf667feb9bcb8cdf9deeae371b0989d1b0b155761048d615c7",
        "4f5582cc52bbf52ee726cf4d8917b9167eb625b96424bae795db4fb8a96fa2cd",
        "501df69d249f3bf64bf145fd80aab917c73f0774db6c3341bce9c945f8ee8f96",
        "53523c23625b252f4bb91426766eaecedb95290d77369bbf1a0a6f74be45c398",
        "547d81eed16bf5341303f0d9e4af3f5432630b7fe1a7f79b26373b98a90734ca",
        "635f75dabec4c219f58a8fa16b92ed5426107c25703bb8d460b0ba30d20675bf",
        "650c32346fbdc68e27cc8ca1ac3d08f2d6596eb82d1b92a8bebc1b8637e21d59",
        "6b985247fd96f3e4a614cba141d18ae4fa7475d2a93c06d332b5e111cde258aa",
        "757a658c84fe6dffeff58418059afe86d24cfe9587041fe515e0c97fe2f9ccfe",
        "75afdf236c81a4498f1bd94f790cc94668e4a0c6a5ff8544ff9aae4c7a16a4e2",
        "778530b089e00f90e9a382bbd64d9856eacb0ac2944c9bb81392884fc2176535",
        "7b9b14412acc85713867abf2a83e298da72e6b7816c0b48fd6ef516a8b3c3af7",
        "7dd9d18bda333ca7cb185152ea285f0d0f54206796f532342d2e5d6749fbe998",
        "882125922e0012c10dca64d4e324c9d031af6a3c9168901e9d8f1a4b6679eb87",
        "8bbc98b75ee0f5aecdb008d9949a9da4ba1a90d2e79bdf3dd99c1962e7ff8a47",
        "8bd55c3dc266b29e11de8dcac9e9492b82111c5caa86e0713eb513cd1cf9cd93",
        "904dafc9017baa742ab4844dbb1f9ffd1bf58c9abc73f47d439ce86b0e605a22",
        "a684b399287843de8f8c7bad590d7b6b7957e290f7ce7725196a19e8d5388af1",
        "ae76ad5ee38ba00c7299326cfbb708ded67d2b72fc791e44862ee0e01e1abb84",
        "aeabf33eb984578dc9330d4ac0c726c3d117a3052a91b3a1d2862e4d294f5e03",
        "b1e527517bf84f3f3c8adc18bc2b18afc2298f5341c401741b4882c66701279b",
        "b4cb61e5efe9cbea2f3b3f3b7fa0e2786b33d52c937e12378d6d56d778382b4f",
        "ba2b45406fe66ee0a014a0428786d577b343cbb600146182d348b0915fcbae8c",
        "bc980f8a34bbc6ff4c0693bee7dc632e2844e63716504be82151213057e7aa8c",
        "c1482f901893b3ae6870a7035bc5feb7dd7b05e5338b4dfd1718176227afe3b5",
        "c4a3e0a1239135ccf00b469d01769bc9de159de8d44fed6ab3e8500a6aacfb55",
        "ce4293139b2a0bd0f25e7a6bbb09ca461cdc59591034f83866aa982f110c52aa",
        "cfb733c7f3632a617791d8595929e7821b4d0daa770278e5bab71109d6081351",
        "d1235e7e9fb0f49e404694c0f440cd99eb1dab6f2379f7d0692da0561f48dfc8",
        "db8fad6f2314cf1119bdd11928c727f7febdd63b834ea8bd0ccb0196b1950040",
        "db90ac93b0dffa5cee92b7bafe1b63faac034df0a1bb3edd8d3fe5da56fec6a7",
        "e965b3609764575ac99b2739a397ee549bd9e039badf14b0d6dbee771b71a25a",
        "ea76316d9ac0ed2c378304e9aba63a16c2261f36e3d27a2b2c95ecbaed091c2e",
        "edfae94757d34875d9b629d80e940a9a06fcb85de8bfe1ed16f4ad1262d83db4",
        "ee77f2a1f8d8c493ed2f706b0137529301690ec95ae7a09bbd8b310a6fd851cd",
        "ef68f34119b55ce83b805b6f746d9b16bb2f5e556ff274c54a0e692e076e9015",
        "efd055afa8c1dfe1cb9059f3a144e5a6f65e5b5f03cf9d20f1bb2ecdf93fd643",
        "f3dc5c6cc3564efb244cac0559a4b23f04152281f4f860e018f5730dc7eab31d",
        "f6e9a3b7a6c7c1557a1ea827047d7ade18425434cb1837edf3562b19ec43f71d",
        "fdf17de00a831d42cd4880badf9a2c68b028b92a12fd5e0e1202928662e0ac38"
    ]
}

extension Gift {
    enum Outcome: Equatable { case added, wrong, used, alreadyLifetime }

    /// Mã một năm cộng dồn vào hạn còn lại.
    mutating func redeem(_ text: String, kind: GiftCode?, at date: Date = .now) -> Outcome {
        guard let kind else { return .wrong }
        let print = GiftCode.fingerprint(text)
        if used.contains(print) { return .used }
        if isLifetime { return .alreadyLifetime }
        switch kind {
        case .lifetime: isLifetime = true
        case .year: until = Calendar(identifier: .gregorian).date(byAdding: .year, value: 1, to: max(until ?? date, date))
        }
        used.append(print)
        return .added
    }
}
#endif
