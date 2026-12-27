import Foundation
import XCTest

@testable import DuoSeek

@MainActor
final class HotelBookingTests: XCTestCase {
  private func destination(_ id: String) throws -> HotelBooking {
    let hotel = try XCTUnwrap(HotelStore().hotels.first { $0.id == id })
    // Just after midnight on New Year's Day in Shanghai.
    let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-31T16:01:00Z"))
    return HotelBooking(hotel: hotel, now: now)
  }

  private func query(_ url: URL, _ key: String) throws -> String {
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
    return try XCTUnwrap(items?.first { $0.name == key }?.value)
  }

  func testAtourDeepLinkAndWebsiteUseTheSameLhasaProperty() throws {
    let target = try destination("5401012")
    XCTAssertEqual(target.webURL.absoluteString, "https://mobile.yaduo.com/atour/hotel/detail?id=5401012")
    let app = try XCTUnwrap(target.appURL)
    XCTAssertEqual(app.scheme, "atourlife")
    XCTAssertEqual(app.host, "hoteldetails")
    let data = try XCTUnwrap(Data(base64Encoded: query(app, "param")))
    let request = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertEqual(request["chainId"] as? Int, 5_401_012)
    XCTAssertEqual(request["checkInDate"] as? String, "2027-01-01")
    XCTAssertEqual(request["checkOutDate"] as? String, "2027-01-02")
  }

  func testJiPreservesLeadingZeroAndLocalDatesOnBothRoutes() throws {
    let target = try destination("ji:0100206")
    let app = try XCTUnwrap(target.appURL)
    XCTAssertEqual(app.scheme, "hanting")
    XCTAssertEqual(app.host?.lowercased(), "hotel")
    XCTAssertEqual(app.path, "/Detail")
    XCTAssertEqual(try query(app, "hotelid"), "0100206")
    XCTAssertEqual(try query(app, "checkindate"), "2027/01/01")
    XCTAssertEqual(try query(app, "checkoutdate"), "2027/01/02")
    XCTAssertEqual(try query(target.webURL, "hotelId"), "0100206")
    XCTAssertEqual(try query(target.webURL, "checkInDate"), "2027-01-01")
    XCTAssertEqual(try query(target.webURL, "checkOutDate"), "2027-01-02")
  }

  func testOpenUsesAppFirstAndOnlyFallsBackWhenNeeded() async throws {
    for id in ["200003", "ji:3130093"] {
      let booking = try destination(id)
      let app = try XCTUnwrap(booking.appURL)
      var calls: [URL] = []
      let accepted = await booking.open { calls.append($0); return true }
      XCTAssertTrue(accepted)
      XCTAssertEqual(calls, [app])

      calls.removeAll()
      let fallback = await booking.open { calls.append($0); return $0.scheme == "https" }
      XCTAssertTrue(fallback)
      XCTAssertEqual(calls, [app, booking.webURL])

      calls.removeAll()
      let manual = await booking.open(webOnly: true) { calls.append($0); return true }
      XCTAssertTrue(manual)
      XCTAssertEqual(calls, [booking.webURL])

      calls.removeAll()
      let failed = await booking.open { calls.append($0); return false }
      XCTAssertFalse(failed)
      XCTAssertEqual(calls, [app, booking.webURL])
    }
  }
}
