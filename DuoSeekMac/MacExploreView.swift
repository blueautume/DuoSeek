import AppKit
import MapKit
import SwiftUI

struct MacExploreView: View {
  @State private var session: MacExploreSession
  @State private var columnVisibility = NavigationSplitViewVisibility.all
  @State private var showingInspector = false
  @FocusState private var searchFocused: Bool

  init(store: HotelStore) {
    _session = State(initialValue: MacExploreSession(store: store))
  }

  var body: some View {
    NavigationSplitView(columnVisibility: $columnVisibility) {
      sidebar
        .navigationSplitViewColumnWidth(min: 260, ideal: 310, max: 380)
    } detail: {
      let hotels = session.filteredHotels
      MacHotelMapView(
        hotels: hotels, selectedHotelID: session.selectedHotelID,
        selectedPlace: session.selectedPlace, command: session.mapCommand,
        showsUserLocation: session.location.isAuthorized,
        onSelect: { session.selectHotel($0) },
        onSelectPlace: {
          if let place = session.selectedPlace { session.selection = .place(place) }
          showingInspector = true
        },
        onRegionChange: { session.region = $0 }
      )
      .ignoresSafeArea(edges: .bottom)
      .overlay(alignment: .bottomLeading) {
        Group {
          if session.store.catalog == nil && session.store.loadError == nil {
            ProgressView("正在加载酒店…").controlSize(.small)
          } else {
            Text("\(hotels.count.formatted()) 家酒店")
          }
        }
        .font(.caption).padding(.horizontal, 12).padding(.vertical, 7)
        .background(.regularMaterial, in: Capsule())
        .padding(.leading, 18).padding(.bottom, 38)
        .allowsHitTesting(false)
      }
      .navigationTitle(session.selectedPlace?.name ?? "寻朵")
      .inspector(isPresented: $showingInspector) {
        MacInspectorView(session: session)
          .inspectorColumnWidth(min: 285, ideal: 325, max: 400)
          .toolbar {
            if showingInspector {
              ToolbarItem(placement: .automatic) {
                Button {
                  showingInspector = false
                  session.clearSelection()
                } label: {
                  Image(systemName: "xmark")
                }
                .help("关闭详细信息").accessibilityIdentifier("macCloseInspector")
              }
            }
          }
      }
    }
    .navigationSplitViewStyle(.balanced)
    .frame(minWidth: 980, minHeight: 620)
    .toolbar { mapToolbar }
    .focusedSceneValue(\.macMapActions, mapActions)
    .onChange(of: session.query) { _, _ in session.updateQuery() }
    .onChange(of: session.selection) { _, selection in
      if selection != nil { showingInspector = true }
    }
    .onChange(of: session.radius) { _, _ in if session.showingNearby { session.focusNearbyArea() } }
    .onChange(of: session.browseMode) { _, mode in
      if mode == .saved { searchFocused = false }
    }
    .onChange(of: session.hideApproximate) { _, hidden in
      if hidden, case .hotel(let hotel) = session.selection, hotel.isApproximate {
        showingInspector = false
        session.clearSelection()
      }
    }
    .onExitCommand {
      showingInspector = false
      session.clearSelection()
    }
    .alert(
      "当前位置",
      isPresented: Binding(
        get: { session.location.message != nil },
        set: { if !$0 { session.location.message = nil } }
      )
    ) {
      Button("知道了", role: .cancel) { session.location.message = nil }
      Button("打开系统设置") {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
      }
    } message: {
      Text(session.location.message ?? "")
    }
  }

  private var sidebar: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        HStack(spacing: 8) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField("搜索地点、酒店或品牌", text: $session.query)
            .textFieldStyle(.plain).focused($searchFocused)
            .onSubmit {
              searchFocused = false
              session.submitSearch()
            }
            .accessibilityIdentifier("macPlaceSearch")
          if !session.query.isEmpty {
            Button {
              session.query = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.plain).foregroundStyle(.secondary).help("清除搜索")
          }
        }
        .padding(9).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        brandFilter
      }
      .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 12)
      Picker("浏览", selection: $session.browseMode) {
        ForEach(MacBrowseMode.allCases) { mode in Text(mode.rawValue).tag(mode) }
      }
      .pickerStyle(.segmented).labelsHidden()
      .padding(.horizontal, 14).padding(.bottom, 12)
      .accessibilityIdentifier("macBrowseMode")
      sidebarList
    }
    .navigationTitle(session.sidebarTitle)
  }

  private var sidebarList: some View {
    List {
      if let error = session.store.loadError {
        Text(error).foregroundStyle(.secondary)
        Button("重新读取酒店目录", action: session.store.load)
      }
      if session.browseMode == .saved {
        let hotels = session.savedHotels
        Section("\(hotels.count) 家收藏") {
          if hotels.isEmpty { Text("在酒店详情中点爱心保存。").foregroundStyle(.secondary) }
          ForEach(hotels) { hotel in hotelRow(hotel) }
        }
      } else if session.showingNearby {
        nearbySection
      } else if !session.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        searchSections
      } else {
        if !session.recentPlaces.isEmpty {
          Section("最近搜索") {
            ForEach(session.recentPlaces) { place in placeRow(place) }
          }
        }
        Section {
          Button {
            session.showMapAreaHotels()
          } label: {
            Label("地图附近的酒店", systemImage: "bed.double")
          }
          .accessibilityIdentifier("macMapAreaAtour")
          Button {
            session.browseMode = .saved
          } label: {
            Label("收藏的酒店", systemImage: "heart")
          }
        }
        Section {
          Text("搜索目的地查看附近酒店，也可以按集团或品牌查找。")
            .font(.callout).foregroundStyle(.secondary).padding(.vertical, 8)
        }
      }
    }
    .listStyle(.sidebar)
    .accessibilityIdentifier("macSidebarList")
  }

  @ViewBuilder private var searchSections: some View {
    let hotels = session.hotelSearchResults
    if session.search.isSearching {
      HStack(spacing: 8) {
        ProgressView().controlSize(.small)
        Text("正在搜索地点…")
      }
    }
    if session.isHotelQuery { localHotelSection(hotels) }
    if !session.search.results.isEmpty {
      Section("地点") { ForEach(session.search.results) { place in placeRow(place) } }
    } else if !session.search.suggestions.isEmpty {
      Section("地点建议") {
        ForEach(session.search.suggestions) { suggestion in
          Button {
            searchFocused = false
            session.resolve(suggestion)
          } label: {
            MacSearchRow(
              title: suggestion.title, subtitle: suggestion.subtitle, symbol: "mappin.circle.fill")
          }
          .buttonStyle(.plain).accessibilityIdentifier("macSuggestion_\(suggestion.id)")
        }
      }
    }
    if !session.isHotelQuery { localHotelSection(hotels) }
    if let error = session.search.errorMessage {
      Text(error).font(.callout).foregroundStyle(.secondary)
      Button("重新搜索", action: session.submitSearch)
    } else if !session.search.isSearching && session.search.results.isEmpty
      && session.search.suggestions.isEmpty && hotels.isEmpty
    {
      Text("试试其他地点、集团或品牌，也可以调整筛选条件。").foregroundStyle(.secondary)
    }
  }

  @ViewBuilder private func localHotelSection(_ hotels: [Hotel]) -> some View {
    if !hotels.isEmpty {
      Section("酒店") {
        ForEach(hotels) { hotel in hotelRow(hotel, searchResult: true) }
      }
    }
  }

  @ViewBuilder private var nearbySection: some View {
    let hotels = session.nearbyHotels
    Section {
      if let place = session.selectedPlace {
        Text(place.name).font(.headline).lineLimit(2)
      }
      Picker("范围", selection: $session.radius) {
        Text("5公里").tag(5_000.0)
        Text("10公里").tag(10_000.0)
        Text("20公里").tag(20_000.0)
      }
      .pickerStyle(.segmented).labelsHidden().accessibilityIdentifier("macNearbyRadius")
      Text("\(hotels.count) 家 · 直线距离，由近到远")
        .font(.caption).foregroundStyle(.secondary)
    }
    Section {
      if hotels.isEmpty {
        Text("此范围内暂无门店，试试扩大范围或选择更多品牌。")
          .foregroundStyle(.secondary).padding(.vertical, 10)
      }
      ForEach(hotels) { item in
        hotelRow(item.hotel, distance: item.formattedDistance)
      }
    }
  }

  private func placeRow(_ place: PlaceResult) -> some View {
    Button {
      searchFocused = false
      session.selectPlace(place)
    } label: {
      MacSearchRow(title: place.name, subtitle: place.address, symbol: "mappin.circle.fill")
    }
    .buttonStyle(.plain).accessibilityIdentifier("macPlaceResult_\(place.id)")
  }

  private func hotelRow(_ hotel: Hotel, distance: String? = nil, searchResult: Bool = false)
    -> some View
  {
    Button {
      searchFocused = false
      session.selectHotel(hotel)
    } label: {
      VStack(alignment: .leading, spacing: 7) {
        MacSearchRow(title: hotel.name, subtitle: hotel.address, symbol: "bed.double.fill")
        HStack {
          Text(hotel.brand.name).foregroundStyle(.secondary).lineLimit(1)
          if hotel.isApproximate {
            Text("位置约略").foregroundStyle(.secondary).fixedSize()
          }
          Spacer(minLength: 0)
          if let distance {
            Text(hotel.isApproximate ? "约\(distance)" : distance)
              .foregroundStyle(.blue).monospacedDigit().fixedSize()
          }
          if session.store.favorites.contains(hotel.id) {
            Image(systemName: "heart.fill").foregroundStyle(.blue)
          }
        }
        .font(.caption).padding(.leading, 31)
      }
      .padding(.vertical, 3)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(
      searchResult ? "macHotelSearchResult_\(hotel.id)" : "macHotelRow_\(hotel.id)")
  }

  private var brandFilter: some View {
    let active = !session.brands.isEmpty || session.hideApproximate
    let summary = session.brands.isEmpty ? "全部品牌" : "已选 \(session.brands.count) 个品牌"
    let description = summary + (session.hideApproximate ? "，已隐藏约略位置" : "")
    return Menu {
      Button {
        session.brands = []
      } label: {
        Label("全部品牌", systemImage: session.brands.isEmpty ? "checkmark" : "circle")
      }
      Divider()
      ForEach(session.store.brandGroups) { entry in
        groupMenu(entry)
      }
      Divider()
      Toggle("隐藏约略位置", isOn: $session.hideApproximate)
        .accessibilityIdentifier("macHideApproximate")
      Button("重置筛选", action: session.resetFilters).disabled(!active)
    } label: {
      Image(systemName: active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
    }
    .menuStyle(.borderlessButton).fixedSize()
    .disabled(session.store.brandGroups.isEmpty)
    .help(active ? description : "筛选酒店品牌")
    .accessibilityLabel("筛选酒店品牌")
    .accessibilityValue(description)
    .accessibilityIdentifier("macBrandFilter")
  }

  private func groupMenu(_ entry: HotelBrandGroup) -> some View {
    let count = entry.brands.filter(session.brands.contains).count
    let allSelected = count == entry.brands.count
    let status = count == 0 ? "\(entry.count.formatted()) 家" : "已选 \(count)/\(entry.brands.count)"
    return Menu("\(entry.group.name) · \(status)") {
      Button(allSelected ? "取消全选" : "全选本集团") {
        if allSelected { session.brands.subtract(entry.brands) }
        else { session.brands.formUnion(entry.brands) }
      }
      Divider()
      ForEach(entry.brands) { brand in
        let total = session.store.brandCounts[brand, default: 0]
        Toggle(
          "\(brand.name) · \(total.formatted()) 家",
          isOn: Binding(
            get: { session.brands.contains(brand) },
            set: { enabled in
              if enabled { session.brands.insert(brand) } else { session.brands.remove(brand) }
            }))
          .accessibilityIdentifier("macBrand_\(brand.rawValue)")
      }
    }
    .accessibilityIdentifier("macBrandGroup_\(entry.group.rawValue)")
  }

  @ToolbarContentBuilder private var mapToolbar: some ToolbarContent {
    ToolbarItemGroup(placement: .automatic) {
      Button {
        session.mapCommand = MacMapCommand(action: .zoomIn)
      } label: {
        Image(systemName: "plus.magnifyingglass")
      }
      .help("放大地图（⌘=）")
      Button {
        session.mapCommand = MacMapCommand(action: .zoomOut)
      } label: {
        Image(systemName: "minus.magnifyingglass")
      }
      .help("缩小地图（⌘-）")
      Button(action: session.showAllHotels) {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
      }
      .help("显示所有酒店（⌘0）")
      Button {
        session.location.locate()
      } label: {
        Image(systemName: "location")
      }
      .help("我的位置").accessibilityIdentifier("macLocate")
      Button {
        showingInspector.toggle()
      } label: {
        Image(systemName: "sidebar.right")
      }
      .help("显示详细信息（⌘I）").accessibilityIdentifier("macToggleInspector")
    }
  }

  private var mapActions: MacMapActions {
    MacMapActions(
      search: {
        columnVisibility = .all
        searchFocused = true
      },
      zoomIn: { session.mapCommand = MacMapCommand(action: .zoomIn) },
      zoomOut: { session.mapCommand = MacMapCommand(action: .zoomOut) },
      showAll: session.showAllHotels, locate: { session.location.locate() },
      nearby: session.showNearbyHotels, toggleInspector: { showingInspector.toggle() })
  }
}

private struct MacSearchRow: View {
  let title: String
  let subtitle: String
  let symbol: String

  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(.blue)
        .frame(width: 21, height: 24).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 5) {
        Text(title).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(2)
        if !subtitle.isEmpty {
          Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
      }
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, 5).contentShape(Rectangle())
  }
}
