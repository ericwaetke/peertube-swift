//
//  WatchHistoryClient.swift
//  PeerTubeSwift
//
//  Created by Eric Wätke on 30.11.26.
//

import Dependencies
import Foundation
import SQLiteData
import TubeSDK

struct WatchHistoryClient: Sendable {
  var loadDeviceHistory: @Sendable () async throws -> [VideoRow]
  var loadAccountHistory: @Sendable (_ client: TubeSDKClient) async throws -> [VideoRow]
}

extension WatchHistoryClient: DependencyKey {
  static let liveValue = WatchHistoryClient(
    loadDeviceHistory: {
      @Dependency(\.defaultDatabase) var database
      return try await database.read { db in
        return
          try VideoActivity
          .where { $0.type.eq(VideoActivity.VideoActivityType.watched) }
          .where { $0.videoID.isNot(nil) }
          .group(by: \.videoID)
          .order { $0.timestamp.max().desc() }
          .join(Video.all) { $0.videoID.eq($1.id) }
          .leftJoin(VideoChannel.all) { $1.channelID.eq($2.id) }
          .leftJoin(Instance.all) { $1.instanceID.eq($3.host) }
          .select { VideoRow.Columns(video: $1, channel: $2, instance: $3) }
          .fetchAll(db)
      }
    },
    loadAccountHistory: { client in
      @Dependency(\.defaultDatabase) var database

      let remote = try await client.getMyHistory(count: 100)
      return try await database.write { db in
        return try remote.compactMap { video in
          return try saveVideo(try AssembledVideo(tubeVideo: video, client: client), in: db)
        }
      }
    }
  )
}

extension WatchHistoryClient {
  func load(client: TubeSDKClient?) async throws -> [VideoRow] {
    let device = try await loadDeviceHistory()

    guard let client, client.currentToken != nil else {
      print("No client to fetch history, only getting device history")
      return device
    }
    do {
      return Self.merge(account: try await loadAccountHistory(client), device: device)
    } catch {
      return device
    }
  }

  static func merge(account: [VideoRow], device: [VideoRow]) -> [VideoRow] {
    var seen = Set<Video.ID>()
    return (account + device).filter { seen.insert($0.video.id).inserted }
  }
}

extension DependencyValues {
  var watchHistoryClient: WatchHistoryClient {
    get { self[WatchHistoryClient.self] }
    set { self[WatchHistoryClient.self] = newValue }
  }
}
