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
    XCTAssertTrue(waitUntil(map) { Self.hotelCount(on: $0) == 40_129 })
    XCTAssertTrue(app.buttons["brandFilter"].isHittable)
    XCTAssertEqual(app.buttons["brandFilter"].value as? String, "全部品牌")
    XCTAssertFalse(app.buttons["cityPicker"].exists)
    XCTAssertFalse(app.staticTexts["下一站，安心住。"].exists)
    XCTAssertFalse(app.staticTexts["发现好住处"].exists)
    attachScreenshot(named: "地图与低位搜索面板")
  }

  func testSearchHeaderKeepsControlsAligned() {
    tapWhenHittable(app.textFields["placeSearch"])
    let dismiss = app.buttons["dismissSearchKeyboard"]
    waitForStableFrame(dismiss)
    assertAlignedButtons(["brandFilter", "dismissSearchKeyboard"])
    tapWhenHittable(dismiss)

    let collapse = app.buttons["collapseSearch"]
    waitForStableFrame(collapse)
    assertAlignedButtons(["brandFilter", "collapseSearch"])
    attachScreenshot(named: "展开搜索按钮对齐")
    tapWhenHittable(collapse)
    XCTAssertTrue(waitUntil(app.scrollViews["placeSearchResults"]) { !$0.exists })
    assertSearchControlsAreReachable()
  }

  func testDraggingSearchDownRestoresCompactMap() {
    let panel = element("mapPanelContent")
    waitForStableFrame(panel)
    let compactTop = panel.frame.minY
    let location = app.buttons["我的位置"]
    let initialPosition = location.frame
    tapWhenHittable(app.textFields["placeSearch"])
    tapWhenHittable(app.buttons["dismissSearchKeyboard"])
    waitForStableFrame(app.buttons["collapseSearch"])
    XCTAssertLessThan(panel.frame.minY, compactTop - 40)
    XCTAssertFalse(location.exists && location.isHittable)

    // Drag the grabber, keeping clear of the text field.
    let grabber = panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
      .withOffset(CGVector(dx: 0, dy: 10))
    grabber.press(forDuration: 0.1, thenDragTo: app.coordinate(
      withNormalizedOffset: CGVector(dx: 0.5, dy: 0.96)))
    XCTAssertTrue(waitUntil(panel) { abs($0.frame.minY - compactTop) < 2 })
    assertSearchControlsAreReachable()
    XCTAssertTrue(location.isHittable)
    XCTAssertEqual(location.frame.midY, initialPosition.midY, accuracy: 1)
    attachScreenshot(named: "搜索下拉后地图署名与定位按钮")
  }

  func testBrandMenuAcceptsMoreThanOneBrandAndCanReset() {
    let map = element("hotelMap")
    XCTAssertTrue(waitUntil(map) { Self.hotelCount(on: $0) > 0 })
    let total = Self.hotelCount(on: map)
    openBrandFilter()
    tapWhenHittable(app.buttons["brandGroup_atour"])
    let atourS = app.buttons["brandOption_atourS"]
    tapWhenHittable(atourS)
    XCTAssertTrue(waitUntil(atourS) { $0.isSelected })
    attachScreenshot(named: "集团展开与品牌多选")

    let search = app.textFields["brandSearch"]
    tapWhenHittable(search)
    search.typeText("全季\n")
    let ji = app.buttons["brandOption_ji"]
    tapWhenHittable(ji)
    XCTAssertTrue(waitUntil(ji) { $0.isSelected })
    XCTAssertTrue(app.buttons["resetBrandFilter"].isHittable)
    XCTAssertFalse(element("brandSelectionSummary").exists)
    applyBrandFilter(expecting: "已选 2 项")
    XCTAssertTrue(
      waitUntil(map) {
        let count = Self.hotelCount(on: $0)
        return count > 0 && count < total
      })

    openBrandFilter()
    tapWhenHittable(app.buttons["brandGroup_atour"])
    XCTAssertTrue(waitUntil(atourS) { $0.isSelected })
    tapWhenHittable(atourS)
    applyBrandFilter(expecting: "已选 1 项")

    openBrandFilter()
    tapWhenHittable(app.buttons["resetBrandFilter"])
    applyBrandFilter(expecting: "全部品牌")
    XCTAssertTrue(waitUntil(map) { Self.hotelCount(on: $0) == total })
  }

  func testFitFilteredHotelsPreservesAtourBrandSelection() {
    let map = element("hotelMap")
    XCTAssertTrue(waitUntil(map) { Self.hotelCount(on: $0) > 0 })
    let total = Self.hotelCount(on: map)
    let fit = app.buttons["fitFilteredHotels"]
    let zoom = app.buttons["放大地图"]
    XCTAssertTrue(waitUntil(fit) { $0.exists && $0.isHittable })
    XCTAssertEqual(fit.label, "显示全部筛选酒店")
    XCTAssertGreaterThan(fit.frame.midX, app.frame.midX)
    XCTAssertEqual(fit.frame.midX, zoom.frame.midX, accuracy: 2)
    XCTAssertLessThanOrEqual(fit.frame.maxY, zoom.frame.minY + 1)

    openBrandFilter()
    let group = app.buttons["brandGroup_atour"]
    tapWhenHittable(group)
    tapWhenHittable(app.buttons["brandOption_atour"])
    tapWhenHittable(app.buttons["brandOption_atourS"])
    XCTAssertTrue(waitUntil(group) { $0.value as? String == "已选2/7" })
    attachScreenshot(named: "亚朵集团已选两个品牌")
    applyBrandFilter(expecting: "已选 2 项")
    XCTAssertTrue(waitUntil(map) { (1..<total).contains(Self.hotelCount(on: $0)) })
    let filteredCount = Self.hotelCount(on: map)
    tapWhenHittable(zoom)
    tapWhenHittable(fit)
    attachScreenshot(named: "全局显示筛选后的亚朵酒店")
    XCTAssertEqual(app.buttons["brandFilter"].value as? String, "已选 2 项")
    XCTAssertEqual(Self.hotelCount(on: map), filteredCount)
  }

  func testBTHGroupCollapseRestoresFollowingGroupsWithoutMovingHeader() {
    openBrandFilter()
    let list = app.scrollViews["brandFilterList"]
    let search = app.textFields["brandSearch"]
    let previous = app.buttons["brandGroup_jinjiang"]
    let group = app.buttons["brandGroup_bth"]
    let following = app.buttons["brandGroup_dossen"]
    let firstBrand = app.buttons["brandOption_bth:如家·neo"]
    assertFullyVisible(following, inside: list)
    waitForStableFrame(following)
    let searchTop = search.frame.minY
    let previousTop = previous.frame.minY
    let groupTop = group.frame.minY
    let followingTop = following.frame.minY
    XCTAssertEqual(group.label, "首旅如家")
    XCTAssertEqual(group.value as? String ?? "", "")
    XCTAssertFalse(app.buttons["resetBrandFilter"].exists)
    XCTAssertFalse(element("hideApproximate").exists)
    XCTAssertFalse(element("brandSelectionSummary").exists)
    let counts = list.staticTexts.matching(
      NSPredicate(format: "label MATCHES %@", #".*\d\s*(?:家|个品牌|项).*"#))
    XCTAssertEqual(counts.count, 0)
    attachScreenshot(named: "精简筛选页")

    // Check the next group's actual position. A hidden row can still reserve its full height.
    for cycle in 0..<2 {
      tapWhenHittable(group)
      assertFullyVisible(firstBrand, inside: list)
      waitForStableFrame(firstBrand)
      XCTAssertEqual(search.frame.minY, searchTop, accuracy: 1)
      XCTAssertEqual(group.frame.minY, groupTop, accuracy: 1)
      XCTAssertEqual(firstBrand.label, "如家·neo")
      XCTAssertFalse((firstBrand.value as? String ?? "").contains(where: \.isNumber))
      XCTAssertEqual(counts.count, 0)
      XCTAssertFalse(following.exists && following.isHittable)
      if cycle == 0 { attachScreenshot(named: "首旅如家展开") }

      tapWhenHittable(group)
      XCTAssertTrue(waitUntil(firstBrand) { !$0.exists || !$0.isHittable })
      assertFullyVisible(following, inside: list)
      waitForStableFrame(following)
      XCTAssertEqual(search.frame.minY, searchTop, accuracy: 1)
      XCTAssertEqual(previous.frame.minY, previousTop, accuracy: 1)
      XCTAssertEqual(group.frame.minY, groupTop, accuracy: 1)
      XCTAssertEqual(following.frame.minY, followingTop, accuracy: 1)
    }
    attachScreenshot(named: "首旅如家收起后集团恢复原位")
    applyBrandFilter(expecting: "全部品牌")
  }

  func testAtHouseBrandAliasesAndSelectionSurviveGroupCollapse() {
    openBrandFilter()
    let search = app.textFields["brandSearch"]
    let option = app.buttons["brandOption_other"]
    let group = app.buttons["brandGroup_atour"]
    for term in ["嘉邸", "Athouse", "A.T.HOUSE"] {
      tapWhenHittable(search)
      search.typeText(term + "\n")
      XCTAssertTrue(waitUntil(option) { $0.exists && $0.isHittable && $0.label == "A.T.HOUSE" })
      if term == "嘉邸" { tapWhenHittable(option) }
      XCTAssertTrue(waitUntil(option) { $0.isSelected })
      tapWhenHittable(app.buttons["clearBrandSearch"])
      XCTAssertTrue(waitUntil(group) { $0.exists && $0.isHittable })
    }

    // Use the first row to observe the disclosure even on screens where A.T.HOUSE is offscreen.
    let firstBrand = app.buttons["brandOption_atour"]
    tapWhenHittable(group)
    XCTAssertTrue(waitUntil(firstBrand) { $0.exists && $0.isHittable })
    tapWhenHittable(group)
    XCTAssertTrue(waitUntil(firstBrand) { !$0.exists || !$0.isHittable })
    XCTAssertTrue(waitUntil(group) { $0.value as? String == "已选1/7" })
    tapWhenHittable(group)
    XCTAssertTrue(waitUntil(firstBrand) { $0.exists && $0.isHittable })
    scrollTo(option, in: app.scrollViews["brandFilterList"])
    XCTAssertTrue(waitUntil(option) { $0.exists && $0.isHittable && $0.isSelected })
    applyBrandFilter(expecting: "已选 1 项")

    let hotel = searchHotel(id: "3100075", name: "嘉邸")
    XCTAssertTrue(hotel.waitForExistence(timeout: 8))
  }

  func testWholeGroupPreservesNearbyRadiusOnResetAndCancel() {
    openSearchShortcut("mapAreaAtour")
    let radius = element("nearbyRadius").buttons["20公里"]
    tapWhenHittable(radius)
    XCTAssertTrue(waitUntil(radius) { $0.isSelected })
    openBrandFilter()
    let search = app.textFields["brandSearch"]
    tapWhenHittable(search)
    search.typeText("亚朵集团\n")
    let allAtour = app.buttons["selectBrandGroup_atour"]
    tapWhenHittable(allAtour)
    XCTAssertTrue(waitUntil(allAtour) { $0.label == "清空亚朵集团" })
    tapWhenHittable(app.buttons["clearBrandSearch"])
    let group = app.buttons["brandGroup_atour"]
    let reset = app.buttons["resetBrandFilter"]
    XCTAssertTrue(waitUntil(group) { $0.exists && $0.value as? String == "已选7/7" })
    XCTAssertTrue(waitUntil(reset) { $0.exists && $0.isHittable })
    XCTAssertGreaterThanOrEqual(reset.frame.minX, search.frame.maxX - 1)
    XCTAssertFalse(element("brandSelectionSummary").exists)
    attachScreenshot(named: "已选亚朵集团与重置入口")
    tapWhenHittable(group)
    let firstBrand = app.buttons["brandOption_atour"]
    XCTAssertTrue(waitUntil(firstBrand) { $0.isHittable && $0.isSelected })
    XCTAssertTrue(waitUntil(app.buttons["brandOption_atourS"]) { $0.isSelected })
    tapWhenHittable(group)
    XCTAssertTrue(waitUntil(firstBrand) { !$0.exists || !$0.isHittable })
    applyBrandFilter(expecting: "已选 7 项")
    XCTAssertTrue(radius.isSelected)

    openBrandFilter()
    XCTAssertTrue(waitUntil(allAtour) { $0.label == "清空亚朵集团" })
    tapWhenHittable(reset)
    XCTAssertTrue(waitUntil(reset) { !$0.exists || !$0.isHittable })
    XCTAssertEqual(group.value as? String ?? "", "")
    XCTAssertEqual(allAtour.label, "全选亚朵集团")
    tapWhenHittable(app.buttons["cancelBrandFilter"])
    XCTAssertTrue(
      waitUntil(app.buttons["brandFilter"]) {
        $0.isHittable && $0.value as? String == "已选 7 项"
      })
    XCTAssertTrue(radius.isSelected)

    openBrandFilter()
    XCTAssertTrue(waitUntil(group) { $0.value as? String == "已选7/7" })
    tapWhenHittable(allAtour)
    XCTAssertTrue(waitUntil(allAtour) { $0.label == "全选亚朵集团" })
    tapWhenHittable(allAtour)
    tapWhenHittable(reset)
    applyBrandFilter(expecting: "全部品牌")
    XCTAssertTrue(radius.isSelected)
    tapWhenHittable(app.buttons["closeNearbyHotels"])
    assertSearchControlsAreReachable()
  }

  func testLocalHotelSearchRefreshesWhenBrandSelectionChanges() {
    let name = "如家精选 上海虹桥路地铁站店"
    let result = searchHotel(id: "bth:J21024", name: name)
    XCTAssertTrue(result.waitForExistence(timeout: 8))
    openBrandFilter()
    let search = app.textFields["brandSearch"]
    tapWhenHittable(search)
    search.typeText("全季\n")
    tapWhenHittable(app.buttons["brandOption_ji"])
    applyBrandFilter(expecting: "已选 1 项")
    XCTAssertEqual(app.textFields["placeSearch"].value as? String, name)
    XCTAssertTrue(waitUntil(result) { !$0.exists })
    openBrandFilter()
    tapWhenHittable(app.buttons["resetBrandFilter"])
    applyBrandFilter(expecting: "全部品牌")
    XCTAssertTrue(result.waitForExistence(timeout: 8))
  }

  func testSharedHotelAppearsOnlyOnceWhenBothGroupsAreSelected() {
    openBrandFilter()
    let search = app.textFields["brandSearch"]
    tapWhenHittable(search)
    search.typeText("铂尔曼\n")
    tapWhenHittable(app.buttons["brandOption_hworld:铂尔曼"])
    applyBrandFilter(expecting: "已选 1 项")
    let result = searchHotel(id: "accor:7564", name: "上海中星雅高铂尔曼酒店")
    XCTAssertTrue(result.waitForExistence(timeout: 8))

    openBrandFilter()
    tapWhenHittable(search)
    search.typeText("铂尔曼\n")
    tapWhenHittable(app.buttons["brandOption_accor:铂尔曼"])
    applyBrandFilter(expecting: "已选 2 项")
    let matches = app.buttons.matching(identifier: "hotelSearchResult_accor:7564")
    XCTAssertTrue(matches.firstMatch.waitForExistence(timeout: 8))
    XCTAssertEqual(matches.count, 1)
  }

  func testBrandFilterSupportsLargestTextAndRecoversFromEmptySearch() {
    app.terminate()
    app.launchArguments += [
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    app.launch()
    assertSearchControlsAreReachable()
    openBrandFilter()
    let search = app.textFields["brandSearch"]
    tapWhenHittable(search)
    search.typeText("没有这个品牌\n")
    XCTAssertTrue(element("noMatchingBrands").waitForExistence(timeout: 8))
    tapWhenHittable(app.buttons["clearBrandSearch"])
    tapWhenHittable(search)
    search.typeText("亚朵S\n")
    let option = app.buttons["brandOption_atourS"]
    XCTAssertTrue(option.waitForExistence(timeout: 8))
    scrollTo(option, in: app.scrollViews["brandFilterList"])
    tapWhenHittable(option)
    XCTAssertTrue(waitUntil(option) { $0.isSelected })
    attachScreenshot(named: "辅助功能大字品牌搜索")
    applyBrandFilter(expecting: "已选 1 项")
  }

  func testJiLocalSearchOpensHotelWithHuazhuBookingLink() {
    openHotel(id: "ji:3130093", name: "全季湖州南浔酒店")
    assertCompleteHotelDetails(bookingLabel: "前往华住会查询与预订")
    assertFullyVisible(element("hotelPhone"), inside: element("mapPanelContent"))
    XCTAssertTrue(element("hotelPhone").label.contains("0572-3015688"))
    attachScreenshot(named: "全季酒店详情及华住会预订入口")
    tapWhenHittable(element("bookHotel"))
    let mini = app.buttons["openHotelWeChat_0"]
    XCTAssertTrue(waitUntil(mini) { $0.exists && $0.isHittable && $0.label.contains("华住会") })
    XCTAssertTrue(app.buttons["openHworldApp"].isHittable)
    XCTAssertTrue(app.buttons["打开门店网页"].isHittable)
    attachScreenshot(named: "华住会三种预订方式")
  }

  func testLhasaHotelShowsFullInformationImmediatelyWithoutFavoriteOrExpandActions() {
    openHotel(id: "5401012", name: "拉萨布达拉宫宗角禄康公园亚朵酒店")
    assertCompleteHotelDetails(bookingLabel: "前往亚朵官方查询与预订")
    assertFullyVisible(
      app.staticTexts["西藏自治区拉萨市城关区公德林街道巴尔库南路4号"], inside: element("mapPanelContent"))
    XCTAssertFalse(element("hotelPhone").exists)
    attachScreenshot(named: "拉萨门店首次打开即显示完整详情")
    tapWhenHittable(app.buttons["closeHotelDetails"])
    assertSearchControlsAreReachable()
  }

  func testClosingHotelRestoresCompactSearchThenNearbyList() {
    let id = "4114002"
    let name = "商丘夏邑长寿阁汉唐文化街亚朵酒店"
    let panel = element("mapPanelContent")
    waitForStableFrame(panel)
    let compactHeight = panel.frame.height
    let close = app.buttons["closeHotelDetails"]

    openHotel(id: id, name: name)
    waitForStableFrame(panel)
    XCTAssertGreaterThan(panel.frame.height, compactHeight)
    assertFullyVisible(close, inside: panel)
    tapWhenHittable(close)
    XCTAssertTrue(waitUntil(close) { !$0.exists })
    assertSearchControlsAreReachable()
    waitForStableFrame(panel)
    XCTAssertEqual(panel.frame.height, compactHeight, accuracy: 1)
    XCTAssertFalse(app.scrollViews["placeSearchResults"].exists)
    XCTAssertFalse(app.keyboards.firstMatch.exists)
    XCTAssertEqual(app.textFields["placeSearch"].value as? String, name)

    // The map is now centered on this hotel, so the nearby list needs no location permission.
    openSearchShortcut("mapAreaAtour")
    let radius = element("nearbyRadius").buttons["20公里"]
    tapWhenHittable(radius)
    XCTAssertTrue(waitUntil(radius) { $0.isSelected })
    let row = app.scrollViews["nearbyHotelsList"].buttons["hotelRow_\(id)"]
    assertFullyVisible(row, inside: panel)
    waitForStableFrame(panel)
    let nearbyHeight = panel.frame.height
    tapWhenHittable(row)
    XCTAssertTrue(waitUntil(element("hotelPanelTitle")) { $0.exists && $0.label == name })
    tapWhenHittable(close)
    XCTAssertTrue(waitUntil(close) { !$0.exists })
    assertFullyVisible(row, inside: panel)
    waitForStableFrame(panel)
    XCTAssertEqual(panel.frame.height, nearbyHeight, accuracy: 1)
    XCTAssertTrue(radius.isSelected)
    tapWhenHittable(app.buttons["closeNearbyHotels"])
    assertSearchControlsAreReachable()
  }

  func testJinjiangAndHiltonOfferBothOfficialChannelsAtSharedHotel() {
    openHotel(id: "hilton:SHATZHX", name: "上海九亭虹桥国展希尔顿欢朋酒店")
    tapWhenHittable(element("bookHotel"))
    let hilton = app.buttons["openHotelWeChat_0"]
    let jinjiang = app.buttons["openHotelWeChat_1"]
    XCTAssertTrue(waitUntil(hilton) { $0.exists && $0.isHittable })
    XCTAssertTrue(hilton.label.contains("希尔顿官方预订"))
    XCTAssertTrue(jinjiang.label.contains("锦江荟"))
    XCTAssertTrue(app.buttons["打开希尔顿门店网页"].exists)
    XCTAssertTrue(app.buttons["打开锦江酒店门店网页"].exists)
    attachScreenshot(named: "希尔顿与锦江两种微信预订入口")
  }

  func testIHGOffersMapSearchAndManualMiniProgramLookup() {
    openHotel(id: "ihg:SHGPJ", name: "上海金桥中心智选假日酒店")
    XCTAssertTrue(element("approximateHotelLocation").exists)
    XCTAssertEqual(element("navigateToHotel").label, "地图查找")
    tapWhenHittable(element("bookHotel"))
    let copy = app.buttons["copyHotelName_0"]
    XCTAssertTrue(waitUntil(copy) { $0.isHittable && $0.label.contains("洲际优悦会") })
    XCTAssertTrue(app.buttons["打开门店网页"].exists)
    XCTAssertFalse(app.buttons["openHotelWeChat_0"].exists)
    tapWhenHittable(copy)
    XCTAssertTrue(waitUntil(copy) { $0.label.contains("已复制店名") })
    attachScreenshot(named: "智选假日微信搜索及官网入口")
  }

  func testAtourBookingOffersThreeRoutesAndCancelKeepsSelectedHotel() {
    let name = "嘉兴南湖世贸中心亚朵酒店"
    openHotel(id: "330403", name: name)
    tapWhenHittable(element("bookHotel"))
    let miniProgram = app.buttons["微信小程序"]
    XCTAssertTrue(waitUntil(miniProgram) { $0.exists && $0.isHittable })
    let atour = app.buttons["openAtourApp"]
    XCTAssertTrue(atour.isHittable)
    XCTAssertTrue(atour.label.contains("复制店名"))
    XCTAssertTrue(app.buttons["打开门店网页"].isHittable)
    attachScreenshot(named: "亚朵门店预订方式")
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.15)).tap()
    XCTAssertTrue(waitUntil(miniProgram) { !$0.exists })
    XCTAssertEqual(element("hotelPanelTitle").label, name)
    XCTAssertTrue(element("bookHotel").isHittable)
  }

  func testAtourBookingOptionsRemainReachableAtLargestTextSize() {
    app.terminate()
    app.launchArguments += [
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    app.launch()
    assertSearchControlsAreReachable()
    openHotel(id: "330403", name: "嘉兴南湖世贸中心亚朵酒店")
    let book = element("bookHotel")
    scrollTo(book, in: app.scrollViews["hotelDetails"])
    tapWhenHittable(book)
    let options = app.scrollViews["bookingOptions"]
    XCTAssertTrue(options.waitForExistence(timeout: 8))
    for id in ["openAtourApp", "微信小程序", "打开门店网页"] {
      let button = app.buttons[id]
      scrollTo(button, in: options)
      XCTAssertTrue(button.isHittable)
    }
    attachScreenshot(named: "大字预订方式")
    tapWhenHittable(app.buttons["closeBookingOptions"])
    XCTAssertTrue(waitUntil(options) { !$0.exists })
    XCTAssertTrue(book.isHittable)
  }

  func testOverviewFromHotelDetail() {
    openHotel(id: hotelID, name: hotelName)
    let fit = app.buttons["fitFilteredHotels"]
    let close = app.buttons["closeHotelDetails"]
    waitForStableFrame(element("mapPanelContent"))
    XCTAssertTrue(close.isHittable)
    attachScreenshot(named: "上海酒店详情与街区地图")

    tapWhenHittable(fit)
    // The map frame stays fixed while the camera moves. Allow the recording to capture the zoom.
    let overviewTime = Date().addingTimeInterval(2.5)
    XCTAssertTrue(waitUntil(fit) { Date() >= overviewTime && $0.exists && $0.isHittable })
    XCTAssertEqual(element("hotelPanelTitle").label, hotelName)
    XCTAssertTrue(close.isHittable)
    XCTAssertTrue(app.buttons["放大地图"].isHittable)
    attachScreenshot(named: "全局缩放后保留上海酒店详情")
  }

  func testRepeatedZoomControlsRemainUsableAfterHotelSelection() {
    openFixtureHotel()
    tapWhenHittable(app.buttons["closeHotelDetails"])
    let zoomOut = app.buttons["缩小地图"]
    let zoomIn = app.buttons["放大地图"]
    for _ in 0..<9 { tapWhenHittable(zoomOut) }
    for _ in 0..<3 { tapWhenHittable(zoomIn) }
    for _ in 0..<3 { tapWhenHittable(zoomOut) }
    XCTAssertTrue(zoomIn.isHittable)
    XCTAssertTrue(zoomOut.isHittable)
    XCTAssertTrue(app.textFields["placeSearch"].isHittable)
    attachScreenshot(named: "选择酒店并反复缩放后的数量聚合")
  }

  func testSearchResultFavoriteSurvivesRelaunchAndCanBeRemovedFromSavedList() {
    let added = saveFixtureFromSearch()
    app.terminate()
    app.launch()
    openSearchShortcut("savedHotels")
    let list = app.scrollViews["savedHotelsList"]
    let row = list.buttons["hotelRow_\(hotelID)"]
    scrollTo(row, in: list)
    XCTAssertTrue(waitUntil(row) { $0.exists && $0.isHittable })
    if added { removeSavedFixture(row) }
    tapWhenHittable(app.buttons["closeSavedHotels"])
    assertSearchControlsAreReachable()
  }

  func testSearchAndBrandFilterRemainReachableAfterRotation() {
    XCUIDevice.shared.orientation = .landscapeLeft
    assertSearchControlsAreReachable()
    let panel = element("mapPanelContent")
    assertFullHeight(panel)
    assertFullyVisible(app.textFields["placeSearch"], inside: panel)
    assertFullyVisible(app.buttons["brandFilter"], inside: panel)
    tapWhenHittable(app.textFields["placeSearch"])
    app.textFields["placeSearch"].typeText(hotelName)
    let localHotel = app.buttons["hotelSearchResult_\(hotelID)"]
    XCTAssertTrue(localHotel.waitForExistence(timeout: 5))
    attachScreenshot(named: "横屏地点搜索")
    XCUIDevice.shared.orientation = .portrait
    XCTAssertTrue(waitUntil(app.textFields["placeSearch"]) { $0.exists && $0.isHittable })
    XCTAssertTrue(localHotel.waitForExistence(timeout: 5))
  }

  func testNearbyPanelKeepsHeaderAndRadiusVisibleAtLowestDetent() {
    tapWhenHittable(app.textFields["placeSearch"])
    // This entry uses the current map centre and bundled catalogue, without a place search.
    tapWhenHittable(app.buttons["mapAreaAtour"])
    let panel = element("mapPanelContent")
    let header = element("nearbyPanelHeader")
    XCTAssertTrue(waitUntil(header) { $0.exists && $0.frame.height > 0 })
    waitForStableFrame(panel)
    let expandedTop = panel.frame.minY
    let location = app.buttons["我的位置"]
    let gap = expandedTop - location.frame.maxY
    XCTAssertTrue(location.isHittable)
    XCTAssertGreaterThan(gap, 0)

    dragSheetToLowestDetent(from: header)
    XCTAssertTrue(
      waitUntil(panel) { $0.exists && $0.frame.minY > expandedTop + 12 },
      "The gesture must actually lower the nearby panel")
    XCTAssertTrue(location.isHittable)
    XCTAssertEqual(panel.frame.minY - location.frame.maxY, gap, accuracy: 2)

    for control in [
      header, element("nearbyPanelTitle"), app.buttons["backToPlaceDetails"],
      app.buttons["brandFilter"], app.buttons["closeNearbyHotels"], element("nearbyRadius"),
    ] {
      assertFullyVisible(control, inside: panel)
    }
    assertAlignedButtons(["backToPlaceDetails", "brandFilter", "closeNearbyHotels"])
    let widestRadius = element("nearbyRadius").buttons["20公里"]
    tapWhenHittable(widestRadius)
    XCTAssertTrue(waitUntil(widestRadius) { $0.isSelected })
    attachScreenshot(named: "附近列表下拉后完整标题与范围筛选")

    tapWhenHittable(app.buttons["closeNearbyHotels"])
    assertSearchControlsAreReachable()
    XCTAssertFalse(app.scrollViews["placeSearchResults"].exists)
  }

  func testHotelDetailsKeepNavigationAndCloseVisibleAfterCollapsing() {
    openFixtureHotel()
    let panel = element("mapPanelContent")
    waitForStableFrame(panel)
    let lowHeight = panel.frame.height
    let header = element("hotelPanelHeader")
    let start = header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
    start.press(forDuration: 0.1, thenDragTo: top)
    XCTAssertTrue(waitUntil(panel) { $0.frame.height > lowHeight + 40 })
    waitForStableFrame(panel)
    let expandedTop = panel.frame.minY

    dragSheetToLowestDetent(from: header)
    XCTAssertTrue(
      waitUntil(panel) { $0.exists && $0.frame.minY > expandedTop + 12 },
      "The gesture must actually lower the hotel details")
    assertFullyVisible(app.buttons["navigateToHotel"], inside: panel)
    assertFullyVisible(element("bookHotel"), inside: panel)
    assertFullyVisible(app.buttons["closeHotelDetails"], inside: panel)
    attachScreenshot(named: "酒店详情下拉后导航与关闭可见")

    tapWhenHittable(app.buttons["closeHotelDetails"])
    assertSearchControlsAreReachable()
    XCTAssertFalse(app.scrollViews["placeSearchResults"].exists)
  }

  func testPlaceDetailsKeepTitleAndActionsVisibleAtLowestDetent() {
    openSearchShortcut("mapAreaAtour")
    tapWhenHittable(app.buttons["backToPlaceDetails"])
    let panel = element("mapPanelContent")
    waitForStableFrame(panel)
    let lowHeight = panel.frame.height
    let expand = app.buttons["expandDetails"]
    assertFullyVisible(expand, inside: panel)
    tapWhenHittable(expand)
    XCTAssertTrue(
      waitUntil(panel) { $0.frame.height > lowHeight + 40 },
      "Expected expansion from \(lowHeight), got \(panel.frame)")
    waitForStableFrame(panel)
    let expandedTop = panel.frame.minY

    dragSheetToLowestDetent(from: element("placePanelHeader"))
    XCTAssertTrue(waitUntil(panel) { $0.frame.minY > expandedTop + 12 })
    assertPlaceControlsAreVisible(inside: panel)
    attachScreenshot(named: "地点详情最低位完整标题与操作")

    tapWhenHittable(app.buttons["nearbyAtour"])
    tapWhenHittable(app.buttons["backToPlaceDetails"])
    assertPlaceControlsAreVisible(inside: panel)
    tapWhenHittable(app.buttons["closePlaceDetails"])
    assertSearchControlsAreReachable()
    XCTAssertFalse(app.scrollViews["placeSearchResults"].exists)
  }

  func testEmptyFavoritesKeepHeaderAndCloseVisibleAtLowestDetent() throws {
    openSearchShortcut("savedHotels")
    let list = app.scrollViews["savedHotelsList"]
    XCTAssertTrue(list.waitForExistence(timeout: 5))
    let savedRow = list.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH %@", "hotelRow_")
    ).firstMatch
    try XCTSkipIf(savedRow.exists, "Preserve existing favorites; this check needs an empty list")
    let panel = element("mapPanelContent")
    let expandedTop = panel.frame.minY
    dragSheetToLowestDetent(from: element("savedPanelHeader"))
    XCTAssertTrue(waitUntil(panel) { $0.frame.minY > expandedTop + 12 })
    assertSavedHeaderIsVisible(inside: panel)
    assertFullyVisible(app.staticTexts["还没有收藏的酒店"], inside: panel)
    attachScreenshot(named: "空收藏最低位标题与关闭")

    tapWhenHittable(app.buttons["closeSavedHotels"])
    assertSearchControlsAreReachable()
    XCTAssertFalse(app.scrollViews["placeSearchResults"].exists)
  }

  func testPopulatedFavoritesCanOpenHotelAndReturnAfterCollapsing() {
    let added = saveFixtureFromSearch()
    openSearchShortcut("savedHotels")
    let panel = element("mapPanelContent")
    let expandedTop = panel.frame.minY
    dragSheetToLowestDetent(from: element("savedPanelHeader"))
    XCTAssertTrue(waitUntil(panel) { $0.frame.minY > expandedTop + 12 })
    assertSavedHeaderIsVisible(inside: panel)
    let row = app.scrollViews["savedHotelsList"].buttons["hotelRow_\(hotelID)"]
    scrollTo(row, in: app.scrollViews["savedHotelsList"])
    tapWhenHittable(row)
    assertFullyVisible(app.buttons["closeHotelDetails"], inside: panel)
    tapWhenHittable(app.buttons["closeHotelDetails"])
    assertSavedHeaderIsVisible(inside: panel)
    attachScreenshot(named: "酒店详情返回收藏列表")
    if added { removeSavedFixture(row) }
    tapWhenHittable(app.buttons["closeSavedHotels"])
    assertSearchControlsAreReachable()
    XCTAssertFalse(app.scrollViews["placeSearchResults"].exists)
  }

  func testAboutUsesFullHeightAndDoneRestoresParentSearch() {
    openSearchShortcut("aboutDirectory")
    let content = element("aboutContent")
    XCTAssertTrue(content.waitForExistence(timeout: 5))
    assertFullHeight(content)
    assertFullyVisible(app.buttons["aboutDone"], inside: content)
    XCTAssertTrue(app.navigationBars["关于寻朵"].exists)
    attachScreenshot(named: "关于目录全高与完成按钮")

    tapWhenHittable(app.buttons["aboutDone"])
    XCTAssertTrue(waitUntil(content) { !$0.exists })
    let panel = element("mapPanelContent")
    assertSearchControlsAreReachable()
    assertFullyVisible(app.textFields["placeSearch"], inside: panel)
    let collapse = app.buttons["collapseSearch"]
    scrollTo(collapse, in: app.scrollViews["placeSearchResults"])
    tapWhenHittable(collapse)
    XCTAssertTrue(waitUntil(app.scrollViews["placeSearchResults"]) { !$0.exists })
    assertSearchControlsAreReachable()
  }

  func testAccessibilityTextUsesFullHeightForSearchNearbyAndPlaceDetails() {
    app.terminate()
    app.launchArguments += [
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    app.launch()
    assertSearchControlsAreReachable()
    let panel = element("mapPanelContent")
    assertFullHeight(panel)
    assertFullyVisible(app.textFields["placeSearch"], inside: panel)
    assertFullyVisible(app.buttons["brandFilter"], inside: panel)
    XCTAssertFalse(app.buttons["collapseSearch"].exists)

    openSearchShortcut("mapAreaAtour")
    assertFullHeight(panel)
    dragSheetToLowestDetent(from: element("nearbyPanelHeader"))
    assertFullHeight(panel)
    for control in [
      element("nearbyPanelTitle"), app.buttons["backToPlaceDetails"], app.buttons["brandFilter"],
      app.buttons["closeNearbyHotels"], element("nearbyRadius"),
    ] {
      assertFullyVisible(control, inside: panel)
    }
    assertAlignedButtons(["backToPlaceDetails", "brandFilter", "closeNearbyHotels"])
    attachScreenshot(named: "辅助功能最大文字附近列表全高回退")

    tapWhenHittable(app.buttons["backToPlaceDetails"])
    assertFullHeight(panel)
    assertPlaceControlsAreVisible(inside: panel)
    tapWhenHittable(app.buttons["closePlaceDetails"])
    assertFullHeight(panel)
    assertFullyVisible(app.textFields["placeSearch"], inside: panel)
    assertFullyVisible(app.buttons["brandFilter"], inside: panel)
  }

  func testLandscapeHotelDetailsStayFullHeightAfterDragging() {
    openFixtureHotel()
    XCUIDevice.shared.orientation = .landscapeLeft
    let panel = element("mapPanelContent")
    XCTAssertTrue(waitUntil(panel) { _ in self.app.frame.width > self.app.frame.height })
    assertFullHeight(panel)
    dragSheetToLowestDetent(from: element("hotelPanelHeader"))
    assertFullHeight(panel)
    for control in [
      element("hotelPanelTitle"), app.buttons["navigateToHotel"], element("bookHotel"),
      app.buttons["closeHotelDetails"],
    ] {
      assertFullyVisible(control, inside: panel)
    }
    attachScreenshot(named: "横屏酒店详情全高回退")

    tapWhenHittable(app.buttons["closeHotelDetails"])
    XCTAssertTrue(waitUntil(app.buttons["closeHotelDetails"]) { !$0.exists })
    assertFullHeight(panel)
    assertFullyVisible(app.textFields["placeSearch"], inside: panel)
    assertFullyVisible(app.buttons["brandFilter"], inside: panel)
  }

  func testAccessibilityLandscapeSearchKeepsKeyboardDismissalVisible() {
    app.terminate()
    app.launchArguments += [
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    app.launch()
    XCUIDevice.shared.orientation = .landscapeLeft
    let panel = element("mapPanelContent")
    XCTAssertTrue(waitUntil(panel) { _ in self.app.frame.width > self.app.frame.height })
    assertFullHeight(panel)

    let search = app.textFields["placeSearch"]
    tapWhenHittable(search)
    let keyboard = app.keyboards.firstMatch
    XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
    // The prefix matches the bundled catalogue; no online search result is needed.
    search.typeText("上海徐家汇")
    let dismissKeyboard = app.buttons["dismissSearchKeyboard"]
    assertFullyVisible(dismissKeyboard, inside: panel)
    XCTAssertTrue(
      waitUntil(dismissKeyboard) {
        $0.exists && $0.isHittable && $0.frame.maxY <= keyboard.frame.minY + 1
      },
      "The entire keyboard-dismiss button must remain above the software keyboard")
    assertAlignedButtons(["brandFilter", "dismissSearchKeyboard"])
    attachScreenshot(named: "辅助功能最大文字横屏键盘收起按钮固定可见")

    tapWhenHittable(dismissKeyboard)
    XCTAssertTrue(waitUntil(keyboard) { !$0.exists })
    assertFullHeight(panel)
    assertFullyVisible(search, inside: panel)
    assertFullyVisible(app.buttons["brandFilter"], inside: panel)
    XCTAssertEqual(search.value as? String, "上海徐家汇")
  }

  private func openFixtureHotel() {
    openHotel(id: hotelID, name: hotelName)
  }

  private func searchHotel(id: String, name: String) -> XCUIElement {
    let search = app.textFields["placeSearch"]
    tapWhenHittable(search)
    // Local catalogue matches are available while typing, with no network prerequisite.
    search.typeText(name)
    return app.buttons["hotelSearchResult_\(id)"]
  }

  private func openHotel(id: String, name: String) {
    tapWhenHittable(searchHotel(id: id, name: name))
    XCTAssertTrue(waitUntil(element("hotelPanelTitle")) { $0.exists && $0.label == name })
  }

  private func assertCompleteHotelDetails(bookingLabel: String) {
    let panel = element("mapPanelContent")
    waitForStableFrame(panel)
    // Read every field without dragging, scrolling, or tapping the booking link.
    for control in [
      element("hotelPanelTitle"), app.buttons["closeHotelDetails"], app.buttons["navigateToHotel"],
      element("bookHotel"), element("copyHotelAddress"), element("hotelSnapshot"),
    ] {
      assertFullyVisible(control, inside: panel)
    }
    assertAlignedButtons(["shareHotel", "closeHotelDetails"])
    assertAlignedButtons(["navigateToHotel", "bookHotel"], allowStack: true)
    XCTAssertEqual(element("bookHotel").label, bookingLabel)
    XCTAssertFalse(app.buttons["detailFavorite"].exists)
    XCTAssertFalse(app.buttons["expandDetails"].exists)
    XCTAssertFalse(app.staticTexts["查看更多信息"].exists)
    XCTAssertFalse(app.staticTexts["详细信息"].exists)
  }

  private func favoriteAction(for row: XCUIElement) -> XCUIElement {
    XCTAssertTrue(waitUntil(row) { $0.exists && $0.isHittable })
    row.press(forDuration: 1)
    let action = app.buttons.matching(NSPredicate(
      format: "identifier == %@ OR label IN %@", "toggleHotelFavorite", ["收藏酒店", "取消收藏"] as NSArray
    )).firstMatch
    XCTAssertTrue(waitUntil(action) { $0.exists && $0.isHittable })
    return action
  }

  /// Return true only when the test added the hotel, so user favorites survive.
  private func saveFixtureFromSearch() -> Bool {
    let action = favoriteAction(for: searchHotel(id: hotelID, name: hotelName))
    if action.label == "取消收藏" {
      // Dismiss the context menu without changing this existing favorite.
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.1)).tap()
      XCTAssertTrue(waitUntil(action) { !$0.exists })
      return false
    }
    XCTAssertEqual(action.label, "收藏酒店")
    action.tap()
    XCTAssertTrue(waitUntil(action) { !$0.exists })
    return true
  }

  private func removeSavedFixture(_ row: XCUIElement) {
    let action = favoriteAction(for: row)
    XCTAssertEqual(action.label, "取消收藏")
    action.tap()
    XCTAssertTrue(waitUntil(row) { !$0.exists })
  }

  private func openSearchShortcut(_ identifier: String) {
    tapWhenHittable(app.textFields["placeSearch"])
    let clear = app.buttons["清除搜索"]
    if clear.exists { tapWhenHittable(clear) }
    let dismissKeyboard = app.buttons["dismissSearchKeyboard"]
    if dismissKeyboard.exists {
      tapWhenHittable(dismissKeyboard)
      XCTAssertTrue(waitUntil(app.keyboards.firstMatch) { !$0.exists })
    }
    let shortcut = app.buttons[identifier]
    scrollTo(shortcut, in: app.scrollViews["placeSearchResults"])
    tapWhenHittable(shortcut)
  }

  private func scrollTo(_ target: XCUIElement, in scrollView: XCUIElement) {
    for _ in 0..<5 {
      if target.exists && target.isHittable { return }
      scrollView.swipeUp()
    }
  }

  private func assertPlaceControlsAreVisible(inside panel: XCUIElement) {
    for control in [
      element("placePanelTitle"), app.buttons["nearbyAtour"], app.buttons["navigateToPlace"],
      app.buttons["closePlaceDetails"],
    ] {
      assertFullyVisible(control, inside: panel)
    }
    assertAlignedButtons(["sharePlace", "closePlaceDetails"])
    assertAlignedButtons(["nearbyAtour", "navigateToPlace"], allowStack: true)
  }

  private func assertSavedHeaderIsVisible(inside panel: XCUIElement) {
    for control in [
      element("savedPanelTitle"), app.buttons["closeSavedHotels"],
    ] {
      assertFullyVisible(control, inside: panel)
    }
  }

  private func assertFullHeight(
    _ panel: XCUIElement, file: StaticString = #filePath, line: UInt = #line
  ) {
    XCTAssertTrue(
      waitUntil(panel) { $0.exists && $0.frame.height > self.app.frame.height * 0.7 },
      "Expected full-height fallback: panel \(panel.frame), screen \(app.frame)",
      file: file, line: line)
  }

  private static func hotelCount(on map: XCUIElement) -> Int {
    guard map.exists else { return 0 }
    return Int(map.label.filter(\.isNumber)) ?? 0
  }

  private func openBrandFilter() {
    tapWhenHittable(app.buttons["brandFilter"])
    XCTAssertTrue(waitUntil(app.textFields["brandSearch"]) { $0.exists && $0.isHittable })
  }

  private func applyBrandFilter(expecting value: String) {
    tapWhenHittable(app.buttons["applyBrandFilter"])
    XCTAssertTrue(waitUntil(app.textFields["brandSearch"]) { !$0.exists })
    XCTAssertTrue(
      waitUntil(app.buttons["brandFilter"]) { $0.isHittable && $0.value as? String == value })
  }

  private func assertSearchControlsAreReachable(file: StaticString = #filePath, line: UInt = #line)
  {
    for element in [app.textFields["placeSearch"], app.buttons["brandFilter"]] {
      XCTAssertTrue(
        waitUntil(element) { $0.exists && $0.isHittable },
        "Control unavailable: \(element.identifier)", file: file, line: line)
    }
  }

  private func element(_ identifier: String) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: identifier).firstMatch
  }

  private func dragSheetToLowestDetent(from header: XCUIElement) {
    XCTAssertTrue(
      waitUntil(header) { $0.exists && $0.isHittable && self.app.frame.contains($0.frame) })
    waitForStableFrame(header)
    // The pinned header resizes the sheet. Starting above it can pull down Notification Center.
    let start = header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    let origin = app.coordinate(withNormalizedOffset: .zero)
    let end = origin.withOffset(
      CGVector(dx: app.frame.width / 2, dy: app.frame.height - 36))
    start.press(forDuration: 0.1, thenDragTo: end)
    waitForStableFrame(element("mapPanelContent"))
  }

  private func waitForStableFrame(_ element: XCUIElement) {
    var previousFrame = CGRect.null
    var unchangedSince = Date()
    XCTAssertTrue(
      waitUntil(element) {
        guard $0.exists else { return false }
        let frame = $0.frame
        guard frame.width > 0 && frame.height > 0 else { return false }
        if frame != previousFrame {
          previousFrame = frame
          unchangedSince = Date()
          return false
        }
        return Date().timeIntervalSince(unchangedSince) >= 0.35
      },
      "Layout did not settle for \(element.identifier)")
  }

  private func assertAlignedButtons(
    _ ids: [String], allowStack: Bool = false, file: StaticString = #filePath, line: UInt = #line
  ) {
    let frames = ids.map { element($0).frame }
    guard let first = frames.first else { return }
    for (id, frame) in zip(ids, frames) {
      XCTAssertGreaterThanOrEqual(min(frame.width, frame.height), 44, id, file: file, line: line)
      XCTAssertEqual(frame.width, first.width, accuracy: 1, id, file: file, line: line)
      if allowStack && frame.minY >= first.maxY {
        XCTAssertEqual(frame.midX, first.midX, accuracy: 1, id, file: file, line: line)
      } else {
        XCTAssertEqual(frame.height, first.height, accuracy: 1, id, file: file, line: line)
        XCTAssertEqual(frame.midY, first.midY, accuracy: 1, id, file: file, line: line)
      }
    }
  }

  private func assertFullyVisible(
    _ element: XCUIElement, inside panel: XCUIElement,
    file: StaticString = #filePath, line: UInt = #line
  ) {
    XCTAssertTrue(
      waitUntil(element) {
        let visiblePanel = panel.frame.intersection(self.app.frame).insetBy(dx: -1, dy: -1)
        return $0.exists && $0.isHittable && $0.frame.width > 0 && $0.frame.height > 0
          && visiblePanel.contains($0.frame)
      },
      "Clipped or unreachable \(element.identifier): \(element.frame), panel: \(panel.frame)",
      file: file, line: line)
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
    waitForStableFrame(app)
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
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
    screenshot.name = "学校附近酒店与直线距离"
    screenshot.lifetime = .keepAlways
    add(screenshot)
    firstHotel.tap()
    XCTAssertTrue(app.buttons["closeHotelDetails"].waitForExistence(timeout: 8))
  }
}
