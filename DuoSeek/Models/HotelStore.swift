import CoreLocation
import MapKit
import Observation
import SwiftUI

@MainActor @Observable
final class HotelStore {
  private(set) var catalog: HotelCatalog?
  @ObservationIgnored fileprivate private(set) var catalogGeneration = 0
  private(set) var availableBrands: [HotelBrand] = []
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

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    favorites = Set(defaults.stringArray(forKey: "savedHotelIDs") ?? [])
    load()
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
    let sourceID = hotel.brand == .ji ? "ji" : "atour"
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

  func load() {
    do {
      guard let url = Bundle.main.url(forResource: "hotels", withExtension: "json") else {
        throw CatalogError.missingResource
      }
      let catalog = try JSONDecoder().decode(HotelCatalog.self, from: Data(contentsOf: url))
      guard catalog.coordinateSystem == "WGS-84", !catalog.hotels.isEmpty,
        Set(catalog.hotels.map(\.id)).count == catalog.hotels.count,
        catalog.hotels.allSatisfy({
          CLLocationCoordinate2DIsValid($0.coordinate) && !$0.name.isEmpty
        })
      else {
        throw CatalogError.invalidCatalog
      }
      let brands = Set(catalog.hotels.map(\.brand))
      availableBrands = HotelBrand.allCases.filter(brands.contains)
      catalogGeneration += 1
      self.catalog = catalog
      loadError = nil
    } catch {
      loadError = "酒店目录暂时无法读取，请重新尝试。"
    }
  }

  private enum CatalogError: Error { case missingResource, invalidCatalog }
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
