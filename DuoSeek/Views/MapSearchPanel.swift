import SwiftUI

struct MapSearchPanel: View {
  @Binding var query: String
  let search: PlaceSearchService
  let store: HotelStore
  let recentPlaces: [PlaceResult]
  let isExpanded: Bool
  let onExpand: () -> Void
  let onCollapse: () -> Void
  let onSearch: () -> Void
  let onSelectPlace: (PlaceResult) -> Void
  let onSuggestion: (PlaceSuggestion) -> Void
  let onSelectHotel: (Hotel) -> Void
  let onMapArea: () -> Void
  let onFavorites: () -> Void
  let onAbout: () -> Void
  @FocusState private var focused: Bool

  private var hotelMatches: [Hotel] {
    guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
    let filter = HotelFilter(query: query, brands: store.filter.brands)
    return Array(store.hotels.filter { filter.matches($0, favorites: store.favorites) }.prefix(8))
  }

  private var isHotelQuery: Bool {
    ["亚朵", "轻居", "萨和", "嘉邸"].contains { query.localizedStandardContains($0) }
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        HStack(spacing: 10) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField("搜索地点或地址", text: $query)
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
            }
            .accessibilityLabel("清除搜索")
          }
        }
        .padding(.horizontal, 15).frame(height: 50)
        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
        BrandFilterMenu(store: store)
      }
      .padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 16)

      if isExpanded {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 18) {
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
              if isHotelQuery { localHotelResults }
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
              if !isHotelQuery { localHotelResults }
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
                && hotelMatches.isEmpty
              {
                Text("输入学校、车站、商圈或详细地址，再点击键盘上的搜索。")
                  .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 16)
              }
            }
          }
          .buttonStyle(.plain)
          .padding(.horizontal, 24).padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("placeSearchResults")
      }
    }
    .onChange(of: focused) { _, value in if value { onExpand() } }
    .onChange(of: isExpanded) { _, expanded in if !expanded { focused = false } }
  }

  @ViewBuilder private var localHotelResults: some View {
    if !hotelMatches.isEmpty {
      sectionTitle("亚朵酒店")
      ForEach(hotelMatches) { hotel in
        Button {
          focused = false
          onSelectHotel(hotel)
        } label: {
          SearchResultLabel(
            title: hotel.name, subtitle: hotel.address, symbol: "bed.double.circle.fill")
        }
        .accessibilityIdentifier("hotelSearchResult_\(hotel.id)")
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
          title: "地图附近的亚朵", subtitle: "以当前位置或地图中心为起点", symbol: "bed.double.circle.fill")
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
      Text("先找到想去的地点，再看看周围有哪些亚朵。")
        .font(.subheadline).foregroundStyle(.secondary)
      Button("关于酒店目录", action: onAbout).font(.footnote)
      Button("收起") {
        focused = false
        onCollapse()
      }.font(.subheadline)
    }
  }

  private func sectionTitle(_ title: String) -> some View {
    Text(title).font(.title3.weight(.bold)).foregroundStyle(.primary)
  }
}

struct BrandFilterMenu: View {
  let store: HotelStore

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
        Text(store.filter.brands.isEmpty ? "筛选" : "筛选 \(store.filter.brands.count)")
          .font(.system(size: 11, weight: .medium))
      }
      .frame(width: 52, height: 50)
      .mapGlass(cornerRadius: 25)
    }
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

  var body: some View {
    HStack(alignment: .center, spacing: 14) {
      Image(systemName: symbol).font(.system(size: 32)).foregroundStyle(.blue)
        .frame(width: 40).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 5) {
        Text(title).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(2)
        if !subtitle.isEmpty {
          Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
        }
      }
      Spacer(minLength: 0)
    }
    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, 3).contentShape(Rectangle())
  }
}
