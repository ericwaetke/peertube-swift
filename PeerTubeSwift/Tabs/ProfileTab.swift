//
//  SettingsTab.swift
//  PeerTubeSwift
//
//  Created by Eric Wätke on 26.12.25.
//

import ComposableArchitecture
import FontKit
import SQLiteData
import SwiftUI
import TubeSDK

@Reducer
enum ProfileTabPath {
  case channelDetails(VideoChannelFeature)
  case feed(FeedFeature)
  case settings(SettingsFeature)
}
extension ProfileTabPath.State: Equatable {}

@Reducer
struct ProfileTabFeature {
  @ObservableState
  struct State: Equatable {
    var path = StackState<ProfileTabPath.State>()
    var profileTabView = ProfileTabViewFeature.State()
  }

  enum Action {
    case path(StackAction<ProfileTabPath.State, ProfileTabPath.Action>)
    case profileTabView(ProfileTabViewFeature.Action)
  }

  var body: some ReducerOf<Self> {
    Scope(state: \.profileTabView, action: \.profileTabView) {
      ProfileTabViewFeature()
    }

    Reduce { state, action in
      switch action {
      case .profileTabView(.accountButtonTapped):
        state.path.append(.settings(SettingsFeature.State()))
        return .none
      case .profileTabView(.showAllWatchHistoryButtonTapped):
        state.path.append(.feed(FeedFeature.State(feedType: .watchHistory)))
        return .none
      case .path(.element(id: _, action: .feed(.channelTapped(let row)))),
        .profileTabView(.delegate(.channelTapped(let row))):
        guard let channel = row.channel, let instance = row.instance else { return .none }

        state.path.append(
          .channelDetails(
            FeedNavigationFeature.channelState(
              host: instance.host,
              instance: instance,
              channelName: channel.name
            )
          )
        )
        let id = state.path.ids.last!

        return .send(
          .path(
            .element(
              id: id,
              action: .channelDetails(
                FeedNavigationFeature.loadChannelFromRow(
                  channelId: channel.id, channelName: channel.name, avatarUrl: channel.avatarUrl,
                  bannerUrl: channel.bannerUrl, description: channel.description,
                  host: instance.host)
              )
            )
          )
        )

      case .profileTabView:
        return .none
      case .path(_):
        return .none
      }
    }
    .forEach(\.path, action: \.path)
  }
}

struct ProfileTab: View {
  @Bindable var store: StoreOf<ProfileTabFeature>
  var body: some View {
    NavigationStack(path: $store.scope(state: \.path, action: \.path)) {
      ProfileTabView(store: store.scope(state: \.profileTabView, action: \.profileTabView))
    } destination: { store in
      switch store.case {
      case .settings(let store):
        SettingsView(store: store)
      case .channelDetails(let store):
        VideoChannelView(store: store)
      case .feed(let store):
        Feed(store: store)
      }
    }
  }
}

#Preview {
  let _ = prepareDependencies {
    try! $0.bootstrapDatabase()
    try! $0.defaultDatabase.seed()
    try! $0.defaultDatabase.seedWatchHistory()
  }

  ProfileTab(
    store: Store(initialState: ProfileTabFeature.State()) {
      ProfileTabFeature()
    }
  )
}
