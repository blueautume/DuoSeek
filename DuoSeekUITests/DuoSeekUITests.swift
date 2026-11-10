import XCTest

final class DuoSeekUITests: XCTestCase {
  private var app: XCUIApplication!
  private let hotelID = "200003"
  private let hotelName = "上海徐家汇中心文定路亚朵酒店"

  override func setUpWithError() throws {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = .portrait
    app = XCUIApplication()
    app.launchArguments += ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
    app.launch()
    XCTAssertTrue(
      waitUntil(app.textFields["placeSearch"], timeout: 15) { $0.exists && $0.isHittable })
  }

  override func tearDownWithError() throws {
    app.terminate()
    app = nil
    XCUIDevice.shared.orientation = .portrait
  }

  func testLaunchUsesCompactSearchPanelWithoutOldPromotionalChrome() {
    let map = app.descendants(matching: .any).matching(identifier: "hotelMap").firstMatch
    XCTAssertTrue(map.waitForExistence(timeout: 5))
    XCTAssertTrue(map.label.contains("2291") || map.label.contains("2,291"))
    XCTAssertTrue(app.buttons["brandFilter"].isHittable)
    XCTAssertEqual(app.buttons["brandFilter"].value as? String, "全部品牌")
    XCTAssertFalse(app.buttons["cityPicker"].exists)
    XCTAssertFalse(app.staticTexts["下一站，安心住。"].exists)
    XCTAssertFalse(app.staticTexts["发现好住处"].exists)
    attachScreenshot(named: "地图与低位搜索面板")
  }

  func testBrandMenuAcceptsMoreThanOneBrandAndCanReset() {
    selectMenuItem("亚朵 S")
    XCTAssertTrue(waitUntil(app.buttons["brandFilter"]) { ($0.value as? String) == "已选 1 个品牌" })
    selectMenuItem("轻居")
    XCTAssertTrue(waitUntil(app.buttons["brandFilter"]) { ($0.value as? String) == "已选 2 个品牌" })
    selectMenuItem("亚朵 S")
    XCTAssertTrue(waitUntil(app.buttons["brandFilter"]) { ($0.value as? String) == "已选 1 个品牌" })
    selectMenuItem("全部品牌")
    XCTAssertTrue(waitUntil(app.buttons["brandFilter"]) { ($0.value as? String) == "全部品牌" })
  }

  func testLocalHotelSearchOpensLowDetailsAndFavoritesSurviveRelaunch() {
    openFixtureHotel()
    XCTAssertTrue(app.buttons["navigateToHotel"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["closeHotelDetails"].exists)
    XCTAssertTrue(waitUntil(app.buttons["expandDetails"]) { $0.exists && $0.isHittable })
    attachScreenshot(named: "酒店默认低位详情")
    tapWhenHittable(app.buttons["expandDetails"])
    let favorite = app.buttons["detailFavorite"]
    XCTAssertTrue(waitUntil(favorite) { $0.exists && $0.isHittable })
    if !favorite.label.contains("已收藏") {
      // Repeated isolated test runs may already have saved this fixture.
      tapWhenHittable(favorite)
    }
    XCTAssertTrue(waitUntil(favorite) { $0.label.contains("已收藏") })
    attachScreenshot(named: "上拉后的酒店详情")

    app.terminate()
    app.launch()
    openFixtureHotel()
    tapWhenHittable(app.buttons["expandDetails"])
    let restored = app.buttons["detailFavorite"]
    XCTAssertTrue(waitUntil(restored) { $0.exists && $0.isHittable && $0.label.contains("已收藏") })
    restored.tap()
    XCTAssertTrue(waitUntil(restored) { !$0.label.contains("已收藏") })
    tapWhenHittable(app.buttons["closeHotelDetails"])
    XCTAssertTrue(waitUntil(app.textFields["placeSearch"]) { $0.exists && $0.isHittable })
  }

  func testSearchAndBrandFilterRemainReachableAfterRotation() {
    XCUIDevice.shared.orientation = .landscapeLeft
    assertSearchControlsAreReachable()
    tapWhenHittable(app.textFields["placeSearch"])
    app.textFields["placeSearch"].typeText(hotelName)
    let localHotel = app.buttons["hotelSearchResult_\(hotelID)"]
    XCTAssertTrue(localHotel.waitForExistence(timeout: 5))
    attachScreenshot(named: "横屏地点搜索")
    XCUIDevice.shared.orientation = .portrait
    XCTAssertTrue(waitUntil(app.textFields["placeSearch"]) { $0.exists && $0.isHittable })
    XCTAssertTrue(localHotel.waitForExistence(timeout: 5))
  }

  private func openFixtureHotel() {
    let search = app.textFields["placeSearch"]
    tapWhenHittable(search)
    // Local catalogue matches are available while typing, with no network prerequisite.
    search.typeText(hotelName)
    tapWhenHittable(app.buttons["hotelSearchResult_\(hotelID)"])
  }

  private func selectMenuItem(_ title: String) {
    let item = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    if !item.exists || !item.isHittable { tapWhenHittable(app.buttons["brandFilter"]) }
    tapWhenHittable(item)
  }

  private func assertSearchControlsAreReachable(file: StaticString = #filePath, line: UInt = #line)
  {
    for element in [app.textFields["placeSearch"], app.buttons["brandFilter"]] {
      XCTAssertTrue(
        waitUntil(element) { $0.exists && $0.isHittable },
        "Control unavailable: \(element.identifier)", file: file, line: line)
    }
  }

  private func tapWhenHittable(
    _ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line
  ) {
    XCTAssertTrue(
      waitUntil(element) { $0.exists && $0.isHittable },
      "Element unavailable: \(element.identifier)", file: file, line: line)
    element.tap()
  }

  private func waitUntil(
    _ element: XCUIElement, timeout: TimeInterval = 8, condition: @escaping (XCUIElement) -> Bool
  ) -> Bool {
    let expectation = XCTNSPredicateExpectation(
      predicate: NSPredicate { _, _ in condition(element) }, object: nil)
    return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
  }

  private func attachScreenshot(named name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}

/// Opt-in acceptance check against the real Apple Maps service. Enable
/// ATOUR_LIVE_MAP_SEARCH_TESTS=1 in the test action's environment to run it.
/// Default local checks never substitute fake schools or coordinates for results.
final class DuoSeekLivePlaceSearchUITests: XCTestCase {
  private var app: XCUIApplication!

  override func setUpWithError() throws {
    try XCTSkipUnless(
      ProcessInfo.processInfo.environment["ATOUR_LIVE_MAP_SEARCH_TESTS"] == "1",
      "Requires an explicit live Apple Maps network check")
    continueAfterFailure = false
    XCUIDevice.shared.orientation = .portrait
    app = XCUIApplication()
    app.launchArguments += ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
    app.launch()
  }

  override func tearDownWithError() throws {
    app?.terminate()
    app = nil
    XCUIDevice.shared.orientation = .portrait
  }

  func testSchoolSearchShowsPlaceThenNearbyHotelsWithDistances() {
    let school = "上海大学附属嘉善实验学校"
    let search = app.textFields["placeSearch"]
    XCTAssertTrue(search.waitForExistence(timeout: 15))
    search.tap()
    search.typeText(school + "\n")
    let schoolResult = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "placeResult_", school)
    ).firstMatch
    XCTAssertTrue(
      schoolResult.waitForExistence(timeout: 60),
      "The real Maps service must return the requested school")
    schoolResult.tap()
    XCTAssertTrue(
      app.descendants(matching: .any).matching(identifier: "placeDetails").firstMatch
        .waitForExistence(timeout: 8))
    let nearby = app.buttons["nearbyAtour"]
    if !nearby.isHittable { app.buttons["expandDetails"].tap() }
    nearby.tap()
    let list = app.scrollViews["nearbyHotelsList"]
    XCTAssertTrue(list.waitForExistence(timeout: 8))
    XCTAssertTrue(
      app.descendants(matching: .any).matching(identifier: "nearbyRadius").firstMatch.exists)
    let firstHotel = list.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH %@", "hotelRow_")
    ).firstMatch
    XCTAssertTrue(firstHotel.waitForExistence(timeout: 8))
    XCTAssertNotNil(
      firstHotel.label.range(of: "[0-9]+(?:[.,][0-9]+)?\\s*(?:公里|米)", options: .regularExpression))
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "学校附近亚朵与直线距离"
    screenshot.lifetime = .keepAlways
    add(screenshot)
    firstHotel.tap()
    XCTAssertTrue(app.buttons["closeHotelDetails"].waitForExistence(timeout: 8))
  }
}
