import XCTest

@testable import DuoSeekMac

@MainActor
final class BrandFilterSearchTests: XCTestCase {
  func testBrandAndAliasSearchKeepTheOriginalGroupForSelectionCounts() throws {
    let groups = HotelStore().brandGroups
    for query in ["嘉邸", " At House ", "A.T.HOUSE"] {
      let matches = MacBrandFilterPopover.matches(in: groups, query: query)
      XCTAssertEqual(matches.map(\.id), [.atour])
      let match = try XCTUnwrap(matches.first)
      XCTAssertEqual(match.brands, [.atHouse])
      XCTAssertEqual(match.entry.selectionSummary([.atHouse, .ji]), "已选1/7")
    }
    XCTAssertTrue(MacBrandFilterPopover.matches(in: groups, query: "不存在的品牌").isEmpty)
  }

  func testGroupSearchExposesAllItsBrandsAndClearedSearchRestoresEveryGroup() throws {
    let groups = HotelStore().brandGroups
    let hworld = try XCTUnwrap(groups.first { $0.group == .hworld })
    for query in ["华住", "华住会", "H WORLD"] {
      let matches = MacBrandFilterPopover.matches(in: groups, query: query)
      XCTAssertEqual(matches.map(\.id), [.hworld])
      XCTAssertEqual(matches.first?.brands, hworld.brands)
    }
    XCTAssertEqual(MacBrandFilterPopover.matches(in: groups, query: " ").map(\.id), groups.map(\.id))
  }
}
