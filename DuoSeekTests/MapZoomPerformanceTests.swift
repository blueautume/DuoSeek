import MapKit
import SwiftUI
import UIKit
import XCTest

@testable import DuoSeek

/// Run the same test with Release + ENABLE_TESTABILITY=YES on both revisions.
/// Display-link callback gaps include simulator scheduling and map tile work.
/// Report them for comparison without asserting device-specific frame rates.
@MainActor
final class MapZoomPerformanceTests: XCTestCase {
  func testFullCatalogZoomAndPan() async throws {
    let hotels = HotelStore().hotels
    XCTAssertEqual(hotels.count, 40_129)
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap {
      $0 as? UIWindowScene
    }.first)
    let previous = scene.windows.first(where: \.isKeyWindow)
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
      previous?.makeKey()
    }
    host.view.layoutIfNeeded()
    let map = try XCTUnwrap(findMap(in: host.view))
    let coordinator = try XCTUnwrap(map.delegate as? HotelMapView.Coordinator)
    let shanghai = CLLocationCoordinate2D(latitude: 31.20, longitude: 121.45)
    let neighbor = CLLocationCoordinate2D(latitude: 31.22, longitude: 121.48)
    let mainland = CLLocationCoordinate2D(latitude: 35.2, longitude: 104.5)
    func region(_ center: CLLocationCoordinate2D, _ span: Double) -> MKCoordinateRegion {
      .init(center: center, span: .init(latitudeDelta: span, longitudeDelta: span))
    }
    let route = [
      region(shanghai, 0.03), region(neighbor, 0.03), region(shanghai, 0.2),
      region(shanghai, 1.5), region(shanghai, 8), region(mainland, 52),
      region(shanghai, 8), region(shanghai, 1.5), region(shanghai, 0.2),
    ]
    map.setRegion(region(mainland, 52), animated: false)
    try await Task.sleep(for: .seconds(2))
    let nationalPins = map.annotations.count
    XCTAssertGreaterThan(nationalPins, 0)

    // Reconcile unchanged inputs as SwiftUI does on unrelated state updates.
    var unchangedMS: [Double] = []
    for _ in 0..<40 {
      let start = CACurrentMediaTime()
      coordinator.updateAnnotations(in: map)
      unchangedMS.append((CACurrentMediaTime() - start) * 1_000)
    }
    let probe = DisplayProbe()
    let link = CADisplayLink(target: probe, selector: #selector(DisplayProbe.tick))
    link.add(to: .main, forMode: .common)
    defer { link.invalidate() }
    var peakPins = nationalPins
    for _ in 0..<3 {
      for target in route {
        map.setRegion(target, animated: true)
        try await Task.sleep(for: .milliseconds(600))
        peakPins = max(peakPins, map.annotations.count)
      }
    }
    let gaps = probe.gapsMS.sorted()
    let slow = gaps.filter { $0 > 50 }.count
    print("MAP_ZOOM hotels=\(hotels.count) steps=\(route.count * 3) "
      + "nationalPins=\(nationalPins) peakPins=\(peakPins) "
      + "syncMedianMS=\(unchangedMS.sorted()[unchangedMS.count / 2]) "
      + "callbacks=\(gaps.count) over50MS=\(slow) "
      + "gapP95MS=\(gaps.isEmpty ? 0 : gaps[gaps.count * 95 / 100]) "
      + "gapMaxMS=\(gaps.last ?? 0)")
    XCTAssertFalse(map.annotations.isEmpty)
  }

  private func findMap(in view: UIView) -> MKMapView? {
    if let map = view as? MKMapView { return map }
    for child in view.subviews {
      if let map = findMap(in: child) { return map }
    }
    return nil
  }

  @MainActor
  private final class DisplayProbe: NSObject {
    private var last = CACurrentMediaTime()
    var gapsMS: [Double] = []

    @objc func tick() {
      let now = CACurrentMediaTime()
      gapsMS.append((now - last) * 1_000)
      last = now
    }
  }
}
