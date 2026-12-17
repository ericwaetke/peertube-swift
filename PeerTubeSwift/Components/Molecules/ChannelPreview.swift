import ComposableArchitecture
import Dependencies
import FontKit
import SQLiteData
import SwiftUI
import TubeSDK

enum ChannelPreviewVariant {
  case regular
  case prominent
}

@Reducer
struct ChannelPreviewFeature {
  @ObservableState
  struct State: Equatable, Identifiable {
    let host: String
    /// Stable row identity, independent of later channel/instance updates.
    let channelID: String
    @Shared(.inMemory("client")) var client: TubeSDKClient = try! TubeSDKClient(
      scheme: "https", host: "peertube.wtf")

    var userBadge: UserBadgeFeature.State
    var notificationBell: NotificationBellFeature.State
    var videoChannel: TubeSDK.VideoChannel?
    var instance: Instance?
    var isSubscribedToChannel = false
    var isLoadingAvatar = false
    var variant: ChannelPreviewVariant = .regular
    var language: String?
    var primaryCategory: String?

    var id: String { channelID }

    init(
      host: String,
      notificationBell: NotificationBellFeature.State,
      videoChannel: TubeSDK.VideoChannel?,
      instance: Instance? = nil,
      isSubscribedToChannel: Bool = false,
      variant: ChannelPreviewVariant = .regular,
      language: String? = nil,
      primaryCategory: String? = nil,
      channelID: String? = nil
    ) {
      self.host = host
      self.channelID = channelID ?? "\(videoChannel?.name ?? "")@\(videoChannel?.host ?? host)"
      self.notificationBell = notificationBell
      self.videoChannel = videoChannel
      self.instance = instance
      self.isSubscribedToChannel = isSubscribedToChannel
      self.userBadge = UserBadgeFeature.State(
        variant: .medium,
        avatarUrl: videoChannel?.avatars?.first?.fileUrl,
        channelDisplayName: videoChannel?.displayName ?? "Unknown Channel",
        instanceDisplayName: videoChannel?.host ?? "Unknown Community",
        instanceIconUrl: instance?.avatarUrl
      )
      self.variant = variant
      self.language = language
      self.primaryCategory = primaryCategory
    }
  }

  enum Action {
    case notificationBell(NotificationBellFeature.Action)
    case userBadge(UserBadgeFeature.Action)

    case loadChannelPreview(TubeSDK.VideoChannel)
    case loadAvatarIfNeeded
    case avatarLoaded(String?)
    case instanceLoaded(Instance)
    case subscribeButtonTapped
    case changeSubscriptionState(Bool)
    case subscriptionStateLoaded(Bool, Bool)
    case channelTapped
  }

  @Dependency(\.channelDiscovery) var channelDiscovery

  var body: some ReducerOf<Self> {
    Scope(state: \.notificationBell, action: \.notificationBell) {
      NotificationBellFeature()
    }
    Reduce { state, action in
      switch action {
      case .notificationBell:
        return .none
      case .userBadge(_):
        return .none

      case .loadChannelPreview(let videoChannel):
        state.videoChannel = videoChannel
        state.userBadge = UserBadgeFeature.State(
          variant: .medium,
          avatarUrl: videoChannel.avatars?.first?.fileUrl,
          channelDisplayName: videoChannel.displayName ?? "Unknown Channel",
          instanceDisplayName: videoChannel.host ?? "Unknown Community",
          instanceIconUrl: state.instance?.avatarUrl
        )
        // Get channel info for subscription
        guard let channelUsername = videoChannel.name,
          let channelHost = videoChannel.host
        else {
          return .none
        }

        let channelId = "\(channelUsername)@\(channelHost)"

        // Fetch instance info for avatar
        return .run {
          [client = state.client, channelHost = channelHost, channelId = channelId] send in
          @Dependency(\.defaultDatabase) var database
          @Dependency(\.peertubeOrchestrator) var peertubeOrchestrator

          await send(.notificationBell(.setChannelId(channelId)))

          // Fetch instance avatar
          if let instanceObj = try? await peertubeOrchestrator.syncInstanceInfo(
            channelHost, database)
          {
            await send(.instanceLoaded(instanceObj))
          }

          // Load subscription state
          var localIsSubscribed = false
          var localNotificationState = false
          if let subscription = try? await database.read({ db in
            try PeertubeSubscription.where { $0.channelID.eq(channelId) }.fetchOne(db)
          }) {
            localIsSubscribed = true
            localNotificationState = subscription.notifyOnNewVideo
          }

          if client.currentToken != nil {
            let isSubscribed = try? await client.checkSubscription(channelUri: channelId)
            await send(
              .subscriptionStateLoaded(isSubscribed ?? localIsSubscribed, localNotificationState))
          } else {
            await send(.subscriptionStateLoaded(localIsSubscribed, localNotificationState))
          }
        }

      case .loadAvatarIfNeeded:
        guard !state.isLoadingAvatar,
          state.videoChannel?.avatars?.first?.fileUrl == nil,
          let handle = state.videoChannel?.name,
          let host = state.videoChannel?.host
        else { return .none }

        state.isLoadingAvatar = true
        return .run { [handle, host] send in
          let url = await channelDiscovery.loadAvatar(handle, host)
          await send(.avatarLoaded(url))
        }
        .cancellable(id: "avatar-\(handle)@\(host)", cancelInFlight: true)

      case .avatarLoaded(let url):
        state.isLoadingAvatar = false
        guard let url else { return .none }

        state.videoChannel?.avatars = [ActorImage(fileUrl: url)]
        // UserBadgeFeature.State's fields are all `let`, so rebuild it.
        state.userBadge = UserBadgeFeature.State(
          variant: .medium,
          avatarUrl: url,
          channelDisplayName: state.videoChannel?.displayName ?? "Unknown Channel",
          instanceDisplayName: state.videoChannel?.host ?? "Unknown Community",
          instanceIconUrl: state.instance?.avatarUrl
        )
        return .none

      case .instanceLoaded(let instance):
        state.instance = instance
        if state.userBadge.instanceIconUrl != instance.avatarUrl {
          state.userBadge = UserBadgeFeature.State(
            variant: .medium,
            avatarUrl: state.videoChannel?.avatars?.first?.fileUrl,
            channelDisplayName: state.videoChannel?.displayName ?? "Unknown Channel",
            instanceDisplayName: state.videoChannel?.host ?? "Unknown Community",
            instanceIconUrl: instance.avatarUrl
          )
        }

        return .none

      case .subscribeButtonTapped:
        let isSubscribed = state.isSubscribedToChannel
        return .send(.changeSubscriptionState(!isSubscribed))

      case .changeSubscriptionState(let newSubscriptionState):
        state.isSubscribedToChannel = newSubscriptionState
        let videoChannel = state.videoChannel
        return .run {
          [
            client = state.client,
            videoChannel = videoChannel,
            newSubscriptionState = newSubscriptionState
          ] _ in
          @Dependency(\.defaultDatabase) var database

          guard let videoChannel = videoChannel,
            let channelUsername = videoChannel.name,
            let channelHost = videoChannel.host
          else {
            return
          }

          let channelId = "\(channelUsername)@\(channelHost)"

          await withErrorReporting {
            if newSubscriptionState {
              try await database.write { db in
                if try Instance.find(channelHost).fetchOne(db) == nil {
                  try Instance.insert {
                    Instance(host: channelHost, scheme: "https")
                  }.execute(db)
                }

                if try VideoChannel.find(channelId).fetchOne(db) == nil {
                  try VideoChannel.insert {
                    VideoChannel(
                      id: channelId,
                      name: videoChannel.displayName ?? channelUsername,
                      avatarUrl: videoChannel.avatars?.first?.fileUrl,
                      instanceID: channelHost
                    )
                  }.execute(db)
                }

                try PeertubeSubscription.insert {
                  PeertubeSubscription.Draft(channelID: channelId, createdAt: .now)
                }.execute(db)
              }
              if client.currentToken != nil {
                try? await client.addSubscription(channelUri: channelId)
              }
            } else {
              try await database.write { db in
                try PeertubeSubscription.where { $0.channelID.eq(channelId) }.delete().execute(db)
              }
              if client.currentToken != nil {
                try? await client.removeSubscription(channelUri: channelId)
              }
            }
          }
        }

      case .subscriptionStateLoaded(let isSubscribed, let notifyOnNewVideo):
        state.isSubscribedToChannel = isSubscribed
        return .run { send in
          await send(.notificationBell(.setToggleState(notifyOnNewVideo)))
        }

      case .channelTapped:
        return .none
      }
    }
  }
}

struct ChannelPreviewView: View {
  @Bindable var store: StoreOf<ChannelPreviewFeature>

  var body: some View {
    if store.variant == .prominent {
      VStack(alignment: .leading, spacing: 12) {
        mainChannelPreview

        if let description = store.videoChannel?.description {
          Text(description)
            .font(CustomFont.inclusiveSansRegular.swiftUIFont(size: 15, relativeTo: .subheadline))
            .foregroundStyle(Color.Label.primary)
            .lineLimit(2)
        }

        if store.language != nil || store.primaryCategory != nil {
          // Language and Category Tag
          HStack {
            if let language = store.language {
              HStack(spacing: 4) {
                Image(systemName: "globe")
                Text(language)
              }
              .foregroundStyle(Color.Label.primary)
              .padding(.horizontal, 6)
              .padding(.vertical, 3)
              .background(
                RoundedRectangle(cornerRadius: 7)
                  .fill(Color.Fill.secondary)
              )
            }

            if let primaryCategory = store.primaryCategory {
              Text(primaryCategory)
                .foregroundStyle(Color.Label.primary)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                  RoundedRectangle(cornerRadius: 7)
                    .fill(Color(uiColor: .quaternaryLabel))
                )
            }
          }
        }
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 20)
      .background(
        RoundedRectangle(cornerRadius: 26)
          .fill(Color.Backgrounds.card)
          .stroke(.separator, lineWidth: 0.33)
      )
    } else {
      mainChannelPreview
    }
  }

  @ViewBuilder
  var mainChannelPreview: some View {
    HStack(alignment: .center, spacing: 12) {
      UserBadge(
        store: store.scope(
          state: \.userBadge,
          action: \.userBadge
        ))

      Spacer()

      subscribeButton
    }
    .animation(.spring, value: store.state.isSubscribedToChannel)
  }

  private var subscribeButton: some View {
    HStack(spacing: 4) {
      if store.state.isSubscribedToChannel {
        NotificationBell(
          store: store.scope(
            state: \.notificationBell,
            action: \.notificationBell
          )
        )
        .transition(.move(edge: .trailing).combined(with: .blurReplace))
      }

      Button {
        store.send(.subscribeButtonTapped)
      } label: {
        Text(store.state.isSubscribedToChannel ? "Unsubscribe" : "Subscribe")
          .transaction { transaction in
            transaction.animation = nil
          }
      }
      .buttonStyle(
        store.state.isSubscribedToChannel
          ? RiverButtonSmall(type: .secondary) : RiverButtonSmall(type: .primary))
    }
  }
}

#Preview {
  let _ = prepareDependencies {
    try! $0.bootstrapDatabase()
    try! $0.defaultDatabase.seed()
  }

  return VStack {
    Spacer()
    VStack {
      Text("Regular")
      ChannelPreviewView(
        store: Store(
          initialState: ChannelPreviewFeature.State(
            host: "peertube.cpy.re",
            notificationBell: NotificationBellFeature.State(
              channelId: "chocopie@peertube.cpy.re",
              isOn: false
            ),
            videoChannel: TubeSDK.VideoChannel(
              id: 1,
              name: "chocopie",
              host: "peertube.cpy.re",
              displayName: "Choco Pie Channel",
              description: "This is a test channel description."
            ),
            variant: .regular
          )
        ) {
          ChannelPreviewFeature()
        }
      )
    }
    VStack {
      Text("Prominent")
      ChannelPreviewView(
        store: Store(
          initialState: ChannelPreviewFeature.State(
            host: "peertube.cpy.re",
            notificationBell: NotificationBellFeature.State(
              channelId: "chocopie@peertube.cpy.re",
              isOn: false
            ),
            videoChannel: TubeSDK.VideoChannel(
              id: 1,
              name: "chocopie",
              host: "peertube.cpy.re",
              displayName: "Choco Pie Channel",
              description: "This is a test channel description."
            ),
            variant: .prominent,
            language: "EN",
          )
        ) {
          ChannelPreviewFeature()
        }
      )
    }
    Spacer()
  }
  .background(Color(uiColor: .secondarySystemBackground))
}
