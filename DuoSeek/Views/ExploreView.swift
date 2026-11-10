import MapKit
import SwiftUI

enum MapPanelRoute: Equatable {
  case search, place, nearby, favorites
  case hotel(Hotel)
}

enum MapPanelDetent {
  static let compact = PresentationDetent.height(92)
  static let detail = PresentationDetent.height(290)
  static let all: Set<PresentationDetent> = [compact, detail, .medium, .large]
}

struct ExploreView: View {
  @State private var store = HotelStore()
  @State private var location = LocationService()
  @State private var search = PlaceSearchService()
  @State private var command: MapCommand?
  @State private var panelPresented = false
  @State private var route = MapPanelRoute.search
  @State private var hotelReturnRoute = MapPanelRoute.search
  @State private var detent = MapPanelDetent.compact
  @State private var query = ""
  @State private var selectedPlace: PlaceResult?
  @State private var recentPlaces: [PlaceResult] = []
  @State private var radius: Double = 10_000
  @State private var searchTask: Task<Void, Never>?
  @State private var showingAbout = false

  var body: some View {
    GeometryReader { geometry in
      let bottom = mapBottomInset(height: geometry.size.height)
      ZStack(alignment: .bottomTrailing) {
        HotelMapView(
          hotels: store.filteredHotels, selectedHotelID: store.selectedHotelID,
          command: command, showsUserLocation: location.isAuthorized,
          contentInsets: UIEdgeInsets(top: 64, left: 24, bottom: bottom, right: 84),
          onSelect: selectHotel, onRegionChange: { store.region = $0 },
          onOpenList: showMapAreaHotels,
          selectedPlace: selectedPlace, onSelectPlace: reopenPlace
        )
        .ignoresSafeArea()

        if detent != .large {
          VStack(spacing: 1) {
            mapButton("plus", label: "放大地图") { command = MapCommand(action: .zoomIn) }
            Divider().frame(width: 24)
            mapButton("minus", label: "缩小地图") { command = MapCommand(action: .zoomOut) }
            Divider().frame(width: 24)
            mapButton("location", label: "我的位置") { location.locate() }
          }
          .frame(width: 48)
          .mapGlass(cornerRadius: 25)
          .padding(.trailing, 18)
          .padding(.bottom, min(bottom + 8, geometry.size.height - 200))
        }
      }
    }
    .onAppear {
      panelPresented = true
      location.onLocate = { coordinate in
        command = MapCommand(action: .center(coordinate, span: 0.045))
      }
    }
    .onChange(of: query) { _, text in
      guard search.query != text else { return }
      searchTask?.cancel()
      search.updateQuery(text, region: store.region)
    }
    .onChange(of: radius) { _, _ in if route == .nearby { focusNearbyArea() } }
    .sheet(isPresented: $panelPresented) {
      panelContent
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .presentationDetents(MapPanelDetent.all, selection: $detent)
        .presentationBackground { NativeMapSheetBackground() }
        .presentationCornerRadius(32)
        .presentationDragIndicator(.visible)
        .presentationContentInteraction(.resizes)
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationCompactAdaptation(.none)
        .interactiveDismissDisabled()
        .sheet(isPresented: $showingAbout) { AboutView(store: store) }
        .alert(
          "当前位置",
          isPresented: Binding(
            get: { location.message != nil },
            set: { if !$0 { location.message = nil } }
          )
        ) {
          Button("知道了", role: .cancel) { location.message = nil }
          if let url = URL(string: UIApplication.openSettingsURLString) {
            Link("打开设置", destination: url)
          }
        } message: {
          Text(location.message ?? "")
        }
    }
  }

  @ViewBuilder private var panelContent: some View {
    switch route {
    case .search:
      MapSearchPanel(
        query: $query, search: search, store: store, recentPlaces: recentPlaces,
        isExpanded: detent != MapPanelDetent.compact,
        onExpand: { detent = .large }, onCollapse: { detent = MapPanelDetent.compact },
        onSearch: submitSearch, onSelectPlace: selectPlace, onSuggestion: resolve,
        onSelectHotel: selectHotel, onMapArea: showMapAreaHotels,
        onFavorites: {
          route = .favorites
          detent = .medium
        },
        onAbout: { showingAbout = true }
      )
    case .place:
      if let place = selectedPlace {
        PlaceDetailView(
          place: place,
          nearbyCount: store.nearbyHotels(to: place.coordinate, radius: radius).count,
          radius: radius, onClose: closePlace, onExpand: { detent = .large },
          onNearby: {
            route = .nearby
            detent = .medium
            focusNearbyArea()
          }
        )
      }
    case .nearby:
      if let place = selectedPlace {
        NearbyHotelsView(
          place: place, store: store, radius: $radius,
          onBack: reopenPlace, onClose: closePlace, onSelectHotel: selectHotel
        )
      }
    case .favorites:
      SavedHotelsView(store: store, onClose: closePlace, onSelectHotel: selectHotel)
    case .hotel(let hotel):
      HotelDetailView(
        hotel: hotel, store: store, origin: selectedPlace,
        onClose: closeHotel, onExpand: { detent = .large }
      )
      .id(hotel.id)
    }
  }

  private func mapButton(_ image: String, label: String, action: @escaping () -> Void) -> some View
  {
    Button(action: action) {
      Image(systemName: image).font(.system(size: 18, weight: .medium))
        .frame(width: 48, height: 46)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
  }

  private func mapBottomInset(height: CGFloat) -> CGFloat {
    if detent == MapPanelDetent.compact { return 150 }
    if detent == .large { return max(150, height * 0.8) }
    if detent == .medium { return max(180, height * 0.5 + 44) }
    return min(340, height * 0.55)
  }

  private func submitSearch() {
    detent = .large
    searchTask?.cancel()
    search.updateQuery(query, region: store.region)
    searchTask = Task { await search.search(region: store.region) }
  }

  private func resolve(_ suggestion: PlaceSuggestion) {
    searchTask?.cancel()
    search.updateQuery(query, region: store.region)
    searchTask = Task {
      if let place = await search.resolve(suggestion, region: store.region), !Task.isCancelled {
        selectPlace(place)
      }
    }
  }

  private func selectPlace(_ place: PlaceResult) {
    selectedPlace = place
    store.selectedHotelID = nil
    recentPlaces.removeAll { $0.id == place.id }
    recentPlaces.insert(place, at: 0)
    recentPlaces = Array(recentPlaces.prefix(6))
    route = .place
    detent = MapPanelDetent.detail
    command = MapCommand(action: .center(place.coordinate, span: 0.045))
  }

  private func selectHotel(_ hotel: Hotel) {
    if case .hotel = route {} else { hotelReturnRoute = route }
    searchTask?.cancel()
    store.selectedHotelID = hotel.id
    route = .hotel(hotel)
    detent = MapPanelDetent.detail
    command = MapCommand(action: .center(hotel.coordinate, span: 0.025))
  }

  private func reopenPlace() {
    guard selectedPlace != nil else { return }
    store.selectedHotelID = nil
    route = .place
    detent = MapPanelDetent.detail
  }

  private func closePlace() {
    selectedPlace = nil
    store.selectedHotelID = nil
    query = ""
    search.clear()
    route = .search
    detent = MapPanelDetent.compact
  }

  private func closeHotel() {
    store.selectedHotelID = nil
    route = hotelReturnRoute
    if route == .nearby || route == .favorites {
      detent = .medium
      if route == .nearby { focusNearbyArea() }
    } else if route == .place {
      detent = MapPanelDetent.detail
      if let place = selectedPlace {
        command = MapCommand(action: .center(place.coordinate, span: 0.045))
      }
    } else {
      detent = MapPanelDetent.compact
    }
  }

  private func showMapAreaHotels() {
    if selectedPlace == nil {
      let coordinate = location.location?.coordinate ?? store.region.center
      selectedPlace = PlaceResult(
        id: "map-area", name: location.location == nil ? "地图中心" : "我的位置",
        address: "以此位置为起点查找周围酒店", latitude: coordinate.latitude,
        longitude: coordinate.longitude, category: "地图位置"
      )
    }
    store.selectedHotelID = nil
    route = .nearby
    detent = .medium
    focusNearbyArea()
  }

  private func focusNearbyArea() {
    guard let place = selectedPlace else { return }
    command = MapCommand(action: .center(place.coordinate, span: radius / 111_000 * 2.3))
  }
}

#Preview { ExploreView() }
