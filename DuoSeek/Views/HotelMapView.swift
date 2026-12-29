import MapKit
import SwiftUI

/// A one-shot map operation. A new identifier runs the same operation again.
struct MapCommand: Identifiable {
  let id = UUID()
  let action: Action

  enum Action {
    case fit
    case center(CLLocationCoordinate2D, span: Double)
    case zoomIn
    case zoomOut
  }
}

struct HotelMapView: UIViewRepresentable {
  let hotels: [Hotel]
  let selectedHotelID: String?
  let command: MapCommand?
  var showsUserLocation = false
  var attributionMargins = UIEdgeInsets.zero
  var contentInsets = UIEdgeInsets(top: 64, left: 24, bottom: 160, right: 84)
  let onSelect: (Hotel) -> Void
  let onRegionChange: (MKCoordinateRegion) -> Void
  var onOpenList: (() -> Void)? = nil
  var selectedPlace: PlaceResult? = nil
  var onSelectPlace: (() -> Void)? = nil
  var onFirstRender: (() -> Void)? = nil

  func makeCoordinator() -> Coordinator {
    Coordinator(self)
  }

  func makeUIView(context: Context) -> MKMapView {
    let map = ContentInsetMapView(frame: .zero)
    map.delegate = context.coordinator
    map.mapType = .standard
    map.pointOfInterestFilter = .includingAll
    map.showsCompass = true
    map.showsScale = true
    map.isPitchEnabled = false
    map.showsUserLocation = showsUserLocation
    // Expose one actionable summary; the searchable list is the accessible
    // equivalent of the thousands of annotations on this dense canvas.
    map.accessibilityElementsHidden = false
    map.isAccessibilityElement = false
    map.updateAccessibilitySummary(hotelCount: hotels.count) {
      [weak coordinator = context.coordinator] in
      guard let action = coordinator?.parent.onOpenList else { return false }
      action()
      return true
    }
    map.insetsLayoutMarginsFromSafeArea = false
    map.preferredMargins = attributionMargins
    map.register(
      HotelMarkerView.self, forAnnotationViewWithReuseIdentifier: HotelMarkerView.reuseID)
    map.register(
      HotelMarkerView.self, forAnnotationViewWithReuseIdentifier: HotelMarkerView.selectedReuseID)
    map.register(
      HotelClusterView.self, forAnnotationViewWithReuseIdentifier: HotelClusterView.reuseID)
    map.register(
      HotelClusterView.self, forAnnotationViewWithReuseIdentifier: HotelClusterView.groupReuseID)
    map.register(
      PlaceMarkerView.self, forAnnotationViewWithReuseIdentifier: PlaceMarkerView.reuseID)
    map.addGestureRecognizer(OverviewInterrupt { [weak coordinator = context.coordinator] in
      coordinator?.cancelOverview()
    })
    map.onSizeChange = { [weak coordinator = context.coordinator, weak map] in
      guard let map else { return }
      coordinator?.cancelOverview()
      coordinator?.hotelLayer.cameraMoved(in: map)
    }
    map.setRegion(Self.nationalRegion, animated: false)
    return map
  }

  func updateUIView(_ map: MKMapView, context: Context) {
    let coordinator = context.coordinator
    coordinator.parent = self
    if let map = map as? ContentInsetMapView {
      map.preferredMargins = attributionMargins
      map.updateAccessibilitySummary(hotelCount: hotels.count) { [weak coordinator] in
        guard let action = coordinator?.parent.onOpenList else { return false }
        action()
        return true
      }
    }
    if map.showsUserLocation != showsUserLocation {
      map.showsUserLocation = showsUserLocation
    }
    coordinator.updateAnnotations(in: map)
    coordinator.updatePlaceAnnotation(in: map)

    if let command, coordinator.lastCommandID != command.id {
      coordinator.lastCommandID = command.id
      coordinator.perform(command.action, in: map)
    }
    coordinator.updateSelection(in: map)
  }

  static func dismantleUIView(_ map: MKMapView, coordinator: Coordinator) {
    coordinator.cancelOverview()
    map.delegate = nil
    (map as? ContentInsetMapView)?.onSizeChange = nil
    coordinator.hotelLayer.reset()
  }

  private static let nationalRegion = MKCoordinateRegion(
    center: CLLocationCoordinate2D(latitude: 35.2, longitude: 104.5),
    span: MKCoordinateSpan(latitudeDelta: 38, longitudeDelta: 52)
  )

  final class Coordinator: NSObject, MKMapViewDelegate {
    var parent: HotelMapView {
      didSet {
        if overview != nil, parent.hotels != oldValue.hotels { cancelOverview() }
      }
    }
    var lastCommandID: UUID?
    let hotelLayer = HotelMapLayer()
    private var placeAnnotation: PlaceAnnotation?
    private var isSynchronizingSelection = false
    private var overview: OverviewZoom?
    private var displayLink: CADisplayLink?
    private var renderedFirstFrame = false

    init(_ parent: HotelMapView) {
      self.parent = parent
    }

    func updateAnnotations(in map: MKMapView) {
      isSynchronizingSelection = true
      defer { isSynchronizingSelection = false }

      hotelLayer.update(hotels: parent.hotels, selectedID: parent.selectedHotelID, in: map)
    }

    func updatePlaceAnnotation(in map: MKMapView) {
      guard placeAnnotation?.place != parent.selectedPlace else { return }
      if let placeAnnotation { map.removeAnnotation(placeAnnotation) }
      placeAnnotation = parent.selectedPlace.map(PlaceAnnotation.init(place:))
      if let placeAnnotation { map.addAnnotation(placeAnnotation) }
    }

    func updateSelection(in map: MKMapView) {
      guard !isSynchronizingSelection else { return }
      isSynchronizingSelection = true
      defer { isSynchronizingSelection = false }

      for selected in map.selectedAnnotations {
        if let pin = selected as? HotelMapPin, pin !== hotelLayer.selectedAnnotation
        {
          map.deselectAnnotation(selected, animated: false)
        }
      }
      if let annotation = hotelLayer.selectedAnnotation {
        let isAlreadySelected = map.selectedAnnotations.contains {
          ($0 as? HotelMapPin) === annotation
        }
        if !isAlreadySelected { map.selectAnnotation(annotation, animated: false) }
      }
    }

    // MapKit adds edgePadding to layoutMargins. Reserve the moving sheet and
    // controls only when framing a target, without moving the map attribution.
    private func cameraPadding(in map: MKMapView) -> UIEdgeInsets {
      let margins = map.layoutMargins
      let insets = parent.contentInsets
      return UIEdgeInsets(
        top: max(0, insets.top - margins.top), left: max(0, insets.left - margins.left),
        bottom: max(0, insets.bottom - margins.bottom), right: max(0, insets.right - margins.right)
      ).constrained(to: map.bounds.inset(by: margins).size)
    }

    func perform(_ action: MapCommand.Action, in map: MKMapView) {
      cancelOverview()
      switch action {
      case .fit:
        var rect = hotelLayer.hotelBounds
        guard !rect.isNull else { return }
        var padding = cameraPadding(in: map)
        if rect.width <= 1 && rect.height <= 1 {
          // A single property or several sharing the same coordinates.
          rect = focusRect(on: rect.origin.coordinate, span: 0.025)
        } else {
          // Leave just the extra room needed for badges around the outermost points.
          padding.top += max(12, map.safeAreaInsets.top + 44 - map.layoutMargins.top - padding.top)
          padding.left += 12
          padding.bottom += 12
          padding.right += 16
        }
        guard map.window != nil, !UIAccessibility.isReduceMotionEnabled else {
          map.setVisibleMapRect(rect, edgePadding: padding, animated: false)
          return
        }
        guard let zoom = OverviewZoom(map: map, target: rect, padding: padding) else {
          map.setVisibleMapRect(rect, edgePadding: padding, animated: true)
          return
        }
        overview = zoom
        let link = CADisplayLink(target: self, selector: #selector(stepOverview))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        displayLink = link
        link.add(to: .main, forMode: .common)
      case .center(let coordinate, let span):
        let delta = min(max(span, 0.002), 100)
        map.setVisibleMapRect(
          focusRect(on: coordinate, span: delta), edgePadding: cameraPadding(in: map), animated: true)
      case .zoomIn:
        zoom(map, factor: 0.5)
      case .zoomOut:
        zoom(map, factor: 2)
      }
    }

    func cancelOverview() {
      displayLink?.invalidate()
      displayLink = nil
      overview = nil
    }

    @objc private func stepOverview(_ link: CADisplayLink) {
      guard let zoom = overview, zoom.map.window != nil else {
        cancelOverview()
        return
      }
      let progress = zoom.advance(to: link.targetTimestamp)
      if progress >= 1 || UIAccessibility.isReduceMotionEnabled {
        cancelOverview()
        zoom.map.setVisibleMapRect(zoom.target, edgePadding: zoom.padding, animated: false)
      } else {
        zoom.map.setVisibleMapRect(zoom.rect(at: progress), edgePadding: zoom.padding, animated: false)
      }
    }

    private func focusRect(on coordinate: CLLocationCoordinate2D, span: Double) -> MKMapRect {
      let northWest = MKMapPoint(
        CLLocationCoordinate2D(
          latitude: min(85, coordinate.latitude + span / 2),
          longitude: coordinate.longitude - span / 2
        ))
      let southEast = MKMapPoint(
        CLLocationCoordinate2D(
          latitude: max(-85, coordinate.latitude - span / 2),
          longitude: coordinate.longitude + span / 2
        ))
      return MKMapRect(
        x: min(northWest.x, southEast.x), y: min(northWest.y, southEast.y),
        width: max(abs(southEast.x - northWest.x), 1),
        height: max(abs(southEast.y - northWest.y), 1)
      )
    }

    private func zoom(_ map: MKMapView, factor: Double) {
      var region = map.region
      region.span.latitudeDelta = min(max(region.span.latitudeDelta * factor, 0.002), 150)
      region.span.longitudeDelta = min(max(region.span.longitudeDelta * factor, 0.002), 180)
      map.setRegion(region, animated: true)
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
      if let place = annotation as? PlaceAnnotation {
        let view =
          mapView.dequeueReusableAnnotationView(
            withIdentifier: PlaceMarkerView.reuseID, for: place
          ) as! PlaceMarkerView
        view.configure(place.place)
        return view
      }
      if let cluster = annotation as? MKClusterAnnotation {
        let view =
          mapView.dequeueReusableAnnotationView(
            withIdentifier: HotelClusterView.reuseID, for: cluster
          ) as! HotelClusterView
        view.configure(count: HotelMapPin.summary(of: cluster).count)
        return view
      }
      guard let annotation = annotation as? HotelMapPin else { return nil }
      guard let hotel = annotation.hotel else {
        let view = mapView.dequeueReusableAnnotationView(
          withIdentifier: HotelClusterView.groupReuseID, for: annotation
        ) as! HotelClusterView
        view.configure(count: annotation.count)
        return view
      }
      let view =
        mapView.dequeueReusableAnnotationView(
          withIdentifier: annotation.isSelected
            ? HotelMarkerView.selectedReuseID : HotelMarkerView.reuseID,
          for: annotation
        ) as! HotelMarkerView
      view.configure(hotel)
      return view
    }

    func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
      guard !isSynchronizingSelection else { return }
      if let place = view.annotation as? PlaceAnnotation {
        // Keep the location tappable when switching between its details and
        // the nearby-hotel list; the blue marker itself remains on the map.
        mapView.deselectAnnotation(place, animated: false)
        DispatchQueue.main.async { [weak self] in self?.parent.onSelectPlace?() }
        return
      }
      if let cluster = view.annotation as? MKClusterAnnotation {
        showGroup(cluster, bounds: HotelMapPin.summary(of: cluster).bounds, in: mapView)
        return
      }
      guard let pin = view.annotation as? HotelMapPin else { return }
      if let hotel = pin.hotel {
        DispatchQueue.main.async { [weak self] in self?.parent.onSelect(hotel) }
      } else {
        showGroup(pin, bounds: pin.bounds, in: mapView)
      }
    }

    private func showGroup(_ pin: MKAnnotation, bounds: MKMapRect, in map: MKMapView) {
      map.deselectAnnotation(pin, animated: false)
      let padding = cameraPadding(in: map)
      if bounds.width < 500 && bounds.height < 500 {
        // Co-located properties should zoom in even from a street-level view.
        let point = MKMapPoint(pin.coordinate)
        let side = min(6_000, map.visibleMapRect.width / 2, map.visibleMapRect.height / 2)
        let rect = MKMapRect(
          x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
        map.setVisibleMapRect(rect, edgePadding: padding, animated: true)
      } else {
        map.setVisibleMapRect(bounds, edgePadding: padding, animated: true)
      }
    }

    func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
      guard fullyRendered, !renderedFirstFrame, let onFirstRender = parent.onFirstRender else { return }
      renderedFirstFrame = true
      DispatchQueue.main.async { onFirstRender() }
    }

    func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
      hotelLayer.cameraMoved(in: mapView)
    }

    func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
      // During the zoom, mapViewDidChangeVisibleRegion already schedules cluster updates.
      guard overview == nil else { return }
      hotelLayer.refresh(in: mapView)
      updateSelection(in: mapView)
      let region = mapView.region
      DispatchQueue.main.async { [weak self] in self?.parent.onRegionChange(region) }
    }
  }
}

/// For long zooms, advance through map levels at a steady rate instead of
/// interpolating distances in metres. Keep the hotel in view as the centre moves.
@MainActor
private final class OverviewZoom {
  let map: MKMapView
  let target: MKMapRect
  let padding: UIEdgeInsets
  private var lastFrame = CACurrentMediaTime()
  private var elapsed: TimeInterval = 0
  private let duration: TimeInterval
  private let origin: MKMapPoint
  private let viewport: CGSize
  private let scale: Double
  private let ratio: Double

  init?(map: MKMapView, target: MKMapRect, padding: UIEdgeInsets) {
    let area = map.bounds.inset(by: map.layoutMargins).inset(by: padding)
    guard area.width > 0, area.height > 0, map.camera.heading == 0 else { return nil }
    let initial = map.visibleMapRect.width / map.bounds.width
    let final = max(target.width / area.width, target.height / area.height)
    let levels = abs(log2(final / initial))
    // MapKit handles short adjustments well, including pans of similar scale.
    guard levels.isFinite, levels > 1 else { return nil }
    self.map = map
    self.target = target
    self.padding = padding
    origin = MKMapPoint(map.convert(CGPoint(x: area.midX, y: area.midY), toCoordinateFrom: map))
    viewport = area.size
    scale = initial
    ratio = final / initial
    duration = min(1.35, 0.35 + levels * 0.085)
  }

  func advance(to timestamp: CFTimeInterval) -> Double {
    // A slow tile or cluster update should not skip several zoom levels.
    elapsed += min(0.05, max(0, timestamp - lastFrame))
    lastFrame = timestamp
    return elapsed / duration
  }

  func rect(at progress: Double) -> MKMapRect {
    let t = progress * progress * (3 - 2 * progress)
    let factor = pow(ratio, t)
    // Move proportionally to the visible distance, so most panning happens
    // while zoomed out rather than sweeping rapidly past streets.
    let pan = (factor - 1) / (ratio - 1)
    let width = viewport.width * scale * factor
    let height = viewport.height * scale * factor
    return MKMapRect(
      x: origin.x + (target.midX - origin.x) * pan - width / 2,
      y: origin.y + (target.midY - origin.y) * pan - height / 2,
      width: width, height: height)
  }
}

/// Yield to MapKit's own gesture recognizers as soon as a finger touches the map.
private final class OverviewInterrupt: UIGestureRecognizer {
  private let interrupt: () -> Void

  init(_ interrupt: @escaping () -> Void) {
    self.interrupt = interrupt
    super.init(target: nil, action: nil)
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
    interrupt()
    state = .failed
  }
}

/// Keeps framing padding valid as the map rotates or its SwiftUI container resizes.
/// Updating margins deliberately does not change the camera or discard a user's pan.
private final class ContentInsetMapView: MKMapView {
  // MapKit otherwise expands cluster members during accessibility snapshots.
  // Use the public container API to expose only this constant-size leaf.
  private lazy var summaryElement: MapSummaryAccessibilityElement = {
    let element = MapSummaryAccessibilityElement(accessibilityContainer: self)
    element.isAccessibilityElement = true
    element.accessibilityIdentifier = "hotelMap"
    element.accessibilityTraits = .button
    element.accessibilityHint = "双击打开酒店列表"
    return element
  }()

  override var accessibilityElements: [Any]? {
    get { [summaryElement] }
    set {}
  }

  override func accessibilityElementCount() -> Int { 1 }
  override func accessibilityElement(at index: Int) -> Any? {
    index == 0 ? summaryElement : nil
  }
  override func index(ofAccessibilityElement element: Any) -> Int {
    guard let element = element as? UIAccessibilityElement else { return NSNotFound }
    return element === summaryElement ? 0 : NSNotFound
  }

  func updateAccessibilitySummary(hotelCount: Int, onActivate: @escaping () -> Bool) {
    summaryElement.accessibilityLabel = "酒店地图，\(hotelCount) 家酒店"
    summaryElement.accessibilityFrameInContainerSpace = bounds
    summaryElement.onActivate = onActivate
  }

  var preferredMargins: UIEdgeInsets = .zero {
    didSet { applyMargins() }
  }

  var onSizeChange: (() -> Void)?
  private var lastSize: CGSize = .zero

  override func layoutSubviews() {
    super.layoutSubviews()
    if lastSize != bounds.size {
      lastSize = bounds.size
      onSizeChange?()
    }
    applyMargins()
    summaryElement.accessibilityFrameInContainerSpace = bounds
  }

  private func applyMargins() {
    let adjusted = preferredMargins.constrained(to: bounds.size)
    if layoutMargins != adjusted { layoutMargins = adjusted }
  }
}

private extension UIEdgeInsets {
  func constrained(to size: CGSize) -> UIEdgeInsets {
    func finitePositive(_ value: CGFloat) -> CGFloat {
      value.isFinite ? max(0, value) : 0
    }
    var top = finitePositive(self.top)
    var bottom = finitePositive(self.bottom)
    var left = finitePositive(self.left)
    var right = finitePositive(self.right)
    let verticalLimit = max(0, size.height * 0.78)
    let horizontalLimit = max(0, size.width * 0.78)
    if top + bottom > verticalLimit, top + bottom > 0 {
      let ratio = verticalLimit / (top + bottom)
      top *= ratio
      bottom *= ratio
    }
    if left + right > horizontalLimit, left + right > 0 {
      let ratio = horizontalLimit / (left + right)
      left *= ratio
      right *= ratio
    }
    return UIEdgeInsets(top: top, left: left, bottom: bottom, right: right)
  }
}

private final class MapSummaryAccessibilityElement: UIAccessibilityElement {
  var onActivate: (() -> Bool)?

  override func accessibilityActivate() -> Bool {
    onActivate?() ?? false
  }
}

/// A searched location stays independent of the hotel clustering collection.
private final class PlaceAnnotation: NSObject, MKAnnotation {
  let place: PlaceResult
  var coordinate: CLLocationCoordinate2D { place.coordinate }
  var title: String? { place.name }
  var subtitle: String? { place.address }

  init(place: PlaceResult) { self.place = place }
}

private final class PlaceMarkerView: MKMarkerAnnotationView {
  static let reuseID = "SearchedPlaceMarker"

  func configure(_ place: PlaceResult) {
    clusteringIdentifier = nil
    displayPriority = .required
    // The searched place must not suppress nearby hotel markers or clusters.
    collisionMode = .none
    markerTintColor = .systemBlue
    glyphTintColor = .white
    glyphText = nil
    glyphImage = UIImage(systemName: "mappin")
    titleVisibility = .visible
    subtitleVisibility = .hidden
    canShowCallout = false
    animatesWhenAdded = false
    accessibilityLabel = place.name
    accessibilityHint = "查看地点信息和附近酒店"
  }
}

final class HotelMarkerView: MKMarkerAnnotationView {
  static let reuseID = "AtourHotelMarker"
  static let groupID = "AtourHotels"
  static let selectedReuseID = "SelectedAtourHotelMarker"

  override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
    super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
    configureRole()
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    configureRole()
  }

  override func prepareForReuse() {
    super.prepareForReuse()
    // MKMarkerAnnotationView clears clustering and priority during reuse.
    // Restore this pool's fixed role before MapKit attaches the next annotation;
    // selection must never change the role of an already displayed marker.
    configureRole()
  }

  override func prepareForDisplay() {
    super.prepareForDisplay()
    // Scale once per display, around the pin tip. MapKit already enlarges
    // selected markers, so give those a smaller additional lift.
    let scale: CGFloat = reuseIdentifier == Self.selectedReuseID ? 1.08 : 1.22
    let rise = bounds.height * (scale - 1) / 2
    transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: 0, ty: -rise)
  }

  private func configureRole() {
    let selected = reuseIdentifier == Self.selectedReuseID
    clusteringIdentifier = selected ? nil : Self.groupID
    collisionMode = selected ? .none : .circle
    displayPriority = selected ? .required : .defaultLow
  }

  func configure(_ hotel: Hotel) {
    markerTintColor = UIColor(hotel.brand.color)
    glyphTintColor = .white
    // Render separate masks so both sizes keep crisp, high-contrast lettering.
    let label = hotel.brand.shortName
    glyphImage = Self.glyph(label, selected: false)
    selectedGlyphImage = Self.glyph(label, selected: true)
    titleVisibility = .adaptive
    subtitleVisibility = .hidden
    canShowCallout = false
    animatesWhenAdded = false
    accessibilityLabel = hotel.name
    accessibilityHint = "查看酒店详情"
  }

  private static let glyphs: NSCache<NSString, UIImage> = {
    let cache = NSCache<NSString, UIImage>()
    cache.totalCostLimit = 8 * 1024 * 1024
    return cache
  }()

  private static func glyph(_ text: String, selected: Bool) -> UIImage {
    let key = (selected ? "selected-\(text)" : text) as NSString
    if let cached = glyphs.object(forKey: key) { return cached }
    let scale: CGFloat = selected ? 2 : 1
    let canvas = CGSize(width: 22 * scale, height: 20 * scale)
    let size: CGFloat = text.count == 1 ? 15 : 13
    let attributes: [NSAttributedString.Key: Any] = [
      .font: UIFont.systemFont(ofSize: size * scale, weight: .semibold),
      .foregroundColor: UIColor.white,
    ]
    let label = text as NSString
    let measured = label.size(withAttributes: attributes)
    let mask = UIGraphicsImageRenderer(size: canvas).image { context in
      let cg = context.cgContext
      cg.translateBy(x: canvas.width / 2, y: canvas.height / 2)
      cg.scaleBy(x: min(1, canvas.width / max(measured.width, 1)), y: 1)
      label.draw(at: CGPoint(x: -measured.width / 2, y: -measured.height / 2), withAttributes: attributes)
    }.withRenderingMode(.alwaysTemplate)
    let cost = mask.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
    glyphs.setObject(mask, forKey: key, cost: cost)
    return mask
  }
}

private final class HotelClusterView: MKAnnotationView {
  static let reuseID = "AtourHotelCluster"

  static let groupReuseID = "HotelMapGroup"
  private static let badges: NSCache<NSNumber, UIImage> = {
    let cache = NSCache<NSNumber, UIImage>()
    cache.countLimit = 128
    cache.totalCostLimit = 8 * 1024 * 1024
    return cache
  }()

  func configure(count: Int) {
    clusteringIdentifier = reuseIdentifier == Self.groupReuseID ? HotelMarkerView.groupID : nil
    collisionMode = .circle
    displayPriority = .defaultHigh
    canShowCallout = false
    centerOffset = .zero
    accessibilityLabel = "\(count) 家酒店"
    accessibilityHint = "轻点放大地图"
    let key = NSNumber(value: count)
    if let badge = Self.badges.object(forKey: key) {
      image = badge
      return
    }
    let diameter: CGFloat = count >= 100 ? 52 : count >= 10 ? 46 : 40
    let canvas = CGSize(width: diameter + 10, height: diameter + 10)
    let badge = UIGraphicsImageRenderer(size: canvas).image { renderer in
      let context = renderer.cgContext
      let circle = CGRect(x: 5, y: 3, width: diameter, height: diameter)
      context.setShadow(
        offset: CGSize(width: 0, height: 2), blur: 5,
        color: UIColor.black.withAlphaComponent(0.18).cgColor)
      UIColor(red: 0.16, green: 0.31, blue: 0.27, alpha: 1).setFill()
      UIBezierPath(ovalIn: circle).fill()
      context.setShadow(offset: .zero, blur: 0)
      UIColor.white.withAlphaComponent(0.88).setStroke()
      let ring = UIBezierPath(ovalIn: circle.insetBy(dx: 2, dy: 2))
      ring.lineWidth = 1.5
      ring.stroke()
      let attributes: [NSAttributedString.Key: Any] = [
        .font: UIFont.monospacedDigitSystemFont(
          ofSize: count >= 1_000 ? 15 : 17, weight: .semibold),
        .foregroundColor: UIColor.white,
      ]
      let label = "\(count)" as NSString
      let size = label.size(withAttributes: attributes)
      label.draw(
        at: CGPoint(x: circle.midX - size.width / 2, y: circle.midY - size.height / 2),
        withAttributes: attributes)
    }
    if let bitmap = badge.cgImage {
      Self.badges.setObject(badge, forKey: key, cost: bitmap.bytesPerRow * bitmap.height)
    }
    image = badge
  }
}
