//
//  ProfileView.swift
//  PeerTubeSwift
//
//  Created by Eric Wätke on 03.08.26.
//

import ComposableArchitecture
import FontKit
import SQLiteData
import SwiftUI
import TubeSDK

@Reducer
struct ProfileTabViewFeature {
  @ObservableState
  struct State: Equatable {
    @Shared(.inMemory("client")) var client: TubeSDKClient?

    @Presents var login: LoginFeature.State?
    @Shared(.inMemory("session")) var session: UserSession?

    enum HealthStatus: Equatable {
      case loading
      case healthy(ServerConfig)
      case error(String)
    }

    var healthStatus: HealthStatus = .loading
    var watchHistory = WatchHistoryFeature.State()
  }

  enum Action {
    case onAppear
    case sessionLoaded(UserSession?)

    case accountButtonTapped

    case checkInstanceHealth
    case instanceHealthResponse(Result<ServerConfig, NetworkError>)

    case goToCCVideo
    case setClient(TubeSDKClient)

    case loginButtonTapped
    case login(PresentationAction<LoginFeature.Action>)

    case testNotification

    case dismiss

    case showAllWatchHistoryButtonTapped
    case watchHistory(WatchHistoryFeature.Action)

    case delegate(Delegate)

    @CasePathable enum Delegate {
      case didLogin
      case didLogout
      case videoTapped(row: VideoRow)
      case channelTapped(row: VideoRow)
    }
  }

  @Dependency(\.authClient) var authClient
  @Dependency(\.dismiss) var dismiss
  @Dependency(\.urlSession) var urlSession

  var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .onAppear:
        return .run { send in
          let session = try? await authClient.getSession()
          await send(.sessionLoaded(session))
          await send(.checkInstanceHealth)
        }

      case .sessionLoaded(let session):
        state.$session.withLock { $0 = session }
        if let session = session {
          state.$client.withLock {
            $0 = try! TubeSDKClient(
              scheme: "https", host: session.host, token: session.token, session: urlSession)
          }
        } else if var client = state.client {
          client.currentToken = nil
          state.$client.withLock { $0 = client }
        }
        return .none

      case .checkInstanceHealth:
        state.healthStatus = .loading
        return .run { [client = state.client] send in
          if let client = client {
            do {
              let config = try await client.instance.getConfig()
              await send(.instanceHealthResponse(.success(config)))
            } catch {
              await send(
                .instanceHealthResponse(.failure(.connectionFailed(error.localizedDescription))))
            }
          } else {
            await send(
              .instanceHealthResponse(.failure(.connectionFailed("no client"))))
          }
        }

      case .instanceHealthResponse(.success(let config)):
        state.healthStatus = .healthy(config)
        return .none

      case .instanceHealthResponse(.failure(let error)):
        state.healthStatus = .error(error.localizedDescription)
        return .none

      case .goToCCVideo:
        return .none

      case .setClient(let client):
        state.$client.withLock { $0 = client }
        return .send(.checkInstanceHealth)

      case .accountButtonTapped:
        return .none

      case .loginButtonTapped:
        state.login = LoginFeature.State()
        return .none

      case .login(.presented(.delegate(.didLogin(let session)))):
        state.$session.withLock { $0 = session }
        state.$client.withLock {
          $0 = try! TubeSDKClient(
            scheme: "https", host: session.host, token: session.token, session: urlSession)
        }
        state.login = nil
        return .merge(
          .send(.checkInstanceHealth),
          .send(.delegate(.didLogin))
        )

      case .login:
        return .none

      case .dismiss:
        return .run { [dismiss] _ in
          await dismiss()
        }

      case .watchHistory(.delegate(.videoTapped(let row))):
        return .send(.delegate(.videoTapped(row: row)))

      case .watchHistory(.delegate(.channelTapped(let row))):
        return .send(.delegate(.channelTapped(row: row)))

      case .watchHistory:
        return .none

      case .delegate:
        return .none

      case .testNotification:
        return .run { @MainActor _ in
          await PeerTubeSwiftApp.performSubscriptionRefresh()
        }
      case .showAllWatchHistoryButtonTapped:
        return .none
      }
    }
    .ifLet(\.$login, action: \.login) {
      LoginFeature()
    }
    Scope(state: \.watchHistory, action: \.watchHistory) {
      WatchHistoryFeature()
    }
  }
}

struct ProfileTabView: View {
  @Bindable var store: StoreOf<ProfileTabViewFeature>
  var body: some View {
    Form {
      Section {
        ListInfoPrimary(
          topLine: store.state.session?.username ?? "No Account Signed In",
          bottomLine: "\(store.state.session != nil ? "Account & App Settings" : "App Settings")"
        ) {
          store.send(.accountButtonTapped)
        } leadingImage: {
          if let session = store.state.session {
            AvatarView(url: session.avatarUrl, name: session.username, size: 68)
          }
        } trailingAction: {
          Image(systemName: "chevron.right")
            .foregroundStyle(Color(uiColor: .tertiaryLabel))
        }

        if store.state.session == nil {
          Button {
            store.send(.loginButtonTapped)
          } label: {
            Text("Sign In")
              .foregroundStyle(Color("Label/Action"))
              .font(CustomFont.inclusiveSansRegular.swiftUIFont(size: 17, relativeTo: .body))
              .containerRelativeFrame(.horizontal)
          }
        }
      } footer: {
        if store.state.session == nil {
          Text(
            "To sign in, you’ll need an account with a Peertube community. You can find a list of all communities here."
          )
          .font(
            CustomFont.inclusiveSansRegular.swiftUIFont(size: 15, relativeTo: .subheadline)
          )
          .foregroundStyle(Color("Label/Secondary"))
        }
      }
      .listRowBackground(Color.Backgrounds.card)

      Section {
        WatchHistory(
          store: store.scope(
            state: \.watchHistory,
            action: \.watchHistory
          )
        )
        .listRowInsets(EdgeInsets())
      } header: {
        HStack {
          Text("Watch History")
            .font(
              CustomFont.inclusiveSansSemiBold.swiftUIFont(size: 13, relativeTo: .footnote)
            )
            .textCase(.uppercase)
            .foregroundStyle(Color("Label/Secondary"))
          Spacer()
          Button("Show All") {
            store.send(.showAllWatchHistoryButtonTapped)
          }
        }
      }
      .listRowBackground(Color.Backgrounds.card)

      // TODO: Add this section lol
      //      Section {
      //
      //      } header: {
      //        HStack {
      //          Text("Playlists")
      //            .font(
      //              CustomFont.inclusiveSansSemiBold.swiftUIFont(size: 13, relativeTo: .footnote)
      //            )
      //            .textCase(.uppercase)
      //            .foregroundStyle(Color("Label/Secondary"))
      //          Spacer()
      //          Button("Show All") {}
      //        }
      //      }
    }
    .scrollContentBackground(.hidden)
    .background(Color.Backgrounds.base)
    .navigationTitle("Your Profile")
    .task {
      self.store.send(.onAppear)
    }
    .sheet(item: $store.scope(state: \.login, action: \.login)) { loginStore in
      NavigationStack {
        LoginView(store: loginStore)
      }
    }
  }
}

#Preview(
  traits: .dependencies {
    try $0.bootstrapDatabase()
    try $0.defaultDatabase.seed()
    try $0.defaultDatabase.seedWatchHistory()
  }
) {
  ProfileTab(
    store: Store(initialState: ProfileTabFeature.State()) {
      ProfileTabFeature()
    }
  )
}
