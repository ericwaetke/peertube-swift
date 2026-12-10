//
//  05_RecommendedChannels.swift
//  PeerTubeSwift
//
//  Created by Eric Wätke on 21.09.26.
//

import ComposableArchitecture
import Dependencies
import FontKit
import PeerSeekSDK
import SwiftUI
import TubeSDK

@Reducer
struct OnboardingRecommendedChannelsFeature {
  @ObservableState
  struct State: Equatable {
    var channels: IdentifiedArrayOf<ChannelPreviewFeature.State> = []
    @Shared(.appStorage("interestedCategories")) var selectedCategories: Set<PeerSeekSDK.Category> =
      []
    @Shared(.appStorage("preferedLanguages")) var selectedLanguages: [Locale.Language] =
      Locale.Language.defaultPreferredLanguages()

    var loading = false

    var hasChannels: Bool { !channels.isEmpty }

    @Presents var channelDetails: VideoChannelFeature.State?
  }

  enum Action {
    case loadChannelRecommendations
    case saveChannelRecommendations([ChannelRecommendation])
    case recommendationsLoadingFailed
    case channels(IdentifiedActionOf<ChannelPreviewFeature>)

    case channelDetails(PresentationAction<VideoChannelFeature.Action>)
    case channelTapped(host: String, channel: TubeSDK.VideoChannel?)
  }

  @Dependency(\.channelDiscovery) var channelDiscovery
  private static func languageName(for code: String?) -> String? {
    guard let code, !code.isEmpty else { return nil }
    return Locale.current.localizedString(forLanguageCode: code) ?? code
  }

  private static func rowState(for recommendation: ChannelRecommendation, channelID: String)
    -> ChannelPreviewFeature.State
  {
    let channel = recommendation.channel
    return ChannelPreviewFeature.State(
      host: channel.host ?? "",
      notificationBell: NotificationBellFeature.State(channelId: channelID),
      videoChannel: channel,
      instance: Instance(host: channel.host ?? "", scheme: "https"),
      variant: .prominent,
      language: languageName(for: recommendation.primaryLanguage),
      primaryCategory: recommendation.category,
      channelID: channelID
    )
  }

  var body: some Reducer<State, Action> {
    Reduce { state, action in
      switch action {
      case .loadChannelRecommendations:
        state.loading = true
        return .run {
          [
            selectedCategories = state.selectedCategories,
            selectedLanguages = state.selectedLanguages
          ]
          send in
          do {
            let recommendations = try await channelDiscovery.getRecommendedChannels(
              selectedCategories, selectedLanguages
            )
            await send(.saveChannelRecommendations(recommendations))
          } catch {
            // Leave the current list untouched if recommendations can't load.
            print("error loading channels: \(error)")
            await send(.recommendationsLoadingFailed)
          }
        }
      case .recommendationsLoadingFailed:
        state.loading = false
        return .none
      case .saveChannelRecommendations(let recommendations):
        state.loading = false
        // Keep the service's order, drop channels without a usable
        // "name@host" identity, and collapse duplicates (first one wins).
        var seen: Set<String> = []
        var rows: [ChannelPreviewFeature.State] = []
        for recommendation in recommendations {
          let channel = recommendation.channel
          guard let name = channel.name,
            let host = channel.host
          else { continue }
          let channelID = "\(name)@\(host)"
          guard seen.insert(channelID).inserted else { continue }
          rows.append(Self.rowState(for: recommendation, channelID: channelID))
        }
        state.channels = IdentifiedArrayOf(uniqueElements: rows)
        let loadEffects = rows.compactMap { row -> Effect<Action>? in
          guard let channel = row.videoChannel else { return nil }
          return .send(
            .channels(.element(id: row.channelID, action: .loadChannelPreview(channel))))
        }
        return loadEffects.isEmpty ? .none : .merge(loadEffects)
      case .channels:
        return .none

      case .channelDetails:
        return .none
      case .channelTapped(let host, let channel):
        // `channel.id` is the channel's numeric id on its own instance, not a
        // usable identifier elsewhere. Load by "name@host" like every other
        // entry point (`FeedNavigationFeature.navigateToChannel`): the fetch
        // overwrites the recommendation payload's avatar/banner with the
        // channel's authoritative data and falls back to the payload when the
        // instance cannot be reached.
        guard let channel = channel,
          let channelName = channel.name
        else {
          // Todo: surface error state
          return .none
        }
        let displayName = channel.displayName ?? channelName
        state.channelDetails = VideoChannelFeature.State(
          host: host,
          instance: Instance(host: host, scheme: "https")
        )
        state.channelDetails?.channelName = displayName
        return .send(
          .channelDetails(
            .presented(
              .loadChannelFromRow(
                channelId: "\(channelName)@\(host)",
                channelName: displayName,
                avatarUrl: channel.avatars?.first?.fileUrl,
                bannerUrl: channel.banners?.first?.fileUrl,
                description: channel.description,
                host: host
              ))))
      }
    }
    .forEach(\.channels, action: \.channels) {
      ChannelPreviewFeature()
    }
    .ifLet(\.$channelDetails, action: \.channelDetails) {
      VideoChannelFeature()
    }
  }
}

struct OnboardingRecommendedChannelsView: View {
  @Bindable var store: StoreOf<OnboardingRecommendedChannelsFeature>

  var body: some View {
    ScrollView {
      if store.loading {
        ProgressView()
      }
      LazyVStack {
        ForEach(store.scope(state: \.channels, action: \.channels)) { row in
          ChannelPreviewView(store: row)
            .task(id: row.channelID) {
              row.send(.loadAvatarIfNeeded)
            }
            .onTapGesture {
              store.send(.channelTapped(host: row.host, channel: row.videoChannel))
            }
        }
      }
      .padding()
    }
    .sheet(item: $store.scope(state: \.channelDetails, action: \.channelDetails)) { store in
      VideoChannelView(store: store)
        .presentationDetents([.large])
    }
  }
}

#Preview {
  let _ = prepareDependencies {
    try! $0.bootstrapDatabase()
  }

  let store = Store(
    initialState: OnboardingRecommendedChannelsFeature.State(
      selectedCategories: [PeerSeekSDK.Category.food, PeerSeekSDK.Category.activism]
    )
  ) {
    OnboardingRecommendedChannelsFeature()
  }

  OnboardingRecommendedChannelsView(
    store: store
  )
  .task {
    store.send(.loadChannelRecommendations)
  }
}
