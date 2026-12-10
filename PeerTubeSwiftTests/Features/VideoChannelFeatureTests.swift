//
//  VideoChannelFeatureTests.swift
//  PeerTubeSwiftTests
//

import ComposableArchitecture
import Foundation
import GRDB
import SQLiteData
import Testing
import TubeSDK

@testable import PeerTubeSwift

/// Reads the shared client from the same in-memory storage channel features use.
private struct SharedClientReader {
  @Shared(.inMemory("client")) var client: TubeSDKClient = try! TubeSDKClient(
    scheme: "https", host: "peertube.wtf")

  func read() -> TubeSDKClient { client }
}

/// Captures requests issued by fake `TubeTransport`s.
private final class RequestRecorder: @unchecked Sendable {
  private let lock = NSLock()
  private var recorded: [(host: String?, path: String?)] = []

  func record(_ request: URLRequest) {
    lock.lock()
    defer { lock.unlock() }
    recorded.append((request.url?.host, request.url?.path))
  }

  var requests: [(host: String?, path: String?)] {
    lock.lock()
    defer { lock.unlock() }
    return recorded
  }
}

/// A full page of videos so the reducer keeps `hasMoreVideos` true for pagination.
private func videosResponseData(host: String, count: Int = 15) -> Data {
  let videos = (1...count).map { index in
    let uuid = String(format: "00000000-0000-0000-0000-%012d", index)
    return """
      {"id":\(index),"uuid":"\(uuid)","name":"Remote Video \(index)","duration":120,"channel":{"id":1,"name":"handle","host":"\(host)","displayName":"Handle","url":"https://\(host)/c/handle"}}
      """
  }
  return Data("{\"total\":\(count),\"data\":[\(videos.joined(separator: ","))]}".utf8)
}

extension BaseSuite {
  @MainActor
  @Suite struct VideoChannelFeatureTests {
    /// A remote channel still starts on the home instance; federation decides
    /// whether that request succeeds. The channel's own instance is only a fallback.
    @Test func remoteChannelPrefersHomeClient() async {
      let remoteHost = "remote.example"

      let store = TestStore(
        initialState: VideoChannelFeature.State(host: remoteHost),
        reducer: { VideoChannelFeature() }
      ) {
        $0.defaultInMemoryStorage = InMemoryStorage()
      }

      #expect(store.state.apiClient.instance.host == "peertube.wtf")
      #expect(store.state.remoteClient.instance.host == remoteHost)
    }

    /// A channel on the user's home instance keeps the authenticated shared client.
    @Test func homeChannelKeepsSharedApiClient() async {
      let homeHost = "peertube.wtf"
      var sharedClient: TubeSDKClient?

      let store = TestStore(
        initialState: {
          sharedClient = SharedClientReader().read()
          return VideoChannelFeature.State(host: homeHost)
        }(),
        reducer: { VideoChannelFeature() }
      ) {
        $0.defaultInMemoryStorage = InMemoryStorage()
      }

      #expect(store.state.apiClient === sharedClient)
    }

    /// When the home instance can serve the channel, no request goes to the
    /// channel's own instance.
    @Test func homeSuccessDoesNotContactRemoteInstance() async {
      let remoteHost = "remote.example"
      let recorder = RequestRecorder()
      let homeTransport = TubeTransport { request in
        recorder.record(request)
        return (
          videosResponseData(host: remoteHost),
          HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        )
      }
      let remoteTransport = TubeTransport { request in
        recorder.record(request)
        throw URLError(.badServerResponse)
      }

      var state = VideoChannelFeature.State(
        host: remoteHost,
        videoDetails: TubeSDK.VideoDetails(
          channel: TubeSDK.VideoChannel(name: "handle", host: remoteHost)
        )
      )
      state.apiClient = try! TubeSDKClient(
        scheme: "https", host: "peertube.wtf", token: nil, transport: homeTransport
      )
      state.remoteClient = try! TubeSDKClient(
        scheme: "https", host: remoteHost, token: nil, transport: remoteTransport
      )

      let store = TestStore(initialState: state) {
        VideoChannelFeature()
      } withDependencies: {
        $0.defaultInMemoryStorage = InMemoryStorage()
      }
      store.exhaustivity = .off

      await store.send(.loadVideos)
      await store.receive(\.finishLoadingVideos)

      #expect(recorder.requests.count == 1)
      #expect(recorder.requests.first?.host == "peertube.wtf")
      #expect(store.state.apiClient.instance.host == "peertube.wtf")
      #expect(store.state.videos.first?.name == "Remote Video 1")
    }

    /// A home instance that cannot federate the channel falls back to the
    /// channel's own instance, and subsequent pages stay there.
    @Test func homeFailureFallsBackToChannelInstance() async {
      let remoteHost = "remote.example"
      let recorder = RequestRecorder()
      let homeTransport = TubeTransport { request in
        recorder.record(request)
        throw URLError(.badServerResponse)
      }
      let remoteTransport = TubeTransport { request in
        recorder.record(request)
        return (
          videosResponseData(host: remoteHost),
          HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        )
      }

      var state = VideoChannelFeature.State(
        host: remoteHost,
        videoDetails: TubeSDK.VideoDetails(
          channel: TubeSDK.VideoChannel(name: "handle", host: remoteHost)
        )
      )
      state.apiClient = try! TubeSDKClient(
        scheme: "https", host: "peertube.wtf", token: nil, transport: homeTransport
      )
      state.remoteClient = try! TubeSDKClient(
        scheme: "https", host: remoteHost, token: nil, transport: remoteTransport
      )

      let store = TestStore(initialState: state) {
        VideoChannelFeature()
      } withDependencies: {
        $0.defaultInMemoryStorage = InMemoryStorage()
      }
      store.exhaustivity = .off

      await store.send(.loadVideos)
      await store.receive(\.apiFallbackUsed)
      await store.receive(\.finishLoadingVideos)

      #expect(recorder.requests.count == 2)
      #expect(recorder.requests[0].host == "peertube.wtf")
      #expect(recorder.requests[1].host == remoteHost)
      #expect(
        recorder.requests[1].path
          == "/api/v1/video-channels/handle@\(remoteHost)/videos"
      )
      #expect(store.state.apiClient.instance.host == remoteHost)
      #expect(store.state.videos.first?.name == "Remote Video 1")

      // Pagination must not retry the home instance once fallback has happened.
      await store.send(
        .loadMoreVideosIfNeeded(currentItemId: "00000000-0000-0000-0000-000000000015")
      )
      await store.receive(\.finishLoadingVideos)

      #expect(recorder.requests.count == 3)
      #expect(recorder.requests.last?.host == remoteHost)
    }

    /// If neither instance can serve the channel, keep the home client as the
    /// preferred one so a later visit can retry federation.
    @Test func failedFetchesKeepHomeClientAndEmptyList() async {
      let remoteHost = "remote.example"
      let recorder = RequestRecorder()
      let failingTransport = TubeTransport { request in
        await recorder.record(request)
        throw URLError(.badServerResponse)
      }

      var state = VideoChannelFeature.State(
        host: remoteHost,
        videoDetails: TubeSDK.VideoDetails(
          channel: TubeSDK.VideoChannel(name: "handle", host: remoteHost)
        )
      )
      state.apiClient = try! TubeSDKClient(
        scheme: "https", host: "peertube.wtf", token: nil, transport: failingTransport
      )
      state.remoteClient = try! TubeSDKClient(
        scheme: "https", host: remoteHost, token: nil, transport: failingTransport
      )

      let store = TestStore(initialState: state) {
        VideoChannelFeature()
      } withDependencies: {
        $0.defaultInMemoryStorage = InMemoryStorage()
      }
      store.exhaustivity = .off

      await store.send(.loadVideos)
      await store.receive(\.finishLoadingVideos)

      #expect(recorder.requests.count == 2)
      #expect(store.state.apiClient.instance.host == "peertube.wtf")
      #expect(store.state.videos.isEmpty)
    }

    @Test func loadChannelFromRowLoadsSubscriptionStateIntoChannelPreview() async throws {
      let remoteHost = "remote.example"
      let database = try appDatabase()
      try await database.write { db in
        try db.execute(
          sql: """
            INSERT INTO "instances" ("host", "scheme") VALUES ('remote.example', 'https');
            INSERT INTO "videoChannels" ("id", "name", "instanceID")
              VALUES ('alice@remote.example', 'Alice', 'remote.example');
            INSERT INTO "peertubeSubscriptions" ("channelID", "notifyOnNewVideo")
              VALUES ('alice@remote.example', 1);
            """)
      }

      let failingTransport = TubeTransport { _ in
        throw URLError(.badServerResponse)
      }

      var state = VideoChannelFeature.State(host: remoteHost)
      state.apiClient = try! TubeSDKClient(
        scheme: "https", host: "peertube.wtf", token: nil, transport: failingTransport
      )
      state.remoteClient = try! TubeSDKClient(
        scheme: "https", host: remoteHost, token: nil, transport: failingTransport
      )
      state.channelPreview.$client.withLock {
        $0 = try! TubeSDKClient(
          scheme: "https", host: "peertube.wtf", token: nil, transport: failingTransport)
      }

      let store = TestStore(initialState: state) {
        VideoChannelFeature()
      } withDependencies: {
        $0.defaultDatabase = database
        $0.defaultInMemoryStorage = InMemoryStorage()
        $0.peertubeOrchestrator.syncInstanceInfo = { host, _ in
          Instance(host: host, scheme: "https")
        }
      }
      store.exhaustivity = .off

      await store.send(
        .loadChannelFromRow(
          channelId: "alice@\(remoteHost)", channelName: "Alice", avatarUrl: nil,
          bannerUrl: nil, description: nil, host: remoteHost))
      await store.receive(\.channelDetailsLoaded)
      await store.receive(\.channelPreview.subscriptionStateLoaded)

      #expect(store.state.channelPreview.isSubscribedToChannel == true)

      await store.receive(\.channelPreview.notificationBell.setToggleState, true)
      await store.finish()

      #expect(store.state.channelPreview.notificationBell.isOn == true)
    }
  }
}
