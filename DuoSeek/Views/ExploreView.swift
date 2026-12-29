import MapKit
import SwiftUI

enum MapPanelRoute: Equatable {
  case search, place, nearby, favorites
  case hotel(Hotel)
}

enum MapPanelDetent {
  static let compact = PresentationDetent.height(92)
  static let detail = PresentationDetent.height(290)
  static let nearbyHeight: CGFloat = 220
  static let nearby = PresentationDetent.height(nearbyHeight)

  static func minimumHeight(for route: MapPanelRoute, searchHeight: CGFloat = 92) -> CGFloat {
    switch route {
    case .search: searchHeight
    case .nearby: nearbyHeight
    case .place, .hotel, .favorites: 290
    }
  }

  static func minimum(for route: MapPanelRoute, searchHeight: CGFloat = 92) -> PresentationDetent {
    .height(minimumHeight(for: route, searchHeight: searchHeight))
  }

  static func supported(
    for route: MapPanelRoute, searchHeight: CGFloat = 92, includesMedium: Bool = true
  ) -> Set<PresentationDetent> {
    var heights: Set<PresentationDetent>
    switch route {
    case .search: heights = [.height(searchHeight), detail, .large]
    case .nearby: heights = [nearby, .large]
    case .place, .hotel, .favorites: heights = [detail, .large]
    }
    if includesMedium { heights.insert(.medium) }
    return heights
  }
}

private struct MapPanelMeasurement {
  let route: MapPanelRoute
  let detent: PresentationDetent
  let viewportHeight: CGFloat
  let height: CGFloat
}

struct ExploreView: View {
  @Environment(\.verticalSizeClass) private var verticalSizeClass
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @ScaledMetric(relativeTo: .body) private var searchLineHeight: CGFloat = 22
  @State private var store = HotelStore(deferLoading: true)
  @State private var location = LocationService()
  @State private var search = PlaceSearchService()
  @State private var command: MapCommand?
  @State private var panelPresented = false
  @State private var route = MapPanelRoute.search
  @State private var hotelReturnRoute = MapPanelRoute.search
  @State private var hotelReturnDetent = MapPanelDetent.compact
  @State private var detent = MapPanelDetent.compact
  @State private var outgoingDetents: Set<PresentationDetent> = []
  @State private var transitionID = 0
  @State private var viewportHeight: CGFloat = 0
  @State private var hotelHeight: CGFloat = 350
  @State private var panelMeasurement: MapPanelMeasurement?
  @State private var panelPosition = MapPanelPosition()
  @State private var query = ""
  @State private var selectedPlace: PlaceResult?
  @State private var recentPlaces: [PlaceResult] = []
  @State private var radius: Double = 10_000
  @State private var searchTask: Task<Void, Never>?
  @State private var showingAbout = false

  private var searchFieldHeight: CGFloat { max(MapPanelMetrics.controlSize, searchLineHeight + 28) }
  private var searchCompactHeight: CGFloat { max(92, searchFieldHeight + 42) }
  private var searchCompactDetent: PresentationDetent { .height(searchCompactHeight) }

  private var requiresFullHeight: Bool {
    verticalSizeClass == .compact || dynamicTypeSize.isAccessibilitySize
      || (viewportHeight > 0 && viewportHeight < 400)
  }

  private var hotelDetent: PresentationDetent {
    if viewportHeight > 0 && hotelHeight + 72 >= viewportHeight { return .large }
    return .height(hotelHeight)
  }

  private var interactiveDetent: PresentationDetent {
    if case .hotel = route, !requiresFullHeight, hotelDetent != .large { return hotelDetent }
    return .medium
  }

  private var panelDetents: Set<PresentationDetent> {
    if requiresFullHeight { return [.large] }
    if case .hotel = route { return [hotelDetent, .large] }
    let minimumHeight = MapPanelDetent.minimumHeight(for: route, searchHeight: searchCompactHeight)
    // A system medium height can be shorter than our content minimum on small screens.
    let includesMedium = viewportHeight > 0 && viewportHeight / 2 >= minimumHeight + 16
    return MapPanelDetent.supported(
      for: route, searchHeight: searchCompactHeight, includesMedium: includesMedium)
  }

  // Routing and rotation can change the supported heights in the same update.
  // Keep the sheet binding valid before SwiftUI evaluates its presentation.
  private var visibleDetent: PresentationDetent {
    if panelDetents.contains(detent) { return detent }
    if case .hotel = route { return requiresFullHeight ? .large : hotelDetent }
    let minimum = MapPanelDetent.minimum(for: route, searchHeight: searchCompactHeight)
    return panelDetents.contains(minimum) ? minimum : .large
  }

  private var panelDetentSelection: Binding<PresentationDetent> {
    Binding(get: { visibleDetent }, set: { value in
      // A disappearing stop is only an animation endpoint, never a new selection.
      if panelDetents.contains(value) { detent = value }
    })
  }

  private var presentedDetents: Set<PresentationDetent> {
    guard !requiresFullHeight, !outgoingDetents.isEmpty else { return panelDetents }
    // Introducing a new, shorter minimum midway through a move can make
    // UIKit start from that height instead of the currently visible sheet.
    var stops = outgoingDetents.union([visibleDetent, .large])
    // Retain the system threshold for interacting with the map behind the sheet.
    if panelDetents.contains(.medium) { stops.insert(.medium) }
    return stops
  }

  private var detailTransition: AnyTransition {
    reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
  }

  // Keep the current stop installed until the native sheet finishes moving.
  // A second selection or a measured hotel height can supersede the first move.
  private func movePanel(
    to destination: MapPanelRoute, at height: PresentationDetent, updateContent: () -> Void = {}
  ) {
    let start = visibleDetent
    transitionID += 1
    let id = transitionID
    withAnimation(reduceMotion ? .easeOut(duration: 0.18) : .smooth, completionCriteria: .removed) {
      // Changes that insert or remove a conditional panel belong in the same transaction.
      updateContent()
      route = destination
      detent = height
      if !outgoingDetents.isEmpty || !panelDetents.contains(start) {
        outgoingDetents.insert(start)
      }
    } completion: {
      guard transitionID == id else { return }
      outgoingDetents.removeAll()
    }
  }

  var body: some View {
    GeometryReader { geometry in
      let safeBottom = geometry.safeAreaInsets.bottom
      let margins = mapAttributionMargins(safeAreaBottom: safeBottom)
      let bottom = max(
        margins.bottom + 32,
        mapBottomInset(height: geometry.size.height, safeAreaBottom: safeBottom))
      let hotels = store.filteredHotels
      ZStack(alignment: .bottomTrailing) {
        HotelMapView(
          hotels: hotels, selectedHotelID: store.selectedHotelID,
          command: command, showsUserLocation: location.isAuthorized,
          attributionMargins: margins,
          contentInsets: UIEdgeInsets(top: margins.top, left: 24, bottom: bottom, right: 84),
          onSelect: selectHotel, onRegionChange: { store.region = $0 },
          onOpenList: showMapAreaHotels,
          selectedPlace: selectedPlace, onSelectPlace: reopenPlace,
          onFirstRender: revealMap
        )
        .ignoresSafeArea()

        if !requiresFullHeight {
          // Use a stable orientation during a drag, even when the sheet passes
          // through the height at which a vertical toolbar would no longer fit.
          let horizontal = needsHorizontalControls(height: geometry.size.height)
          mapControls(hasHotels: !hotels.isEmpty, horizontal: horizontal)
            .modifier(MapControlsPosition(
              panel: panelPosition, availableHeight: geometry.size.height,
              safeBottom: safeBottom, minimumBottom: margins.bottom + 32,
              horizontal: horizontal))
        }

        if !panelPresented {
          Color("LaunchBackground")
            .overlay { Image("LaunchMark").resizable().frame(width: 120, height: 120) }
            .ignoresSafeArea()
            .accessibilityHidden(true)
            .transition(.opacity)
        }
      }
      .onChange(of: geometry.size.height, initial: true) { _, height in viewportHeight = height }
    }
    .ignoresSafeArea(.keyboard, edges: .bottom)
    .task { await store.loadIfNeeded() }
    .task {
      // Offline maps may never finish rendering. Search must still be usable.
      try? await Task.sleep(for: .milliseconds(650))
      if !Task.isCancelled { revealMap() }
    }
    .onAppear {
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
      ZStack(alignment: .top) {
        panelContent
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .background {
        MapPanelPositionReader(position: panelPosition)
        GeometryReader { geometry in
          Color.clear.onChange(of: geometry.size.height, initial: true) { _, height in
            panelMeasurement = MapPanelMeasurement(
              route: route, detent: visibleDetent, viewportHeight: viewportHeight, height: height)
          }
        }
      }
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("mapPanelContent")
      .presentationDetents(presentedDetents, selection: panelDetentSelection)
      .presentationBackgroundInteraction(.enabled(upThrough: interactiveDetent))
      .mapPanelAppearance()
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

  private func revealMap() {
    guard !panelPresented else { return }
    withAnimation(.easeOut(duration: reduceMotion ? 0.12 : 0.24)) {
      panelPresented = true
    }
  }

  private func needsHorizontalControls(height: CGFloat) -> Bool {
    let restingHeight: CGFloat
    if case .hotel = route {
      restingHeight = hotelHeight
    } else {
      restingHeight = max(height / 2, MapPanelDetent.minimumHeight(for: route))
    }
    let required = MapControlsPosition.columnHeight + MapControlsPosition.panelGap
      + MapControlsPosition.fadeDistance
    return height - restingHeight < required
  }

  @ViewBuilder private var panelContent: some View {
    switch route {
    case .search:
      MapSearchPanel(
        query: $query, search: search, store: store, recentPlaces: recentPlaces,
        isExpanded: visibleDetent != searchCompactDetent,
        fieldHeight: searchFieldHeight, canCollapse: !requiresFullHeight,
        onExpand: { movePanel(to: .search, at: .large) },
        onCollapse: { movePanel(to: .search, at: searchCompactDetent) },
        onSearch: submitSearch, onSelectPlace: selectPlace, onSuggestion: resolve,
        onSelectHotel: selectHotel, onMapArea: showMapAreaHotels,
        onFavorites: { movePanel(to: .favorites, at: .medium) },
        onAbout: { showingAbout = true }
      )
      .transition(.opacity)
    case .place:
      if let place = selectedPlace {
        PlaceDetailView(
          place: place,
          nearbyCount: store.nearbyHotels(to: place.coordinate, radius: radius).count,
          radius: radius, onClose: closePlace, onExpand: { movePanel(to: .place, at: .large) },
          onNearby: {
            movePanel(to: .nearby, at: .medium)
            focusNearbyArea()
          }
        )
        .transition(detailTransition)
      }
    case .nearby:
      if let place = selectedPlace {
        NearbyHotelsView(
          place: place, store: store, radius: $radius,
          isCompact: visibleDetent == MapPanelDetent.nearby,
          onBack: reopenPlace, onClose: closePlace, onSelectHotel: selectHotel
        )
        .transition(detailTransition)
      }
    case .favorites:
      SavedHotelsView(store: store, onClose: closePlace, onSelectHotel: selectHotel)
        .transition(detailTransition)
    case .hotel(let hotel):
      HotelDetailView(
        hotel: hotel, store: store, origin: selectedPlace,
        onClose: closeHotel, onContentHeight: { height in
          guard route == .hotel(hotel), !requiresFullHeight,
            height.isFinite, height > 0, abs(height - hotelHeight) >= 1 else { return }
          movePanel(to: .hotel(hotel), at: detent == .large ? .large : .height(height)) {
            hotelHeight = height
          }
        }
      )
      .id(hotel.id)
      .transition(detailTransition)
      .zIndex(1)
    }
  }

  private func mapControls(hasHotels: Bool, horizontal: Bool) -> some View {
    // A tall detail sheet on a short screen can leave room for only one row.
    let layout = horizontal ? AnyLayout(HStackLayout(spacing: 1)) : AnyLayout(VStackLayout(spacing: 1))
    let divider = Divider().frame(width: horizontal ? nil : 24, height: horizontal ? 24 : nil)
    return layout {
      mapButton("arrow.up.left.and.arrow.down.right", label: "显示全部筛选酒店") {
        command = MapCommand(action: .fit)
      }
      .accessibilityIdentifier("fitFilteredHotels")
      .disabled(!hasHotels)
      divider
      mapButton("plus", label: "放大地图") { command = MapCommand(action: .zoomIn) }
      divider
      mapButton("minus", label: "缩小地图") { command = MapCommand(action: .zoomOut) }
      divider
      mapButton("location", label: "我的位置") { location.locate() }
    }
    .mapGlass(cornerRadius: 25)
  }

  private func mapButton(_ image: String, label: String, action: @escaping () -> Void) -> some View
  {
    Button(action: action) {
      Image(systemName: image).font(.system(size: 18, weight: .medium))
        .frame(width: 48, height: 46)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
  }

  // Keep MapKit's logo and legal link just above the lowest resting position.
  // The sheet floats above the bottom edge on iOS 26 and later.
  private func mapAttributionMargins(safeAreaBottom: CGFloat) -> UIEdgeInsets {
    let base: CGFloat
    if #available(iOS 26.0, *) {
      base = 20
    } else {
      base = safeAreaBottom + 4
    }
    return UIEdgeInsets(top: 64, left: 8, bottom: searchCompactHeight + base, right: 12)
  }

  private func mapBottomInset(height: CGFloat, safeAreaBottom: CGFloat) -> CGFloat {
    let fallback: CGFloat
    if visibleDetent == .large {
      fallback = height * 0.8
    } else if case .hotel = route {
      fallback = hotelHeight
    } else if visibleDetent == .medium {
      fallback = height / 2
    } else if visibleDetent == MapPanelDetent.detail {
      fallback = 290
    } else if visibleDetent == MapPanelDetent.nearby {
      fallback = MapPanelDetent.nearbyHeight
    } else {
      fallback = searchCompactHeight
    }
    // Selection commands must use the destination panel, not a measurement
    // left over from the previous route or orientation.
    let measuredHeight = panelMeasurement.flatMap { measurement -> CGFloat? in
      guard measurement.route == route, measurement.detent == visibleDetent,
        measurement.viewportHeight == viewportHeight, measurement.height > 0
      else { return nil }
      return measurement.height
    }
    return (measuredHeight ?? fallback) + safeAreaBottom + 24
  }

  private func submitSearch() {
    movePanel(to: .search, at: .large)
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
    store.selectedHotelID = nil
    movePanel(to: .place, at: MapPanelDetent.detail) {
      selectedPlace = place
      recentPlaces.removeAll { $0.id == place.id }
      recentPlaces.insert(place, at: 0)
      recentPlaces = Array(recentPlaces.prefix(6))
    }
    command = MapCommand(action: .center(place.coordinate, span: 0.045))
  }

  private func selectHotel(_ hotel: Hotel) {
    if case .hotel = route {
    } else {
      hotelReturnRoute = route
      hotelReturnDetent = route == .search ? searchCompactDetent : visibleDetent
    }
    searchTask?.cancel()
    store.selectedHotelID = hotel.id
    // Frame the destination before the sheet has its first measured height.
    let estimate: CGFloat = 325 + (hotel.phone == nil ? 0 : 64) + (selectedPlace == nil ? 0 : 32)
    movePanel(to: .hotel(hotel), at: .height(estimate)) { hotelHeight = estimate }
    command = MapCommand(action: .center(hotel.coordinate, span: 0.025))
  }

  private func reopenPlace() {
    guard selectedPlace != nil else { return }
    store.selectedHotelID = nil
    movePanel(to: .place, at: MapPanelDetent.detail)
  }

  private func closePlace() {
    store.selectedHotelID = nil
    movePanel(to: .search, at: searchCompactDetent) {
      selectedPlace = nil
      query = ""
      search.clear()
    }
  }

  private func closeHotel() {
    store.selectedHotelID = nil
    movePanel(to: hotelReturnRoute, at: hotelReturnDetent)
    if route == .nearby {
      focusNearbyArea()
    } else if route == .place {
      if let place = selectedPlace {
        command = MapCommand(action: .center(place.coordinate, span: 0.045))
      }
    }
  }

  private func showMapAreaHotels() {
    store.selectedHotelID = nil
    movePanel(to: .nearby, at: .medium) {
      if selectedPlace == nil {
        let coordinate = location.location?.coordinate ?? store.region.center
        selectedPlace = PlaceResult(
          id: "map-area", name: location.location == nil ? "地图中心" : "我的位置",
          address: "以此位置为起点查找周围酒店", latitude: coordinate.latitude,
          longitude: coordinate.longitude, category: "地图位置"
        )
      }
    }
    focusNearbyArea()
  }

  private func focusNearbyArea() {
    guard let place = selectedPlace else { return }
    command = MapCommand(action: .center(place.coordinate, span: radius / 111_000 * 2.3))
  }
}

#Preview { ExploreView() }

private extension View {
  @ViewBuilder func mapPanelAppearance() -> some View {
    if #available(iOS 18.0, *) {
      self
        .presentationBackground { NativeMapSheetBackground() }
        .presentationCornerRadius(32)
        .presentationDragIndicator(.visible)
        .presentationContentInteraction(.resizes)
        .presentationCompactAdaptation(.none)
    } else {
      // Keep the native sheet style on iOS 17 to avoid a first-layout loop.
      self
    }
  }
}
