import SwiftUI

struct ExploreView: View {
    let focusToken: Int
    @ObservedObject private var store = MotionBGsStore.shared
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private let columns = [GridItem(.adaptive(minimum: 300, maximum: 460), spacing: 24)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(store.activeQuery.map { "“\($0)”" } ?? "Explore")
                            .font(.system(size: 40, weight: .bold))
                        Text("10,000+ live wallpapers from motionbgs.com. Hover to preview, one click to set.")
                            .font(.system(size: 16)).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Picker("", selection: $store.quality) {
                        ForEach(MBQuality.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                    .help("Download quality. HD files are smaller and lighter on battery.")
                }

                searchField

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(MBTopic.all) { topic in
                            Chip(title: topic.title, selected: store.activeQuery == nil && store.topic == topic) {
                                query = ""
                                store.select(topic)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }

                LazyVGrid(columns: columns, spacing: 30) {
                    ForEach(store.items) { item in
                        ShowcaseCard(item: .online(item), category: store.currentCategory, showsTitle: true)
                            .onAppear { store.loadMoreIfNeeded(after: item) }
                    }
                }

                Group {
                    if store.loading {
                        ProgressView()
                    } else if let error = store.error {
                        VStack(spacing: 12) {
                            Label(error, systemImage: "wifi.exclamationmark").foregroundStyle(Theme.secondary)
                            Chip(title: "Try Again", selected: true) { store.reload() }
                        }
                    } else if store.items.isEmpty {
                        Text(store.activeQuery.map { "No results for “\($0)”." } ?? "Nothing here yet.")
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)

                HStack(spacing: 6) {
                    Text("Wallpapers from")
                    Link("motionbgs.com", destination: MotionBGs.base)
                    Text("· Artwork belongs to its creators; for personal use.")
                }
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.top, 120)
            .padding(.bottom, 50)
        }
        .scrollIndicators(.hidden)
        .task { if store.items.isEmpty && !store.loading { store.reload() } }
        .onAppear { if focusToken > 0 { searchFocused = true } }
        .onChange(of: focusToken) { searchFocused = true }
    }

    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.secondary)
            TextField("Search anime, games, characters, places…", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 17))
                .focused($searchFocused)
                .onSubmit { store.search(query) }
            if !query.isEmpty {
                Button {
                    query = ""
                    store.select(store.topic ?? MBTopic.all[0])
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(Capsule().fill(Theme.surface))
        .overlay(Capsule().strokeBorder(searchFocused ? Color.white.opacity(0.4) : Theme.stroke))
        .frame(maxWidth: 640)
    }
}
