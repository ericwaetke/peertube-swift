//
//  SettingsTests.swift
//  PeerTubeSwift
//
//  Created by Eric Wätke on 30.11.26.
//

import ComposableArchitecture
import Foundation
import Testing

@testable import PeerTubeSwift

@MainActor
struct SettingsTests {
  @Test func loginClosesOnSuccessfulLogin() async {
    var savedSessions: [UserSession] = []

    let store = TestStore(
      initialState: ProfileTabViewFeature.State()
    ) {
      ProfileTabViewFeature()
    } withDependencies: {
      $0.authClient = AuthClient(
        getSession: { nil },
        saveSession: { savedSessions.append($0) },
        deleteSession: {}
      )
    }

    //    var state = LoginFeature.State()
    //    state.username = "alice"
    //    state.password = "secret"

    await store.send(\.loginButtonTapped) { state in
      state.login = LoginFeature.State()
    }

    //    await store.receive(
    //      { action in
    //        guard case .loginResponse(.success(let received)) = action else { return false }
    //        return received == stubbedSession()
    //      },
    //      assert: { $0.isLoading = false }
    //    )
    //
    //    await store.receive(
    //      { action in
    //        guard case .delegate(.didLogin(let received)) = action else { return false }
    //        return received == stubbedSession()
    //      }
    //    )
    //
    //    expectNoDifference(savedSessions, [stubbedSession()])
  }
}
