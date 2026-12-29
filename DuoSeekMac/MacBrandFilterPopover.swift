import SwiftUI

struct MacBrandFilterPopover: View {
  let groups: [HotelBrandGroup]
  @Binding var selection: Set<HotelBrand>
  @State private var query = ""
  @State private var expanded: Set<HotelGroup> = []
  @FocusState private var searchFocused: Bool
  @Environment(\.dismiss) private var dismiss

  struct Match: Identifiable {
    let entry: HotelBrandGroup
    let brands: [HotelBrand]
    var id: HotelGroup { entry.group }
  }

  static func matches(in groups: [HotelBrandGroup], query: String) -> [Match] {
    func normalize(_ value: String) -> String {
      value.filter { !$0.isWhitespace }.normalizedHotelText
    }
    let term = normalize(query)
    func matches(_ value: String) -> Bool { normalize(value).localizedStandardContains(term) }
    return groups.compactMap { entry in
      let group = entry.group
      let matchesGroup = term.isEmpty
        || [group.name, group.rawValue, group.miniProgramName].contains(where: matches)
      let brands = matchesGroup ? entry.brands : entry.brands.filter { brand in
        matches(brand.name) || brand.searchAliases.contains(where: matches)
      }
      return brands.isEmpty ? nil : Match(entry: entry, brands: brands)
    }
  }

  var body: some View {
    let results = Self.matches(in: groups, query: query)
    let searching = query.contains { !$0.isWhitespace }
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
        TextField("搜索集团或品牌", text: $query)
          .textFieldStyle(.plain)
          .focused($searchFocused)
          .accessibilityIdentifier("macBrandSearch")
        if !query.isEmpty {
          Button {
            query = ""
            searchFocused = true
          } label: {
            Image(systemName: "xmark.circle.fill")
          }
          .buttonStyle(.borderless)
          .accessibilityLabel("清除品牌搜索")
        }
      }
      .padding(8)
      .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
      .padding(12)
      Divider()
      if results.isEmpty {
        ContentUnavailableView("没有匹配的集团或品牌", systemImage: "magnifyingglass",
                               description: Text("试试更短的关键词"))
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .accessibilityIdentifier("macNoMatchingBrands")
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(results) { match in
              groupHeader(match, searching: searching)
              if searching || expanded.contains(match.id) {
                ForEach(match.brands) { brand in
                  Toggle(brand.name, isOn: Binding(
                    get: { selection.contains(brand) },
                    set: { selected in
                      if selected { selection.insert(brand) }
                      else { selection.remove(brand) }
                    }))
                    .toggleStyle(.checkbox)
                    .padding(.vertical, 4)
                    .padding(.leading, 26)
                    .accessibilityIdentifier("macBrand_\(brand.rawValue)")
                }
              }
            }
          }
          .padding(.horizontal, 12).padding(.vertical, 5)
        }
      }
      Divider()
      HStack {
        Button("重置") {
          selection.removeAll()
          query = ""
        }
          .disabled(selection.isEmpty && query.isEmpty)
          .accessibilityIdentifier("macResetBrandFilter")
        Spacer()
        Text(selection.isEmpty ? "全部品牌" : "已选 \(selection.count) 个品牌")
          .foregroundStyle(.secondary)
        Button("完成") { dismiss() }
          .keyboardShortcut(.defaultAction)
      }
      .padding(12)
    }
    .frame(width: 340, height: 430)
    .onAppear { searchFocused = true }
    .onExitCommand { dismiss() }
  }

  private func groupHeader(_ match: Match, searching: Bool) -> some View {
    let group = match.entry.group
    return HStack(spacing: 8) {
      if searching {
        groupLabel(match.entry)
      } else {
        Button {
          if expanded.contains(group) { expanded.remove(group) } else { expanded.insert(group) }
        } label: {
          HStack(spacing: 7) {
            Image(systemName: expanded.contains(group) ? "chevron.down" : "chevron.right")
              .font(.caption).frame(width: 12).foregroundStyle(.secondary)
            groupLabel(match.entry)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(group.name)
        .accessibilityValue([match.entry.selectionSummary(selection),
                             expanded.contains(group) ? "已展开" : "已折叠"]
                              .compactMap { $0 }.joined(separator: "，"))
        .accessibilityIdentifier("macBrandGroup_\(group.rawValue)")
      }
      Spacer(minLength: 2)
      if match.brands.count == match.entry.brands.count {
        let all = match.brands.allSatisfy(selection.contains)
        Button(all ? "取消全选" : "全选") {
          if all { selection.subtract(match.brands) } else { selection.formUnion(match.brands) }
        }
        .buttonStyle(.link)
        .accessibilityLabel((all ? "取消全选" : "全选") + group.name)
        .accessibilityIdentifier("macSelectBrandGroup_\(group.rawValue)")
      }
    }
    .padding(.vertical, 7)
  }

  private func groupLabel(_ entry: HotelBrandGroup) -> some View {
    HStack(spacing: 7) {
      Circle().fill(entry.group.color).frame(width: 8, height: 8)
      Text(entry.group.name).fontWeight(.medium)
      if let summary = entry.selectionSummary(selection) {
        Text(summary).font(.caption).foregroundStyle(.secondary).monospacedDigit()
      }
    }
  }
}
