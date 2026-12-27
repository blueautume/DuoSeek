import SwiftUI

enum HotelGroup: String, CaseIterable, Identifiable {
  case atour, hworld, jinjiang, bth, dossen, hilton, ihg, marriott, accor, wyndham

  var id: Self { self }

  var name: String {
    switch self {
    case .atour: "亚朵集团"
    case .hworld: "华住集团"
    case .jinjiang: "锦江酒店"
    case .bth: "首旅如家"
    case .dossen: "东呈集团"
    case .hilton: "希尔顿"
    case .ihg: "洲际"
    case .marriott: "万豪"
    case .accor: "雅高"
    case .wyndham: "温德姆"
    }
  }

  var miniProgramName: String {
    switch self {
    case .atour: "亚朵"
    case .hworld: "华住会"
    case .jinjiang: "锦江荟"
    case .bth: "首旅如家酒店集团"
    case .dossen: "东呈青猫会酒店预订"
    case .hilton: "希尔顿官方预订"
    case .ihg: "洲际优悦会"
    case .marriott: "万豪旅享家"
    case .accor: "雅高心悦界"
    case .wyndham: "Wyndham酒店及度假村官方预订"
    }
  }

  var website: URL {
    let host = switch self {
    case .atour: "mobile.yaduo.com/atour/hotel"
    case .hworld: "hrewards.huazhu.com/hotel"
    case .jinjiang: "hotel.bestwehotel.com"
    case .bth: "www.bthhotels.com"
    case .dossen: "www.dossen.com"
    case .hilton: "www.hilton.com.cn"
    case .ihg: "www.ihg.com.cn"
    case .marriott: "www.marriott.com.cn"
    case .accor: "all.accor.com"
    case .wyndham: "www.wyndhamhotels.com/zh-cn"
    }
    return URL(string: "https://" + host)!
  }

  var color: Color {
    switch self {
    case .atour: Theme.forest
    case .hworld: Color(red: 0.67, green: 0.32, blue: 0.09)
    case .jinjiang: Color(red: 0.40, green: 0.26, blue: 0.64)
    case .bth: Color(red: 0.70, green: 0.20, blue: 0.14)
    case .dossen: Color(red: 0.03, green: 0.45, blue: 0.43)
    case .hilton: Color(red: 0.06, green: 0.30, blue: 0.60)
    case .ihg: Color(red: 0.52, green: 0.32, blue: 0.18)
    case .marriott: Color(red: 0.60, green: 0.11, blue: 0.26)
    case .accor: Color(red: 0.20, green: 0.25, blue: 0.51)
    case .wyndham: Color(red: 0.00, green: 0.42, blue: 0.59)
    }
  }
}

/// Group-qualified keys distinguish a brand offered by two reservation channels.
/// The original catalogue's short keys remain valid, including "ji".
struct HotelBrand: Hashable, Identifiable, Codable, RawRepresentable {
  let rawValue: String
  let group: HotelGroup
  let name: String
  var id: String { rawValue }

  private init(_ key: String, _ name: String, group: HotelGroup = .atour) {
    self.rawValue = key
    self.group = group
    self.name = name
  }

  static let atour = Self("atour", "亚朵酒店")
  static let ji = Self("ji", "全季酒店", group: .hworld)
  static let atourS = Self("atourS", "亚朵 S")
  static let atourX = Self("atourX", "亚朵 X")
  static let light = Self("light", "轻居")
  static let nature = Self("nature", "亚朵见野")
  static let savhe = Self("savhe", "萨和")
  // The original catalogue stores Shanghai A.T.HOUSE under this legacy key.
  static let atHouse = Self("other", "A.T.HOUSE")

  private static let original = Dictionary(
    uniqueKeysWithValues: [atour, ji, atourS, atourX, light, nature, savhe, atHouse].map { ($0.rawValue, $0) })

  init?(rawValue: String) {
    if let original = Self.original[rawValue] {
      self = original
      return
    }
    guard let delimiter = rawValue.firstIndex(of: ":"),
          let group = HotelGroup(rawValue: String(rawValue[..<delimiter])) else { return nil }
    let label = String(rawValue[rawValue.index(after: delimiter)...])
    guard !label.isEmpty else { return nil }
    self.init(rawValue, label, group: group)
  }

  init(from decoder: Decoder) throws {
    let value = try decoder.singleValueContainer()
    guard let brand = Self(rawValue: try value.decode(String.self)) else {
      throw DecodingError.dataCorruptedError(in: value, debugDescription: "Invalid hotel brand")
    }
    self = brand
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }

  var searchAliases: [String] {
    self == .atHouse ? ["Athouse", "嘉邸"] : []
  }

  /// Use the first two visible letters or digits. For one-letter brands like
  /// W酒店 the generic suffix should not become part of the mark.
  var shortName: String {
    let label = name == "其他品牌" ? group.name : name
    let stem = label.hasSuffix("酒店") && label.count > 2 ? label.dropLast(2) : label[...]
    let prefix = stem.lazy.filter { $0.isLetter || $0.isNumber }.prefix(2)
    return prefix.isEmpty ? String(group.name.prefix(2)) : String(prefix)
  }

  var color: Color {
    switch self {
    case .ji: Color(red: 0.64, green: 0.38, blue: 0.07)
    case .atourS: Color(red: 0.47, green: 0.34, blue: 0.19)
    case .atourX: Color(red: 0.29, green: 0.37, blue: 0.47)
    case .light: Color(red: 0.63, green: 0.39, blue: 0.26)
    case .nature: Color(red: 0.36, green: 0.46, blue: 0.26)
    case .savhe: Color(red: 0.47, green: 0.35, blue: 0.42)
    case .atHouse: Theme.forest
    default: group.color
    }
  }

  static func isHotelQuery(_ query: String) -> Bool {
    ["酒店", "亚朵", "全季", "JI Hotel", "轻居", "萨和", "见野", "嘉邸", "A.T.HOUSE", "Athouse"].contains {
      query.localizedStandardContains($0)
    }
  }
}

struct HotelBrandGroup: Identifiable {
  let group: HotelGroup
  let brands: [HotelBrand]
  let count: Int
  var id: HotelGroup { group }

  func selectionSummary(_ selection: Set<HotelBrand>) -> String? {
    let chosen = brands.filter(selection.contains)
    guard !chosen.isEmpty else { return nil }
    if chosen.count == brands.count && chosen.count > 1 { return "已选全部" }
    return "已选 " + chosen.map(\.name).joined(separator: "、")
  }
}

struct HotelChannel: Codable, Hashable {
  let brand: HotelBrand
  let hotelId: String?
  let url: String?
  let wechatURL: String?
}
