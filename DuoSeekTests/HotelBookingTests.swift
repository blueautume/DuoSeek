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

  func testAtourAppAndWebsiteUseTheSameLhasaProperty() throws {
    let target = try destination("5401012")
    XCTAssertEqual(target.webURL.absoluteString, "https://mobile.yaduo.com/atour/hotel/detail?id=5401012")
    let app = try XCTUnwrap(target.appURL)
    XCTAssertEqual(app.scheme, "atourlife")
    XCTAssertEqual(app.host, "page")
    XCTAssertEqual(app.path, "/jumpToWhere")
    let encoded = try query(app, "param")
    XCTAssertEqual(app.query(percentEncoded: true), "param=\(encoded)")
    let data = try XCTUnwrap(Data(base64Encoded: encoded))
    let page = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertEqual(page["page"] as? String, "hotelDetail")
    XCTAssertNil(page["callId"])
    let request = try XCTUnwrap(page["data"] as? [String: Any])
    XCTAssertEqual(request["chainId"] as? Int, 5_401_012)
    XCTAssertEqual(request["beginDate"] as? String, "2027-01-01")
    XCTAssertEqual(request["endDate"] as? String, "2027-01-02")
  }

  func testAtourWeChatLinkEncodesExactlyOneHotelQuery() throws {
    for id in ["5401012", "200003", "6505001"] {
      let target = try destination(id)
      let weChat = try XCTUnwrap(target.weChatURL)
      XCTAssertEqual(weChat.scheme, "weixin")
      XCTAssertEqual(weChat.host, "dl")
      XCTAssertEqual(weChat.path(percentEncoded: true), "/business/")
      XCTAssertEqual(try query(weChat, "appid"), "wx42c1491feb6d12a1")
      XCTAssertEqual(try query(weChat, "path"), "subpacks/NormalModule/HotelDetails/HotelDetails")
      XCTAssertEqual(try query(weChat, "query"), "chainId=\(id)")
      XCTAssertTrue(weChat.absoluteString.contains("query=chainId%3D\(id)"))
      XCTAssertEqual(try query(target.webURL, "id"), id)
    }
    XCTAssertNil(try destination("ji:6505001").weChatURL)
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

  func testOnlyTheSelectedAppIsTriedBeforeTheHotelWebsite() async throws {
    let choices: [(String, HotelBooking.Route)] = [
      ("200003", .app), ("5401012", .weChat), ("ji:3130093", .app),
    ]
    for (id, route) in choices {
      let booking = try destination(id)
      let app = try XCTUnwrap(route == .weChat ? booking.weChatURL : booking.appURL)
      var calls: [URL] = []
      let accepted = await booking.open(route) { calls.append($0); return true }
      XCTAssertTrue(accepted)
      XCTAssertEqual(calls, [app])

      calls.removeAll()
      let fallback = await booking.open(route) { calls.append($0); return $0.scheme == "https" }
      XCTAssertTrue(fallback)
      XCTAssertEqual(calls, [app, booking.webURL])

      calls.removeAll()
      let manual = await booking.open(.web) { calls.append($0); return true }
      XCTAssertTrue(manual)
      XCTAssertEqual(calls, [booking.webURL])

      calls.removeAll()
      let failed = await booking.open(route) { calls.append($0); return false }
      XCTAssertFalse(failed)
      XCTAssertEqual(calls, [app, booking.webURL])
    }
  }
}
