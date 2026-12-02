//
//  Settings.swift
//  PeerTubeSwift
//
//  Created by Eric Wätke on 03.08.26.
//

import ComposableArchitecture
import FontKit
import SwiftUI
import TubeSDK

@Reducer
struct SettingsFeature {
  @ObservableState
  struct State: Equatable {
    @Shared(.inMemory("session")) var session: UserSession?

    @Shared(.inMemory("client")) var client: TubeSDKClient?

    @Presents var onboarding: OnboardingFeature.State?
  }

  enum Action {
    case buttonTapped
    case logoutButtonTapped
    case onboardingButtonTapped

    case onboarding(PresentationAction<OnboardingFeature.Action>)
  }

  @Dependency(\.authClient) var authClient
  @Dependency(\.dismiss) var dismiss

  var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .buttonTapped:
        return .none

      case .logoutButtonTapped:
        state.$session.withLock { $0 = nil }
        //      state.$client.withLock { $0.currentToken = nil }
        return .run { send in
          try? await authClient.deleteSession()
          await dismiss()
        }
      case .onboardingButtonTapped:
        state.onboarding = OnboardingFeature.State(
          onboardingStep: .launchScreen,
          launchScreen: OnboardingLaunchScreenFeature.State(),
          login: LoginFeature.State(),
          preferedLanguage: OnboardingPreferedLanguageFeature.State(),
          topics: OnboardingTopicsFeature.State(),
          recommendedChannels: OnboardingRecommendedChannelsFeature.State()
        )
        return .none
      case .onboarding(.presented(.finishOnboarding)):
        state.onboarding = nil
        return .none
      case .onboarding(_):
        return .none
      }
    }
    .ifLet(\.$onboarding, action: \.onboarding) {
      OnboardingFeature()
    }
  }
}

struct SettingsView: View {
  @Bindable var store: StoreOf<SettingsFeature>

  var body: some View {
    Form {
      if let client = store.client {
        Section {
          Button {
          } label: {
            Text(client.instance.host)
              .font(CustomFont.inclusiveSansRegular.swiftUIFont(size: 17, relativeTo: .body))
              .foregroundStyle(Color(uiColor: .label))
          }
        } header: {
          HStack {
            Text("Your Community")
              .font(
                CustomFont.inclusiveSansSemiBold.swiftUIFont(size: 13, relativeTo: .footnote)
              )
              .textCase(.uppercase)
              .foregroundStyle(Color("Label/Secondary"))
            Spacer()
          }
        }
        .listRowBackground(Color.Backgrounds.card)
      }

      if store.session != nil {
        Section {
          Button {
          } label: {
            Text("Display Name")
              .font(CustomFont.inclusiveSansRegular.swiftUIFont(size: 17, relativeTo: .body))
              .foregroundStyle(Color(uiColor: .label))
          }
          Button {
          } label: {
            Text("Email")
              .font(CustomFont.inclusiveSansRegular.swiftUIFont(size: 17, relativeTo: .body))
              .foregroundStyle(Color(uiColor: .label))
          }
          Button {
          } label: {
            HStack {
              Text("Password")
                .font(CustomFont.inclusiveSansRegular.swiftUIFont(size: 17, relativeTo: .body))
                .foregroundStyle(Color(uiColor: .label))
              Spacer()
              Text("Change")
                .foregroundStyle(Color("Label/Action"))
                .font(CustomFont.inclusiveSansRegular.swiftUIFont(size: 17, relativeTo: .body))
            }
          }
        } header: {
          HStack {
            Text("Account")
              .font(
                CustomFont.inclusiveSansSemiBold.swiftUIFont(size: 13, relativeTo: .footnote)
              )
              .textCase(.uppercase)
              .foregroundStyle(Color("Label/Secondary"))
            Spacer()
          }
        }
        .listRowBackground(Color.Backgrounds.card)
      }
      Section {
        Button {
        } label: {
          Text("Languages")
            .font(CustomFont.inclusiveSansRegular.swiftUIFont(size: 17, relativeTo: .body))
            .foregroundStyle(Color(uiColor: .label))
        }
        Button {
        } label: {
          Text("Prefered Categories")
            .font(CustomFont.inclusiveSansRegular.swiftUIFont(size: 17, relativeTo: .body))
            .foregroundStyle(Color(uiColor: .label))
        }
      } header: {
        HStack {
          Text("Recommendations")
            .font(
              CustomFont.inclusiveSansSemiBold.swiftUIFont(size: 13, relativeTo: .footnote)
            )
            .textCase(.uppercase)
            .foregroundStyle(Color("Label/Secondary"))
          Spacer()
        }
      }
      .listRowBackground(Color.Backgrounds.card)

      Button {
        store.send(.logoutButtonTapped)
      } label: {
        Text("Log out")
          .foregroundStyle(Color("Label/Action"))
          .font(CustomFont.inclusiveSansRegular.swiftUIFont(size: 17, relativeTo: .body))
      }
      .listRowBackground(Color.Backgrounds.card)
      Button {
        store.send(.onboardingButtonTapped)
      } label: {
        Text("Replay Onboarding")
          .foregroundStyle(Color("Label/Action"))
          .font(CustomFont.inclusiveSansRegular.swiftUIFont(size: 17, relativeTo: .body))
      }
      .listRowBackground(Color.Backgrounds.card)
    }
    .navigationTitle("Account Settings")
    .fullScreenCover(item: $store.scope(state: \.onboarding, action: \.onboarding)) { childStore in
      OnboardingView(store: childStore)
    }
    .scrollContentBackground(.hidden)
    .background(Color.Backgrounds.base)
  }
}

#Preview("Logged Out") {
  NavigationStack {
    SettingsView(
      store: Store(
        initialState: SettingsFeature.State()
      ) {
        SettingsFeature()
      })
  }
}

#Preview("Logged In") {
  NavigationStack {
    SettingsView(
      store: Store(
        initialState: SettingsFeature.State(
          session: Shared(
            wrappedValue: UserSession(
              username: "somepeertubeuser",
              host: "river.video",
              token: OAuthToken(accessToken: "", refreshToken: "", tokenType: "", expiresIn: 1)
            ), .inMemory("session")),
          client: Shared(
            wrappedValue: try! TubeSDKClient(scheme: "https", host: "peertube.wtf"),
            .inMemory("client"))
        )
      ) {
        SettingsFeature()
      })
  }
}
