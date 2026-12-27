import CoreLocation
import MapKit
import Observation
import SwiftUI

/// The immutable, bundled directory is shared by windows. Keep the legacy
/// snapshot separate on disk so its Atour and JI refresh tools still work.
private struct HotelSnapshot {
  private struct Supplement: Decodable {
    let fetchedAt: String
    let hotels: [Hotel]
  }

  enum CatalogError: Error { case missingResource, invalidCatalog }

  static let bundled = Result { try HotelSnapshot() }
  let catalog: HotelCatalog
  let groups: [HotelBrandGroup]
  let counts: [HotelBrand: Int]
  let keywords: [String]
  let searchIndex: [String]
  let jiDate: String

  init() throws {
    func read<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
      guard let url = Bundle.main.url(forResource: name, withExtension: "json") else {
        throw CatalogError.missingResource
      }
      return try JSONDecoder().decode(T.self, from: Data(contentsOf: url, options: .mappedIfSafe))
    }
    let base = try read("hotels", as: HotelCatalog.self)
    self.jiDate = base.sources?.first { $0.id == "ji" }?.fetchedAt ?? base.fetchedAt
    let extra = try read("chain-hotels", as: Supplement.self)
    let hotels = base.hotels + extra.hotels
    guard base.coordinateSystem == "WGS-84", !base.hotels.isEmpty, !extra.hotels.isEmpty,
          Set(hotels.map(\.id)).count == hotels.count,
          hotels.allSatisfy({ CLLocationCoordinate2DIsValid($0.coordinate) && !$0.name.isEmpty }),
          extra.hotels.allSatisfy({ $0.channels?.first?.brand == $0.brand }) else {
      throw CatalogError.invalidCatalog
    }

    var counts: [HotelBrand: Int] = [:]
    for hotel in hotels {
      counts[hotel.brand, default: 0] += 1
      for partner in hotel.channels?.dropFirst() ?? [] {
        counts[partner.brand, default: 0] += 1
      }
    }
    self.counts = counts
    let groups = HotelGroup.allCases.map { group in
      let brands = counts.keys.filter { $0.group == group }.sorted {
        let lhs = counts[$0, default: 0], rhs = counts[$1, default: 0]
        return lhs == rhs ? $0.name < $1.name : lhs > rhs
      }
      return HotelBrandGroup(group: group, brands: brands, count: brands.reduce(0) {
        $0 + counts[$1, default: 0]
      })
    }
    guard groups.allSatisfy({ !$0.brands.isEmpty }) else { throw CatalogError.invalidCatalog }
    self.groups = groups

    let sources = groups.map { item in
      let group = item.group
      let date = group == .atour ? base.sources?.first { $0.id == "atour" }?.fetchedAt : nil
      return HotelCatalog.Source(
        id: group.rawValue, sourceName: group.name, sourceURL: group.website.absoluteString,
        fetchedAt: date ?? extra.fetchedAt, hotelCount: item.count)
    }
    self.catalog = HotelCatalog(
      sources: sources, sourceName: "连锁酒店目录", sourceURL: base.sourceURL,
      fetchedAt: extra.fetchedAt,
      coverage: "中国大陆 10 个集团。合作门店分别计入各集团，在地图和总数中只计一次。部分门店仅有约略位置，请在预订前核对地址。",
      coordinateSystem: "WGS-84 + approximate", hotels: hotels)
    let groupWords = HotelGroup.allCases.flatMap { [$0.name, $0.rawValue, $0.miniProgramName] }
    let brandWords = counts.keys.flatMap { [$0.name] + $0.searchAliases }
    let aliases = ["汉庭", "全季", "亚朵", "锦江", "东呈", "华住", "首旅", "如家", "假日", "速8", "丽枫", "维也纳"]
    self.keywords = Set((brandWords + groupWords + aliases).map(\.normalizedHotelText))
      .filter { $0.count > 1 }
      .sorted { $0.count == $1.count ? $0 < $1 : $0.count > $1.count }
    self.searchIndex = hotels.map(\.searchText)
  }
}


@MainActor @Observable
final class HotelStore {
  private var snapshot: HotelSnapshot?
  var catalog: HotelCatalog? { snapshot?.catalog }
  var brandGroups: [HotelBrandGroup] { snapshot?.groups ?? [] }
  var brandCounts: [HotelBrand: Int] { snapshot?.counts ?? [:] }
  @ObservationIgnored private var lastSearch: (
    text: String, filter: HotelFilter, favorites: Set<String>, limit: Int, hotels: [Hotel]
  )?
  @ObservationIgnored fileprivate private(set) var catalogGeneration = 0
  var availableBrands: [HotelBrand] { brandGroups.flatMap(\.brands) }
  private(set) var loadError: String?
  private(set) var favorites: Set<String>
  var filter = HotelFilter()
  var selectedHotelID: String?
  var region = MKCoordinateRegion(
    center: CLLocationCoordinate2D(latitude: 34.3, longitude: 106.0),
    span: MKCoordinateSpan(latitudeDelta: 40, longitudeDelta: 55)
  )
  private let defaults: UserDefaults
  private let results = HotelResultsCache()

  init(defaults: UserDefaults = .standard, deferLoading: Bool = false) {
    self.defaults = defaults
    favorites = Set(defaults.stringArray(forKey: "savedHotelIDs") ?? [])
    if !deferLoading { apply(HotelSnapshot.bundled) }
  }

  var hotels: [Hotel] { catalog?.hotels ?? [] }
  var filteredHotels: [Hotel] {
    results.hotels(in: self, matching: filter)
  }
  var cities: [(name: String, count: Int)] {
    Dictionary(grouping: hotels, by: \.city)
      .map { (name: $0.key, count: $0.value.count) }
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
  var hasFilters: Bool { filter != HotelFilter() }
  var snapshotDate: String { String(catalog?.fetchedAt.prefix(10) ?? "") }

  func snapshotDate(for hotel: Hotel) -> String {
    if hotel.brand == .ji { return String(snapshot?.jiDate.prefix(10) ?? "") }
    let sourceID = hotel.brand.group.rawValue
    guard let source = catalog?.sources?.first(where: { $0.id == sourceID }) else {
      return snapshotDate
    }
    return String(source.fetchedAt.prefix(10))
  }

  var visibleHotels: [Hotel] {
    let center = CLLocation(latitude: region.center.latitude, longitude: region.center.longitude)
    return filteredHotels.filter { hotel in
      let latitudeDistance = abs(hotel.latitude - region.center.latitude)
      let longitudeDistance = abs(
        (hotel.longitude - region.center.longitude + 540).truncatingRemainder(dividingBy: 360) - 180
      )
      return latitudeDistance <= region.span.latitudeDelta / 2
        && longitudeDistance <= region.span.longitudeDelta / 2
    }.map { hotel in
      (
        hotel: hotel,
        distance: CLLocation(latitude: hotel.latitude, longitude: hotel.longitude).distance(
          from: center)
      )
    }.sorted { $0.distance < $1.distance }.map(\.hotel)
  }

  /// Distances are straight-line distances from the chosen place, rather than
  /// routes or travel estimates. MapKit and the bundled catalogue use WGS-84.
  func nearbyHotels(
    to coordinate: CLLocationCoordinate2D,
    radius: CLLocationDistance = 10_000
  ) -> [NearbyHotel] {
    results.nearby(in: self, matching: filter, around: coordinate, radius: radius)
  }

  func toggleFavorite(_ hotel: Hotel) {
    if !favorites.insert(hotel.id).inserted { favorites.remove(hotel.id) }
    defaults.set(favorites.sorted(), forKey: "savedHotelIDs")
  }

  /// Decode and index on a worker on first launch. A foreground SwiftUI
  /// render should not pay the cost of reading 40,000 rows.
  func loadIfNeeded() async {
    guard snapshot == nil && loadError == nil else { return }
    let result = await Task.detached(priority: .userInitiated) { HotelSnapshot.bundled }.value
    guard !Task.isCancelled, snapshot == nil else { return }
    apply(result)
  }

  func load() {
    apply(Result { try HotelSnapshot() })
  }

  private func apply(_ result: Result<HotelSnapshot, Error>) {
    switch result {
    case .success(let value):
      snapshot = value
      catalogGeneration += 1
      lastSearch = nil
      loadError = nil
    case .failure:
      loadError = "酒店目录暂时无法读取，请重新尝试。"
    }
  }

  func isHotelQuery(_ query: String) -> Bool {
    let value = query.normalizedHotelText
    return HotelBrand.isHotelQuery(query)
      || snapshot?.keywords.contains(where: { value.contains($0) }) == true
  }

  func searchHotels(query: String, filter: HotelFilter, limit: Int) -> [Hotel] {
    guard let snapshot, limit > 0 else { return [] }
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines).normalizedHotelText
    guard !text.isEmpty else { return [] }
    let saved = filter.favoritesOnly ? favorites : []
    if let cached = lastSearch, cached.text == text, cached.filter == filter,
       cached.favorites == saved, cached.limit == limit { return cached.hotels }

    var local = filter
    // The directory uses both “brand + city” and “city + brand” name order.
    if let keyword = snapshot.keywords.first(where: { text.contains($0) }) {
      local.query = text.replacingOccurrences(of: keyword, with: " \(keyword) ")
    } else {
      local.query = text
    }
    let source = snapshot.catalog.hotels
    var matches: [Hotel] = []
    for index in source.indices {
      if local.matches(source[index], favorites: saved, indexedText: snapshot.searchIndex[index]) {
        matches.append(source[index])
        if matches.count == limit { break }
      }
    }
    lastSearch = (text, filter, saved, limit, matches)
    return matches
  }
}

/// One cache per map. Kept outside observation so reading the map or sidebar
/// never triggers another SwiftUI update. Only the latest filter and area survive.
@MainActor
final class HotelResultsCache {
  private var filtered: (
    generation: Int, filter: HotelFilter, favorites: Set<String>, hotels: [Hotel]
  )?
  private var area: (
    center: CLLocationCoordinate2D, radius: CLLocationDistance, hotels: [NearbyHotel]
  )?

  func hotels(in store: HotelStore, matching filter: HotelFilter) -> [Hotel] {
    // Read the observed inputs even on a hit. A favorite change only affects
    // the map when the active filter actually restricts it to favorites.
    let source = store.hotels
    let favorites: Set<String> = filter.favoritesOnly ? store.favorites : []
    if let filtered, filtered.generation == store.catalogGeneration,
      filtered.filter == filter, filtered.favorites == favorites
    {
      return filtered.hotels
    }
    let hotels = filter == HotelFilter()
      ? source : source.filter { filter.matches($0, favorites: favorites) }
    filtered = (store.catalogGeneration, filter, favorites, hotels)
    area = nil
    return hotels
  }

  func nearby(
    in store: HotelStore, matching filter: HotelFilter,
    around center: CLLocationCoordinate2D, radius: CLLocationDistance
  ) -> [NearbyHotel] {
    let source = hotels(in: store, matching: filter)
    if let area, area.center.latitude == center.latitude,
      area.center.longitude == center.longitude, area.radius == radius
    {
      return area.hotels
    }
    let hotels = NearbyHotel.find(in: source, around: center, radius: radius)
    area = (center, radius, hotels)
    return hotels
  }
}

struct NearbyHotel: Identifiable, Hashable {
  let hotel: Hotel
  let distance: CLLocationDistance

  var id: String { hotel.id }

  var formattedDistance: String {
    guard distance.isFinite, distance >= 0 else { return "—" }
    if distance < 1_000 { return "\(Int(max(0, distance).rounded()))米" }
    return "\((distance / 1_000).formatted(.number.precision(.fractionLength(1))))公里"
  }

  static func find(
    in hotels: [Hotel], around coordinate: CLLocationCoordinate2D,
    radius: CLLocationDistance = 10_000
  ) -> [NearbyHotel] {
    guard CLLocationCoordinate2DIsValid(coordinate), radius.isFinite, radius > 0 else { return [] }
    let origin = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
    // One degree of latitude is over 110 km everywhere on WGS-84. A looser
    // bound skips distant cities without changing exact distances at the edge.
    let latitudeLimit = radius / 100_000
    return hotels.compactMap { hotel in
      guard abs(hotel.latitude - coordinate.latitude) <= latitudeLimit,
        CLLocationCoordinate2DIsValid(hotel.coordinate) else { return nil }
      let distance = CLLocation(latitude: hotel.latitude, longitude: hotel.longitude).distance(
        from: origin)
      guard distance.isFinite, distance <= radius else { return nil }
      return NearbyHotel(hotel: hotel, distance: distance)
    }.sorted {
      if $0.distance == $1.distance { return $0.id < $1.id }
      return $0.distance < $1.distance
    }
  }
}

@MainActor @Observable
final class LocationService: NSObject, @preconcurrency CLLocationManagerDelegate {
  private let manager = CLLocationManager()
  private(set) var isAuthorized = false
  private(set) var location: CLLocation?
  var message: String?
  var onLocate: ((CLLocationCoordinate2D) -> Void)?
  private var wantsLocation = false

  override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    isAuthorized = Self.authorizationAllowsLocation(manager.authorizationStatus)
  }

  func locate() {
    wantsLocation = true
    switch manager.authorizationStatus {
    case .notDetermined: manager.requestWhenInUseAuthorization()
    case .authorizedAlways: manager.requestLocation()
    #if !os(macOS)
      case .authorizedWhenInUse: manager.requestLocation()
    #endif
    case .denied, .restricted: message = "请在系统设置中允许寻朵访问位置，即可查看附近酒店。"
    @unknown default: message = "当前无法获取位置，请稍后再试。"
    }
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    isAuthorized = Self.authorizationAllowsLocation(manager.authorizationStatus)
    if isAuthorized && wantsLocation { manager.requestLocation() }
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let latest = locations.last else { return }
    wantsLocation = false
    location = latest
    onLocate?(latest.coordinate)
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    message = "暂时无法获取当前位置，可以搜索城市或拖动地图查找酒店。"
  }

  private static func authorizationAllowsLocation(_ status: CLAuthorizationStatus) -> Bool {
    #if os(macOS)
      status == .authorizedAlways
    #else
      status == .authorizedWhenInUse || status == .authorizedAlways
    #endif
  }
}
