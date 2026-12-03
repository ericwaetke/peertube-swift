//
//  SettingsTests.swift
//  PeerTubeSwift
//
//  Created by Eric Wätke on 30.11.26.
//

import ComposableArchitecture
import DependenciesTestSupport
import Foundation
import Testing
import TubeSDK

@testable import PeerTubeSwift

@MainActor
struct SettingsTests {
  @Test func openLogin() async {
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

  @Test func closeOnSuccessfulLogin() async {
    installOnboardingStubProtocol()

    var savedSessions: [UserSession] = []
    var state = LoginFeature.State()
    state.username = "alice"
    state.password = "secret"

    let store = TestStore(
      initialState: ProfileTabViewFeature.State(
        login: state
      )
    ) {
      ProfileTabViewFeature()
    } withDependencies: {
      $0.defaultInMemoryStorage = InMemoryStorage()
      $0.urlSession = URLSession(configuration: .ephemeral)
      $0.authClient = AuthClient(
        getSession: { nil },
        saveSession: { savedSessions.append($0) },
        deleteSession: {}
      )
    }

    store.exhaustivity = .off
    await store.send(\.login.loginButtonTapped) {
      $0.login?.errorMessage = nil
      $0.login?.isLoading = true
    }

    await store.receive(\.login.loginResponse.success) {
      $0.login?.isLoading = false
    }

    await store.receive(\.login.delegate.didLogin, stubbedSession()) {
      $0.$session.withLock { $0 = stubbedSession() }
      $0.$client.withLock {
        $0 = try! TubeSDKClient(
          scheme: "https", host: onboardingTestHost, token: stubbedToken()
        )
      }
      $0.login = nil
    }
    await store.receive(\.checkInstanceHealth)

    await store.receive(\.delegate.didLogin)
    await store.receive(\.instanceHealthResponse.success) {
      $0.healthStatus = .healthy(stubbedServerConfig())
    }
    #expect(store.state.session == stubbedSession())
    #expect(store.state.login == nil)
    #expect(store.state.healthStatus == .healthy(stubbedServerConfig()))
    expectNoDifference(savedSessions, [stubbedSession()])

  }

  @Test func logoutPopsSettingsAndReturnsToProfileRoot() async {
    var deletedSessions = 0

    var state = ProfileTabFeature.State()
    state.path.append(
      .settings(
        SettingsFeature.State(
          session: Shared(wrappedValue: stubbedSession(), .inMemory("session"))
        )
      )
    )

    let store = TestStore(initialState: state) {
      ProfileTabFeature()
    } withDependencies: {
      $0.authClient = AuthClient(
        getSession: { nil },
        saveSession: { _ in },
        deleteSession: { deletedSessions += 1 }
      )
    }

    let settingsId = state.path.ids.first!

    await store.send(\.path[id: settingsId].settings.logoutButtonTapped)
    await store.receive(\.path.popFrom, settingsId) {
      $0.path.pop(from: settingsId)
    }

    #expect(deletedSessions == 1)
    expectNoDifference(store.state.path.count, 0)
  }
}
