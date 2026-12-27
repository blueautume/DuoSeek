import CoreLocation
import SwiftUI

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
  var approximate: Bool? = nil
  var channels: [HotelChannel]? = nil

  var isApproximate: Bool { approximate == true }

  var bookingDestinations: [HotelBooking] {
    guard let channels else { return [HotelBooking(hotel: self)] }
    let routes = channels.filter { $0.url != nil }.map { HotelBooking(hotel: self, channel: $0) }
    return routes.isEmpty ? [HotelBooking(hotel: self)] : routes
  }

  var hasHistoricalPhone: Bool {
    phoneSource == "confirmed_local_match" || phoneSource == "historical_partial_match"
  }

  var bookingLabel: String {
    switch brand.group {
    case .atour: "前往亚朵官方查询与预订"
    case .hworld: "前往华住会查询与预订"
    default: "前往\(brand.group.name)查询与预订"
    }
  }

  var bookingURL: URL { HotelBooking(hotel: self).webURL }

  var coordinate: CLLocationCoordinate2D {
    CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
  }

  var mapURL: URL {
    var parts = URLComponents(string: "https://maps.apple.com/")!
    if isApproximate {
      parts.queryItems = [URLQueryItem(name: "q", value: "\(city) \(name)")]
      return parts.url!
    }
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
    let primary = phone.components(separatedBy: CharacterSet(charactersIn: "/,，;；转")).first ?? phone
    let digits = primary.filter { $0.isNumber || $0 == "+" }
    return digits.count < 6 ? nil : URL(string: "tel:\(digits)")
  }
}

/// Built at the moment of the tap so a sheet left open overnight uses fresh dates.
struct HotelBooking {
  enum Route { case app, weChat, web }

  let group: HotelGroup
  let webURL: URL
  let appURL: URL?
  let weChatURL: URL?
  private let atourName: String?

  init(hotel: Hotel, channel: HotelChannel? = nil, now: Date = Date()) {
    let source = channel ?? hotel.channels?.first(where: { $0.url != nil })
    let group = source?.brand.group ?? hotel.brand.group
    self.group = group
    atourName = group == .atour ? hotel.name : nil

    let fallback = source?.url.flatMap(URL.init(string:)).flatMap {
      $0.scheme == "https" && $0.host != nil ? $0 : nil
    } ?? group.website
    let detail = group.website.appending(path: "detail")
    switch group {
    case .atour:
      let id = hotel.id
      guard id.utf8.allSatisfy({ (48...57).contains($0) }), let number = Int(id), number > 0 else {
        webURL = fallback
        appURL = nil
        weChatURL = nil
        return
      }
      webURL = detail.appending(queryItems: [URLQueryItem(name: "id", value: id)])
      appURL = URL(string: "atourlife://")
      weChatURL = Self.miniProgram(
        appID: "wx42c1491feb6d12a1", path: "subpacks/NormalModule/HotelDetails/HotelDetails",
        query: "chainId=\(id)")
    case .hworld:
      let isJi = hotel.brand == .ji
      let id = isJi && hotel.id.hasPrefix("ji:") ? String(hotel.id.dropFirst(3)) : source?.hotelId
      guard let id, Self.isIdentifier(id), !isJi || (Int(id) ?? 0) > 0 else {
        webURL = fallback
        appURL = nil
        weChatURL = nil
        return
      }
      let formatter = ISO8601DateFormatter()
      formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
      formatter.formatOptions = [.withFullDate]
      let start = formatter.string(from: now)
      let end = formatter.string(from: now.addingTimeInterval(86_400))
      weChatURL = Self.miniProgram(
        appID: "wx286efc12868f2559", path: "packages/booking/pages/hotel/detail/index",
        query: "hotelId=\(id)&checkInDate=\(start)&checkOutDate=\(end)&dayCount=1")
      webURL = isJi ? detail.appending(queryItems: [
        URLQueryItem(name: "checkInDate", value: start),
        URLQueryItem(name: "checkOutDate", value: end),
        URLQueryItem(name: "hotelId", value: id),
      ]) : fallback
      appURL = URL(string: "hanting://Hotel/Detail")!.appending(queryItems: [
        URLQueryItem(name: "hotelid", value: id),
        URLQueryItem(name: "citysource", value: "1"),
        URLQueryItem(name: "checkindate", value: start.replacingOccurrences(of: "-", with: "/")),
        URLQueryItem(name: "checkoutdate", value: end.replacingOccurrences(of: "-", with: "/")),
      ])
    case .jinjiang:
      webURL = fallback
      appURL = nil
      if let id = source?.hotelId, Self.isIdentifier(id) {
        weChatURL = Self.miniProgram(
          appID: "wx4e5614dba2dc7974", path: "project/hotel/views/detail/detail",
          query: "innId=\(id)")
      } else {
        weChatURL = nil
      }
    case .hilton:
      webURL = fallback
      appURL = nil
      // The fragment is the hotel's opaque identifier on Hilton's WeChat handoff page.
      if let link = source?.wechatURL, link.hasPrefix("https://digital.hilton.com.cn/mp/t#"),
         let url = URL(string: link), url.fragment?.isEmpty == false {
        weChatURL = url
      } else {
        weChatURL = nil
      }
    default:
      webURL = fallback
      appURL = nil
      weChatURL = nil
    }
  }

  private static func isIdentifier(_ value: String) -> Bool {
    !value.isEmpty && value.allSatisfy {
      $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_")
    }
  }

  private static func miniProgram(appID: String, path: String, query: String) -> URL {
    // Encode the entire inner query once, including its equals sign.
    URL(string: "weixin://dl/business/")!.appending(queryItems: [
      URLQueryItem(name: "appid", value: appID),
      URLQueryItem(name: "path", value: path),
      URLQueryItem(name: "query", value: query),
    ])
  }

  @MainActor
  func open(
    _ route: Route, copyHotelName: (String) -> Void, using openURL: (URL) async -> Bool
  ) async -> Bool {
    let preferred: URL? = switch route {
    case .app: appURL
    case .weChat: weChatURL
    case .web: nil
    }
    if let preferred {
      // Copy while DuoSeek is still in the foreground so the name is ready to paste on arrival.
      if route == .app, let atourName { copyHotelName(atourName) }
      if await openURL(preferred) { return true }
    }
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
  var hideApproximate: Bool = false
  /// An empty set includes every brand. The legacy single-brand filter is
  /// retained for compatibility and is intersected when both are supplied.
  var brands: Set<HotelBrand> = []

  init(query: String = "", city: String? = nil, brand: HotelBrand? = nil,
       favoritesOnly: Bool = false, brands: Set<HotelBrand> = [], hideApproximate: Bool = false) {
    self.query = query
    self.terms = Self.searchTerms(query)
    self.city = city
    self.brand = brand
    self.favoritesOnly = favoritesOnly
    self.brands = brands
    self.hideApproximate = hideApproximate
  }

  private static func searchTerms(_ query: String) -> [String] {
    // Accept both “上海全季” and the official “全季上海…” word order.
    query.replacingOccurrences(of: "JI Hotel", with: "全季", options: .caseInsensitive)
      .replacingOccurrences(of: "全季酒店", with: "全季")
      .replacingOccurrences(of: "全季", with: " 全季 ")
      .normalizedHotelText
      .split(whereSeparator: \.isWhitespace).map(String.init)
  }

  func includes(_ brand: HotelBrand) -> Bool {
    (self.brand == nil || self.brand == brand) && (brands.isEmpty || brands.contains(brand))
  }

  func matches(_ hotel: Hotel, favorites: Set<String>, indexedText: String? = nil) -> Bool {
    if hideApproximate && hotel.isApproximate { return false }
    if let city, hotel.city != city { return false }
    // Selecting two distributors of a property must still produce one pin.
    if !includes(hotel.brand),
       hotel.channels?.contains(where: { includes($0.brand) }) != true { return false }
    if favoritesOnly && !favorites.contains(hotel.id) { return false }
    if terms.isEmpty { return true }
    if terms.contains("全季") && hotel.brand != .ji { return false }
    let text = indexedText ?? hotel.searchText
    return terms.allSatisfy { text.contains($0) }
  }
}

extension String {
  var normalizedHotelText: String {
    lowercased().replacingOccurrences(of: "麗", with: "丽")
      .replacingOccurrences(of: "臺", with: "台")
  }
}

extension Hotel {
  var searchText: String {
    var text = "\(name) \(city) \(province ?? "") \(district ?? "") \(address) \(id)"
    func append(_ brand: HotelBrand) {
      let group = brand.group
      text += " \(brand.name) \(group.name) \(group.rawValue) \(group.miniProgramName)"
      for alias in brand.searchAliases { text += " " + alias }
    }
    append(brand)
    if let channels {
      for channel in channels where channel.brand != brand {
        append(channel.brand)
        if let number = channel.hotelId { text += " " + number }
      }
    }
    return text.normalizedHotelText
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
