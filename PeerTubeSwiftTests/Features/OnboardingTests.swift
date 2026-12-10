import ComposableArchitecture
import Foundation
import GRDB
import SQLiteData
import Testing
import TubeSDK

@testable import PeerTubeSwift

private func onboardingState(
  step: OnboardingStep = .launchScreen,
  stepCount: OnboardingStepCount = .withoutLogin
) -> OnboardingFeature.State {
  OnboardingFeature.State(
    onboardingStep: step,
    onboardingStepCount: stepCount,
    nextButton: O_NextButtonFeature.State(variant: step.nextButtonVariant),
    launchScreen: .init(),
    login: .init(),
    preferedLanguage: .init(),
    topics: .init(),
    recommendedChannels: .init()
  )
}

private func appInitialState(
  hadOnboarding: Bool = false,
  onboarding: OnboardingFeature.State? = nil
) -> AppFeature.State {
  var state = AppFeature.State()
  state.$hadOnboarding.withLock { $0 = hadOnboarding }
  state.onboarding = onboarding
  return state
}

private struct PreferredLanguagesWriter {
  @Shared(.appStorage("preferedLanguages")) var languages: [Locale.Language] = []

  func write(_ languages: [Locale.Language]) {
    self.$languages.withLock { $0 = languages }
  }
}

private struct SharedFailingClientWriter {
  @Shared(.inMemory("client")) var client: TubeSDKClient = try! TubeSDKClient(
    scheme: "https", host: "peertube.wtf")

  func write(_ client: TubeSDKClient) {
    self.$client.withLock { $0 = client }
  }
}

private let subscribedRecommendation = ChannelRecommendation(
  channel: TubeSDK.VideoChannel(
    name: "alice",
    host: "peertube.example",
    displayName: "Alice"
  ),
  primaryLanguage: "en",
  category: "Activism"
)

private final class DismissRecorder: @unchecked Sendable {
  private let lock = NSLock()
  private var count = 0

  func record() {
    lock.lock()
    defer { lock.unlock() }
    count += 1
  }

  var invocations: Int {
    lock.lock()
    defer { lock.unlock() }
    return count
  }
}

private final class RequestedLanguagesRecorder: @unchecked Sendable {
  private let lock = NSLock()
  private var recorded: [[Locale.Language]] = []

  func record(_ languages: [Locale.Language]) {
    lock.lock()
    defer { lock.unlock() }
    recorded.append(languages)
  }

  var first: [Locale.Language]? {
    lock.lock()
    defer { lock.unlock() }
    return recorded.first
  }
}

@MainActor
struct OnboardingTests {
  @Test func startWithoutAccountWalksThroughFlow() async {
    let store = TestStore(
      initialState: OnboardingFeature.State(
        onboardingStep: .launchScreen,
        onboardingStepCount: .withoutLogin,
        launchScreen: .init(),
        login: .init(),
        preferedLanguage: .init(),
        topics: .init(),
        recommendedChannels: .init()
      )
    ) {
      OnboardingFeature()
    }

    await store.send(\.launchScreen.startWithoutAccountButtonTapped)

    await store.receive(\.setOnboardingStep, .preferedLanguage) {
      $0.onboardingStep = .preferedLanguage
    }

    await store.send(\.nextButton.nextButtonTapped, .next)
    await store.receive(\.setOnboardingStep, .topics) { $0.onboardingStep = .topics }

    await store.send(\.nextButton.nextButtonTapped, .next)
    await store.receive(\.recommendedChannels.loadChannelRecommendations) {
      $0.recommendedChannels.loading = true
    }
    await store.receive(\.setOnboardingStep, .recommendedChannels) {
      $0.onboardingStep = .recommendedChannels
      $0.nextButton.variant = .finish
    }
    await store.receive(\.recommendedChannels.saveChannelRecommendations, [ChannelRecommendation]())
    {
      $0.recommendedChannels.loading = false
    }

    await store.send(\.nextButton.nextButtonTapped, .finish)
    await store.receive(\.finishOnboarding)
  }

  @Test func launchScreenWithAccountGoesToCorrectScreen() async {
    let store = TestStore(initialState: onboardingState()) {
      OnboardingFeature()
    }

    await store.send(\.launchScreen.usePeerTubeAccountButtonTapped) {
      $0.onboardingStepCount = .withLogin
    }
    await store.receive(\.setOnboardingStep, .login) {
      $0.onboardingStep = .login
      $0.nextButton.variant = .login
    }
  }

  @Test func launchScreenWithoutAccountGoesToCorrectScreen() async {
    let store = TestStore(initialState: onboardingState()) {
      OnboardingFeature()
    }

    await store.send(\.launchScreen.startWithoutAccountButtonTapped)
    await store.receive(\.setOnboardingStep, .preferedLanguage) {
      $0.onboardingStep = .preferedLanguage
    }
  }

  @Test func launchScreenPeertubeInfoGoesToCorrectScreen() async {
    let store = TestStore(initialState: onboardingState()) {
      OnboardingFeature()
    }

    await store.send(\.launchScreen.infoButtonTapped) {
      $0.launchScreen.whatIsPeertube = WhatIsPeertubeFeature.State()
    }
  }

  @Test func loginBackButtonGoesBack() async {
    let store = TestStore(initialState: onboardingState(step: .login, stepCount: .withLogin)) {
      OnboardingFeature()
    }

    await store.send(\.backButtonTapped)
    await store.receive(\.collapseKeyboard)
    await store.receive(\.setOnboardingStep, .launchScreen) {
      $0.onboardingStep = .launchScreen
      $0.nextButton.variant = .next
    }
  }

  @Test func tappingLogInButtonCollapsesKeyboard() async {
    installOnboardingStubProtocol()

    var savedSessions: [UserSession] = []
    var state = onboardingState(step: .login, stepCount: .withLogin)
    state.login.username = "alice"
    state.login.password = "secret"

    let store = TestStore(initialState: state) {
      OnboardingFeature()
    } withDependencies: {
      $0.authClient = AuthClient(
        getSession: { nil },
        saveSession: { savedSessions.append($0) },
        deleteSession: {}
      )
    }

    await store.send(\.nextButton.nextButtonTapped, .login)

    await store.receive(\.collapseKeyboard)
    await store.receive(\.login.loginButtonTapped) {
      $0.login.isLoading = true
      $0.login.errorMessage = nil
    }

    await store.receive(\.login.loginResponse.success, stubbedSession()) {
      $0.login.isLoading = false
    }

    await store.receive(\.login.delegate.didLogin, stubbedSession())

    await store.receive(\.setOnboardingStep, .preferedLanguage) {
      $0.onboardingStep = .preferedLanguage
      $0.nextButton.variant = .next
    }
  }

  @Test func nextVariantFromLoginAdvancesToPreferedLanguage() async {
    let store = TestStore(initialState: onboardingState(step: .login, stepCount: .withLogin)) {
      OnboardingFeature()
    }

    await store.send(\.nextButton.nextButtonTapped, .next)
    await store.receive(\.collapseKeyboard)
    await store.receive(\.setOnboardingStep, .preferedLanguage) {
      $0.onboardingStep = .preferedLanguage
      $0.nextButton.variant = .next
    }
  }

  @Test func nextButtonVariantFollowsStep() {
    #expect(OnboardingStep.login.nextButtonVariant == .login)
    #expect(OnboardingStep.recommendedChannels.nextButtonVariant == .finish)
    #expect(OnboardingStep.launchScreen.nextButtonVariant == .next)
    #expect(OnboardingStep.preferedLanguage.nextButtonVariant == .next)
    #expect(OnboardingStep.topics.nextButtonVariant == .next)
  }

  @Test func backButtonWalksBackwardsWithoutAccount() async {
    let store = TestStore(
      initialState: onboardingState(step: .recommendedChannels, stepCount: .withoutLogin)
    ) {
      OnboardingFeature()
    }

    await store.send(\.backButtonTapped)
    await store.receive(\.setOnboardingStep, .topics) {
      $0.onboardingStep = .topics
      $0.nextButton.variant = .next
    }

    await store.send(\.backButtonTapped)
    await store.receive(\.setOnboardingStep, .preferedLanguage) {
      $0.onboardingStep = .preferedLanguage
    }

    await store.send(\.backButtonTapped)
    await store.receive(\.setOnboardingStep, .launchScreen) { $0.onboardingStep = .launchScreen }

    await store.send(\.backButtonTapped)
  }

  @Test func backFromPreferedLanguageGoesToLoginWhenWithLogin() async {
    let store = TestStore(
      initialState: onboardingState(step: .preferedLanguage, stepCount: .withLogin)
    ) {
      OnboardingFeature()
    }

    await store.send(\.backButtonTapped)
    await store.receive(\.setOnboardingStep, .login) {
      $0.onboardingStep = .login
      $0.nextButton.variant = .login
    }
  }

  @Test func skipButtonTappedInvokesDismiss() async {
    let recorder = DismissRecorder()
    let store = TestStore(initialState: onboardingState()) {
      OnboardingFeature()
    } withDependencies: {
      $0.dismiss = DismissEffect { recorder.record() }
    }

    let task = await store.send(\.skipButtonTapped)
    await task.finish()
    #expect(recorder.invocations == 1)
  }

  @Test func finishFromRecommendedChannelsFinishesEvenWhenWithLogin() async {
    let store = TestStore(
      initialState: onboardingState(step: .recommendedChannels, stepCount: .withLogin)
    ) {
      OnboardingFeature()
    }

    await store.send(\.nextButton.nextButtonTapped, .finish)
    await store.receive(\.finishOnboarding)
    #expect(store.state.onboardingStep == .recommendedChannels)
  }

  // TDD (blocked on OnboardingStep.rules — does not compile yet):
  //
  // @Test func backFromRulesGoesToRecommendedChannels() async {
  //   let store = TestStore(
  //     initialState: onboardingState(step: .rules, stepCount: .withLogin)
  //   ) {
  //     OnboardingFeature()
  //   }
  //   await store.send(\.backButtonTapped)
  //   await store.receive(\.setOnboardingStep, .recommendedChannels) {
  //     $0.onboardingStep = .recommendedChannels
  //   }
  // }
}

@MainActor
struct OnboardingLanguageTests {
  @Test func defaultLanguagesResolveRegionQualifiedIdentifiers() {
    let languages = Locale.Language.defaultPreferredLanguages(
      preferred: ["en-US", "de-DE", "zh-Hans-CN"],
      system: Locale.Language.systemLanguages
    )
    expectNoDifference(languages.map(\.minimalIdentifier), ["en", "de", "zh"])
  }

  @Test func defaultLanguagesAreDeduplicated() {
    let languages = Locale.Language.defaultPreferredLanguages(
      preferred: ["en-US", "en"],
      system: Locale.Language.systemLanguages
    )
    #expect(languages.count == 1)
  }

  @Test func addLanguageButtonTappedPresentsSheet() async throws {
    let initialState = OnboardingPreferedLanguageFeature.State()
    let languages = initialState.languages
    let store = TestStore(initialState: initialState) {
      OnboardingPreferedLanguageFeature()
    }

    await store.send(\.addLanguageButtonTapped) {
      $0.addLanguageSheet = OnboardingLanguageListFeature.State(
        alreadySelectedLanguages: languages)
    }
  }

  @Test func languageTappedAddsLanguageAndDismissesSheet() async throws {
    PreferredLanguagesWriter().write([])
    var initialState = OnboardingPreferedLanguageFeature.State()
    guard
      let newLanguage = Locale.Language.systemLanguages.first(where: {
        !initialState.languages.contains($0)
      })
    else {
      Issue.record("Expected at least one system language not yet selected")
      return
    }
    initialState.addLanguageSheet = OnboardingLanguageListFeature.State(
      alreadySelectedLanguages: initialState.languages)
    let store = TestStore(initialState: initialState) {
      OnboardingPreferedLanguageFeature()
    }

    await store.send(.addLanguageSheet(.presented(.languageTapped(newLanguage)))) {
      $0.$languages.withLock { languages in languages.append(newLanguage) }
    }
    await store.receive(\.dismissSheet) { $0.addLanguageSheet = nil }
  }

  @Test func languageTappedForAlreadySelectedLanguageOnlyDismissesSheet() async throws {
    let language = Locale.Language(identifier: "en")
    var initialState = OnboardingPreferedLanguageFeature.State()
    initialState.$languages.withLock { $0 = [language] }
    initialState.addLanguageSheet = OnboardingLanguageListFeature.State(
      alreadySelectedLanguages: [language])
    let store = TestStore(initialState: initialState) {
      OnboardingPreferedLanguageFeature()
    }

    await store.send(.addLanguageSheet(.presented(.languageTapped(language))))
    await store.receive(\.dismissSheet) { $0.addLanguageSheet = nil }
  }

  @Test func sheetDismissButtonDismissesSheet() async throws {
    var initialState = OnboardingPreferedLanguageFeature.State()
    initialState.addLanguageSheet = OnboardingLanguageListFeature.State(
      alreadySelectedLanguages: initialState.languages)
    let store = TestStore(initialState: initialState) {
      OnboardingPreferedLanguageFeature()
    }

    await store.send(.addLanguageSheet(.presented(.dismissButtonTapped)))
    await store.receive(\.dismissSheet) { $0.addLanguageSheet = nil }
  }

  @Test func removeLanguageTappedRemovesLanguage() async throws {
    guard let language = Locale.Language.systemLanguages.first else {
      Issue.record("Expected at least one system language")
      return
    }
    var initialState = OnboardingPreferedLanguageFeature.State()
    initialState.$languages.withLock { $0 = [language] }
    let store = TestStore(initialState: initialState) {
      OnboardingPreferedLanguageFeature()
    }

    await store.send(\.removeLanguageTapped, language) {
      $0.$languages.withLock { $0 = [] }
    }
  }

  @Test func languageListStateExcludesAlreadySelectedLanguages() async throws {
    guard let language = Locale.Language.systemLanguages.first else {
      Issue.record("Expected at least one system language")
      return
    }
    let state = OnboardingLanguageListFeature.State(alreadySelectedLanguages: [language])

    #expect(!state.availableLanguages.contains(language))
    #expect(!state.preferedLanguages.contains(language))
  }

  @Test func tappingCategoryAddsItToSelection() async throws {
    guard let category = shownCategories.keys.first else {
      Issue.record("Expected at least one shown category")
      return
    }
    var initialState = OnboardingTopicsFeature.State()
    initialState.$selectedCategories.withLock { $0 = [] }
    let store = TestStore(initialState: initialState) {
      OnboardingTopicsFeature()
    }

    await store.send(\.tappedOnCategoryCard, category) {
      $0.$selectedCategories.withLock { $0 = [category] }
    }
  }

  @Test func tappingSelectedCategoryRemovesIt() async throws {
    guard let category = shownCategories.keys.first else {
      Issue.record("Expected at least one shown category")
      return
    }
    var initialState = OnboardingTopicsFeature.State()
    initialState.$selectedCategories.withLock { $0 = [category] }
    let store = TestStore(initialState: initialState) {
      OnboardingTopicsFeature()
    }

    await store.send(\.tappedOnCategoryCard, category) {
      $0.$selectedCategories.withLock { $0 = [] }
    }
  }
}

@MainActor
struct OnboardingRulesTests {
  @Test func acceptGuidelinesToggleUpdatesSharedState() async {
    var initialState = OnboardingRulesFeature.State()
    initialState.$acceptedGuidelines.withLock { $0 = false }
    let store = TestStore(initialState: initialState) {
      OnboardingRulesFeature()
    }

    await store.send(.acceptGuidelinesToggleTapped(true)) {
      $0.$acceptedGuidelines.withLock { $0 = true }
    }
    await store.send(.acceptGuidelinesToggleTapped(false)) {
      $0.$acceptedGuidelines.withLock { $0 = false }
    }
  }

  @Test func acceptPrivacyPolicyToggleUpdatesSharedState() async {
    var initialState = OnboardingRulesFeature.State()
    initialState.$acceptedPrivacyPolicy.withLock { $0 = false }
    let store = TestStore(initialState: initialState) {
      OnboardingRulesFeature()
    }

    await store.send(.acceptPrivacyPolicyToggleTapped(true)) {
      $0.$acceptedPrivacyPolicy.withLock { $0 = true }
    }
    await store.send(.acceptPrivacyPolicyToggleTapped(false)) {
      $0.$acceptedPrivacyPolicy.withLock { $0 = false }
    }
  }
}

@MainActor
struct AppOnboardingTests {
  @Test func taskOpensOnboardingWhenNotSeenBefore() async {
    let store = TestStore(initialState: appInitialState(hadOnboarding: false)) {
      AppFeature()
    } withDependencies: {
      try! $0.bootstrapDatabase()
    }

    await store.send(\.task)
    await store.receive(\.openOnboarding) { $0.onboarding = onboardingState() }
    await store.receive(\.sessionLoaded, .none) { $0.isLoaded = true }
  }

  @Test func finishOnboardingDismissesOnboardingAndMarksDone() async {
    let store = TestStore(
      initialState: appInitialState(
        hadOnboarding: false,
        onboarding: onboardingState(step: .recommendedChannels, stepCount: .withoutLogin)
      )
    ) {
      AppFeature()
    } withDependencies: {
      try! $0.bootstrapDatabase()
    }

    #expect(store.state.onboarding != nil)

    await store.send(.onboarding(.presented(.finishOnboarding))) {
      $0.onboarding = nil
      $0.$hadOnboarding.withLock { $0 = true }
    }
  }

  @Test func skipButtonDismissesOnboardingAndMarksDone() async {
    let recorder = DismissRecorder()
    let store = TestStore(
      initialState: appInitialState(hadOnboarding: false, onboarding: onboardingState())
    ) {
      AppFeature()
    } withDependencies: {
      try! $0.bootstrapDatabase()
      $0.dismiss = DismissEffect { recorder.record() }
    }

    #expect(store.state.onboarding != nil)

    await store.send(.onboarding(.presented(.skipButtonTapped))) {
      $0.$hadOnboarding.withLock { $0 = true }
    }
    await store.receive(\.onboarding.dismiss) {
      $0.onboarding = nil
    }
  }
}

extension BaseSuite {
  @MainActor
  @Suite(.serialized) struct OnboardingStepMappingTests {
    @Test func stepIndexFollowsStepCount() {
      expectNoDifference(OnboardingStep.launchScreen.stepIndex(for: .withLogin), 0)
      expectNoDifference(OnboardingStep.launchScreen.stepIndex(for: .withoutLogin), 0)
      expectNoDifference(OnboardingStep.login.stepIndex(for: .withLogin), 1)
      expectNoDifference(OnboardingStep.login.stepIndex(for: .withoutLogin), -1)
      expectNoDifference(OnboardingStep.preferedLanguage.stepIndex(for: .withLogin), 2)
      expectNoDifference(OnboardingStep.preferedLanguage.stepIndex(for: .withoutLogin), 1)
      expectNoDifference(OnboardingStep.topics.stepIndex(for: .withLogin), 3)
      expectNoDifference(OnboardingStep.topics.stepIndex(for: .withoutLogin), 2)
      expectNoDifference(OnboardingStep.recommendedChannels.stepIndex(for: .withLogin), 4)
      expectNoDifference(OnboardingStep.recommendedChannels.stepIndex(for: .withoutLogin), 3)
      expectNoDifference(OnboardingStepCount.withLogin.rawValue, 5)
      expectNoDifference(OnboardingStepCount.withoutLogin.rawValue, 3)
    }

    @Test func headlineIsShownOnlyOnContentSteps() {
      expectNoDifference(
        OnboardingStep.preferedLanguage.headline, "Select your Prefered Languages")
      expectNoDifference(
        OnboardingStep.topics.headline, "What topics are you interested in?")
      expectNoDifference(
        OnboardingStep.recommendedChannels.headline, "Which Creators Do You Find Interesting?")
      expectNoDifference(OnboardingStep.launchScreen.headline, nil)
      expectNoDifference(OnboardingStep.login.headline, nil)
    }

    @Test func visibilityFlagsFollowStep() {
      let steps: [OnboardingStep] = [
        .launchScreen, .login, .preferedLanguage, .topics, .recommendedChannels,
      ]
      for step in steps {
        let isLaunch = step == .launchScreen
        let isLogin = step == .login
        expectNoDifference(step.nextButtonVisible, !isLaunch)
        expectNoDifference(step.backButtonVisible, !isLaunch)
        expectNoDifference(step.onboardingHeaderVisible, !isLaunch && !isLogin)
        expectNoDifference(step.skipButtonVisible, !isLaunch && !isLogin)
      }
    }

    @Test func nextButtonLabelsFollowVariant() {
      expectNoDifference(O_NextButtonVariant.next.label, "Next")
      expectNoDifference(O_NextButtonVariant.login.label, "Login")
      expectNoDifference(O_NextButtonVariant.finish.label, "Finish")
    }
  }
}

extension BaseSuite {
  @MainActor
  @Suite(.serialized) struct OnboardingHardenedFlowTests {
    @Test func collapseKeyboardClearsFocusedField() async {
      var state = onboardingState(step: .login, stepCount: .withLogin)
      state.login.focusedField = .password
      let store = TestStore(initialState: state) {
        OnboardingFeature()
      }

      await store.send(\.collapseKeyboard) {
        $0.login.focusedField = nil
      }
    }

    @Test func successfulLoginAdvancesToLanguageAndFlipsVariant() async {
      let store = TestStore(initialState: onboardingState(step: .login, stepCount: .withLogin)) {
        OnboardingFeature()
      }

      await store.send(.login(.delegate(.didLogin(stubbedSession()))))
      await store.receive(\.setOnboardingStep, .preferedLanguage) {
        $0.onboardingStep = .preferedLanguage
        $0.nextButton.variant = .next
      }
    }

    @Test func withAccountWalksFromSuccessfulLoginToFinish() async {
      let store = TestStore(initialState: onboardingState(step: .login, stepCount: .withLogin)) {
        OnboardingFeature()
      }

      await store.send(.login(.delegate(.didLogin(stubbedSession()))))
      await store.receive(\.setOnboardingStep, .preferedLanguage) {
        $0.onboardingStep = .preferedLanguage
        $0.nextButton.variant = .next
      }

      await store.send(\.nextButton.nextButtonTapped, .next)
      await store.receive(\.setOnboardingStep, .topics) {
        $0.onboardingStep = .topics
      }

      await store.send(\.nextButton.nextButtonTapped, .next)
      await store.receive(\.recommendedChannels.loadChannelRecommendations) {
        $0.recommendedChannels.loading = true
      }
      await store.receive(\.setOnboardingStep, .recommendedChannels) {
        $0.onboardingStep = .recommendedChannels
        $0.nextButton.variant = .finish
      }
      await store.receive(
        \.recommendedChannels.saveChannelRecommendations, [ChannelRecommendation]()
      ) {
        $0.recommendedChannels.loading = false
      }

      await store.send(\.nextButton.nextButtonTapped, .finish)
      await store.receive(\.finishOnboarding)
    }

    @Test func backFromTopicsGoesToLanguageWhenWithLogin() async {
      let store = TestStore(
        initialState: onboardingState(step: .topics, stepCount: .withLogin)
      ) {
        OnboardingFeature()
      }

      await store.send(\.backButtonTapped)
      await store.receive(\.setOnboardingStep, .preferedLanguage) {
        $0.onboardingStep = .preferedLanguage
      }
    }

    @Test func selectedLanguageIsVisibleInParentState() async throws {
      PreferredLanguagesWriter().write([])
      let store = TestStore(
        initialState: onboardingState(step: .preferedLanguage, stepCount: .withoutLogin)
      ) {
        OnboardingFeature()
      }
      let alreadySelected = store.state.preferedLanguage.languages
      guard
        let language = Locale.Language.systemLanguages.first(where: {
          !alreadySelected.contains($0)
        })
      else {
        Issue.record("Expected a system language not yet selected")
        return
      }

      await store.send(\.preferedLanguage.addLanguageButtonTapped) {
        $0.preferedLanguage.addLanguageSheet = OnboardingLanguageListFeature.State(
          alreadySelectedLanguages: alreadySelected
        )
      }
      await store.send(
        .preferedLanguage(.addLanguageSheet(.presented(.languageTapped(language))))
      ) {
        $0.preferedLanguage.$languages.withLock { $0 = alreadySelected + [language] }
      }
      await store.receive(\.preferedLanguage.dismissSheet) {
        $0.preferedLanguage.addLanguageSheet = nil
      }

      expectNoDifference(store.state.preferedLanguage.languages, alreadySelected + [language])
    }

    @Test func selectedTopicsAreVisibleInParentState() async throws {
      guard let category = shownCategories.keys.first else {
        Issue.record("Expected at least one shown category")
        return
      }
      let store = TestStore(
        initialState: {
          var state = onboardingState(step: .topics, stepCount: .withoutLogin)
          state.topics.$selectedCategories.withLock { $0 = [] }
          return state
        }()
      ) {
        OnboardingFeature()
      }

      await store.send(\.topics.tappedOnCategoryCard, category) {
        $0.topics.$selectedCategories.withLock { $0 = [category] }
      }
      expectNoDifference(store.state.topics.selectedCategories, [category])
    }

    @Test func finishButtonTappedDismissesOnboarding() async {
      let store = TestStore(
        initialState: appInitialState(
          hadOnboarding: false,
          onboarding: onboardingState(step: .recommendedChannels, stepCount: .withoutLogin))
      ) {
        AppFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
      }

      #expect(store.state.onboarding != nil)

      await store.send(
        .onboarding(.presented(.nextButton(.nextButtonTapped(.finish))))
      ) {
        $0.$hadOnboarding.withLock { $0 = true }
      }
      await store.receive(\.onboarding.presented.finishOnboarding) {
        $0.onboarding = nil
      }
    }

    @Test func finishButtonTappedDismissesOnboardingInDebugSettings() async {
      let store = TestStore(
        initialState: SettingsFeature.State(
          onboarding: onboardingState(step: .recommendedChannels, stepCount: .withoutLogin))
      ) {
        SettingsFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
      }

      #expect(store.state.onboarding != nil)

      await store.send(
        .onboarding(.presented(.nextButton(.nextButtonTapped(.finish))))
      )
      await store.receive(\.onboarding.presented.finishOnboarding) {
        $0.onboarding = nil
      }
    }
  }
}

extension BaseSuite {
  @MainActor
  @Suite(.serialized) struct AppOnboardingHardenedTests {
    @Test func settingsReplayPresentsOnboarding() async {
      let store = TestStore(initialState: SettingsFeature.State()) {
        SettingsFeature()
      } withDependencies: {
        try! $0.bootstrapDatabase()
      }

      await store.send(\.onboardingButtonTapped) {
        $0.onboarding = OnboardingFeature.State(
          onboardingStep: .launchScreen,
          launchScreen: OnboardingLaunchScreenFeature.State(),
          login: LoginFeature.State(),
          preferedLanguage: OnboardingPreferedLanguageFeature.State(),
          topics: OnboardingTopicsFeature.State(),
          recommendedChannels: OnboardingRecommendedChannelsFeature.State()
        )
      }
    }
  }
}

extension BaseSuite {
  @MainActor
  @Suite(.serialized) struct RecommendedChannelsTests {
    @Test func channelsStepStartsEmptyUntilRecommendationsLoad() {
      let state = OnboardingRecommendedChannelsFeature.State()
      #expect(state.hasChannels == false)
    }

    @Test func channelsResponseDecodesHighlightedAndRecommended() throws {
      let json = """
        {
          "highlighted": [
            {
              "channel": {
                "id": 1,
                "name": "highlighted",
                "host": "peertube.example",
                "displayName": "Highlighted"
              },
              "primaryLanguage": "en",
              "category": "Art"
            }
          ],
          "recommended": [
            {
              "channel": {
                "id": 2,
                "name": "alice",
                "host": "peertube.example",
                "displayName": "Alice",
                "followersCount": 880,
                "createdAt": "2026-02-19T00:46:37.338Z",
                "updatedAt": "2026-12-09T14:26:58.536Z",
                "avatars": [
                  {
                    "fileUrl": "https://peertube.example/avatars/alice-48.jpg",
                    "width": 48,
                    "height": 48,
                    "path": null,
                    "createdAt": "2026-02-22T13:19:37.562Z",
                    "updatedAt": "2026-12-07T13:09:04.769Z"
                  }
                ],
                "banners": [
                  {
                    "fileUrl": "https://peertube.example/banners/alice.jpg",
                    "width": 1920,
                    "height": 317,
                    "path": "/lazy-static/banners/alice.jpg"
                  }
                ]
              },
              "primaryLanguage": "de",
              "category": "Activism"
            },
            {
              "channel": {
                "id": 3,
                "name": "bob",
                "host": "peertube.example",
                "displayName": "Bob",
                "avatars": [],
                "banners": []
              },
              "primaryLanguage": null,
              "category": "Art"
            }
          ]
        }
        """

      let decoded = try TubeDecoder().decode(ChannelsResponse.self, from: Data(json.utf8))

      #expect(decoded.highlighted.first?.channel.name == "highlighted")
      #expect(decoded.recommended.count == 2)
      #expect(decoded.recommended.first?.channel.name == "alice")
      #expect(decoded.recommended.first?.channel.host == "peertube.example")
      #expect(decoded.recommended.first?.channel.displayName == "Alice")
      #expect(
        decoded.recommended.first?.channel.avatars?.first?.fileUrl
          == "https://peertube.example/avatars/alice-48.jpg")
      #expect(
        decoded.recommended.first?.channel.banners?.first?.fileUrl
          == "https://peertube.example/banners/alice.jpg")
      #expect(decoded.recommended.first?.channel.createdAt != nil)
      #expect(decoded.recommended.first?.primaryLanguage == "de")
      #expect(decoded.recommended.first?.category == "Activism")
      #expect(decoded.recommended.last?.channel.avatars?.isEmpty == true)
      #expect(decoded.recommended.last?.primaryLanguage == nil)
      #expect(decoded.recommended.last?.category == "Art")
    }

    @Test func loadChannelRecommendationsPassesSelectedLanguages() async {
      let recorder = RequestedLanguagesRecorder()
      let selected = [
        Locale.Language(identifier: "de-DE"),
        Locale.Language(identifier: "en-GB"),
      ]
      var initialState = OnboardingRecommendedChannelsFeature.State()
      initialState.$selectedLanguages.withLock { $0 = selected }

      let store = TestStore(initialState: initialState) {
        OnboardingRecommendedChannelsFeature()
      } withDependencies: {
        $0.channelDiscovery.getRecommendedChannels = { _, languages in
          recorder.record(languages)
          return []
        }
      }

      await store.send(.loadChannelRecommendations) { $0.loading = true }
      await store.receive(\.saveChannelRecommendations, [ChannelRecommendation]()) {
        $0.loading = false
      }

      #expect(recorder.first == selected)
    }

    @Test func subscribingToRecommendedChannelPersistsFeedVisibleSubscription() async throws {
      let channel = subscribedRecommendation
      let channelID = "alice@peertube.example"

      let database = try appDatabase()

      let store = TestStore(
        initialState: OnboardingRecommendedChannelsFeature.State()
      ) {
        OnboardingRecommendedChannelsFeature()
      } withDependencies: {
        $0.defaultDatabase = database
        $0.channelDiscovery.getRecommendedChannels = { _, _ in [channel] }
        $0.channelDiscovery.loadAvatar = { _, _ in nil }
        $0.peertubeOrchestrator.syncInstanceInfo = { host, _ in
          Instance(host: host, scheme: "https")
        }
      }
      store.exhaustivity = .off

      await store.send(.loadChannelRecommendations)
      await store.receive(\.saveChannelRecommendations)

      await store.send(.channels(.element(id: channelID, action: .subscribeButtonTapped)))
      await store.finish()

      let subscriptionExists = try await database.read { db in
        try Row.fetchOne(
          db,
          sql: "SELECT 1 FROM peertubeSubscriptions WHERE channelID = ?",
          arguments: [channelID]
        ) != nil
      }
      #expect(subscriptionExists)

      let channelExists = try await database.read { db in
        try Row.fetchOne(
          db,
          sql: "SELECT 1 FROM videoChannels WHERE id = ?",
          arguments: [channelID]
        ) != nil
      }
      #expect(channelExists)
    }

    @Test func savingRecommendationsLoadsExistingSubscriptionState() async throws {
      let database = try appDatabase()
      try await database.write { db in
        try db.execute(
          sql: """
            INSERT INTO "instances" ("host", "scheme") VALUES ('peertube.example', 'https');
            INSERT INTO "videoChannels" ("id", "name", "instanceID")
              VALUES ('alice@peertube.example', 'Alice', 'peertube.example');
            INSERT INTO "peertubeSubscriptions" ("channelID", "notifyOnNewVideo")
              VALUES ('alice@peertube.example', 1);
            """)
      }

      let store = TestStore(
        initialState: OnboardingRecommendedChannelsFeature.State()
      ) {
        OnboardingRecommendedChannelsFeature()
      } withDependencies: {
        $0.defaultDatabase = database
        $0.defaultInMemoryStorage = InMemoryStorage()
        $0.channelDiscovery.getRecommendedChannels = { _, _ in [subscribedRecommendation] }
        $0.peertubeOrchestrator.syncInstanceInfo = { host, _ in
          Instance(host: host, scheme: "https")
        }
      }
      store.exhaustivity = .off

      await store.send(.loadChannelRecommendations)
      await store.receive(\.saveChannelRecommendations)
      await store.receive(\.channels[id: "alice@peertube.example"].subscriptionStateLoaded)
      await store.receive(
        \.channels[id: "alice@peertube.example"].notificationBell.setToggleState, true)
      await store.finish()
    }

    @Test func channelTappedLoadsChannelByNameAtHost() async {
      let host = "peertube.example"
      let avatarUrl = "https://peertube.example/avatars/alice.jpg"
      let bannerUrl = "https://peertube.example/banners/alice.jpg"
      let channel = TubeSDK.VideoChannel(
        id: 2,
        name: "alice",
        avatars: [TubeSDK.ActorImage(fileUrl: avatarUrl)],
        host: host,
        displayName: "Alice",
        description: "Alice's channel",
        banners: [TubeSDK.ActorImage(fileUrl: bannerUrl)]
      )

      let store = TestStore(
        initialState: OnboardingRecommendedChannelsFeature.State()
      ) {
        OnboardingRecommendedChannelsFeature()
      } withDependencies: {
        $0.defaultInMemoryStorage = InMemoryStorage()
      }
      store.exhaustivity = .off

      await store.send(.channelTapped(host: host, channel: channel))

      #expect(store.state.channelDetails?.host == host)
      #expect(store.state.channelDetails?.instance?.host == host)
      #expect(store.state.channelDetails?.channelName == "Alice")
    }

    @Test func channelSheetLoadsExistingSubscriptionState() async throws {
      let database = try appDatabase()
      try await database.write { db in
        try db.execute(
          sql: """
            INSERT INTO "instances" ("host", "scheme") VALUES ('peertube.example', 'https');
            INSERT INTO "videoChannels" ("id", "name", "instanceID")
              VALUES ('alice@peertube.example', 'Alice', 'peertube.example');
            INSERT INTO "peertubeSubscriptions" ("channelID", "notifyOnNewVideo")
              VALUES ('alice@peertube.example', 1);
            """)
      }

      let storage = InMemoryStorage()
      let failingTransport = TubeTransport { _ in
        throw URLError(.badServerResponse)
      }
      let failingClient = try TubeSDKClient(
        scheme: "https", host: "peertube.wtf", token: nil, transport: failingTransport)

      let store = TestStore(
        initialState: {
          SharedFailingClientWriter().write(failingClient)
          return OnboardingRecommendedChannelsFeature.State()
        }()
      ) {
        OnboardingRecommendedChannelsFeature()
      } withDependencies: {
        $0.defaultDatabase = database
        $0.defaultInMemoryStorage = storage
        $0.channelDiscovery.getRecommendedChannels = { _, _ in [subscribedRecommendation] }
        $0.peertubeOrchestrator.syncInstanceInfo = { host, _ in
          Instance(host: host, scheme: "https")
        }
      }
      store.exhaustivity = .off

      await store.send(.loadChannelRecommendations)
      await store.receive(\.saveChannelRecommendations)
      await store.send(
        .channelTapped(host: "peertube.example", channel: subscribedRecommendation.channel))
      await store.receive(
        \.channelDetails.presented.channelPreview.subscriptionStateLoaded,
        timeout: .seconds(15))

      #expect(store.state.channelDetails?.channelPreview.isSubscribedToChannel == true)

      await store.receive(
        \.channelDetails.presented.channelPreview.notificationBell.setToggleState, true,
        timeout: .seconds(15))

      #expect(store.state.channelDetails?.channelPreview.notificationBell.isOn == true)
    }
  }
}
