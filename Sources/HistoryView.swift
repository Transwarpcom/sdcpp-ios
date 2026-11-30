import SwiftUI
import AVKit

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
        if item.video {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.secondary.opacity(0.15))
                .frame(width: 110, height: 110)
                .overlay(
                    VStack(spacing: 4) {
                        Image(systemName: "film").font(.title2)
                        Text("\(item.files.count) 段").font(.caption2)
                    }
                    .foregroundStyle(.secondary)
                )
        } else if let name = item.files.first,
           let image = Downsample.thumbnail(at: state.imageURL(named: name), maxPixel: 220) {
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
                    if item.video, let name = item.files.first {
                        HistoryVideoPlayer(url: state.imageURL(named: name))
                            .frame(height: 300)
                    }
                    ForEach(item.files, id: \.self) { name in
                        if let image = UIImage(contentsOfFile: state.imageURL(named: name).path) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .contextMenu {
                                    Button("保存到相册") { PhotoSaver.save(image) }
                                    ShareLink(item: state.imageURL(named: name)) {
                                        Label("分享", systemImage: "square.and.arrow.up")
                                    }
                                }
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


enum Downsample {
    /// 按目标像素解码缩略图，避免整张大图进内存
    static func thumbnail(at url: URL, maxPixel: CGFloat) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else {
            return UIImage(contentsOfFile: url.path)
        }
        return UIImage(cgImage: cg)
    }
}


struct HistoryVideoPlayer: View {
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        Group {
            if let player {
                VideoPlayer(player: player).onAppear { player.play() }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { if player == nil { player = AVPlayer(url: url) } }
        .onDisappear { player?.pause() }
    }
}
