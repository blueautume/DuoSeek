import CoreLocation
import MapKit
import Observation

struct PlaceResult: Identifiable, Hashable {
  let id: String
  let name: String
  let address: String
  let latitude: Double
  let longitude: Double
  let category: String?

  init(
    id: String? = nil, name: String, address: String,
    latitude: Double, longitude: Double, category: String? = nil
  ) {
    self.id = id ?? "\(name)|\(latitude)|\(longitude)|\(address)"
    self.name = name
    self.address = address
    self.latitude = latitude
    self.longitude = longitude
    self.category = category
  }

  init(mapItem: MKMapItem) {
    let placemark = mapItem.placemark
    let name = mapItem.name ?? placemark.name ?? "所选地点"
    let address =
      placemark.title
      ?? [placemark.locality, placemark.thoroughfare, placemark.subThoroughfare]
      .compactMap { $0 }.joined(separator: " ")
    self.init(
      name: name, address: address,
      latitude: placemark.coordinate.latitude, longitude: placemark.coordinate.longitude,
      category: Self.categoryName(mapItem.pointOfInterestCategory?.rawValue)
    )
  }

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

  var shareText: String {
    [name, address, mapURL.absoluteString].filter { !$0.isEmpty }.joined(separator: "\n")
  }

  private static func categoryName(_ rawValue: String?) -> String? {
    guard let rawValue else { return nil }
    let names = [
      "MKPOICategorySchool": "学校", "MKPOICategoryUniversity": "大学",
      "MKPOICategoryLibrary": "图书馆", "MKPOICategoryMuseum": "博物馆",
      "MKPOICategoryPark": "公园", "MKPOICategoryNationalPark": "国家公园",
      "MKPOICategoryHotel": "酒店", "MKPOICategoryRestaurant": "餐厅",
      "MKPOICategoryCafe": "咖啡馆", "MKPOICategoryHospital": "医院",
      "MKPOICategoryAirport": "机场", "MKPOICategoryPublicTransport": "公共交通",
      "MKPOICategoryStore": "商店", "MKPOICategoryTheater": "剧院",
      "MKPOICategoryStadium": "体育场", "MKPOICategoryFitnessCenter": "健身中心",
      "MKPOICategoryParking": "停车场", "MKPOICategoryBakery": "面包店",
      "MKPOICategoryBeach": "海滩", "MKPOICategoryZoo": "动物园",
    ]
    return names[rawValue] ?? "兴趣点"
  }
}

struct PlaceSuggestion: Identifiable {
  let title: String
  let subtitle: String
  let completion: MKLocalSearchCompletion
  var id: String { "\(title)|\(subtitle)" }

  init(completion: MKLocalSearchCompletion) {
    self.completion = completion
    title = completion.title
    subtitle = completion.subtitle
  }
}

/// A location search is independent of hotel filtering: choosing a school or
/// address leaves the surrounding hotel markers on the map.
@MainActor @Observable
final class PlaceSearchService: NSObject, @preconcurrency MKLocalSearchCompleterDelegate {
  var query = ""
  private(set) var suggestions: [PlaceSuggestion] = []
  private(set) var results: [PlaceResult] = []
  private(set) var isSearching = false
  private(set) var errorMessage: String?

  @ObservationIgnored private var completer: MKLocalSearchCompleter?
  @ObservationIgnored private var completionTask: Task<Void, Never>?
  @ObservationIgnored private var activeSearch: MKLocalSearch?
  @ObservationIgnored private var operationID = UUID()
  @ObservationIgnored private var completionQuery = ""

  func updateQuery(_ text: String, region: MKCoordinateRegion) {
    query = text
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed != completionQuery else {
      completer?.region = region
      return
    }
    completionQuery = trimmed
    invalidateRequests()
    suggestions = []
    results = []
    errorMessage = nil
    guard !trimmed.isEmpty else { return }

    let generation = operationID
    completionTask = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
      guard let self, !Task.isCancelled, self.operationID == generation else { return }
      let completer = MKLocalSearchCompleter()
      completer.delegate = self
      completer.region = region
      completer.resultTypes = [.address, .pointOfInterest]
      self.completer = completer
      completer.queryFragment = trimmed
    }
  }

  func search(region: MKCoordinateRegion) async {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else {
      clear()
      return
    }
    let request = MKLocalSearch.Request()
    request.naturalLanguageQuery = text
    request.region = region
    request.resultTypes = [.address, .pointOfInterest]
    _ = await run(request, requestedQuery: text)
  }

  func resolve(_ suggestion: PlaceSuggestion, region: MKCoordinateRegion) async -> PlaceResult? {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let request = MKLocalSearch.Request(completion: suggestion.completion)
    request.region = region
    let places = await run(request, requestedQuery: text)
    return places?.first
  }

  func clear() {
    invalidateRequests()
    query = ""
    completionQuery = ""
    suggestions = []
    results = []
    errorMessage = nil
  }

  func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
    guard completer === self.completer,
      completer.queryFragment == query.trimmingCharacters(in: .whitespacesAndNewlines)
    else { return }
    var seen: Set<String> = []
    suggestions = completer.results.map(PlaceSuggestion.init).filter { seen.insert($0.id).inserted }
    errorMessage = nil
  }

  func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
    guard completer === self.completer else { return }
    suggestions = []
    errorMessage = "暂时无法获取地点建议，请检查网络后重试搜索。"
  }

  private func invalidateRequests() {
    operationID = UUID()
    completionTask?.cancel()
    completionTask = nil
    completer?.delegate = nil
    completer?.cancel()
    completer = nil
    activeSearch?.cancel()
    activeSearch = nil
    isSearching = false
  }

  private func run(_ request: MKLocalSearch.Request, requestedQuery: String) async -> [PlaceResult]?
  {
    invalidateRequests()
    let generation = operationID
    let search = MKLocalSearch(request: request)
    activeSearch = search
    isSearching = true
    suggestions = []
    results = []
    errorMessage = nil
    defer {
      if generation == operationID {
        activeSearch = nil
        isSearching = false
      }
    }
    do {
      let response = try await withTaskCancellationHandler {
        try await search.start()
      } onCancel: {
        search.cancel()
      }
      guard generation == operationID, !Task.isCancelled,
        requestedQuery == query.trimmingCharacters(in: .whitespacesAndNewlines)
      else { return nil }
      var seen: Set<String> = []
      let places = response.mapItems.map(PlaceResult.init).filter {
        CLLocationCoordinate2DIsValid($0.coordinate) && seen.insert($0.id).inserted
      }
      results = places
      errorMessage = places.isEmpty ? "没有找到相关地点，请补充城市、学校全名或详细地址。" : nil
      return places
    } catch {
      guard generation == operationID else { return nil }
      if Task.isCancelled || (error as NSError).code == NSURLErrorCancelled { return nil }
      let failure = error as NSError
      if failure.domain == MKErrorDomain && failure.code == MKError.Code.placemarkNotFound.rawValue
      {
        errorMessage = "没有找到相关地点，请补充城市、学校全名或详细地址。"
      } else {
        errorMessage = "地点搜索暂时不可用，请检查网络后重试。"
      }
      return nil
    }
  }
}
