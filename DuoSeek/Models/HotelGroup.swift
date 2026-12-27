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

  /// Use a recognizable word or monogram inside the pin. MapKit displays the
  /// complete property name beneath it. Never cut a new brand mid-word.
  var shortName: String {
    if let label = Self.pinLabels[name] { return label }
    let stem = name.hasSuffix("酒店") ? String(name.dropLast(2)) : name
    if (1...3).contains(stem.count), stem.allSatisfy({ $0.isLetter || $0.isNumber }) {
      return stem
    }
    return group.pinLabel
  }

  private static let pinLabels: [String: String] = [
    "亚朵 S": "S", "亚朵 X": "X", "亚朵见野": "见野", "A.T.HOUSE": "嘉邸",
    "瑞贝庭公寓酒店": "瑞贝庭", "城际服务公寓酒店": "城际", "CitiGO欢阁": "欢阁",
    "CitiGO HOUSE欢阁公寓": "欢阁", "CitiGO欢阁臻选": "欢阁", "花间系列": "花间",
    "美仑美奂": "美仑", "美仑国际": "美仑", "全季大观": "全季", "宜必思尚品": "宜必思",
    "桔子水晶": "水晶", "汉庭优佳": "汉庭", "汉庭快捷": "汉庭", "永乐半山": "半山",
    "城家公寓酒店": "城家", "城家公寓": "城家", "城家高级公寓": "城家", "城家员宿公寓": "城家",
    "施柏阁酒店公寓": "施柏阁", "施柏阁大观": "施柏阁", "瑞士酒店公寓": "瑞士",
    "海口国宾馆": "国宾", "索菲特传奇": "索菲特", "雅高品睿": "品睿", "诺富特套房": "诺富特",
    "JO&JOE": "JO",

    "锦江之星": "锦江", "锦江之星品尚": "品尚", "锦江之星风尚": "风尚", "锦江都城": "都城",
    "维也纳国际酒店": "维也纳", "维也纳3好酒店": "3好", "维也纳智好酒店": "智好",
    "维也纳公寓": "维也纳", "维也纳好眠国际酒店": "好眠", "维纳斯国际酒店": "维纳斯",
    "维纳斯皇家酒店": "维纳斯", "维纳斯度假村": "维纳斯", "喆啡·锐品": "喆啡",
    "希岸·轻雅": "希岸", "希岸DELUXE": "希岸", "7天优品": "7天", "凯里亚德": "K",
    "丽笙精选": "丽笙", "非繁云居": "非繁", "非繁城品": "非繁", "非繁轻简": "非繁",
    "欧暇·地中海": "欧暇", "百时快捷": "百时", "晖廷云居": "晖廷", "庭冉云居": "庭冉",
    "金广快捷": "金广", "瑰悦缤致": "瑰悦", "ZMAX": "ZMAX",

    "如家·neo": "如家", "如家商旅（金标）": "如家", "如家商旅": "如家", "如家精选": "如家",
    "如家联盟": "如家", "如家云联盟": "如家", "驿居（金牌）": "驿居", "逸扉度假酒店": "逸扉",
    "素柏·云酒店": "素柏", "派柏·云酒店": "派柏", "睿柏·云酒店": "睿柏", "诗柏·云酒店": "诗柏",
    "华驿精选": "华驿", "华驿智旅": "华驿", "华驿国际": "华驿", "华驿易居": "华驿",
    "华驿民宿": "华驿", "华驿公寓": "华驿", "华驿浩睡": "浩睡", "华驿优家": "华驿",
    "华驿浩睡精选": "浩睡", "华驿云栖公寓": "云栖", "华驿酒店公寓": "华驿", "华驿优品": "华驿",
    "和颐至尊": "和颐", "和颐至尚": "和颐", "和颐至格": "和颐", "和颐·体验店": "和颐",
    "云上四季": "云上", "云上四季民宿": "云上", "云上四季尚品": "云上",
    "建国扉缦": "扉缦", "建国璞隐": "璞隐", "建国铂萃": "铂萃", "建国熹上": "熹上",
    "建国饭店": "建国", "建国宾馆": "建国", "建国度假酒店": "建国", "建国国际酒店": "建国",
    "建国温泉酒店": "建国", "京伦饭店": "京伦", "柏丽艾尚国际": "柏丽",
    "万信至格酒店": "至格", "万信至格温泉酒店": "至格", "万信瑞铂酒店": "瑞铂", "万信国际酒店": "万信",
    "首旅南苑": "南苑", "上合南苑": "南苑", "南苑环球": "南苑", "南苑饭店": "南苑",
    "南山会馆": "南山", "索特兰纳酒店": "索特", "UP浩睡酒店": "浩睡", "YouU悠游电竞酒店": "悠游",
    "YUNIK": "Y", "YUNIK电竞酒店": "Y",

    "乔治莫兰迪": "莫兰迪", "城市便捷": "便捷", "城市精选": "城市", "宜尚Plus": "宜尚",
    "希尔顿欢朋": "欢朋", "希尔顿逸林": "逸林", "希尔顿花园": "花园", "希尔顿惠庭": "惠庭",
    "希尔顿格芮精选": "格芮", "希尔顿嘉悦里": "嘉悦里", "希尔顿启缤精选": "启缤", "华尔道夫": "WA",
    "智选假日": "智选", "皇冠假日": "皇冠", "假日度假": "假日", "洲至奢选": "洲至", "voco": "voco",
    "臻品之选": "臻品", "福朋喜来登": "福朋", "Design Hotels": "DH", "JW万豪": "JW",
    "万豪行政公寓": "万豪", "万豪旅享家公寓": "万豪", "Moxy": "Moxy", "豪华精选": "豪华",
    "丽思卡尔顿": "丽思", "丽思卡尔顿隐世精品度假酒店": "丽思", "傲途格精选": "傲途格",
    "温德姆花园": "花园", "温德姆至尊豪廷": "豪廷", "爵怡温德姆": "爵怡",
    "Hawthorn Extended Stay": "H", "Wingate": "W", "Baymont": "B",
  ]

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

private extension HotelGroup {
  var pinLabel: String {
    switch self {
    case .atour: "亚朵"
    case .hworld: "华住"
    case .jinjiang: "锦江"
    case .bth: "首旅"
    case .dossen: "东呈"
    default: name
    }
  }
}

struct HotelBrandGroup: Identifiable {
  let group: HotelGroup
  let brands: [HotelBrand]
  let count: Int
  var id: HotelGroup { group }
}

struct HotelChannel: Codable, Hashable {
  let brand: HotelBrand
  let hotelId: String?
  let url: String?
  let wechatURL: String?
}
