import ComposableArchitecture
import Foundation
import Testing
import TubeSDK

@testable import PeerTubeSwift

extension BaseSuite {
  @MainActor
  @Suite struct WatchHistoryNavigationTests {
    private func makeRow() -> VideoRow {
      let host = "example.com"
      let channel = VideoChannel(
        id: "alice@example.com",
        name: "Alice",
        instanceID: host
      )
      let video = Video(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
        channelID: channel.id,
        instanceID: host,
        name: "Watched video",
        publishDate: Date(timeIntervalSince1970: 1_000),
        duration: 600,
        currentTime: 30,
        views: 10,
        comments: 0,
        likes: 1,
        dislikes: 0,
        thumbnailUrl: nil
      )
      return VideoRow(
        video: video,
        channel: channel,
        instance: Instance(host: host, scheme: "https")
      )
    }

    private func makeAuthClient() -> AuthClient {
      AuthClient(getSession: { nil }, saveSession: { _ in }, deleteSession: {})
    }

    private func makeWatchHistoryClient() -> WatchHistoryClient {
      WatchHistoryClient(loadDeviceHistory: { [] }, loadAccountHistory: { _ in [] })
    }

    @Test func cardVideoTapForwardsVideoRow() async {
      let row = makeRow()
      let store = TestStore(initialState: WatchHistoryFeature.State()) {
        WatchHistoryFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
        $0.watchHistoryClient = makeWatchHistoryClient()
        $0.defaultInMemoryStorage = InMemoryStorage()
      }
      store.exhaustivity = .off

      await store.send(.watchHistoryResponse([row]))
      await store.send(
        .cards(.element(id: row.video.id.uuidString, action: .delegate(.videoTapped)))
      )
      await store.receive(\.delegate.videoTapped, row)
    }

    @Test func cardChannelTapForwardsVideoRow() async {
      let row = makeRow()
      let store = TestStore(initialState: WatchHistoryFeature.State()) {
        WatchHistoryFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
        $0.watchHistoryClient = makeWatchHistoryClient()
        $0.defaultInMemoryStorage = InMemoryStorage()
      }
      store.exhaustivity = .off

      await store.send(.watchHistoryResponse([row]))
      await store.send(
        .cards(.element(id: row.video.id.uuidString, action: .delegate(.openChannel)))
      )
      await store.receive(\.delegate.channelTapped, row)
    }

    @Test func profileViewForwardsVideoTap() async {
      let row = makeRow()
      let store = TestStore(initialState: ProfileTabViewFeature.State()) {
        ProfileTabViewFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
        $0.authClient = makeAuthClient()
        $0.watchHistoryClient = makeWatchHistoryClient()
        $0.defaultInMemoryStorage = InMemoryStorage()
      }

      await store.send(.watchHistory(.delegate(.videoTapped(row: row))))
      await store.receive(\.delegate.videoTapped, row)
    }

    @Test func profileViewForwardsChannelTap() async {
      let row = makeRow()
      let store = TestStore(initialState: ProfileTabViewFeature.State()) {
        ProfileTabViewFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
        $0.authClient = makeAuthClient()
        $0.watchHistoryClient = makeWatchHistoryClient()
        $0.defaultInMemoryStorage = InMemoryStorage()
      }

      await store.send(.watchHistory(.delegate(.channelTapped(row: row))))
      await store.receive(\.delegate.channelTapped, row)
    }

    @Test func showAllPushesWatchHistoryFeed() async {
      let store = TestStore(initialState: ProfileTabFeature.State()) {
        ProfileTabFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
        $0.authClient = makeAuthClient()
        $0.watchHistoryClient = makeWatchHistoryClient()
        $0.defaultInMemoryStorage = InMemoryStorage()
      }

      await store.send(.profileTabView(.showAllWatchHistoryButtonTapped)) {
        $0.path.append(.feed(FeedFeature.State(feedType: .watchHistory)))
      }
    }

    @Test func channelTapFromHistoryFeedPushesChannelDetails() async {
      let row = makeRow()
      let store = TestStore(initialState: ProfileTabFeature.State()) {
        ProfileTabFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
        $0.authClient = makeAuthClient()
        $0.watchHistoryClient = makeWatchHistoryClient()
        $0.defaultInMemoryStorage = InMemoryStorage()
      }
      store.exhaustivity = .off

      await store.send(.profileTabView(.showAllWatchHistoryButtonTapped))
      let feedID = store.state.path.ids.first!
      await store.send(.path(.element(id: feedID, action: .feed(.channelTapped(row: row)))))

      let pushedID = store.state.path.ids.last!
      #expect(store.state.path.count == 2)
      #expect(store.state.path[id: pushedID, case: \.feed] == nil)
      let channelState = store.state.path[id: pushedID, case: \.channelDetails]
      #expect(channelState?.host == "example.com")
      #expect(channelState?.channelName == "Alice")
    }

    @Test func channelTapFromStripPushesChannelDetails() async {
      let row = makeRow()
      let store = TestStore(initialState: ProfileTabFeature.State()) {
        ProfileTabFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
        $0.authClient = makeAuthClient()
        $0.watchHistoryClient = makeWatchHistoryClient()
        $0.defaultInMemoryStorage = InMemoryStorage()
      }
      store.exhaustivity = .off

      await store.send(.profileTabView(.delegate(.channelTapped(row: row))))

      let pushedID = store.state.path.ids.last!
      #expect(store.state.path.count == 1)
      #expect(store.state.path[id: pushedID, case: \.feed] == nil)
      let channelState = store.state.path[id: pushedID, case: \.channelDetails]
      #expect(channelState?.host == "example.com")
      #expect(channelState?.channelName == "Alice")
    }

    @Test func videoTapFromHistoryFeedOpensVideoDetail() async {
      let row = makeRow()
      let store = TestStore(initialState: AppFeature.State()) {
        AppFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
        $0.authClient = makeAuthClient()
        $0.watchHistoryClient = makeWatchHistoryClient()
        $0.defaultInMemoryStorage = InMemoryStorage()
      }
      store.exhaustivity = .off

      await store.send(.profileTab(.profileTabView(.showAllWatchHistoryButtonTapped)))
      let feedID = store.state.profileTab.path.ids.first!
      await store.send(
        .profileTab(.path(.element(id: feedID, action: .feed(.videoTapped(row: row)))))
      )

      #expect(store.state.videoDetail?.host == "example.com")
      #expect(store.state.videoDetail?.videoId == row.video.id.uuidString)
    }

    @Test func videoTapFromStripOpensVideoDetail() async {
      let row = makeRow()
      let store = TestStore(initialState: AppFeature.State()) {
        AppFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
        $0.authClient = makeAuthClient()
        $0.watchHistoryClient = makeWatchHistoryClient()
        $0.defaultInMemoryStorage = InMemoryStorage()
      }
      store.exhaustivity = .off

      await store.send(.profileTab(.profileTabView(.delegate(.videoTapped(row: row)))))

      #expect(store.state.videoDetail?.host == "example.com")
      #expect(store.state.videoDetail?.videoId == row.video.id.uuidString)
    }

    @Test func videoTapFromPushedChannelOpensVideoDetail() async {
      let row = makeRow()
      let store = TestStore(initialState: AppFeature.State()) {
        AppFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
        $0.authClient = makeAuthClient()
        $0.watchHistoryClient = makeWatchHistoryClient()
        $0.defaultInMemoryStorage = InMemoryStorage()
      }
      store.exhaustivity = .off

      await store.send(.profileTab(.profileTabView(.delegate(.channelTapped(row: row)))))
      let channelID = store.state.profileTab.path.ids.first!

      await store.send(
        .profileTab(
          .path(
            .element(
              id: channelID,
              action: .channelDetails(
                .delegate(
                  .navigateToVideo(host: "other.example", videoId: "video-42"))))))
      )

      #expect(store.state.videoDetail?.host == "other.example")
      #expect(store.state.videoDetail?.videoId == "video-42")
    }

    @Test func channelFromVideoDetailPushesChannelOnProfileTab() async {
      let row = makeRow()
      let store = TestStore(initialState: AppFeature.State()) {
        AppFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
        $0.authClient = makeAuthClient()
        $0.watchHistoryClient = makeWatchHistoryClient()
        $0.defaultInMemoryStorage = InMemoryStorage()
      }
      store.exhaustivity = .off

      await store.send(.selectedTabChanged(.profile))
      await store.send(.profileTab(.profileTabView(.delegate(.videoTapped(row: row)))))

      let channel = TubeSDK.VideoChannel(
        name: "alice", host: "example.com", displayName: "Alice"
      )
      await store.send(
        .videoDetail(
          .presented(.delegate(.navigateToChannel(host: "example.com", channel: channel)))
        )
      )
      await store.receive(\.navigateToChannelFromVideoDetail)

      #expect(store.state.profileTab.path.count == 1)
      guard let pushedID = store.state.profileTab.path.ids.last else { return }
      let channelState = store.state.profileTab.path[id: pushedID, case: \.channelDetails]
      #expect(channelState?.host == "example.com")
      #expect(channelState?.channelName == "alice")
    }
  }
}
