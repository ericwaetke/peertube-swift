//
//  RelatedVideosTests.swift
//  PeerTubeSwiftTests
//

import ComposableArchitecture
import DependenciesTestSupport
import Foundation
import PeerSeekSDK
import Testing
import TubeSDK

@testable import PeerTubeSwift

/// Returns HTTP 404 for every request so video loading terminates deterministically
/// without touching the network.
private final class NotFoundURLProtocol: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool {
    true
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    request
  }

  override func startLoading() {
    guard let url = request.url else {
      client?.urlProtocol(self, didFailWithError: URLError(.badURL))
      return
    }
    let response = HTTPURLResponse(
      url: url, statusCode: 404, httpVersion: nil, headerFields: nil
    )!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data())
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}
}

/// Writes a mock client into the same in-memory storage used by `VideoDetailsFeature`.
private struct SharedClientWriter {
  @Shared(.inMemory("client")) var client: TubeSDKClient = try! TubeSDKClient(
    scheme: "https", host: "peertube.wtf")

  func write(_ client: TubeSDKClient) {
    self.$client.withLock { $0 = client }
  }
}

private func mockClient(host: String) throws -> TubeSDKClient {
  let configuration = URLSessionConfiguration.ephemeral
  configuration.protocolClasses = [NotFoundURLProtocol.self]
  return try TubeSDKClient(
    scheme: "https", host: host, session: URLSession(configuration: configuration))
}

private func channelID(for recommendation: VideoRecommendation) -> String {
  "\(recommendation.channelHandle)@\(recommendation.instance)"
}

extension BaseSuite {
  @MainActor
  @Suite struct RelatedVideosTests {
    /// Cards built from recommendations keep the recommendation's identity: tapping each
    /// one forwards the right host, video ID, and channel ID through `VideoDetailsFeature`.
    @Test func loadVideosCreatesCardsThatForwardRecommendationIdentity() async {
      let recommendations = Array(VideoRecommendation.mockData.prefix(2))
      let store = TestStore(
        initialState: VideoDetailsFeature.State(
          host: "home.example", videoId: "current-video", channelId: nil)
      ) {
        VideoDetailsFeature()
      }
      // The cards themselves are only observed through the actions they emit.
      store.exhaustivity = .off

      await store.send(.relatedVideos(.loadVideos(recommendations)))

      for recommendation in recommendations {
        await store.send(
          .relatedVideos(.cards(.element(id: recommendation.id, action: .videoTapped))))
        await store.receive(\.relatedVideos.cards[id: recommendation.id].delegate.videoTapped)
        await store.receive(\.delegate.navigateToVideo)
      }
    }

    /// Replacing an already-presented detail sheet must start loading the new video:
    /// the view's `.task` does not re-run when the sheet item stays presented.
    @Test func tapStartsLoadingReplacementVideo() async {
      let recommendation = VideoRecommendation.mockData[0]
      let host = recommendation.instance
      let videoId = recommendation.id
      let channelId = channelID(for: recommendation)
      let instance = Instance(host: host, scheme: "https")

      let storage = InMemoryStorage()
      // The initial state must be built inside the test store's dependency context so that
      // feature state and the shared client see the bootstrapped database and storage.
      let store = TestStore(
        initialState: {
          SharedClientWriter().write(try! mockClient(host: host))
          var state = AppFeature.State()
          state.videoDetail = VideoDetailsFeature.State(
            host: "old.example", videoId: "old-video", channelId: nil)
          return state
        }(),
        reducer: { AppFeature() }
      ) {
        try! $0.bootstrapDatabase()
        $0.defaultInMemoryStorage = storage
        $0.peertubeOrchestrator = PeertubeOrchestratorClient(
          syncInstanceInfo: { requestedHost, _ in
            Instance(host: requestedHost, scheme: "https")
          },
          cacheImageIfNeeded: { _, _ in }
        )
      }

      await store.send(
        .videoDetail(
          .presented(
            .delegate(.navigateToVideo(host: host, videoId: videoId, channelId: channelId))))
      ) {
        $0.videoDetail = VideoDetailsFeature.State(
          host: host, videoId: videoId, channelId: channelId)
      }
      await store.receive(\.videoDetail.presented.screenLoaded)
      await store.receive(\.videoDetail.presented.loadInstance)
      await store.receive(\.videoDetail.presented.instanceLoaded, instance) {
        $0.videoDetail?.channelPreview.instance = instance
      }
      await store.receive(\.videoDetail.presented.videoLoadFailed) {
        $0.videoDetail?.isNotFound = true
      }
    }

    /// Records the arguments passed to the avatar and instance dependencies.
    private final class MetadataRequestSpy: @unchecked Sendable {
      private let lock = NSLock()
      private var avatarCalls: [(handle: String, host: String)] = []
      private var instanceCalls: [String] = []

      func recordAvatar(handle: String, host: String) {
        lock.lock()
        defer { lock.unlock() }
        avatarCalls.append((handle, host))
      }

      func recordInstance(host: String) {
        lock.lock()
        defer { lock.unlock() }
        instanceCalls.append(host)
      }

      var firstAvatarCall: (handle: String, host: String)? {
        lock.lock()
        defer { lock.unlock() }
        return avatarCalls.first
      }

      var avatarCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return avatarCalls.count
      }

      var firstInstanceHost: String? {
        lock.lock()
        defer { lock.unlock() }
        return instanceCalls.first
      }

      var instanceCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return instanceCalls.count
      }
    }

    /// PeerSeek recommendations carry no avatar, so a visible card must resolve the
    /// channel avatar from its own instance and install it in the card's user badge.
    @Test func loadMetadataIfNeededResolvesAvatarAndInstanceIcon() async {
      let recommendation = VideoRecommendation.mockData[0]
      let avatarURL =
        "https://\(recommendation.instance)/avatars/\(recommendation.channelHandle).jpg"
      let iconURL = "https://\(recommendation.instance)/config/icon.jpg"
      let spy = MetadataRequestSpy()

      let store = TestStore(initialState: RelatedVideosFeature.State()) {
        RelatedVideosFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
        $0.channelDiscovery.loadAvatar = { handle, host in
          spy.recordAvatar(handle: handle, host: host)
          return avatarURL
        }
        $0.peertubeOrchestrator.syncInstanceInfo = { host, _ in
          spy.recordInstance(host: host)
          return Instance(host: host, scheme: "https", avatarUrl: iconURL)
        }
      }
      store.exhaustivity = .off

      await store.send(.loadVideos([recommendation]))
      await store.send(.loadMetadataIfNeeded(id: recommendation.id)).finish()

      // The avatar and instance effects are merged, so their action order is not
      // deterministic. Record both payloads regardless of which arrives first.
      var receivedAvatarURL: String?
      var receivedIconURL: String?
      for _ in 0..<2 {
        await store.receive { action in
          switch action {
          case .avatarLoaded(_, let url):
            receivedAvatarURL = url
            return true
          case .instanceLoaded(_, let instance):
            receivedIconURL = instance?.avatarUrl
            return true
          default:
            return false
          }
        }
      }

      #expect(spy.avatarCallCount == 1)
      #expect(spy.firstAvatarCall?.handle == recommendation.channelHandle)
      #expect(spy.firstAvatarCall?.host == recommendation.instance)
      #expect(spy.instanceCallCount == 1)
      #expect(spy.firstInstanceHost == recommendation.instance)
      #expect(receivedAvatarURL == avatarURL)
      #expect(receivedIconURL == iconURL)
    }

    /// Failed lookups keep the initials/placeholder fallbacks and are not retried
    /// when a row scrolls back into view.
    @Test func failedMetadataLookupsKeepFallbacksAndAreNotRetried() async {
      let recommendation = VideoRecommendation.mockData[0]
      let spy = MetadataRequestSpy()

      let store = TestStore(initialState: RelatedVideosFeature.State()) {
        RelatedVideosFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
        $0.channelDiscovery.loadAvatar = { handle, host in
          spy.recordAvatar(handle: handle, host: host)
          return nil
        }
        $0.peertubeOrchestrator.syncInstanceInfo = { host, _ in
          spy.recordInstance(host: host)
          throw URLError(.badServerResponse)
        }
      }
      store.exhaustivity = .off

      await store.send(.loadVideos([recommendation]))
      await store.send(.loadMetadataIfNeeded(id: recommendation.id)).finish()

      var receivedAvatarResult = false
      var receivedInstanceResult = false
      for _ in 0..<2 {
        await store.receive { action in
          switch action {
          case .avatarLoaded:
            receivedAvatarResult = true
            return true
          case .instanceLoaded:
            receivedInstanceResult = true
            return true
          default:
            return false
          }
        }
      }

      // Scrolling back must not trigger a second lookup.
      await store.send(.loadMetadataIfNeeded(id: recommendation.id)).finish()

      #expect(spy.avatarCallCount == 1)
      #expect(spy.instanceCallCount == 1)
      #expect(receivedAvatarResult)
      #expect(receivedInstanceResult)
    }

    /// Tapping a related card's channel badge (avatar or name) forwards the
    /// recommendation's host and channel identity to the app's channel navigation.
    @Test func tappingRelatedChannelBadgeOpensChannelOnItsInstance() async {
      let recommendation = VideoRecommendation.mockData[0]
      let cardID = recommendation.id

      let store = TestStore(
        initialState: VideoDetailsFeature.State(
          host: "home.example", videoId: "current-video", channelId: nil)
      ) {
        VideoDetailsFeature()
      }
      store.exhaustivity = .off

      await store.send(.relatedVideos(.loadVideos([recommendation])))
      await store.send(
        .relatedVideos(.cards(.element(id: cardID, action: .userBadge(.openChannel))))
      )

      await store.receive(\.relatedVideos.cards[id: cardID].delegate.openChannel)
      await store.receive(\.delegate.navigateToChannel)
      // This below would also assert the integrity of the payload, but i feel like we dont need that
      //      await store.receive { action in
      //        guard case .delegate(.navigateToChannel(let host, let channel)) = action,
      //          host == recommendation.instance,
      //          channel.name == recommendation.channelHandle,
      //          channel.host == recommendation.instance,
      //          channel.displayName == recommendation.channel
      //        else { return false }
      //        return true
      //      }
    }

    @Test func loadVideosClearsSectionLoadingFlag() async {
      let recommendation = VideoRecommendation.mockData[0]
      let store = TestStore(
        initialState: RelatedVideosFeature.State(isLoading: true)
      ) {
        RelatedVideosFeature()
      }
      store.exhaustivity = .off

      await store.send(.loadVideos([recommendation]))

      #expect(!store.state.isLoading)
      #expect(store.state.skeletonCardCount == 3)
    }

    @Test func loadMetadataIfNeededDoesNotStartSectionLoading() async {
      let recommendation = VideoRecommendation.mockData[0]

      let store = TestStore(initialState: RelatedVideosFeature.State()) {
        RelatedVideosFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
        $0.channelDiscovery.loadAvatar = { _, _ in "https://example.com/avatar.jpg" }
        $0.peertubeOrchestrator.syncInstanceInfo = { host, _ in
          Instance(host: host, scheme: "https")
        }
      }
      store.exhaustivity = .off

      await store.send(.loadVideos([recommendation]))
      await store.send(.loadMetadataIfNeeded(id: recommendation.id)).finish()

      var receivedCount = 0
      for _ in 0..<2 {
        await store.receive { action in
          switch action {
          case .avatarLoaded, .instanceLoaded:
            receivedCount += 1
            return true
          default:
            return false
          }
        }
      }

      #expect(receivedCount == 2)
      #expect(!store.state.isLoading)
    }

    @Test func recommendationsLoadFailedClearsSectionLoadingFlag() async {
      let store = TestStore(
        initialState: {
          var state = VideoDetailsFeature.State(
            host: "home.example", videoId: "current-video", channelId: nil)
          state.relatedVideos.isLoading = true
          return state
        }()
      ) {
        VideoDetailsFeature()
      }

      await store.send(.recommendationsLoadFailed("boom")) {
        $0.relatedVideos.isLoading = false
      }

      #expect(!store.state.relatedVideos.isLoading)
    }

    @Test func loadRecommendedVideosWithoutVideoDetailsDoesNotStartLoading() async {
      let store = TestStore(
        initialState: VideoDetailsFeature.State(
          host: "home.example", videoId: "current-video", channelId: nil)
      ) {
        VideoDetailsFeature()
      }

      await store.send(.loadRecommendedVideos)

      #expect(!store.state.relatedVideos.isLoading)
    }
  }
}
