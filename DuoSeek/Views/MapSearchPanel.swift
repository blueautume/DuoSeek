import SwiftUI

struct MapSearchPanel: View {
  @Binding var query: String
  let search: PlaceSearchService
  let store: HotelStore
  let recentPlaces: [PlaceResult]
  let isExpanded: Bool
  let fieldHeight: CGFloat
  let canCollapse: Bool
  let onExpand: () -> Void
  let onCollapse: () -> Void
  let onSearch: () -> Void
  let onSelectPlace: (PlaceResult) -> Void
  let onSuggestion: (PlaceSuggestion) -> Void
  let onSelectHotel: (Hotel) -> Void
  let onMapArea: () -> Void
  let onFavorites: () -> Void
  let onAbout: () -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @FocusState private var focused: Bool

  private var hotelMatches: [Hotel] {
    guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
    let filter = HotelFilter(query: query, brands: store.filter.brands)
    let favorites = store.favorites
    return Array(store.hotels.lazy.filter { filter.matches($0, favorites: favorites) }.prefix(8))
  }

  private var isHotelQuery: Bool {
    HotelBrand.isHotelQuery(query)
  }

  private var controlSize: CGFloat {
    dynamicTypeSize.isAccessibilitySize ? MapPanelMetrics.controlSize : fieldHeight
  }

  var body: some View {
    VStack(spacing: 0) {
      Group {
        if dynamicTypeSize.isAccessibilitySize {
          HStack {
            BrandFilterMenu(store: store, diameter: controlSize)
            Spacer()
            searchControls
          }
        } else {
          HStack(spacing: 12) {
            searchField
            BrandFilterMenu(store: store, diameter: controlSize)
            searchControls
          }
        }
      }
      .padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 16)
      .layoutPriority(1)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("searchPanelHeader")

      if isExpanded || dynamicTypeSize.isAccessibilitySize {
        ScrollView {
          VStack(spacing: 0) {
            if dynamicTypeSize.isAccessibilitySize {
              searchField
                .padding(.horizontal, 18).padding(.bottom, 16)
            }
            if isExpanded { searchResultsContent }
          }
        }
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("placeSearchResults")
      }
    }
    .onChange(of: focused) { _, value in if value { onExpand() } }
    .onChange(of: isExpanded) { _, expanded in if !expanded { focused = false } }
  }

  private var searchResultsContent: some View {
    let matches = hotelMatches
    return LazyVStack(alignment: .leading, spacing: 18) {
      if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        emptySearch
      } else {
        if search.isSearching {
          HStack(spacing: 10) {
            ProgressView()
            Text("正在搜索地点…").foregroundStyle(.secondary)
          }
          .padding(.vertical, 12)
        }
        if isHotelQuery { localHotelResults(matches) }
        if !search.results.isEmpty {
          sectionTitle("地点")
          ForEach(search.results) { place in
            Button {
              focused = false
              onSelectPlace(place)
            } label: {
              SearchResultLabel(
                title: place.name, subtitle: place.address, symbol: "mappin.circle.fill")
            }
            .accessibilityIdentifier("placeResult_\(place.id)")
            Divider()
          }
        } else if !search.suggestions.isEmpty {
          sectionTitle("地点建议")
          ForEach(search.suggestions) { suggestion in
            Button {
              focused = false
              onSuggestion(suggestion)
            } label: {
              SearchResultLabel(
                title: suggestion.title, subtitle: suggestion.subtitle,
                symbol: "mappin.circle.fill")
            }
            .accessibilityIdentifier("suggestion_\(suggestion.id)")
            Divider()
          }
        }
        if !isHotelQuery { localHotelResults(matches) }
        if let error = search.errorMessage {
          VStack(alignment: .leading, spacing: 12) {
            Text(error).font(.subheadline).foregroundStyle(.secondary)
            Button("重新搜索") {
              focused = false
              onSearch()
            }
          }
          .padding(.vertical, 12)
        } else if !search.isSearching && search.results.isEmpty && search.suggestions.isEmpty
          && matches.isEmpty
        {
          Text("输入学校、车站、商圈或详细地址，再点击键盘上的搜索。")
            .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 16)
        }
      }
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 24).padding(.bottom, 30)
  }

  private var searchField: some View {
    HStack(spacing: 10) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField("搜索地点、酒店或地址", text: $query)
        .focused($focused).submitLabel(.search).autocorrectionDisabled()
        .accessibilityIdentifier("placeSearch")
        .onSubmit {
          focused = false
          onSearch()
        }
      if !query.isEmpty {
        Button {
          query = ""
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("清除搜索")
      }
    }
    .padding(.leading, 15).padding(.trailing, query.isEmpty ? 15 : 3)
    .frame(minHeight: fieldHeight)
    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
  }

  @ViewBuilder private var searchControls: some View {
    if focused || (isExpanded && canCollapse) {
      Button {
        if focused { focused = false } else { onCollapse() }
      } label: {
        Image(systemName: focused ? "keyboard.chevron.compact.down" : "chevron.down")
          .font(.system(size: 18, weight: .semibold))
          .mapPanelControl(diameter: controlSize)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(focused ? "收起键盘" : "收起搜索")
      .accessibilityIdentifier(focused ? "dismissSearchKeyboard" : "collapseSearch")
    }
  }

  @ViewBuilder private func localHotelResults(_ hotels: [Hotel]) -> some View {
    if !hotels.isEmpty {
      sectionTitle("酒店")
      ForEach(hotels) { hotel in
        Button {
          focused = false
          onSelectHotel(hotel)
        } label: {
          SearchResultLabel(
            title: hotel.name, subtitle: hotel.address, symbol: "bed.double.circle.fill",
            color: hotel.brand.color)
        }
        .accessibilityIdentifier("hotelSearchResult_\(hotel.id)")
        .hotelFavoriteMenu(hotel: hotel, store: store)
        Divider()
      }
    }
  }

  private var emptySearch: some View {
    VStack(alignment: .leading, spacing: 22) {
      if let error = store.loadError {
        Text(error).foregroundStyle(.secondary)
        Button("重新加载酒店", action: store.load)
      }
      if !recentPlaces.isEmpty {
        sectionTitle("最近搜索")
        ForEach(recentPlaces) { place in
          Button {
            focused = false
            onSelectPlace(place)
          } label: {
            SearchResultLabel(title: place.name, subtitle: place.address, symbol: "clock.fill")
          }
        }
        Divider()
      }
      Button {
        focused = false
        onMapArea()
      } label: {
        SearchResultLabel(
          title: "地图附近的酒店", subtitle: "以当前位置或地图中心为起点", symbol: "bed.double.circle.fill")
      }
      .accessibilityIdentifier("mapAreaAtour")
      Button {
        focused = false
        onFavorites()
      } label: {
        SearchResultLabel(
          title: "收藏的酒店", subtitle: "\(store.favorites.count) 家", symbol: "heart.circle.fill")
      }
      .accessibilityIdentifier("savedHotels")
      Divider()
      Text("搜索目的地，查看附近的亚朵和全季酒店。")
        .font(.subheadline).foregroundStyle(.secondary)
      Button {
        focused = false
        onAbout()
      } label: {
        Text("关于酒店目录").font(.footnote).frame(minHeight: 44).contentShape(Rectangle())
      }
      .accessibilityIdentifier("aboutDirectory")
    }
  }

  private func sectionTitle(_ title: String) -> some View {
    Text(title).font(.title3.weight(.bold)).foregroundStyle(.primary)
  }
}

struct BrandFilterMenu: View {
  let store: HotelStore
  var diameter = MapPanelMetrics.controlSize
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    Menu {
      Button {
        store.filter.brands = []
      } label: {
        Label("全部品牌", systemImage: store.filter.brands.isEmpty ? "checkmark" : "circle")
      }
      Divider()
      ForEach(store.availableBrands) { brand in
        Toggle(
          brand.name,
          isOn: Binding(
            get: { store.filter.brands.contains(brand) },
            set: { selected in
              if selected {
                store.filter.brands.insert(brand)
              } else {
                store.filter.brands.remove(brand)
              }
            }
          ))
      }
    } label: {
      VStack(spacing: 3) {
        Image(systemName: "line.3.horizontal.decrease").font(.system(size: 18, weight: .semibold))
        if !dynamicTypeSize.isAccessibilitySize {
          Text(store.filter.brands.isEmpty ? "筛选" : "筛选 \(store.filter.brands.count)")
            .font(.system(size: 11, weight: .medium))
        }
      }
      .mapPanelControl(diameter: diameter)
    }
    .buttonStyle(.plain)
    .menuActionDismissBehavior(.disabled)
    .accessibilityLabel("筛选酒店品牌")
    .accessibilityValue(
      store.filter.brands.isEmpty ? "全部品牌" : "已选 \(store.filter.brands.count) 个品牌"
    )
    .accessibilityIdentifier("brandFilter")
  }
}

struct SearchResultLabel: View {
  let title: String
  let subtitle: String
  let symbol: String
  var color: Color = .blue
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    HStack(alignment: .center, spacing: 14) {
      Image(systemName: symbol).font(.system(size: 32)).foregroundStyle(color)
        .frame(width: 40).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 5) {
        Text(title).font(.body.weight(.medium)).foregroundStyle(.primary)
        if !subtitle.isEmpty {
          Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
      }
      .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
      .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, 3).frame(minHeight: 44).contentShape(Rectangle())
  }
}
