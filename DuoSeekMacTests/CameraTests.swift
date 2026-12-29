import AppKit
import MapKit
import XCTest

@testable import DuoSeekMac

@MainActor
final class CameraTests: XCTestCase {
  func testCenterCommandMovesImmediatelyWithoutWaitingForMapTiles() {
    let (map, coordinator) = makeMap()
    let beijing = CLLocationCoordinate2D(latitude: 39.9042, longitude: 116.4074)
    let school = CLLocationCoordinate2D(latitude: 30.812356, longitude: 120.914034)

    coordinator.perform(.center(beijing, span: 0.05), in: map)
    assertRegion(map.region, contains: beijing)
    XCTAssertLessThan(map.region.span.latitudeDelta, 0.2)

    // A second command must take effect synchronously even without a window,
    // rendered tiles, or an animation completion callback.
    coordinator.perform(.center(school, span: 0.04), in: map)
    assertRegion(map.region, contains: school)
    XCTAssertFalse(map.visibleMapRect.contains(MKMapPoint(beijing)))
    XCTAssertLessThan(map.region.span.latitudeDelta, 0.2)
    XCTAssertLessThan(map.region.span.longitudeDelta, 0.2)
  }

  func testZoomCommandsChangeScaleAndPreserveTheSelectedArea() {
    let (map, coordinator) = makeMap()
    let hotel = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
    coordinator.perform(.center(hotel, span: 0.08), in: map)
    let initial = map.visibleMapRect

    coordinator.perform(.zoomIn, in: map)
    let closer = map.visibleMapRect
    XCTAssertGreaterThan(closer.width, 0)
    XCTAssertGreaterThan(closer.height, 0)
    XCTAssertLessThan(closer.width, initial.width * 0.7)
    XCTAssertLessThan(closer.height, initial.height * 0.7)
    assertRegion(map.region, contains: hotel)

    coordinator.perform(.zoomOut, in: map)
    let restored = map.visibleMapRect
    XCTAssertGreaterThan(restored.width, closer.width * 1.5)
    XCTAssertGreaterThan(restored.height, closer.height * 1.5)
    XCTAssertEqual(restored.width, initial.width, accuracy: initial.width * 0.05)
    XCTAssertEqual(restored.height, initial.height, accuracy: initial.height * 0.05)
    assertRegion(map.region, contains: hotel)
  }

  func testVisibleZoomAccumulatesAndOverviewCanBeInterrupted() async throws {
    let (map, coordinator) = makeMap()
    let window = NSWindow(contentRect: map.frame, styleMask: [.titled, .closable],
                          backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.ignoresMouseEvents = true
    window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    window.contentView = map
    map.setRegion(.init(center: .init(latitude: 31.2, longitude: 121.4),
                        span: .init(latitudeDelta: 0.1, longitudeDelta: 0.1)), animated: false)
    coordinator.attach(to: map)
    window.orderFront(nil)
    defer {
      coordinator.detach()
      window.close()
    }
    let initial = map.visibleMapRect.width
    coordinator.perform(.zoomIn, in: map)
    coordinator.perform(.zoomIn, in: map)
    try await Task.sleep(for: .seconds(0.9))
    XCTAssertEqual(map.visibleMapRect.width, initial / 4, accuracy: initial * 0.02)

    let hotels = HotelStore().hotels
    coordinator.perform(.fit(hotels), in: map)
    if window.occlusionState.contains(.visible), !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      let before = map.visibleMapRect.width
      for _ in 0..<50 {
        try await Task.sleep(for: .milliseconds(10))
        if map.visibleMapRect.width > before * 1.01 { break }
      }
      let intermediate = map.visibleMapRect
      XCTAssertGreaterThan(intermediate.width, before * 1.01)
      XCTAssertFalse(hotels.allSatisfy { intermediate.contains(MKMapPoint($0.coordinate)) })
      // Changing the filter supersedes an in-progress national framing command.
      coordinator.parent = MacHotelMapView(
        hotels: Array(hotels.prefix(1)), selectedHotelID: nil, selectedPlace: nil, command: nil,
        onSelect: { _ in }, onSelectPlace: {}, onRegionChange: { _ in })
      try await Task.sleep(for: .milliseconds(200))
      XCTAssertEqual(map.visibleMapRect.width, intermediate.width, accuracy: intermediate.width * 0.001)
    }
  }

  private func makeMap() -> (MKMapView, MacHotelMapView.Coordinator) {
    let map = MKMapView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
    let parent = MacHotelMapView(
      hotels: [], selectedHotelID: nil, selectedPlace: nil, command: nil,
      onSelect: { _ in }, onSelectPlace: {}, onRegionChange: { _ in })
    return (map, parent.makeCoordinator())
  }

  private func assertRegion(
    _ region: MKCoordinateRegion, contains coordinate: CLLocationCoordinate2D,
    file: StaticString = #filePath, line: UInt = #line
  ) {
    XCTAssertTrue(CLLocationCoordinate2DIsValid(region.center), file: file, line: line)
    XCTAssertGreaterThan(region.span.latitudeDelta, 0, file: file, line: line)
    XCTAssertGreaterThan(region.span.longitudeDelta, 0, file: file, line: line)
    XCTAssertLessThanOrEqual(
      abs(region.center.latitude - coordinate.latitude), region.span.latitudeDelta / 2,
      file: file, line: line)
    XCTAssertLessThanOrEqual(
      abs(region.center.longitude - coordinate.longitude), region.span.longitudeDelta / 2,
      file: file, line: line)
  }
}
