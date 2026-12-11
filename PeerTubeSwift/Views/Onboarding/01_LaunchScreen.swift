//
//  LaunchScreen.swift
//  PeerTubeSwift
//
//  Created by Eric Wätke on 18.09.26.
//

import ComposableArchitecture
import FontKit
import SwiftUI

@Reducer
struct OnboardingLaunchScreenFeature {
  @ObservableState
  struct State: Equatable {
    @Presents var whatIsPeertube: WhatIsPeertubeFeature.State?
  }

  enum Action {
    case startWithoutAccountButtonTapped
    case usePeerTubeAccountButtonTapped
    case infoButtonTapped

    case whatIsPeertube(PresentationAction<WhatIsPeertubeFeature.Action>)
  }

  var body: some Reducer<State, Action> {
    Reduce { state, action in
      switch action {
      case .startWithoutAccountButtonTapped:
        return .none
      case .usePeerTubeAccountButtonTapped:
        return .none
      case .infoButtonTapped:
        state.whatIsPeertube = WhatIsPeertubeFeature.State()
        return .none

      case .whatIsPeertube(.presented(.dismiss)):
        state.whatIsPeertube = nil
        return .none
      case .whatIsPeertube(_):
        return .none
      }
    }
    .ifLet(\.$whatIsPeertube, action: \.whatIsPeertube) {
      WhatIsPeertubeFeature()
    }
  }
}

struct OnboardingLaunchScreenView: View {
  @Bindable var store: StoreOf<OnboardingLaunchScreenFeature>
  @State private var start = Date.now

  var body: some View {
    VStack {
      Text("Powered by PeerTube")
        .font(CustomFont.inclusiveSansSemiBold.swiftUIFont(size: 11, relativeTo: .caption2))
        .foregroundStyle(Color.Label.inverted)

      Spacer()

      headlineArea
        .padding(.top, 200)

      Spacer()

      actionArea
    }
    .background {
      Image("onboarding-background")
        .resizable()
        .aspectRatio(contentMode: .fill)
        .containerRelativeFrame(.horizontal)
        .ignoresSafeArea()
    }

    .sheet(item: $store.scope(state: \.whatIsPeertube, action: \.whatIsPeertube)) {
      whatIsPeertube in
      WhatIsPeerTubeView(store: whatIsPeertube)
        .presentationDetents([.large])
    }
    .zIndex(2)
    .containerRelativeFrame(.horizontal)
  }

  @ViewBuilder
  var headlineArea: some View {
    VStack {
      Text("River")
        .textCase(.uppercase)
        .font(CustomFont.fjallaOne.swiftUIFont(size: 79, relativeTo: .headline))
        .foregroundStyle(Color.Label.inverted)

      Text("Stream Videos Independent of the Tech Giants")
        .textCase(.uppercase)
        .font(CustomFont.fjallaOne.swiftUIFont(size: 28, relativeTo: .title))
        .multilineTextAlignment(.center)
        .foregroundStyle(Color.Label.inverted)
    }
    .padding()
  }

  @ViewBuilder
  var actionArea: some View {
    VStack {
      Button("Get Started Without Account") {
        store.send(.startWithoutAccountButtonTapped)
      }
      .buttonStyle(RiverButtonLarge(type: .primary))

      Button("Use Peertube Account") {
        store.send(.usePeerTubeAccountButtonTapped)
      }
      .buttonStyle(RiverButtonLarge(type: .secondary))

      Button("What’s Peertube?") {
        store.send(.infoButtonTapped)
      }
      .buttonStyle(RiverButtonLarge(type: .plain, foregroundStyle: Color.Label.inverted))
    }
  }
}

#Preview {
  OnboardingLaunchScreenView(
    store: Store(initialState: OnboardingLaunchScreenFeature.State()) {
      OnboardingLaunchScreenFeature()
    }
  )
}
