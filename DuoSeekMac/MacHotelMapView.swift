import AppKit
import MapKit
import SwiftUI

/// Commands use identity so repeating a zoom or fit action still performs it.
struct MacMapCommand: Identifiable {
  let id = UUID()
  let action: Action

  enum Action {
    case fit([Hotel])
    case center(CLLocationCoordinate2D, span: Double)
    case zoomIn
    case zoomOut
  }
}

/// The Mac app wraps the AppKit MapKit view directly. Its bounds represent only
/// the map column; SwiftUI owns the sidebar and inspector outside this view.
struct MacHotelMapView: NSViewRepresentable {
  let hotels: [Hotel]
  let selectedHotelID: String?
  let selectedPlace: PlaceResult?
  let command: MacMapCommand?
  var showsUserLocation = false
  let onSelect: (Hotel) -> Void
  let onSelectPlace: () -> Void
  let onRegionChange: (MKCoordinateRegion) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeNSView(context: Context) -> NSView {
    // Seed MapKit's render surface with a valid drawable size; SwiftUI takes
    // over the map column's frame after this initial construction.
    let container = MacMapContainer(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    let map = container.map
    map.delegate = context.coordinator
    map.mapType = .standard
    map.pointOfInterestFilter = .includingAll
    map.showsCompass = true
    map.showsScale = true
    map.showsZoomControls = false
    map.isPitchEnabled = false
    map.showsUserLocation = showsUserLocation
    container.hotelCount = hotels.count
    map.register(
      MacHotelMarkerView.self, forAnnotationViewWithReuseIdentifier: MacHotelMarkerView.reuseID)
    map.register(
      MacHotelMarkerView.self, forAnnotationViewWithReuseIdentifier: MacHotelMarkerView.selectedReuseID)
    map.register(
      MacHotelClusterView.self, forAnnotationViewWithReuseIdentifier: MacHotelClusterView.reuseID)
    map.register(
      MacHotelClusterView.self, forAnnotationViewWithReuseIdentifier: MacHotelClusterView.groupReuseID)
    map.register(
      MacPlaceMarkerView.self, forAnnotationViewWithReuseIdentifier: MacPlaceMarkerView.reuseID)
    context.coordinator.attach(to: map)
    map.setRegion(Self.nationalRegion, animated: false)
    container.onReady = { [weak coordinator = context.coordinator, weak map] in
      guard let map else { return }
      coordinator?.mapReady(map)
    }
    return container
  }

  func updateNSView(_ nativeView: NSView, context: Context) {
    guard let container = nativeView as? MacMapContainer else { return }
    let map = container.map
    let coordinator = context.coordinator
    coordinator.parent = self
    container.hotelCount = hotels.count
    if map.showsUserLocation != showsUserLocation { map.showsUserLocation = showsUserLocation }
    coordinator.updateHotels(in: map)
    coordinator.updatePlace(in: map)
    container.scheduleReady()
    coordinator.synchronizeSelection(in: map)
  }

  static func dismantleNSView(_ nativeView: NSView, coordinator: Coordinator) {
    guard let container = nativeView as? MacMapContainer else { return }
    container.onReady = nil
    container.map.delegate = nil
    coordinator.detach()
  }

  private static let nationalRegion = MKCoordinateRegion(
    center: CLLocationCoordinate2D(latitude: 35.2, longitude: 104.5),
    span: MKCoordinateSpan(latitudeDelta: 38, longitudeDelta: 52)
  )

  @MainActor
  final class Coordinator: NSObject, MKMapViewDelegate {
    var parent: MacHotelMapView
    private var lastCommandID: UUID?
    private weak var attachedMap: MKMapView?
    private let hotelLayer = HotelMapLayer()
    private var lastMapSize: CGSize = .zero
    private var placeAnnotation: MacPlaceAnnotation?
    private var selectedPin: HotelMapPin?
    private var synchronizingSelection = false
    private var lastReportedRegion: MKCoordinateRegion?
    private let framingInsets = NSEdgeInsets(top: 32, left: 32, bottom: 32, right: 32)

    init(_ parent: MacHotelMapView) { self.parent = parent }

    func attach(to map: MKMapView) {
      attachedMap = map
    }

    func detach() {
      attachedMap = nil
      lastCommandID = nil
      lastMapSize = .zero
      hotelLayer.reset()
      placeAnnotation = nil
      selectedPin = nil
      lastReportedRegion = nil
    }

    func mapReady(_ map: MKMapView) {
      // A representable can receive its first update before AppKit has laid out
      // its map column. Keep the command pending until the native view is ready.
      guard attachedMap === map, map.window != nil,
        map.bounds.width > 64, map.bounds.height > 64
      else { return }
      if let command = parent.command, command.id != lastCommandID {
        lastCommandID = command.id
        perform(command.action, in: map)
      }
      if lastMapSize != map.bounds.size {
        lastMapSize = map.bounds.size
        hotelLayer.refresh(in: map)
      }
    }

    func updateHotels(in map: MKMapView) {
      hotelLayer.update(hotels: parent.hotels, selectedID: parent.selectedHotelID, in: map)
    }

    func updatePlace(in map: MKMapView) {
      guard placeAnnotation?.place != parent.selectedPlace else { return }
      if let placeAnnotation { map.removeAnnotation(placeAnnotation) }
      placeAnnotation = parent.selectedPlace.map(MacPlaceAnnotation.init(place:))
      if let placeAnnotation { map.addAnnotation(placeAnnotation) }
    }

    func synchronizeSelection(in map: MKMapView, retry: Bool = false) {
      let selected = hotelLayer.selectedAnnotation
      guard !synchronizingSelection, retry || selectedPin !== selected else { return }
      selectedPin = selected
      synchronizingSelection = true
      defer { synchronizingSelection = false }
      for annotation in map.selectedAnnotations {
        guard let pin = annotation as? HotelMapPin else { continue }
        if pin === selected { return }
        map.deselectAnnotation(pin, animated: false)
      }
      if let selected { map.selectAnnotation(selected, animated: false) }
    }

    func perform(_ action: MacMapCommand.Action, in map: MKMapView) {
      switch action {
      case .fit(let hotels):
        guard !hotels.isEmpty else { return }
        if hotels.count == 1, let hotel = hotels.first {
          center(hotel.coordinate, span: 0.025, in: map)
        } else {
          let rect = hotels.reduce(MKMapRect.null) { rectangle, hotel in
            let point = MKMapPoint(hotel.coordinate)
            return rectangle.union(MKMapRect(x: point.x, y: point.y, width: 1, height: 1))
          }
          map.setVisibleMapRect(rect, edgePadding: framingInsets, animated: false)
        }
      case .center(let coordinate, let span):
        center(coordinate, span: span, in: map)
      case .zoomIn:
        zoom(map, scale: 0.5)
      case .zoomOut:
        zoom(map, scale: 2)
      }
    }

    private func center(
      _ coordinate: CLLocationCoordinate2D, span: Double, in map: MKMapView
    ) {
      guard CLLocationCoordinate2DIsValid(coordinate), span.isFinite else { return }
      let delta = min(max(span, 0.002), 100)
      let northWest = MKMapPoint(
        CLLocationCoordinate2D(
          latitude: min(coordinate.latitude + delta / 2, 85),
          longitude: coordinate.longitude - delta / 2))
      let southEast = MKMapPoint(
        CLLocationCoordinate2D(
          latitude: max(coordinate.latitude - delta / 2, -85),
          longitude: coordinate.longitude + delta / 2))
      let rect = MKMapRect(
        x: northWest.x, y: northWest.y,
        width: southEast.x - northWest.x, height: southEast.y - northWest.y)
      // Center immediately instead of tying navigation to a tile-loading camera
      // animation. Padding belongs only to the usable native map column.
      map.setVisibleMapRect(rect, edgePadding: framingInsets, animated: false)
    }

    private func zoom(_ map: MKMapView, scale: Double) {
      let rect = map.visibleMapRect
      guard !rect.isNull, !rect.isEmpty else { return }
      let width = min(max(rect.width * scale, 200), MKMapRect.world.width)
      let height = min(max(rect.height * scale, 200), MKMapRect.world.height)
      let target = MKMapRect(
        x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
      map.setVisibleMapRect(target, animated: false)
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
      if let place = annotation as? MacPlaceAnnotation {
        let view =
          mapView.dequeueReusableAnnotationView(
            withIdentifier: MacPlaceMarkerView.reuseID, for: place) as! MacPlaceMarkerView
        view.configure(place.place)
        return view
      }
      if let cluster = annotation as? MKClusterAnnotation {
        let view =
          mapView.dequeueReusableAnnotationView(
            withIdentifier: MacHotelClusterView.reuseID, for: cluster) as! MacHotelClusterView
        view.configure(count: HotelMapPin.summary(of: cluster).count)
        return view
      }
      guard let pin = annotation as? HotelMapPin else { return nil }
      guard let hotel = pin.hotel else {
        let view = mapView.dequeueReusableAnnotationView(
          withIdentifier: MacHotelClusterView.groupReuseID, for: pin) as! MacHotelClusterView
        view.configure(count: pin.count)
        return view
      }
      let view =
        mapView.dequeueReusableAnnotationView(
          withIdentifier: pin.isSelected ? MacHotelMarkerView.selectedReuseID : MacHotelMarkerView.reuseID,
          for: pin) as! MacHotelMarkerView
      view.configure(hotel, selected: pin.isSelected)
      return view
    }

    func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
      guard !synchronizingSelection else { return }
      if let place = view.annotation as? MacPlaceAnnotation {
        mapView.deselectAnnotation(place, animated: false)
        DispatchQueue.main.async { [weak self] in self?.parent.onSelectPlace() }
        return
      }
      if let cluster = view.annotation as? MKClusterAnnotation {
        showCluster(cluster, bounds: HotelMapPin.summary(of: cluster).bounds, in: mapView)
        return
      }
      guard let pin = view.annotation as? HotelMapPin else { return }
      if let hotel = pin.hotel {
        DispatchQueue.main.async { [weak self] in self?.parent.onSelect(hotel) }
      } else {
        showCluster(pin, bounds: pin.bounds, in: mapView)
      }
    }

    private func showCluster(_ annotation: MKAnnotation, bounds: MKMapRect, in map: MKMapView) {
      map.deselectAnnotation(annotation, animated: false)
      if bounds.width < 500 && bounds.height < 500 {
        // Coincident hotels need a usable target even when the group has zero area.
        let point = MKMapPoint(annotation.coordinate)
        let side = min(6_000, map.visibleMapRect.width / 2, map.visibleMapRect.height / 2)
        let target = MKMapRect(x: point.x - side / 2, y: point.y - side / 2,
                               width: side, height: side)
        map.setVisibleMapRect(target, animated: false)
      } else {
        map.setVisibleMapRect(bounds, edgePadding: framingInsets, animated: false)
      }
    }

    func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
      guard attachedMap === mapView else { return }
      hotelLayer.cameraMoved(in: mapView)
    }

    func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
      guard attachedMap === mapView else { return }
      hotelLayer.refresh(in: mapView)
      synchronizeSelection(in: mapView, retry: true)
      let region = mapView.region
      if let previous = lastReportedRegion,
        abs(previous.center.latitude - region.center.latitude) < 1e-7,
        abs(previous.center.longitude - region.center.longitude) < 1e-7,
        abs(previous.span.latitudeDelta - region.span.latitudeDelta) < 1e-7,
        abs(previous.span.longitudeDelta - region.span.longitudeDelta) < 1e-7
      {
        return
      }
      lastReportedRegion = region
      DispatchQueue.main.async { [weak self] in self?.parent.onRegionChange(region) }
    }

    func mapViewDidFinishLoadingMap(_ mapView: MKMapView) {
      (mapView.superview as? MacMapContainer)?.scheduleReady()
    }
  }
}

/// Browsing individual hotels is available in the native sidebar. Supplying a
/// constant-size public accessibility container avoids MapKit expanding every
/// cluster member during VoiceOver and automation snapshots.
private final class MacMapContainer: NSView {
  let map: MKMapView
  var hotelCount = 0
  var onReady: (() -> Void)?
  private var readyCallbackScheduled = false

  override init(frame frameRect: NSRect) {
    map = MKMapView(frame: NSRect(origin: .zero, size: frameRect.size))
    super.init(frame: frameRect)
    wantsLayer = true
    // MapKit owns its renderer and native layout. Keep the map itself as an
    // unmodified MKMapView, constrained inside this accessibility container.
    map.translatesAutoresizingMaskIntoConstraints = false
    addSubview(map)
    NSLayoutConstraint.activate([
      map.leadingAnchor.constraint(equalTo: leadingAnchor),
      map.trailingAnchor.constraint(equalTo: trailingAnchor),
      map.topAnchor.constraint(equalTo: topAnchor),
      map.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
  }

  required init?(coder: NSCoder) { nil }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    scheduleReady()
  }

  override func layout() {
    super.layout()
    scheduleReady()
  }

  func scheduleReady() {
    guard !readyCallbackScheduled else { return }
    readyCallbackScheduled = true
    // Never move MapKit's camera from inside AppKit/SwiftUI layout. Coalesce
    // layout, window and state updates into one callback on the next main turn.
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.readyCallbackScheduled = false
      self.onReady?()
    }
  }

  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .image }
  override func accessibilityLabel() -> String? { "酒店地图，\(hotelCount) 家酒店" }
  override func accessibilityHelp() -> String? { "可在左侧搜索和浏览酒店，使用工具栏缩放地图。" }
  override func accessibilityIdentifier() -> String { "macHotelMap" }
  override func accessibilityChildren() -> [Any]? { [] }
}

private final class MacPlaceAnnotation: NSObject, MKAnnotation {
  let place: PlaceResult
  var coordinate: CLLocationCoordinate2D { place.coordinate }
  var title: String? { place.name }
  var subtitle: String? { place.address }
  init(place: PlaceResult) { self.place = place }
}

final class MacHotelMarkerView: MKMarkerAnnotationView {
  static let reuseID = "MacAtourHotel"
  static let selectedReuseID = "MacSelectedHotel"
  static let groupID = "MacAtourHotels"
  func configure(_ hotel: Hotel, selected: Bool) {
    clusteringIdentifier = selected ? nil : Self.groupID
    collisionMode = selected ? .none : .circle
    displayPriority = selected ? .required : .defaultLow
    markerTintColor = NSColor(hotel.brand.color)
    glyphTintColor = .white
    glyphText = hotel.isApproximate ? "约" : hotel.brand.shortName
    titleVisibility = .adaptive
    subtitleVisibility = .hidden
    canShowCallout = false
    animatesWhenAdded = false
    let label = hotel.isApproximate ? "\(hotel.name) · 位置约略" : hotel.name
    toolTip = label
    setAccessibilityLabel(label)
  }
}

private final class MacPlaceMarkerView: MKMarkerAnnotationView {
  static let reuseID = "MacSearchedPlace"
  func configure(_ place: PlaceResult) {
    clusteringIdentifier = nil
    collisionMode = .none
    displayPriority = .required
    markerTintColor = .systemBlue
    glyphTintColor = .white
    glyphText = nil
    glyphImage = NSImage(systemSymbolName: "mappin", accessibilityDescription: nil)
    titleVisibility = .visible
    subtitleVisibility = .hidden
    canShowCallout = false
    animatesWhenAdded = false
    setAccessibilityLabel(place.name)
  }
}

private final class MacHotelClusterView: MKAnnotationView {
  static let reuseID = "MacAtourCluster"
  static let groupReuseID = "MacHotelGroup"
  private static let badges: NSCache<NSNumber, NSImage> = {
    let cache = NSCache<NSNumber, NSImage>()
    cache.countLimit = 128
    return cache
  }()

  func configure(count: Int) {
    // A precomputed group can still overlap another map pin. Only MapKit's
    // own final cluster view stays outside the native clustering pool.
    clusteringIdentifier = reuseIdentifier == Self.groupReuseID ? MacHotelMarkerView.groupID : nil
    collisionMode = .circle
    displayPriority = .defaultHigh
    canShowCallout = false
    setAccessibilityLabel("\(count) 家酒店")
    let key = NSNumber(value: count)
    if let cached = Self.badges.object(forKey: key) {
      image = cached
      return
    }
    let diameter: CGFloat = count >= 100 ? 50 : count >= 10 ? 44 : 38
    let canvas = NSSize(width: diameter + 10, height: diameter + 10)
    // Draw the complete count instead of relying on the marker glyph's small
    // text area, so nationwide clusters with four digits remain legible.
    let badge = NSImage(size: canvas, flipped: false) { _ in
      let circle = NSRect(x: 5, y: 5, width: diameter, height: diameter)
      NSColor(Theme.forest).setFill()
      NSBezierPath(ovalIn: circle).fill()
      NSColor.white.withAlphaComponent(0.9).setStroke()
      let ring = NSBezierPath(ovalIn: circle.insetBy(dx: 2, dy: 2))
      ring.lineWidth = 1.5
      ring.stroke()
      let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(
          ofSize: count >= 1_000 ? 15 : 17, weight: .semibold),
        .foregroundColor: NSColor.white,
      ]
      let label = "\(count)" as NSString
      let size = label.size(withAttributes: attributes)
      label.draw(
        at: NSPoint(x: circle.midX - size.width / 2, y: circle.midY - size.height / 2),
        withAttributes: attributes)
      return true
    }
    Self.badges.setObject(badge, forKey: key)
    image = badge
  }
}
