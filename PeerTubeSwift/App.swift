//
//  App.swift
//  PeerTubeSwift
//
//  Created by Eric Wätke on 26.12.25.
//

import ComposableArchitecture
import Dependencies
import DependenciesMacros
import PeerSeekSDK
import SQLiteData
import SwiftUI
import TubeSDK

extension DependencyValues {
  @DependencyEntry(liveValue: PeerSeekClient())
  var peerSeekClient = PeerSeekClient()

}

@Reducer
struct AppFeature {
  @ObservableState
  struct State: Equatable {
    var isLoaded = false
    var selectedTab: TubeTab = .feed

    var feedTab = FeedTabFeature.State()
    var exploreTab = ExploreTabFeature.State()
    var searchTab = SearchTabFeature.State()
    var profileTab = ProfileTabFeature.State()
    var miniPlayer = MiniPlayerFeature.State()

    @Presents var videoDetail: VideoDetailsFeature.State?

    @Shared(.inMemory("client")) var client: TubeSDKClient?
    @Shared(.inMemory("session")) var session: UserSession?

    // Onboarding
    @Shared(.appStorage("hadOnboarding")) var hadOnboarding: Bool = false
    @Presents var onboarding: OnboardingFeature.State?
  }

  enum Action {
    case task
    case sessionLoaded(UserSession?)
    case syncSubscriptions

    case selectedTabChanged(TubeTab)

    case feedTab(FeedTabFeature.Action)
    case exploreTab(ExploreTabFeature.Action)
    case searchTab(SearchTabFeature.Action)
    case profileTab(ProfileTabFeature.Action)
    case miniPlayer(MiniPlayerFeature.Action)
    case playerTimeUpdate(Int)
    case videoDetail(PresentationAction<VideoDetailsFeature.Action>)
    case navigateToChannelFromVideoDetail(host: String, channel: TubeSDK.VideoChannel)

    case restoreVideoFromPiP(PlayerManager.VideoInfo)

    case onboarding(PresentationAction<OnboardingFeature.Action>)
    case openOnboarding
  }

  @Dependency(\.authClient) var authClient
  @Dependency(\.tubeSDK) var tubeSDK

  var body: some ReducerOf<AppFeature> {
    Reduce { state, action in
      switch action {

      // Runs onAppear
      case .task:
        return .run { [hadOnboarding = state.hadOnboarding] send in
          print("had Onboarding: \(hadOnboarding)")
          if !hadOnboarding {
            await send(.openOnboarding)
          }

          let session = try? await authClient.getSession()
          await send(.sessionLoaded(session))
        }
      case .sessionLoaded(let session):
        state.isLoaded = true
        state.$session.withLock { $0 = session }
        if let session = session {
          state.$client.withLock {
            $0 = try! tubeSDK.make("https", session.host, session.token)
          }
          return .run { send in
            await send(.feedTab(.subscriptionFeed(.pulledToRefresh)))
            await send(.syncSubscriptions)
          }
        }
        return .none
      case .syncSubscriptions:
        return .run { [session = state.session, tubeSDK] _ in
          @Dependency(\.defaultDatabase) var database

          guard let session else {
            return
          }
          let client = try? tubeSDK.make("https", session.host, session.token)

          if let remoteSubs = try? await client?.getMySubscriptions() {
            try? await database.write { db in
              var remoteIds = Set<String>()
              for channel in remoteSubs {
                guard let host = channel.host, let username = channel.name else {
                  continue
                }
                let id = "\(username)@\(host)"
                remoteIds.insert(id)

                let instance =
                  try Instance
                  .upsert {
                    Instance(host: host, scheme: "https")
                  }
                  .returning(\.self)
                  .fetchOne(db)

                guard let instance = instance else { continue }

                try VideoChannel
                  .upsert {
                    VideoChannel(
                      id: id,
                      name: channel.displayName ?? username,
                      avatarUrl: channel.avatars?.first?.fileUrl,
                      instanceID: instance.id
                    )
                  }
                  .execute(db)

                let exists =
                  try PeertubeSubscription
                  .where { $0.channelID.eq(id) }
                  .fetchOne(db) != nil
                if !exists {
                  try PeertubeSubscription
                    .insert {
                      PeertubeSubscription.Draft(
                        channelID: id, createdAt: channel.createdAt ?? .now
                      )
                    }
                    .execute(db)
                }
              }

              // Delete local subscriptions that are not in the remote list
              let localSubs = try PeertubeSubscription.all.fetchAll(db)
              for localSub in localSubs {
                if !remoteIds.contains(localSub.channelID) {
                  try PeertubeSubscription
                    .where { $0.id.eq(localSub.id) }
                    .delete()
                    .execute(db)
                }
              }
            }
          }
        }
      case .selectedTabChanged(let tab):
        state.selectedTab = tab
        return .none
      case .feedTab(.delegate(.openSettings)):
        return .none
      case .exploreTab(.delegate(.openSettings)):
        return .none

      case .feedTab(.subscriptionFeed(.videoTapped(let row))):
        return openVideo(row, in: &state)

      case .feedTab(
        .navigation(
          .path(
            .element(
              id: _,
              action: .channelDetail(
                .delegate(.navigateToVideo(host: let host, videoId: let videoId)))))
        )):
        return openVideo(host: host, videoId: videoId, in: &state)

      case .exploreTab(
        .navigation(.path(.element(id: _, action: .feed(.videoTapped(row: let row)))))):
        return openVideo(row, in: &state)

      case .exploreTab(.recommendedFeed(.videoTapped(let row))),
        .exploreTab(.newestFeed(.videoTapped(let row))):
        return openVideo(row, in: &state)

      case .exploreTab(
        .navigation(
          .path(
            .element(
              id: _,
              action: .channelDetail(
                .delegate(.navigateToVideo(host: let host, videoId: let videoId)))))
        )):
        return openVideo(host: host, videoId: videoId, in: &state)

      case .searchTab(
        .navigation(.path(.element(id: _, action: .feed(.videoTapped(row: let row)))))):
        return openVideo(row, in: &state)

      case .searchTab(
        .navigation(
          .path(
            .element(
              id: _,
              action: .channelDetail(
                .delegate(.navigateToVideo(host: let host, videoId: let videoId)))))
        )):
        return openVideo(host: host, videoId: videoId, in: &state)

      case .videoDetail(
        .presented(.delegate(.navigateToChannel(host: let host, channel: let channel)))):
        return .send(.navigateToChannelFromVideoDetail(host: host, channel: channel))

      case .navigateToChannelFromVideoDetail(let host, let channel):
        return openChannel(host: host, channel: channel, in: &state)

      case .videoDetail(
        .presented(
          .delegate(
            .navigateToVideo(host: let host, videoId: let videoId, channelId: let channelId)))):
        state.videoDetail = VideoDetailsFeature.State(
          host: host, videoId: videoId, channelId: channelId)
        // The sheet item keeps its identity when its state is replaced, so the view's
        // `.task` does not re-run. Start the new detail's load chain explicitly.
        return .send(.videoDetail(.presented(.screenLoaded)))

      case .videoDetail(.presented(.delegate(.playbackStateChanged(let isPlaying)))):
        return .send(.miniPlayer(.playbackStateChanged(isPlaying: isPlaying)))

      case .videoDetail(.presented(.delegate(.videoRegistered(let info)))):
        return .send(.miniPlayer(.videoRegistered(info)))

      case .miniPlayer(.delegate(.restoreVideo(let info))):
        return .send(.restoreVideoFromPiP(info))

      case .miniPlayer:
        return .none

      case .playerTimeUpdate(let time):
        // A player outliving its sheet must not send a presented action to an
        // absent destination.
        guard state.videoDetail != nil else { return .none }
        return .send(.videoDetail(.presented(.timeUpdate(time))))

      case .videoDetail:
        return .none

      case .feedTab(_), .exploreTab:
        return .none
      case .searchTab:
        return .none

      case .profileTab(.path(.element(id: _, action: .feed(.videoTapped(let row))))):
        return openVideo(row, in: &state)

      case .profileTab(
        .path(
          .element(
            id: _,
            action: .channelDetails(
              .delegate(.navigateToVideo(host: let host, videoId: let videoId))
            )
          )
        )
      ):
        return openVideo(host: host, videoId: videoId, in: &state)

      case .profileTab(.profileTabView(.delegate(.videoTapped(let row)))):
        return openVideo(row, in: &state)

      case .profileTab:
        return .none

      case .restoreVideoFromPiP(let info):
        state.videoDetail = VideoDetailsFeature.State(
          host: info.host,
          videoId: info.videoId,
          channelId: nil
        )
        return .none

      case .openOnboarding:
        state.onboarding = OnboardingFeature.State(
          onboardingStep: .launchScreen,
          launchScreen: OnboardingLaunchScreenFeature.State(),
          login: LoginFeature.State(),
          preferedLanguage: OnboardingPreferedLanguageFeature.State(),
          topics: OnboardingTopicsFeature.State(),
          recommendedChannels: OnboardingRecommendedChannelsFeature.State()
        )
        return .none
      case .onboarding(_):
        return .none
      }
    }

    Scope(state: \.feedTab, action: \.feedTab) {
      FeedTabFeature()
    }
    Scope(state: \.exploreTab, action: \.exploreTab) {
      ExploreTabFeature()
    }
    Scope(state: \.searchTab, action: \.searchTab) {
      SearchTabFeature()
    }
    Scope(state: \.profileTab, action: \.profileTab) {
      ProfileTabFeature()
    }
    Scope(state: \.miniPlayer, action: \.miniPlayer) {
      MiniPlayerFeature()
    }
    .ifLet(\.$videoDetail, action: \.videoDetail) {
      VideoDetailsFeature()
    }
    .ifLet(\.$onboarding, action: \.onboarding) {
      OnboardingFeature()
    }
    // Must run after `.ifLet` above: nilling the presented state from an earlier
    // reducer makes the presentation reducer see an action for absent state.
    Reduce { state, action in
      switch action {
      case .onboarding(.presented(.skipButtonTapped)):
        // The child calls `dismiss()`; let the presentation reducer nil the state
        // so it can also cancel the child's effects.
        state.$hadOnboarding.withLock {
          $0 = true
        }
        return .none
      case .onboarding(.presented(.finishOnboarding)):
        state.$hadOnboarding.withLock {
          $0 = true
        }
        state.onboarding = nil
        return .none
      default:
        return .none
      }
    }
  }

  // MARK: - Navigation helpers

  /// Opens the shared video detail sheet from a feed row.
  private func openVideo(_ row: VideoRow, in state: inout State) -> Effect<Action> {
    guard let instance = row.instance else { return .none }
    state.videoDetail = VideoDetailsFeature.State(
      host: instance.host,
      videoId: row.video.id.uuidString,
      channelId: row.channel?.id
    )
    return .none
  }

  /// Opens the shared video detail sheet from a channel's video link.
  private func openVideo(host: String, videoId: String, in state: inout State) -> Effect<Action> {
    state.videoDetail = VideoDetailsFeature.State(host: host, videoId: videoId, channelId: nil)
    return .none
  }

  /// Pushes a channel onto whichever feed-style tab is selected.
  private func openChannel(
    host: String, channel: TubeSDK.VideoChannel, in state: inout State
  ) -> Effect<Action> {
    state.videoDetail = nil
    guard let channelName = channel.name else { return .none }
    let channelIdentifier = "\(channelName)@\(host)"

    func open(
      _ path: inout StackState<FeedNavigationFeature.Path.State>
    ) -> Effect<FeedNavigationFeature.Action> {
      FeedNavigationFeature.navigateToChannel(
        &path,
        host: host,
        channelIdentifier: channelIdentifier,
        channelName: channel.name,
        avatarUrl: channel.avatars?.first?.fileUrl,
        bannerUrl: channel.banners?.first?.fileUrl,
        channelDescription: channel.description,
        instance: Instance(host: host, scheme: "https")
      )
    }

    switch state.selectedTab {
    case .feed:
      return open(&state.feedTab.navigation.path).map { .feedTab(.navigation($0)) }
    case .explore:
      return open(&state.exploreTab.navigation.path).map { .exploreTab(.navigation($0)) }
    case .search:
      return open(&state.searchTab.navigation.path).map { .searchTab(.navigation($0)) }
    case .profile:
      state.profileTab.path.append(
        .channelDetails(
          FeedNavigationFeature.channelState(
            host: host, instance: Instance(host: host, scheme: "https"),
            channelName: channelName)))
      let pathID = state.profileTab.path.ids.last!
      return .send(
        .profileTab(
          .path(
            .element(
              id: pathID,
              action: .channelDetails(
                FeedNavigationFeature.loadChannelFromRow(
                  channelId: channelIdentifier, channelName: channelName,
                  avatarUrl: channel.avatars?.first?.fileUrl,
                  bannerUrl: channel.banners?.first?.fileUrl,
                  description: channel.description, host: host))))))
    }
  }
}

enum TubeTab {
  case feed
  case explore
  case search
  case profile
}

struct ContentView: View {
  @Bindable var store: StoreOf<AppFeature>
  let playerManager: PlayerManager

  var body: some View {
    Group {
      if store.isLoaded {
        TabView(selection: $store.selectedTab.sending(\.selectedTabChanged)) {
          Tab(
            "Subscriptions",
            systemImage: "rectangle.stack.badge.play",
            value: .feed
          ) {
            FeedTab(
              store: self.store.scope(state: \.feedTab, action: \.feedTab)
            )
          }

          Tab(
            "Explore",
            systemImage: "binoculars",
            value: .explore
          ) {
            ExploreTab(
              store: self.store.scope(state: \.exploreTab, action: \.exploreTab)
            )
          }

          Tab(
            "Search",
            systemImage: "magnifyingglass",
            value: .search
          ) {
            SearchTab(store: self.store.scope(state: \.searchTab, action: \.searchTab))
          }

          Tab(
            "Profile",
            systemImage: "person.circle.fill",
            value: .profile
          ) {
            NavigationStack {
              ProfileTab(
                store: self.store.scope(state: \.profileTab, action: \.profileTab))
            }
          }
        }
      } else {
        ProgressView("Loading …")
      }
    }
    .task {
      await store.send(.task).finish()
    }
    .onAppear {
      playerManager.onPiPRestore = { [store] in
        store.send(.miniPlayer(.maximizeButtonTapped))
      }
      playerManager.onPiPStart = { [store] in
        store.send(.miniPlayer(.pipDidStart))
      }
      playerManager.onPiPStop = { [store] in
        store.send(.miniPlayer(.pipDidStop))
      }
    }
    .onChange(of: store.videoDetail) { oldValue, newValue in
      if oldValue != nil && newValue == nil {
        // The reducer decides whether a running video is promoted to PiP.
        store.send(.miniPlayer(.videoDetailSheetDismissed))
      } else if newValue != nil {
        store.send(.miniPlayer(.videoDetailSheetPresented))
      }
    }
    .sheet(
      item: $store.scope(
        state: \.videoDetail, action: \.videoDetail
      )
    ) { childStore in
      VideoDetails(
        store: childStore,
        playerManager: playerManager,
        onTimeUpdate: { [store = self.store] time in
          store.send(.playerTimeUpdate(time))
        }
      )
      .presentationDragIndicator(.visible)
    }
    .fullScreenCover(item: $store.scope(state: \.onboarding, action: \.onboarding)) {
      childStore in
      OnboardingView(store: childStore)
    }
  }
}

#Preview {
  let _ = prepareDependencies {
    try! $0.bootstrapDatabase()
    try! $0.defaultDatabase.seed()
  }
  ContentView(
    store: Store(initialState: AppFeature.State()) {
      AppFeature()
    },
    playerManager: PlayerManager()
  )
}
