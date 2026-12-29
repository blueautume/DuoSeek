import MapKit

/// A single property, or a weighted point at the centroid of a group. MapKit
/// can still merge neighbouring points across grid boundaries.
final class HotelMapPin: NSObject, MKAnnotation {
  let hotel: Hotel?
  let coordinate: CLLocationCoordinate2D
  let isSelected: Bool
  let count: Int
  let bounds: MKMapRect
  var title: String? { hotel?.name }
  var subtitle: String? { hotel?.address }

  init(hotel: Hotel, selected: Bool) {
    self.hotel = hotel
    coordinate = hotel.coordinate
    isSelected = selected
    count = 1
    let point = MKMapPoint(hotel.coordinate)
    bounds = MKMapRect(x: point.x, y: point.y, width: 1, height: 1)
  }

  fileprivate init(group: MapGroup) {
    hotel = nil
    isSelected = false
    count = group.count
    bounds = group.bounds
    coordinate = MKMapPoint(x: group.sumX / Double(count), y: group.sumY / Double(count)).coordinate
  }

  static func summary(of cluster: MKClusterAnnotation) -> (count: Int, bounds: MKMapRect) {
    var count = 0
    var bounds = MKMapRect.null
    for annotation in cluster.memberAnnotations {
      if let pin = annotation as? HotelMapPin {
        count += pin.count
        bounds = bounds.union(pin.bounds)
      } else {
        let point = MKMapPoint(annotation.coordinate)
        count += 1
        bounds = bounds.union(MKMapRect(x: point.x, y: point.y, width: 1, height: 1))
      }
    }
    return (count, bounds)
  }
}

private struct MapGroup {
  var bounds = MKMapRect.null
  var count = 0
  var first = 0
  var sumX = 0.0
  var sumY = 0.0

  init() {}

  init(index: Int, point: MKMapPoint) {
    bounds = MKMapRect(x: point.x, y: point.y, width: 1, height: 1)
    count = 1
    first = index
    sumX = point.x
    sumY = point.y
  }

  mutating func add(_ other: MapGroup) {
    guard other.count > 0 else { return }
    if count == 0 { first = other.first }
    bounds = bounds.union(other.bounds)
    count += other.count
    sumX += other.sumX
    sumY += other.sumY
  }
}

/// Immutable quadtree in MapKit world coordinates. Build once per filtered
/// catalogue on a worker. Query only intersecting branches on a camera change.
private final class HotelCell {
  static let maximumDepth = 20
  let group: MapGroup
  let children: [HotelCell]

  init(_ members: [Int], points: [MKMapPoint], depth: Int = 0) {
    if members.count == 1 {
      group = MapGroup(index: members[0], point: points[members[0]])
      children = []
      return
    }
    if depth == Self.maximumDepth {
      // Co-located properties: at street level let MapKit cluster actual pins.
      children = members.map { HotelCell([$0], points: points, depth: depth + 1) }
    } else {
      let step = MKMapRect.world.width / Double(2 << depth)
      var quadrants = [[Int]](repeating: [], count: 4)
      for index in members {
        let point = points[index]
        let x = Int(point.x / step) & 1
        let y = Int(point.y / step) & 1
        quadrants[x + 2 * y].append(index)
      }
      children = quadrants.compactMap { members in
        members.isEmpty ? nil : HotelCell(members, points: points, depth: depth + 1)
      }
    }
    group = children.reduce(into: MapGroup()) { $0.add($1.group) }
  }

  // Only the selected point's path changes. Recombine cached sibling totals
  // so both the number and the zoom-to-fit rectangle exclude that property.
  func excluding(_ index: Int, at point: MKMapPoint) -> MapGroup {
    guard group.bounds.contains(point) else { return group }
    if group.count == 1 { return group.first == index ? MapGroup() : group }
    return children.reduce(into: MapGroup()) { $0.add($1.excluding(index, at: point)) }
  }

  func visit(in rect: MKMapRect, levels: Int, _ emit: (HotelCell) -> Void) {
    guard group.bounds.intersects(rect) else { return }
    if levels == 0 || children.isEmpty {
      emit(self)
    } else {
      for child in children { child.visit(in: rect, levels: levels - 1, emit) }
    }
  }
}

/// One layer per map. All mutations of MKMapView and its pins stay on the main actor.
@MainActor
final class HotelMapLayer {
  private enum Key: Hashable {
    case hotel(Int, selected: Bool)
    case group(ObjectIdentifier, excluding: Int?)
  }

  private struct Coverage {
    let area: MKMapRect
    let level: Int
  }

  private var hotels: [Hotel] = []
  private var root: HotelCell?
  private var pins: [Key: HotelMapPin] = [:]
  private var selection: Int?
  private var selectedID: String?
  private(set) var selectedAnnotation: HotelMapPin?
  private var coverage: Coverage?
  private var building: Task<Void, Never>?
  private var pending: Task<Void, Never>?
  private weak var attached: MKMapView?
  private var applying = false

  /// Bounds for this filter, including hotels outside the currently rendered tiles.
  var hotelBounds: MKMapRect {
    if let root { return root.group.bounds }
    // Small sets have no tree. A tap can also arrive before a new tree is ready.
    return hotels.reduce(.null) { bounds, hotel in
      let point = MKMapPoint(hotel.coordinate)
      return bounds.union(MKMapRect(x: point.x, y: point.y, width: 1, height: 1))
    }
  }

  func reset() {
    building?.cancel()
    pending?.cancel()
    building = nil
    pending = nil
    root = nil
    coverage = nil
    let previous = attached
    attached = nil
    previous?.removeAnnotations(Array(pins.values))
    pins.removeAll()
    selectedAnnotation = nil
    selection = nil
    selectedID = nil
    hotels = []
  }

  func update(hotels: [Hotel], selectedID: String?, in map: MKMapView) {
    let changed = attached !== map || self.hotels != hotels
    guard changed || self.selectedID != selectedID else { return }
    if changed {
      reset()
      attached = map
      self.hotels = hotels
      // Small results are cheaper to hand directly to native clustering.
      if hotels.count > 96 {
        building = Task.detached(priority: .userInitiated) { [weak self] in
          guard !Task.isCancelled else { return }
          let points = hotels.map { MKMapPoint($0.coordinate) }
          let tree = HotelCell(Array(points.indices), points: points)
          guard !Task.isCancelled else { return }
          await self?.install(tree)
        }
      }
    }
    self.selectedID = selectedID
    selection = selectedID.flatMap { id in hotels.firstIndex { $0.id == id } }
    coverage = nil
    refresh(in: map)
  }

  private func install(_ tree: HotelCell) {
    // Recheck after the main-actor hop: a newer filter can supersede this job.
    guard !Task.isCancelled, let map = attached else { return }
    root = tree
    building = nil
    coverage = nil
    refresh(in: map)
  }

  /// Coalesce continuous gestures. Read the latest camera when the tick fires,
  /// never queue a chain of obsolete regions or mutate the map inside layout.
  func cameraMoved(in map: MKMapView) {
    guard root != nil, !applying, pending == nil, map === attached else { return }
    pending = Task { [weak self, weak map] in
      try? await Task.sleep(for: .milliseconds(100))
      guard !Task.isCancelled, let self, let map else { return }
      self.pending = nil
      self.refresh(in: map)
    }
  }

  func refresh(in map: MKMapView) {
    guard map === attached, !applying else { return }
    pending?.cancel()
    pending = nil
    let rect = map.visibleMapRect
    let size = map.bounds.size
    var viewport: Coverage?
    if root != nil {
      guard size.width > 0, size.height > 0, rect.width.isFinite, rect.height.isFinite,
        rect.origin.x.isFinite, rect.origin.y.isFinite, rect.width > 0, rect.height > 0
      else { return }
      let spacing = max(44, sqrt(size.width * size.height / 180))
      let scale = max(rect.width / size.width, rect.height / size.height)
      let zoom = log2(MKMapRect.world.width / (spacing * scale))
      var level = min(HotelCell.maximumDepth + 1, max(0, Int(floor(zoom))))
      if let previous = coverage {
        // A small dead band prevents flicker when a pinch hovers at a boundary.
        if zoom >= Double(previous.level) - 0.12 && zoom < Double(previous.level) + 1.12 {
          level = previous.level
        }
        if previous.level == level && previous.area.contains(rect) { return }
      }
      viewport = Coverage(
        area: rect.insetBy(dx: -rect.width * 0.25, dy: -rect.height * 0.25), level: level)
    } else if coverage != nil { return }

    applying = true
    defer { applying = false }
    coverage = viewport ?? Coverage(area: .world, level: 0)
    var next: [Key: HotelMapPin] = [:]
    func single(_ index: Int, selected: Bool) {
      let key = Key.hotel(index, selected: selected)
      next[key] = pins[key] ?? HotelMapPin(hotel: hotels[index], selected: selected)
    }
    if let selection { single(selection, selected: true) }
    if let root, let viewport {
      let selectedPoint = selection.map { MKMapPoint(hotels[$0].coordinate) }
      func include(_ cell: HotelCell) {
        var group = cell.group
        var excluded: Int?
        if let selection, let selectedPoint, group.bounds.contains(selectedPoint) {
          group = cell.excluding(selection, at: selectedPoint)
          excluded = selection
        }
        if group.count == 1 {
          single(group.first, selected: false)
        } else if group.count > 1 {
          let key = Key.group(ObjectIdentifier(cell), excluding: excluded)
          next[key] = pins[key] ?? HotelMapPin(group: group)
        }
      }
      let area = viewport.area
      root.visit(in: area, levels: viewport.level, include)
      // MapKit repeats longitude across the date line. Keys deduplicate
      // cells in very wide views that intersect more than one world.
      if area.minX < 0 || area.maxX > MKMapRect.world.width {
        let shift = area.minX < 0 ? MKMapRect.world.width : -MKMapRect.world.width
        root.visit(in: area.offsetBy(dx: shift, dy: 0), levels: viewport.level, include)
      }
    } else if building == nil {
      for index in hotels.indices where index != selection { single(index, selected: false) }
    }

    let removals = pins.compactMap { next[$0.key] == nil ? $0.value : nil }
    let additions = next.compactMap { pins[$0.key] == nil ? $0.value : nil }
    pins = next
    selectedAnnotation = selection.flatMap { pins[.hotel($0, selected: true)] }
    if !removals.isEmpty { map.removeAnnotations(removals) }
    if !additions.isEmpty { map.addAnnotations(additions) }
  }
}
