//
//  ExploreTab.swift
//  PeerTubeSwift
//
//  Created by Eric Wätke on 26.12.25.
//

import ComposableArchitecture
import Dependencies
import SQLiteData
import SwiftUI
import TubeSDK

enum ExploreFeedSelection: String, Equatable, Hashable {
  case newest
  case recommended

  var feedFilter: FeedFilter {
    switch self {
    case .newest: .exploreNewest
    case .recommended: .recommended
    }
  }
}

@Reducer
struct ExploreTabFeature {
  @ObservableState
  struct State: Equatable {
    var selectedFeed = ExploreFeedSelection.recommended

    var navigation = FeedNavigationFeature.State()
    var recommendedFeed = FeedFeature.State(feedType: .recommended)
    var newestFeed = FeedFeature.State(feedType: .exploreNewest)

    var searchText = String()
    var isSearchActive = false

    @Shared(.inMemory("session")) var session: UserSession?
  }

  enum Action {
    case navigation(FeedNavigationFeature.Action)

    case setSelectedFeed(ExploreFeedSelection)
    case recommendedFeed(FeedFeature.Action)
    case newestFeed(FeedFeature.Action)

    case delegate(Delegate)

    @CasePathable enum Delegate {
      case openSettings
    }
  }

  var body: some ReducerOf<Self> {
    Scope(state: \.navigation, action: \.navigation) {
      FeedNavigationFeature()
    }
    Scope(state: \.recommendedFeed, action: \.recommendedFeed) {
      FeedFeature()
    }
    Scope(state: \.newestFeed, action: \.newestFeed) {
      FeedFeature()
    }
    Reduce { state, action in
      switch action {
      case .navigation(.path(let action)):
        switch action {
        case .element(
          id: _,
          action: .channelDetail(.delegate(.navigateToVideo(host: _, videoId: _)))):
          return .none

        default:
          return .none
        }

      case .setSelectedFeed(let selection):
        withAnimation {
          state.selectedFeed = selection
        }
        return .none

      case .recommendedFeed(.channelTapped(let row)),
        .newestFeed(.channelTapped(let row)):
        return FeedNavigationFeature.navigateToChannelFromRow(&state.navigation.path, row: row)
          .map { (action: FeedNavigationFeature.Action) -> ExploreTabFeature.Action in
            .navigation(action)
          }

      case .recommendedFeed:
        return .none
      case .newestFeed:
        return .none

      case .delegate:
        return .none
      }
    }
  }
}

struct ExploreTab: View {
  @Bindable var store: StoreOf<ExploreTabFeature>

  var body: some View {
    FeedNavigationStack(path: $store.scope(state: \.navigation.path, action: \.navigation.path)) {
      contentView
    }
  }

  @ViewBuilder
  private var contentView: some View {
    Group {
      switch store.selectedFeed {
      case .newest:
        Feed(store: store.scope(\.newestFeed, action: \.newestFeed))
      case .recommended:
        Feed(store: store.scope(\.recommendedFeed, action: \.recommendedFeed))
      }
    }
    .navigationTitle("Explore")
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Picker("Feed", selection: $store.selectedFeed.sending(\.setSelectedFeed)) {
          Text("Newest").tag(ExploreFeedSelection.newest)
          Text("Recommended").tag(ExploreFeedSelection.recommended)
        }
        .pickerStyle(.menu)
        .tint(Color.primary)
      }
    }
    .background(Color.Backgrounds.base)
  }
}

#Preview {
  let _ = prepareDependencies {
    try! $0.bootstrapDatabase()
    try! $0.defaultDatabase.seed()
  }

  ExploreTab(
    store: Store(initialState: ExploreTabFeature.State()) {
      ExploreTabFeature()
    }
  )
}
