//
//  04_Topics.swift
//  PeerTubeSwift
//
//  Created by Eric Wätke on 21.09.26.
//

import ComposableArchitecture
import FontKit
import PeerSeekSDK
import SwiftUI

@Reducer
struct OnboardingTopicsFeature {
  @ObservableState
  struct State: Equatable {
    @Shared(.appStorage("interestedCategories")) var selectedCategories: Set<PeerSeekSDK.Category> =
      []
  }

  enum Action {
    case tappedOnCategoryCard(PeerSeekSDK.Category)
  }

  var body: some Reducer<State, Action> {
    Reduce { state, action in
      switch action {
      case .tappedOnCategoryCard(let category):
        if state.selectedCategories.contains(category) {
          withAnimation {
            state.$selectedCategories.withLock {
              $0.remove(category)
            }
          }
          return .run { _ in
            await UIImpactFeedbackGenerator(style: .soft).impactOccurred()
          }
        } else {
          withAnimation {
            state.$selectedCategories.withLock {
              $0.insert(category)
            }
          }
          return .run { _ in
            await UIImpactFeedbackGenerator(style: .medium).impactOccurred()
          }
        }
      }
    }
  }
}

struct OnboardingTopicsView: View {
  let store: StoreOf<OnboardingTopicsFeature>

  var body: some View {
    ScrollView(.vertical) {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 170))]) {
        ForEach(Array(shownCategories.keys), id: \.self) { category in
          CategoryCard(category: category)
            .onTapGesture {
              store.send(.tappedOnCategoryCard(category))
            }
            //            .overlay(alignment: .topLeading) {
            //              ZStack {
            //                Circle()
            //                  .stroke(
            //                    store.selectedCategories.contains(category)
            //                      ? Color.Fill.primary
            //                    : Color.Label.secondary,
            //                    lineWidth: 1.5
            //                  )
            //                  .fill(
            //                    store.selectedCategories.contains(category)
            //                      ? Color.Fill.primary
            //                      : Color(uiColor: .tertiaryLabel)
            //                  )
            //                  .frame(height: 22)
            //                if store.selectedCategories.contains(category) {
            //                  Image(systemName: "checkmark")
            //                    .font(.system(size: 14.5))
            //                    .fontWeight(.semibold)
            //                    .foregroundStyle(.white)
            //                }
            //              }
            //              .padding(12)
            //            }
            .overlay {
              if store.selectedCategories.contains(category) {
                RoundedRectangle(cornerRadius: 14)
                  .inset(by: -4)
                  .stroke(Color.Fill.primary, lineWidth: 3)
              }
            }
            .scaleEffect(store.selectedCategories.contains(category) ? 0.96 : 1)
        }
      }
      .padding()
    }
  }

}

#Preview {
  NavigationStack {
    OnboardingTopicsView(
      store: Store(initialState: OnboardingTopicsFeature.State()) {
        OnboardingTopicsFeature()
      }
    )
  }
}
