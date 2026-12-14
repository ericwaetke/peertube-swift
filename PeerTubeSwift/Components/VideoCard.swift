import ComposableArchitecture
import Dependencies
import FontKit
import SwiftUI
import TubeSDK

enum VideoCardVariant {
  case large
  case medium
  case small

  var videoCardWidth: CGFloat {
    switch self {
    case .small: .infinity
    case .medium: 300
    case .large: .infinity
    }
  }

  var titleSize: CGFloat {
    switch self {
    case .small, .medium: 20
    case .large: 22
    }
  }
  var titleFont: Font {
    switch self {
    case .small, .medium:
      CustomFont.fjallaOne.swiftUIFont(size: self.titleSize, relativeTo: .title3)
    case .large: CustomFont.fjallaOne.swiftUIFont(size: self.titleSize, relativeTo: .title2)
    }
  }

  var durationFont: Font {
    switch self {
    case .small: CustomFont.inclusiveSansRegular.swiftUIFont(size: 13, relativeTo: .footnote)
    case .medium, .large:
      CustomFont.inclusiveSansRegular.swiftUIFont(size: 15, relativeTo: .subheadline)
    }
  }
}

@Reducer
struct VideoCardFeature {
  @ObservableState
  struct State: Equatable, Identifiable {
    var variant: VideoCardVariant
    var id: String
    var videoUUID: String?
    var videoName: String
    var videoThumbnailUrl: String?
    var videoDuration: Int?
    var videoCurrentTime: Int?
    var videoPublishDate: Date?
    var videoViews: Int?
    var channelDisplayName: String
    var channelAvatarUrl: String?
    var channelId: String?
    var channelDescription: String?
    var instanceDisplayHost: String
    var instanceDisplayAvatarUrl: String?
    var userBadge: UserBadgeFeature.State
    var videoRow: VideoRow?

    var loading: Bool = false
  }

  enum Action {
    case videoTapped
    case userBadge(UserBadgeFeature.Action)
    case delegate(Delegate)

    @CasePathable enum Delegate: Equatable {
      case videoTapped
      case openChannel
    }
  }

  var body: some ReducerOf<Self> {
    Scope(state: \.userBadge, action: \.userBadge) {
      UserBadgeFeature()
    }
    Reduce { state, action in
      switch action {
      case .videoTapped:
        return .send(.delegate(.videoTapped))
      case .userBadge(.openChannel):
        return .send(.delegate(.openChannel))
      case .userBadge:
        return .none
      case .delegate:
        return .none
      }
    }
  }
}

extension VideoCardFeature.State {
  init(row: VideoRow, variant: VideoCardVariant) {
    self.variant = variant
    self.id = row.video.id.uuidString
    self.videoUUID = row.video.id.uuidString
    self.videoName = row.video.name
    self.videoThumbnailUrl = row.video.thumbnailUrl
    self.videoDuration = row.video.duration
    self.videoCurrentTime = row.video.currentTime
    self.videoPublishDate = row.video.publishDate
    self.videoViews = row.video.views
    self.channelDisplayName = row.channel?.name ?? "unknown"
    self.channelAvatarUrl = row.channel?.avatarUrl
    self.channelId = row.channel.map { "\($0.name)@\(row.instance?.host ?? "")" }
    self.channelDescription = row.channel?.description
    self.instanceDisplayHost = row.instance?.host ?? ""
    self.instanceDisplayAvatarUrl = row.instance?.avatarUrl
    self.userBadge = UserBadgeFeature.State(
      variant: variant == .small ? .tiny : variant == .medium ? .small : .medium,
      avatarUrl: row.channel?.avatarUrl ?? "",
      channelDisplayName: row.channel?.name ?? "unknown",
      instanceDisplayName: row.instance?.host ?? "",
      instanceIconUrl: row.instance?.avatarUrl ?? ""
    )
    self.videoRow = row
  }
}

struct VideoCardView: View {
  let store: StoreOf<VideoCardFeature>

  @Dependency(\.peertubeOrchestrator) var peertubeOrchestrator
  @Dependency(\.defaultDatabase) var database

  let hourStyle = Duration.TimeFormatStyle(pattern: .hourMinuteSecond(padHourToLength: 1))
  let minuteStyle = Duration.TimeFormatStyle(pattern: .minuteSecond(padMinuteToLength: 1))
  let secondStyle = Duration.TimeFormatStyle(pattern: .minuteSecond(padMinuteToLength: 2))

  @ViewBuilder
  private var videoThumbnail: some View {
    if let thumbnailUrl = store.videoThumbnailUrl,
      let url = URL(string: thumbnailUrl)
    {
      ZStack(alignment: .topLeading) {
        AsyncImage(url: url) { image in
          image.resizable()
        } placeholder: {
          Color.secondary
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 100, maxHeight: .infinity)
        .clipShape(.rect(cornerRadius: 8))
        .overlay(
          RoundedRectangle(cornerRadius: 8)
            .stroke(.separator, lineWidth: 0.3)
        )
        .task {
          try? await peertubeOrchestrator.cacheImageIfNeeded(thumbnailUrl, database)
        }

        VStack(alignment: .leading) {
          Spacer()
          HStack {
            Spacer()
            if let durationInt = store.videoDuration {
              Text(
                Duration
                  .seconds(durationInt)
                  .formatted(
                    durationInt > 3_600 ? hourStyle : durationInt > 60 ? minuteStyle : secondStyle
                  )
              )
              .font(self.store.state.variant.durationFont)
              .padding(.horizontal, 4)
              .padding(.vertical, 2)
              .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 4))
              .padding(8)
            }
          }
        }

        if let duration = store.videoDuration,
          let currentTime = store.videoCurrentTime,
          duration > 0, currentTime > 0
        {
          VStack {
            Spacer()
            GeometryReader { geometry in
              Rectangle()
                .fill(Color.accentColor)
                .frame(
                  width: geometry.size.width
                    * CGFloat(min(Double(currentTime) / Double(duration), 1.0))
                )
            }
            .frame(height: 4)
          }
          .clipShape(.rect(cornerRadius: 8))
        }
      }
      .aspectRatio(16 / 9, contentMode: .fit)
    } else {
      Color.secondary
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 100, maxHeight: .infinity)
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 8))
    }
  }

  @ViewBuilder
  private var videoDetails: some View {
    HStack(alignment: .top) {
      VStack(alignment: .leading, spacing: 4) {

        Text(store.videoName)
          .font(store.state.variant.titleFont)
          .lineLimit(2)

        if store.state.variant == .small {
          UserBadge(
            store: store.scope(state: \.userBadge, action: \.userBadge)
          )
          .onTapGesture { store.send(.userBadge(.openChannel)) }

          ViewsAndDate(
            views: store.state.videoViews, videoPublishDate: store.state.videoPublishDate,
            unitStyle: store.state.variant != .small ? .full : .short)
        } else {
          ViewsAndDate(
            views: store.state.videoViews, videoPublishDate: store.state.videoPublishDate,
            unitStyle: store.state.variant != .small ? .full : .short)
          UserBadge(
            store: store.scope(state: \.userBadge, action: \.userBadge)
          )
          .onTapGesture { store.send(.userBadge(.openChannel)) }
        }

      }
      Spacer()
    }
    .padding(.horizontal, 8)
  }

  var body: some View {
    if store.loading {
      VideoCardSkeletonView(variant: store.state.variant)
    } else {
      switch store.state.variant {
      case .small:
        HStack(spacing: 6) {
          videoThumbnail
            .padding(.trailing, 8)

          videoDetails
        }
        .padding(8)
        .onTapGesture { store.send(.videoTapped) }
      case .medium, .large:
        VStack {
          videoThumbnail

          videoDetails
        }
        .padding(8)
        .frame(width: store.state.variant.videoCardWidth)
        .onTapGesture { store.send(.videoTapped) }
      }
    }
  }
}

struct VideoCardSkeletonView: View {
  var variant: VideoCardVariant = .medium

  private var thumbnail: some View {
    RoundedRectangle(cornerRadius: 12)
      .fill(Color.Backgrounds.card)
      .skeletonShine()
      .aspectRatio(16 / 9, contentMode: .fit)
      .frame(minWidth: 0, maxWidth: .infinity, minHeight: 100, maxHeight: .infinity)
  }

  private var details: some View {
    HStack(alignment: .top) {
      VStack(alignment: .leading, spacing: 4) {
        RoundedRectangle(cornerRadius: 12)
          .fill(Color.Backgrounds.card)
          .frame(height: variant.titleSize)
          .containerRelativeFrame(.horizontal) { length, _ in
            CGFloat.random(in: 0.5...1) * length
          }
          .skeletonShine()

        RoundedRectangle(cornerRadius: 12)
          .fill(Color.Backgrounds.card)
          .frame(height: 12)
          .containerRelativeFrame(.horizontal) { length, _ in
            CGFloat.random(in: 0.1...0.3) * length
          }
          .skeletonShine()

        RoundedRectangle(cornerRadius: 12)
          .fill(Color.Backgrounds.card)
          .frame(height: 12)
          .containerRelativeFrame(.horizontal) { length, _ in
            CGFloat.random(in: 0.3...0.7) * length
          }
          .skeletonShine()
      }
      Spacer()
    }
    .padding(.horizontal, 8)
  }

  var body: some View {
    switch variant {
    case .small:
      HStack(spacing: 6) {
        thumbnail
          .padding(.trailing, 8)

        details
      }
      .padding(8)
    case .medium, .large:
      VStack {
        thumbnail

        details
      }
      .padding(8)
      .frame(width: variant.videoCardWidth)
    }
  }
}

#Preview {
  ScrollView {
    VStack {
      VideoCardView(
        store: Store(
          initialState: VideoCardFeature.State(
            variant: .large,
            id: "preview",
            videoUUID: "preview-uuid",
            videoName: "Sample Video",
            videoThumbnailUrl: "https://picsum.photos/400/225",
            videoDuration: 3600,
            videoCurrentTime: nil,
            videoPublishDate: Date().addingTimeInterval(-86400),
            videoViews: 420,
            channelDisplayName: "Test Channel",
            channelAvatarUrl: "https://picsum.photos/40",
            channelId: "test@peertube.example.com",
            channelDescription: nil,
            instanceDisplayHost: "peertube.example.com",
            instanceDisplayAvatarUrl: "https://picsum.photos/40",
            userBadge: UserBadgeFeature.State(
              variant: .medium,
              avatarUrl: "https://picsum.photos/40",
              channelDisplayName: "Test Channel",
              instanceDisplayName: "peertube.example.com",
              instanceIconUrl: "https://picsum.photos/40"
            ),
            videoRow: nil,
            loading: true
          ),
          reducer: { VideoCardFeature() }
        )
      )
      VideoCardView(
        store: Store(
          initialState: VideoCardFeature.State(
            variant: .medium,
            id: "preview",
            videoUUID: "preview-uuid",
            videoName: "Sample Video",
            videoThumbnailUrl: "https://picsum.photos/400/225",
            videoDuration: 3600,
            videoCurrentTime: nil,
            videoPublishDate: Date().addingTimeInterval(-86400),
            videoViews: 420,
            channelDisplayName: "Test Channel",
            channelAvatarUrl: "https://picsum.photos/40",
            channelId: "test@peertube.example.com",
            channelDescription: nil,
            instanceDisplayHost: "peertube.example.com",
            instanceDisplayAvatarUrl: "https://picsum.photos/40",
            userBadge: UserBadgeFeature.State(
              variant: .small,
              avatarUrl: "https://picsum.photos/40",
              channelDisplayName: "Test Channel",
              instanceDisplayName: "peertube.example.com",
              instanceIconUrl: "https://picsum.photos/40"
            ),
          ),
          reducer: { VideoCardFeature() }
        )
      )
      VideoCardView(
        store: Store(
          initialState: VideoCardFeature.State(
            variant: .small,
            id: "preview",
            videoUUID: "preview-uuid",
            videoName: "Sample Video",
            videoThumbnailUrl: "https://picsum.photos/400/225",
            videoDuration: 3600,
            videoCurrentTime: nil,
            videoPublishDate: Date().addingTimeInterval(-2_592_000),
            videoViews: 420,
            channelDisplayName: "Test Channel",
            channelAvatarUrl: "https://picsum.photos/40",
            channelId: "test@peertube.example.com",
            channelDescription: nil,
            instanceDisplayHost: "peertube.example.com",
            instanceDisplayAvatarUrl: "https://picsum.photos/40",
            userBadge: UserBadgeFeature.State(
              variant: .tiny,
              avatarUrl: "https://picsum.photos/40",
              channelDisplayName: "Test Channel",
              instanceDisplayName: "peertube.example.com",
              instanceIconUrl: "https://picsum.photos/40"
            ),
            videoRow: nil
          ),
          reducer: { VideoCardFeature() }
        )
      )
    }
  }
}
