import CoreLocation
import MapKit
import Observation

enum MacSelection: Identifiable, Hashable {
  case place(PlaceResult)
  case hotel(Hotel)

  var id: String {
    switch self {
    case .place(let place): "place:\(place.id)"
    case .hotel(let hotel): "hotel:\(hotel.id)"
    }
  }
}

enum MacBrowseMode: String, CaseIterable, Identifiable {
  case explore = "探索"
  case saved = "收藏"
  var id: Self { self }
}

/// Search, map camera and brand selections belong to a window. The app shares
/// its catalogue and saved hotels across windows through the same HotelStore.
@MainActor @Observable
final class MacExploreSession {
  let store: HotelStore
  let search = PlaceSearchService()
  let location = LocationService()
  var query = ""
  private let results = HotelResultsCache()
  private var mapFilter = HotelFilter()
  var brands: Set<HotelBrand> {
    get { mapFilter.brands }
    set { mapFilter.brands = newValue }
  }
  var browseMode = MacBrowseMode.explore
  var selectedPlace: PlaceResult?
  var selection: MacSelection?
  var radius: Double = 10_000
  var showingNearby = false
  var mapCommand: MacMapCommand?
  private(set) var recentPlaces: [PlaceResult] = []
  var region = MKCoordinateRegion(
    center: CLLocationCoordinate2D(latitude: 35.2, longitude: 104.5),
    span: MKCoordinateSpan(latitudeDelta: 38, longitudeDelta: 52))
  @ObservationIgnored private var searchTask: Task<Void, Never>?

  init(store: HotelStore) {
    self.store = store
    location.onLocate = { [weak self] coordinate in
      self?.mapCommand = MacMapCommand(action: .center(coordinate, span: 0.045))
    }
  }

  deinit { searchTask?.cancel() }

  var filteredHotels: [Hotel] {
    results.hotels(in: store, matching: mapFilter)
  }

  var savedHotels: [Hotel] {
    let favorites = store.favorites
    return favorites.isEmpty ? [] : filteredHotels.filter { favorites.contains($0.id) }
  }

  var selectedHotelID: String? {
    if case .hotel(let hotel) = selection { return hotel.id }
    return nil
  }

  var isHotelQuery: Bool {
    HotelBrand.isHotelQuery(query)
  }

  var hotelSearchResults: [Hotel] {
    guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
    let filter = HotelFilter(query: query, brands: brands)
    let favorites = store.favorites
    return Array(
      store.hotels.lazy.filter { filter.matches($0, favorites: favorites) }.prefix(30))
  }

  var nearbyHotels: [NearbyHotel] {
    guard let selectedPlace else { return [] }
    return results.nearby(
      in: store, matching: mapFilter, around: selectedPlace.coordinate, radius: radius)
  }

  var sidebarTitle: String {
    if browseMode == .saved { return "收藏的酒店" }
    if showingNearby { return "附近酒店" }
    if !query.isEmpty { return "搜索结果" }
    return "寻朵"
  }

  func updateQuery() {
    showingNearby = false
    guard search.query != query else { return }
    searchTask?.cancel()
    search.updateQuery(query, region: region)
  }

  func submitSearch() {
    showingNearby = false
    browseMode = .explore
    searchTask?.cancel()
    search.updateQuery(query, region: region)
    searchTask = Task { await search.search(region: region) }
  }

  func resolve(_ suggestion: PlaceSuggestion) {
    searchTask?.cancel()
    search.updateQuery(query, region: region)
    searchTask = Task {
      if let place = await search.resolve(suggestion, region: region), !Task.isCancelled {
        selectPlace(place)
      }
    }
  }

  func selectPlace(_ place: PlaceResult) {
    searchTask?.cancel()
    selectedPlace = place
    selection = .place(place)
    showingNearby = false
    recentPlaces.removeAll { $0.id == place.id }
    recentPlaces.insert(place, at: 0)
    recentPlaces = Array(recentPlaces.prefix(6))
    mapCommand = MacMapCommand(action: .center(place.coordinate, span: 0.045))
  }

  func selectHotel(_ hotel: Hotel) {
    searchTask?.cancel()
    selection = .hotel(hotel)
    mapCommand = MacMapCommand(action: .center(hotel.coordinate, span: 0.025))
  }

  func showNearbyHotels() {
    if selectedPlace == nil {
      selectedPlace = PlaceResult(
        id: "map-center", name: "地图中心", address: "以当前地图中心为起点",
        latitude: region.center.latitude, longitude: region.center.longitude, category: "地图位置")
    }
    browseMode = .explore
    showingNearby = true
    if let selectedPlace { selection = .place(selectedPlace) }
    focusNearbyArea()
  }

  func showMapAreaHotels() {
    selectedPlace = PlaceResult(
      id: "map-center", name: "地图中心", address: "以当前地图中心为起点",
      latitude: region.center.latitude, longitude: region.center.longitude, category: "地图位置")
    showNearbyHotels()
  }

  func focusNearbyArea() {
    guard let selectedPlace else { return }
    mapCommand = MacMapCommand(
      action: .center(selectedPlace.coordinate, span: radius / 111_000 * 2.3))
  }

  func showAllHotels() {
    mapCommand = MacMapCommand(action: .fit(filteredHotels))
  }

  func clearSelection() {
    if case .place = selection {
      selectedPlace = nil
      showingNearby = false
    }
    selection = nil
    if showingNearby { focusNearbyArea() }
  }
}
