import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var state: AppState
    @State private var selected: AppState.HistoryItem?

    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 8)]

    var body: some View {
        NavigationStack {
            Group {
                if state.history.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.on.rectangle").font(.largeTitle).foregroundStyle(.secondary)
                        Text("还没有生成记录").font(.headline)
                        Text("生成一张图后会出现在这里，存在本机。").font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(state.history) { item in
                                Button { selected = item } label: { thumbnail(item) }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button("删除", role: .destructive) { state.deleteHistory(item) }
                                    }
                            }
                        }
                        .padding(8)
                    }
                }
            }
            .navigationTitle("历史")
            .toolbar {
                if !state.history.isEmpty {
                    Button("清空", role: .destructive) { state.clearHistory() }
                }
            }
            .sheet(item: $selected) { item in
                HistoryDetail(item: item)
                    .environmentObject(state)
            }
        }
    }

    @ViewBuilder
    private func thumbnail(_ item: AppState.HistoryItem) -> some View {
        if let name = item.files.first,
           let image = UIImage(contentsOfFile: state.imageURL(named: name).path) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 110, height: 110)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.secondary.opacity(0.15))
                .frame(width: 110, height: 110)
                .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
        }
    }
}

struct HistoryDetail: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    let item: AppState.HistoryItem

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(item.files, id: \.self) { name in
                        if let image = UIImage(contentsOfFile: state.imageURL(named: name).path) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    Text(item.prompt).font(.footnote)
                    Text("\(item.width)×\(item.height) · \(item.steps) 步 · seed \(item.seed) · \(item.date.formatted(date: .numeric, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("详情")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
