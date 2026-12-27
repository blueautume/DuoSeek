import MapKit
import SwiftUI
import XCTest

@testable import DuoSeek

@MainActor
final class MapClusteringTests: XCTestCase {
  func testOrdinaryMarkerKeepsLowPriorityClusteringAfterPreparingForDisplay() {
    let marker = HotelMarkerView(
      annotation: MKPointAnnotation(), reuseIdentifier: HotelMarkerView.reuseID)
    assertOrdinaryRole(marker, context: "After initialization")

    marker.prepareForDisplay()
    assertOrdinaryRole(marker, context: "After prepareForDisplay")
  }

  func testOrdinaryMarkerKeepsClusteringAcrossRepeatedReuseAndDisplayCycles() {
    let marker = HotelMarkerView(
      annotation: MKPointAnnotation(), reuseIdentifier: HotelMarkerView.reuseID)

    for cycle in 1...3 {
      marker.prepareForReuse()
      assertOrdinaryRole(marker, context: "After prepareForReuse \(cycle)")
      marker.annotation = MKPointAnnotation()
      assertOrdinaryRole(marker, context: "After annotation assignment \(cycle)")
      marker.prepareForDisplay()
      assertOrdinaryRole(marker, context: "After reuse/display cycle \(cycle)")
    }
  }

  func testSelectedMarkerRemainsRequiredAndOutsideClusteringAcrossReuse() {
    let marker = HotelMarkerView(
      annotation: MKPointAnnotation(), reuseIdentifier: HotelMarkerView.selectedReuseID)
    assertSelectedRole(marker, context: "After initialization")
    marker.prepareForDisplay()
    assertSelectedRole(marker, context: "After prepareForDisplay")

    for cycle in 1...3 {
      marker.prepareForReuse()
      assertSelectedRole(marker, context: "After prepareForReuse \(cycle)")
      marker.annotation = MKPointAnnotation()
      assertSelectedRole(marker, context: "After annotation assignment \(cycle)")
      marker.prepareForDisplay()
      assertSelectedRole(marker, context: "After reuse/display cycle \(cycle)")
    }
  }

  func testSelectionSwitchUsesSeparateReusePoolsWithoutChangingExistingMarkerRoles() throws {
    let suite = "DuoSeekMapClusteringTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let hotel = try XCTUnwrap(HotelStore(defaults: defaults).hotels.first)
    let map = MKMapView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
    map.register(
      HotelMarkerView.self, forAnnotationViewWithReuseIdentifier: HotelMarkerView.reuseID)
    map.register(
      HotelMarkerView.self, forAnnotationViewWithReuseIdentifier: HotelMarkerView.selectedReuseID)
    let coordinator = mapContent(hotel: hotel, selectedHotelID: nil).makeCoordinator()

    coordinator.updateAnnotations(in: map)
    let ordinaryAnnotation = try XCTUnwrap(map.annotations.first)
    let ordinary = try XCTUnwrap(
      coordinator.mapView(map, viewFor: ordinaryAnnotation) as? HotelMarkerView)
    XCTAssertEqual(ordinary.reuseIdentifier, HotelMarkerView.reuseID)
    ordinary.prepareForDisplay()
    assertOrdinaryRole(ordinary, context: "Initial ordinary pool")

    coordinator.parent = mapContent(hotel: hotel, selectedHotelID: hotel.id)
    coordinator.updateAnnotations(in: map)
    XCTAssertEqual(map.annotations.count, 1)
    let selectedAnnotation = try XCTUnwrap(map.annotations.first)
    XCTAssertFalse((ordinaryAnnotation as AnyObject) === (selectedAnnotation as AnyObject))
    let selected = try XCTUnwrap(
      coordinator.mapView(map, viewFor: selectedAnnotation) as? HotelMarkerView)
    XCTAssertEqual(selected.reuseIdentifier, HotelMarkerView.selectedReuseID)
    selected.prepareForDisplay()
    assertSelectedRole(selected, context: "Selected pool after selection")
    assertOrdinaryRole(ordinary, context: "Existing ordinary view after selection")

    coordinator.parent = mapContent(hotel: hotel, selectedHotelID: nil)
    coordinator.updateAnnotations(in: map)
    XCTAssertEqual(map.annotations.count, 1)
    let restoredAnnotation = try XCTUnwrap(map.annotations.first)
    XCTAssertFalse((selectedAnnotation as AnyObject) === (restoredAnnotation as AnyObject))
    let restored = try XCTUnwrap(
      coordinator.mapView(map, viewFor: restoredAnnotation) as? HotelMarkerView)
    XCTAssertEqual(restored.reuseIdentifier, HotelMarkerView.reuseID)
    restored.prepareForDisplay()
    assertOrdinaryRole(restored, context: "Ordinary pool after deselection")
    assertSelectedRole(selected, context: "Existing selected view after deselection")
  }

  private func mapContent(hotel: Hotel, selectedHotelID: String?) -> HotelMapView {
    HotelMapView(
      hotels: [hotel], selectedHotelID: selectedHotelID, command: nil,
      onSelect: { _ in }, onRegionChange: { _ in })
  }

  func testRenderedMapKeepsNumericClustersAfterRepeatedZoomAndPan() async throws {
    let suite = "DuoSeekRenderedClustering.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let shanghai = CLLocation(latitude: 31.20, longitude: 121.45)
    let hotels = Array(HotelStore(defaults: defaults).hotels.sorted {
      CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: shanghai)
        < CLLocation(latitude: $1.latitude, longitude: $1.longitude).distance(from: shanghai)
    }.prefix(24))
    XCTAssertEqual(hotels.count, 24)

    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap {
      $0 as? UIWindowScene
    }.first)
    let previousKeyWindow = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    let host = UIHostingController(rootView: HotelMapView(
      hotels: hotels, selectedHotelID: nil, command: nil, contentInsets: .zero,
      onSelect: { _ in }, onRegionChange: { _ in }))
    window.rootViewController = host
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      window.rootViewController = nil
      previousKeyWindow?.makeKey()
    }
    host.view.layoutIfNeeded()
    let map = try XCTUnwrap(descendants(of: host.view).compactMap { $0 as? MKMapView }.first)
    let knownCoordinates = Set(hotels.map { "\($0.latitude),\($0.longitude)" })
    let minimumCoverage = Int(ceil(Double(hotels.count) * 0.8))

    for cycle in 1...3 {
      map.setRegion(MKCoordinateRegion(
        center: hotels[0].coordinate,
        span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03)), animated: false)
      let displayedLocalMarkers = await waitForMap {
        self.visibleAnnotationViews(in: map).contains { $0 is HotelMarkerView }
      }
      XCTAssertTrue(displayedLocalMarkers, "Local hotel markers must render in cycle \(cycle)")

      // Move all hotel views offscreen so the next zoom uses the reuse queue.
      map.setRegion(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 39.9, longitude: 116.4),
        span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03)), animated: false)
      let movedOffscreen = await waitForMap {
        self.visibleAnnotationViews(in: map).isEmpty
      }
      XCTAssertTrue(movedOffscreen, "Pan must move hotels offscreen in cycle \(cycle)")

      // MapKit can clamp the requested span after a large camera change on
      // iOS 17. Keep the Shanghai sample in frame even when the span is clamped.
      map.setRegion(MKCoordinateRegion(
        center: shanghai.coordinate,
        span: MKCoordinateSpan(latitudeDelta: 38, longitudeDelta: 52)), animated: false)
      let regrouped = await waitForMap {
        self.visibleAnnotationViews(in: map).reduce(0) { count, view in
          count + ((view.annotation as? MKClusterAnnotation)?.memberAnnotations.count ?? 0)
        } >= minimumCoverage
      }
      XCTAssertTrue(regrouped, "At least 80% of hotels must regroup after cycle \(cycle)")
      let clusters = visibleAnnotationViews(in: map).filter {
        $0.annotation is MKClusterAnnotation
      }
      XCTAssertFalse(clusters.isEmpty)
      var represented = Set<String>()
      for view in clusters {
        let cluster = try XCTUnwrap(view.annotation as? MKClusterAnnotation)
        XCTAssertGreaterThan(cluster.memberAnnotations.count, 1)
        XCTAssertNotNil(view.image, "Numeric cluster image must render")
        XCTAssertEqual(view.accessibilityLabel, "\(cluster.memberAnnotations.count) 家酒店")
        for member in cluster.memberAnnotations {
          let key = "\(member.coordinate.latitude),\(member.coordinate.longitude)"
          XCTAssertTrue(knownCoordinates.contains(key), "Clusters must count real catalogue hotels")
          represented.insert(key)
        }
      }
      XCTAssertGreaterThanOrEqual(represented.count, minimumCoverage)
      XCTAssertLessThanOrEqual(represented.count, hotels.count)
    }

    let image = UIGraphicsImageRenderer(size: window.bounds.size).image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let screenshot = XCTAttachment(image: image)
    screenshot.name = "反复缩放平移后真实酒店数字聚合"
    screenshot.lifetime = .keepAlways
    add(screenshot)
  }

  private func waitForMap(_ condition: () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(8)
    while Date() < deadline {
      if condition() {
        // Let MapKit remove outgoing annotation views before checking counts.
        try? await Task.sleep(for: .milliseconds(200))
        if condition() { return true }
      }
      try? await Task.sleep(for: .milliseconds(100))
    }
    return condition()
  }

  private func descendants(of view: UIView) -> [UIView] {
    [view] + view.subviews.flatMap { descendants(of: $0) }
  }

  private func visibleAnnotationViews(in map: MKMapView) -> [MKAnnotationView] {
    descendants(of: map).compactMap { $0 as? MKAnnotationView }.filter {
      !$0.isHidden && $0.alpha > 0.01
        && map.bounds.intersects($0.convert($0.bounds, to: map))
    }
  }

  private func assertOrdinaryRole(
    _ marker: HotelMarkerView, context: String,
    file: StaticString = #filePath, line: UInt = #line
  ) {
    XCTAssertEqual(marker.clusteringIdentifier, "AtourHotels", context, file: file, line: line)
    XCTAssertEqual(marker.displayPriority, .defaultLow, context, file: file, line: line)
    XCTAssertEqual(marker.collisionMode, .circle, context, file: file, line: line)
  }

  private func assertSelectedRole(
    _ marker: HotelMarkerView, context: String,
    file: StaticString = #filePath, line: UInt = #line
  ) {
    XCTAssertNil(marker.clusteringIdentifier, context, file: file, line: line)
    XCTAssertEqual(marker.displayPriority, .required, context, file: file, line: line)
    XCTAssertEqual(marker.collisionMode, .none, context, file: file, line: line)
  }
}
