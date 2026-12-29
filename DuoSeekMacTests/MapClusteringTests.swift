import AppKit
import MapKit
import SwiftUI
import XCTest

@testable import DuoSeekMac

@MainActor
final class MapClusteringTests: XCTestCase {
  func testDequeueConfigurationRestoresClusteringAfterReuse() throws {
    let hotels = try nearbyHotels()
    let marker = MacHotelMarkerView(
      annotation: MKPointAnnotation(), reuseIdentifier: MacHotelMarkerView.reuseID)
    for _ in 0..<3 {
      marker.prepareForReuse()
      marker.annotation = MKPointAnnotation()
      marker.configure(hotels[0], selected: false)
      marker.prepareForDisplay()
      XCTAssertEqual(marker.clusteringIdentifier, "MacAtourHotels")
      XCTAssertEqual(marker.displayPriority, .defaultLow)
      XCTAssertEqual(marker.collisionMode, .circle)
    }
  }

  func testRenderedClustersSurviveRepeatedZoomAndPan() async throws {
    let hotels = try nearbyHotels()
    let (window, map, _) = try await hostedMap(hotels: hotels)
    defer { window.close() }
    for cycle in 1...3 {
      map.setRegion(region(center: hotels[0].coordinate, span: 0.03), animated: false)
      let local = await waitForMap {
        self.visibleViews(in: map).contains { $0 is MacHotelMarkerView }
      }
      XCTAssertTrue(local, "Local markers must appear in cycle \(cycle)")
      map.setRegion(region(center: .init(latitude: 39.9, longitude: 116.4), span: 0.03), animated: false)
      let offscreen = await waitForMap { self.visibleViews(in: map).isEmpty }
      XCTAssertTrue(offscreen, "Pan must recycle visible markers in cycle \(cycle)")
      map.setRegion(nationalRegion, animated: false)
      await assertClusters(in: map, hotels: hotels, context: "Zoom cycle \(cycle)")
    }
  }

  func testNationalGroupsPreserveHotelTotalsAndZoomIntoTheirBounds() async throws {
    let hotels = HotelStore().hotels
    let (window, map, coordinator) = try await hostedMap(hotels: hotels)
    defer { window.close() }
    coordinator.perform(.fit(hotels), in: map)
    let ready = await waitForMap {
      let pins = map.annotations.compactMap { $0 as? HotelMapPin }
      return pins.count < hotels.count / 4 && pins.reduce(0) { $0 + $1.count } == hotels.count
    }
    XCTAssertTrue(ready, "The complete catalog should fit in a compact set of nationwide pins")

    let pins = map.annotations.compactMap { $0 as? HotelMapPin }.sorted { $0.count > $1.count }
    let group = try XCTUnwrap(pins.first)
    let neighbor = try XCTUnwrap(pins.dropFirst().first)
    XCTAssertGreaterThan(group.count, 1)
    let badge = try XCTUnwrap(coordinator.mapView(map, viewFor: group))
    XCTAssertEqual(badge.clusteringIdentifier, MacHotelMarkerView.groupID)
    XCTAssertEqual(badge.accessibilityLabel(), "\(group.count) 家酒店")

    // MapKit can merge two groups, or a group and an individual hotel.
    let cluster = MKClusterAnnotation(memberAnnotations: [group, neighbor])
    let merged = try XCTUnwrap(coordinator.mapView(map, viewFor: cluster))
    XCTAssertNil(merged.clusteringIdentifier)
    XCTAssertEqual(merged.accessibilityLabel(), "\(group.count + neighbor.count) 家酒店")
    let width = map.visibleMapRect.width
    coordinator.mapView(map, didSelect: badge)
    let focused = await waitForMap {
      map.visibleMapRect.width < width && map.visibleMapRect.contains(group.bounds)
    }
    XCTAssertTrue(focused, "Selecting a group should zoom in and keep every member in view")
  }

  func testHotelSelectionAndClearingKeepNumericClustersAndSelectedMarker() async throws {
    let hotels = try nearbyHotels()
    let (window, map, coordinator) = try await hostedMap(hotels: hotels)
    defer { window.close() }
    map.setRegion(nationalRegion, animated: false)
    await assertClusters(in: map, hotels: hotels, context: "Before selection")

    for index in 0..<8 {
      let selectedHotel = hotels[index % 2]
      coordinator.parent = content(hotels: hotels, selectedID: selectedHotel.id)
      coordinator.updateHotels(in: map)
      coordinator.synchronizeSelection(in: map)
      let selected = await waitForMap {
        map.selectedAnnotations.contains { annotation in
          guard let view = map.view(for: annotation) as? MacHotelMarkerView else { return false }
          return view.clusteringIdentifier == nil && view.displayPriority == .required
            && annotation.coordinate.latitude == selectedHotel.latitude
            && annotation.coordinate.longitude == selectedHotel.longitude
        }
      }
      XCTAssertTrue(selected, "Selected hotel must stay independent during switch \(index)")
      coordinator.perform(.zoomIn, in: map)
      coordinator.perform(.zoomOut, in: map)
      coordinator.parent = content(hotels: hotels, selectedID: nil)
      coordinator.updateHotels(in: map)
      coordinator.synchronizeSelection(in: map)
      await assertClusters(in: map, hotels: hotels, context: "After selection cycle \(index)")
      XCTAssertTrue(map.selectedAnnotations.isEmpty)
    }
  }

  private func nearbyHotels() throws -> [Hotel] {
    let suite = "DuoSeekMacClustering.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let shanghai = CLLocation(latitude: 31.20, longitude: 121.45)
    let hotels = Array(HotelStore(defaults: defaults).hotels.sorted {
      CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: shanghai)
        < CLLocation(latitude: $1.latitude, longitude: $1.longitude).distance(from: shanghai)
    }.prefix(24))
    XCTAssertEqual(hotels.count, 24)
    return hotels
  }

  private func content(hotels: [Hotel], selectedID: String?) -> MacHotelMapView {
    MacHotelMapView(
      hotels: hotels, selectedHotelID: selectedID, selectedPlace: nil, command: nil,
      onSelect: { _ in }, onSelectPlace: {}, onRegionChange: { _ in })
  }

  private func hostedMap(hotels: [Hotel]) async throws
    -> (NSWindow, MKMapView, MacHotelMapView.Coordinator)
  {
    let window = NSWindow(
      contentRect: NSRect(x: 120, y: 120, width: 960, height: 640),
      styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    // Render in the active space without taking keyboard or pointer focus.
    window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    window.canHide = false
    window.ignoresMouseEvents = true
    let host = NSHostingView(rootView: content(hotels: hotels, selectedID: nil))
    host.frame = NSRect(x: 0, y: 0, width: 960, height: 640)
    window.contentView = host
    window.orderFront(nil)
    host.layoutSubtreeIfNeeded()
    let ready = await waitForMap {
      self.descendants(of: host).contains {
        $0 is MKMapView && $0.window === window && !$0.bounds.isEmpty
      }
    }
    XCTAssertTrue(ready, "MapKit must be attached and laid out before changing the camera")
    let map = try XCTUnwrap(descendants(of: host).compactMap { $0 as? MKMapView }.first)
    let coordinator = try XCTUnwrap(map.delegate as? MacHotelMapView.Coordinator)
    return (window, map, coordinator)
  }

  private var nationalRegion: MKCoordinateRegion {
    MKCoordinateRegion(
      center: .init(latitude: 35.2, longitude: 104.5),
      span: .init(latitudeDelta: 38, longitudeDelta: 52))
  }

  private func region(center: CLLocationCoordinate2D, span: Double) -> MKCoordinateRegion {
    MKCoordinateRegion(center: center, span: .init(latitudeDelta: span, longitudeDelta: span))
  }

  private func assertClusters(in map: MKMapView, hotels: [Hotel], context: String) async {
    let minimumCoverage = Int(ceil(Double(hotels.count) * 0.8))
    let regrouped = await waitForMap {
      self.visibleViews(in: map).reduce(0) { count, view in
        count + ((view.annotation as? MKClusterAnnotation)?.memberAnnotations.count ?? 0)
      } >= minimumCoverage
    }
    XCTAssertTrue(
      regrouped,
      "At least 80% of hotels must regroup: \(context), region \(map.region), "
        + "annotations \(map.annotations.count), visible views \(visibleViews(in: map).count), "
        + "window visible \(map.window?.occlusionState.contains(.visible) == true)")
    let known = Set(hotels.map { "\($0.latitude),\($0.longitude)" })
    var represented = Set<String>()
    for view in visibleViews(in: map) {
      guard let cluster = view.annotation as? MKClusterAnnotation else { continue }
      XCTAssertGreaterThan(cluster.memberAnnotations.count, 1, context)
      XCTAssertNotNil(view.image, context)
      XCTAssertEqual(view.accessibilityLabel(), "\(cluster.memberAnnotations.count) 家酒店", context)
      for member in cluster.memberAnnotations {
        let key = "\(member.coordinate.latitude),\(member.coordinate.longitude)"
        XCTAssertTrue(known.contains(key), context)
        represented.insert(key)
      }
    }
    XCTAssertGreaterThanOrEqual(represented.count, minimumCoverage, context)
  }

  private func waitForMap(_ condition: () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(8)
    while Date() < deadline {
      if condition() {
        try? await Task.sleep(for: .milliseconds(200))
        if condition() { return true }
      }
      try? await Task.sleep(for: .milliseconds(100))
    }
    return condition()
  }

  private func descendants(of view: NSView) -> [NSView] {
    [view] + view.subviews.flatMap { descendants(of: $0) }
  }

  private func visibleViews(in map: MKMapView) -> [MKAnnotationView] {
    // AppKit defers display for occluded test windows. Flush pending layout
    // before inspecting the real annotation views after each camera change.
    if let window = map.window, !window.occlusionState.contains(.visible) {
      map.needsLayout = true
      map.layoutSubtreeIfNeeded()
      window.displayIfNeeded()
    }
    return descendants(of: map).compactMap { $0 as? MKAnnotationView }.filter {
      !$0.isHidden && $0.alphaValue > 0.01
        && map.bounds.intersects($0.convert($0.bounds, to: map))
    }
  }

}
