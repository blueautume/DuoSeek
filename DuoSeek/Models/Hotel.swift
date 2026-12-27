import CoreLocation
import SwiftUI

enum HotelBrand: String, Codable, CaseIterable, Identifiable {
  case atour, ji, atourS, atourX, light, nature, savhe, other

  var id: String { rawValue }

  static func isHotelQuery(_ query: String) -> Bool {
    ["亚朵", "全季", "JI Hotel", "轻居", "萨和", "见野", "嘉邸"].contains {
      query.localizedStandardContains($0)
    }
  }

  var name: String {
    switch self {
    case .atour: "亚朵酒店"
    case .ji: "全季酒店"
    case .atourS: "亚朵 S"
    case .atourX: "亚朵 X"
    case .light: "轻居"
    case .nature: "亚朵见野"
    case .savhe: "萨和"
    case .other: "其他品牌"
    }
  }

  var shortName: String {
    switch self {
    case .atour: "亚朵"
    case .ji: "全季"
    case .atourS: "S"
    case .atourX: "X"
    case .light: "轻居"
    case .nature: "见野"
    case .savhe: "萨和"
    case .other: "朵"
    }
  }

  var color: Color {
    switch self {
    case .atour: Theme.forest
    case .ji: Color(red: 0.64, green: 0.38, blue: 0.07)
    case .atourS: Color(red: 0.47, green: 0.34, blue: 0.19)
    case .atourX: Color(red: 0.29, green: 0.37, blue: 0.47)
    case .light: Color(red: 0.63, green: 0.39, blue: 0.26)
    case .nature: Color(red: 0.36, green: 0.46, blue: 0.26)
    case .savhe: Color(red: 0.47, green: 0.35, blue: 0.42)
    case .other: .secondary
    }
  }
}

struct Hotel: Codable, Identifiable, Hashable {
  let id: String
  let name: String
  let brand: HotelBrand
  let city: String
  let address: String
  let latitude: Double
  let longitude: Double
  let province: String?
  let district: String?
  let phone: String?
  var phoneSource: String? = nil
  var listingSource: String? = nil

  var hasHistoricalPhone: Bool {
    phoneSource == "confirmed_local_match" || phoneSource == "historical_partial_match"
  }

  var bookingLabel: String {
    brand == .ji ? "前往华住会查询与预订" : "前往亚朵官方查询与预订"
  }

  var bookingURL: URL { HotelBooking(hotel: self).webURL }

  var coordinate: CLLocationCoordinate2D {
    CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
  }

  var mapURL: URL {
    var parts = URLComponents(string: "https://maps.apple.com/")!
    parts.queryItems = [
      URLQueryItem(name: "ll", value: "\(latitude),\(longitude)"),
      URLQueryItem(name: "q", value: name),
    ]
    return parts.url!
  }

  var shareText: String { "\(name)\n\(address)\n\(mapURL.absoluteString)" }

  var telephoneURL: URL? {
    guard let phone else { return nil }
    // Use the first number when the source lists a switchboard and alternatives.
    let primary = phone.components(separatedBy: CharacterSet(charactersIn: "/,，;； ")).first ?? phone
    let digits = primary.filter { $0.isNumber || $0 == "+" }
    return digits.isEmpty ? nil : URL(string: "tel:\(digits)")
  }
}

/// Built at the moment of the tap so a sheet left open overnight uses fresh dates.
struct HotelBooking {
  enum Route { case app, weChat, web }

  let webURL: URL
  let appURL: URL?
  let weChatURL: URL?

  private struct AtourHotelDetail: Encodable {
    let page = "hotelDetail"
    let data: Stay

    struct Stay: Encodable {
      let chainId: Int
      let beginDate: String
      let endDate: String
    }
  }

  init(hotel: Hotel, now: Date = Date()) {
    let isJi = hotel.brand == .ji
    let home = isJi
      ? URL(string: "https://hrewards.huazhu.com/hotel")!
      : URL(string: "https://mobile.yaduo.com/atour/hotel")!
    let id = isJi ? String(hotel.id.dropFirst(3)) : hotel.id
    guard !isJi || hotel.id.hasPrefix("ji:"), !id.isEmpty,
      id.utf8.allSatisfy({ (48...57).contains($0) }), let number = Int(id), number > 0
    else {
      webURL = home
      appURL = nil
      weChatURL = nil
      return
    }

    let formatter = ISO8601DateFormatter()
    formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
    formatter.formatOptions = [.withFullDate]
    let start = formatter.string(from: now)
    let end = formatter.string(from: now.addingTimeInterval(86_400))
    let detail = home.appending(path: "detail")
    if isJi {
      weChatURL = nil
      // Hotel IDs in Huazhu links are strings, including any leading zeroes.
      webURL = detail.appending(queryItems: [
        URLQueryItem(name: "checkInDate", value: start),
        URLQueryItem(name: "checkOutDate", value: end),
        URLQueryItem(name: "hotelId", value: id),
      ])
      appURL = URL(string: "hanting://Hotel/Detail")!.appending(queryItems: [
        URLQueryItem(name: "hotelid", value: id),
        URLQueryItem(name: "citysource", value: "1"),
        URLQueryItem(name: "checkindate", value: start.replacingOccurrences(of: "-", with: "/")),
        URLQueryItem(name: "checkoutdate", value: end.replacingOccurrences(of: "-", with: "/")),
      ])
    } else {
      webURL = detail.appending(queryItems: [URLQueryItem(name: "id", value: id)])
      // WeChat takes the entire mini-program query as one URL-encoded value.
      weChatURL = URL(string: "weixin://dl/business/")!.appending(queryItems: [
        URLQueryItem(name: "appid", value: "wx42c1491feb6d12a1"),
        URLQueryItem(name: "path", value: "subpacks/NormalModule/HotelDetails/HotelDetails"),
        URLQueryItem(name: "query", value: "chainId=\(id)"),
      ])
      // Atour's iPhone launcher encodes the page payload without the in-app bridge's callId.
      let page = AtourHotelDetail(data: .init(chainId: number, beginDate: start, endDate: end))
      // Match the launcher's literal Base64 padding. URLQueryItem would turn "=" into "%3D".
      appURL = (try? JSONEncoder().encode(page)).flatMap { data in
        URL(string: "atourlife://page/jumpToWhere?param=\(data.base64EncodedString())")
      }
    }
  }

  @MainActor
  func open(_ route: Route, using openURL: (URL) async -> Bool) async -> Bool {
    let preferred: URL? = switch route {
    case .app: appURL
    case .weChat: weChatURL
    case .web: nil
    }
    // iOS can tell us whether it handed off the URL, not what the other app displayed.
    if let preferred, await openURL(preferred) { return true }
    return await openURL(webURL)
  }
}

struct HotelCatalog: Decodable {
  struct Source: Decodable, Identifiable {
    let id: String
    let sourceName: String
    let sourceURL: String
    let fetchedAt: String
    let hotelCount: Int
  }

  let sources: [Source]?
  let sourceName: String
  let sourceURL: String
  let fetchedAt: String
  let coverage: String
  let coordinateSystem: String
  let hotels: [Hotel]
}

struct HotelFilter: Equatable {
  var query: String {
    didSet { terms = Self.searchTerms(query) }
  }
  private var terms: [String]
  var city: String?
  var brand: HotelBrand?
  var favoritesOnly = false
  /// An empty set includes every brand. The legacy single-brand filter is
  /// retained for compatibility and is intersected when both are supplied.
  var brands: Set<HotelBrand> = []

  init(query: String = "", city: String? = nil, brand: HotelBrand? = nil,
       favoritesOnly: Bool = false, brands: Set<HotelBrand> = []) {
    self.query = query
    self.terms = Self.searchTerms(query)
    self.city = city
    self.brand = brand
    self.favoritesOnly = favoritesOnly
    self.brands = brands
  }

  private static func searchTerms(_ query: String) -> [String] {
    // Accept both “上海全季” and the official “全季上海…” word order.
    query.replacingOccurrences(of: "JI Hotel", with: "全季", options: .caseInsensitive)
      .replacingOccurrences(of: "全季酒店", with: "全季")
      .replacingOccurrences(of: "全季", with: " 全季 ")
      .split(whereSeparator: \.isWhitespace).map(String.init)
  }

  func matches(_ hotel: Hotel, favorites: Set<String>) -> Bool {
    if let city, hotel.city != city { return false }
    if let brand, hotel.brand != brand { return false }
    if !brands.isEmpty && !brands.contains(hotel.brand) { return false }
    if favoritesOnly && !favorites.contains(hotel.id) { return false }
    if terms.isEmpty { return true }
    if terms.contains("全季") && hotel.brand != .ji { return false }
    let text =
      "\(hotel.name) \(hotel.city) \(hotel.province ?? "") \(hotel.district ?? "") \(hotel.address) \(hotel.brand.name)"
    return terms.allSatisfy { text.localizedStandardContains($0) }
  }
}

enum Theme {
  static let forest = Color(red: 0.17, green: 0.32, blue: 0.28)
  #if os(macOS)
    static let paper = Color(nsColor: .windowBackgroundColor)
    static let canvas = Color(nsColor: .underPageBackgroundColor)
  #else
    static let paper = Color(uiColor: .systemBackground)
    static let canvas = Color(uiColor: .systemGroupedBackground)
  #endif
  static let ink = Color.primary
  static let sage = Color(red: 0.88, green: 0.92, blue: 0.87)
}
