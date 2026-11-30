//
//  VideoPersistance.swift
//  PeerTubeSwift
//
//  Created by Eric Wätke on 30.11.26.
//

import SQLiteData

func saveVideo(_ video: AssembledVideo, in db: Database) throws -> VideoRow? {
  if try Instance.find(video.instance.host).fetchOne(db) == nil {
    try Instance.insert { video.instance }.execute(db)
  }
  let channel =
    try VideoChannel
    .upsert { video.channel }
    .returning(\.self)
    .fetchOne(db)

  let inserted =
    try Video
    .upsert { Video(assembledVideo: video) }
    .returning(\.self)
    .fetchOne(db)

  guard let inserted else { return nil }

  return VideoRow(video: inserted, channel: channel, instance: video.instance)
}
