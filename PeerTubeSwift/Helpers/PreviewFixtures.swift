//
//  PreviewFixtures.swift
//  PeerTubeSwift
//

import Dependencies
import Foundation
import SQLiteData

extension DatabaseWriter {
  /// Videos with `.watched` activities, for previews that display watch history.
  func seedWatchHistory() throws {
    try write { db in
      try db.seed {
        Video(
          id: UUID(2),
          channelID: "peertube.wtf-1",
          instanceID: "peertube.wtf",
          name: "Minecraft Let's Play #002",
          publishDate: .now,
          duration: 600,
          currentTime: 120,
          views: 142,
          comments: 0,
          likes: 0,
          dislikes: 0,
          thumbnailUrl: "https://i.ytimg.com/vi/DM52HxaLK-Y/hqdefault.jpg"
        )
        Video(
          id: UUID(20),
          channelID: "peertube.wtf-1",
          instanceID: "peertube.wtf",
          name: "Minecraft Let's Play #003",
          publishDate: .now,
          duration: 600,
          currentTime: 120,
          views: 142,
          comments: 0,
          likes: 0,
          dislikes: 0,
          thumbnailUrl: "https://i.ytimg.com/vi/DM52HxaLK-Y/hqdefault.jpg"
        )
        Video(
          id: UUID(21),
          channelID: "peertube.wtf-1",
          instanceID: "peertube.wtf",
          name: "Minecraft Let's Play #004 Jetzt geht es aber richtig ab, ich sag es euch!!!",
          publishDate: .now,
          duration: 600,
          currentTime: 120,
          views: 142,
          comments: 0,
          likes: 0,
          dislikes: 0,
          thumbnailUrl: "https://i.ytimg.com/vi/DM52HxaLK-Y/hqdefault.jpg"
        )
        VideoActivity(
          id: UUID(100),
          videoID: UUID(2),
          channelID: "peertube.wtf-1",
          timestamp: Date(timeIntervalSince1970: 100),
          type: .watched
        )
        VideoActivity(
          id: UUID(101),
          videoID: UUID(20),
          channelID: "peertube.wtf-1",
          timestamp: Date(timeIntervalSince1970: 200),
          type: .watched
        )
        VideoActivity(
          id: UUID(102),
          videoID: UUID(21),
          channelID: "peertube.wtf-1",
          timestamp: Date(timeIntervalSince1970: 300),
          type: .watched
        )
      }
    }
  }
}
