//
//  ChannelRecommendations.swift
//  PeerTubeSwift
//
//  Created by Eric Wätke on 27.07.26.
//

import Dependencies
import Foundation
import PeerSeekSDK
import TubeSDK

struct Response: Codable {
  let status: String
  let data: ResponseData
}
struct ResponseData: Codable {
  let channels: [RecommendedChannel]
}
public struct RecommendedChannel: Codable, Hashable, Sendable {
  let name: String
  let channel_id: String
  let instance: String
  let primary_language: String
  /// Avatar URL from the channel's own PeerTube instance. Resolved lazily when
  /// a row appears; nil means unresolved — `AvatarView` then shows initials.
  var avatarUrl: String? = nil
  /// Category of the video that surfaced this channel, from PeerSeek.
  var primaryCategory: String? = nil
}

extension RecommendedChannel: Identifiable, Equatable {
  public var id: String {
    "\(channel_id)@\(instance)"
  }
}

/// Avatar URL lookups are cached separately from the image bytes cached by
/// `AvatarView`. The double optional distinguishes "never tried" from
/// "tried and failed" so a dead instance isn't retried on every scroll.
private actor AvatarURLCache {
  private var values: [String: String?] = [:]

  func value(for key: String) -> String?? { values[key] }
  func setValue(_ value: String?, for key: String) { values[key] = value }
}

private let avatarURLCache = AvatarURLCache()

/// A recommended channel plus the category that surfaced it and its primary
/// language (ISO code, e.g. "de"; nil when the service has none).
struct ChannelRecommendation: Codable, Equatable {
  let channel: TubeSDK.VideoChannel
  let primaryLanguage: String?
  let category: String?
}

/// Response of `GET /channels` on the recommendations service. `highlighted`
/// is decoded but currently unused: it is reserved for a future highlighted
/// `ChannelPreviewVariant`, which does not exist yet.
struct ChannelsResponse: Codable {
  let highlighted: [ChannelRecommendation]
  let recommended: [ChannelRecommendation]
}

/// Network work for channel discovery lives behind a dependency so the
/// reducers using it can be tested without hitting the recommendations
/// service or PeerTube instances.
struct ChannelDiscoveryClient {
  var getChannelPicks: @Sendable () async throws -> [RecommendedChannel]
  var getRecommendedChannels:
    @Sendable (Set<PeerSeekSDK.Category>, [Locale.Language]) async throws -> [ChannelRecommendation]
  var loadAvatar: @Sendable (_ handle: String, _ instance: String) async -> String?
}

extension ChannelDiscoveryClient: DependencyKey {
  static let liveValue = Self(
    getChannelPicks: { try await fetchChannelPicks() },
    getRecommendedChannels: { categories, languages in
      try await fetchRecommendedChannels(categories: categories, languages: languages)
    },
    loadAvatar: { handle, instance in
      let key = "\(handle)@\(instance)"
      if let cached = await avatarURLCache.value(for: key) { return cached }

      guard let client = try? TubeSDKClient(scheme: "https", host: instance),
        let channel = try? await client.getChannel(channelIdentifier: key)
      else {
        await avatarURLCache.setValue(nil, for: key)
        return nil
      }

      let url =
        channel.avatars?.first?.fileUrl
        ?? channel.avatars?.first?.path.flatMap {
          try? client.getImageUrl(path: $0).absoluteString  // PeerTube < 7.1
        }
      await avatarURLCache.setValue(url, for: key)
      return url
    }
  )

  /// Tests that exercise features using this dependency get empty results
  /// instead of a test failure for accessing an unimplemented dependency.
  static let testValue = Self(
    getChannelPicks: { [] },
    getRecommendedChannels: { _, _ in [] },
    loadAvatar: { _, _ in nil }
  )
}

extension DependencyValues {
  var channelDiscovery: ChannelDiscoveryClient {
    get { self[ChannelDiscoveryClient.self] }
    set { self[ChannelDiscoveryClient.self] = newValue }
  }
}

public func getChannelPicks() async throws -> [RecommendedChannel] {
  try await fetchChannelPicks()
}

private func fetchChannelPicks() async throws -> [RecommendedChannel] {
  print("getting channel picks")
  let url = URL(string: "https://river-website.test/channel_recommendations")

  guard let url = url else {
    throw URLError(.badURL)
  }

  let (data, response) = try await URLSession.shared.data(from: url)

  guard let httpResponse = response as? HTTPURLResponse,
    (200...299).contains(httpResponse.statusCode)
  else {
    throw URLError(.badServerResponse)
  }

  let responseData = try JSONDecoder().decode(Response.self, from: data)

  return responseData.data.channels
}

/// Exact language ids to send for a selected language. The endpoint matches
/// case-sensitively against stored PeerTube ids without locale expansion, so
/// a regional selection contributes every plausible exact form ("en-GB"
/// sends "en-GB" and "en"; "zh" also sends "zh-Hans"). Unmatched ids are
/// harmless.
private func languageIDs(for languages: [Locale.Language]) -> [String] {
  var ids: Set<String> = []
  for language in languages {
    ids.insert(language.minimalIdentifier)
    if let code = language.languageCode?.identifier {
      ids.insert(code)
      if let script = language.script?.identifier, script != "Latn" {
        ids.insert("\(code)-\(script)")
      }
    }
  }
  return ids.sorted()
}

private func fetchRecommendedChannels(
  categories: Set<PeerSeekSDK.Category>,
  languages: [Locale.Language]
) async throws -> [ChannelRecommendation] {
  // Neither topics nor languages selected means no recommendations. Sending
  // no filters at all would return the endpoint's default picks, which does
  // not match the onboarding semantics.
  guard !categories.isEmpty || !languages.isEmpty else { return [] }

  var queryItems: [URLQueryItem] = []
  if !categories.isEmpty {
    queryItems.append(
      URLQueryItem(
        name: "categories",
        value: categories.map(\.rawValue).sorted().joined(separator: ",")
      )
    )
  }
  let languageIDs = languageIDs(for: languages)
  if !languageIDs.isEmpty {
    queryItems.append(
      URLQueryItem(name: "languages", value: languageIDs.joined(separator: ","))
    )
  }

  var components = URLComponents()
  components.scheme = "https"
  components.host = "recommendations.woven.design"
  components.path = "/channels"
  components.queryItems = queryItems

  guard let url = components.url else {
    throw URLError(.badURL)
  }

  let (data, response) = try await URLSession.shared.data(from: url)

  guard let httpResponse = response as? HTTPURLResponse,
    (200...299).contains(httpResponse.statusCode)
  else {
    throw URLError(.badServerResponse)
  }

  // `highlighted` is decoded as part of the response but intentionally not
  // returned yet: there is no highlighted ChannelPreviewVariant to show it in.
  let decoded = try TubeDecoder().decode(ChannelsResponse.self, from: data)

  return decoded.recommended
}
