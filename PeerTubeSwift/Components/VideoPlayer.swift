import AVKit
import ObjectiveC
import SwiftUI
import TubeSDK

struct SeekRequest: Equatable {
  let time: Int
  let id = UUID()
}

struct VideoPlayerView: View {
  @Binding var isPlayerReady: Bool
  var onTimeUpdate: ((Int) -> Void)?
  var onPlaybackStateChange: ((Bool) -> Void)?
  let videoFiles: [TubeSDK.VideoFile]
  let selectedVideoFile: TubeSDK.VideoFile?
  var startTime: Int?
  var seekRequest: SeekRequest?
  var videoTitle: String?
  var channelName: String?
  var thumbnailPath: String?
  var pauseTrigger: Int = 0
  var playerManager: PlayerManager?
  var videoId: String?

  init(
    isPlayerReady: Binding<Bool> = .constant(false),
    onTimeUpdate: ((Int) -> Void)? = nil,
    onPlaybackStateChange: ((Bool) -> Void)? = nil,
    videoFiles: [TubeSDK.VideoFile],
    selectedVideoFile: TubeSDK.VideoFile?,
    startTime: Int? = nil,
    seekRequest: SeekRequest? = nil,
    videoTitle: String? = nil,
    channelName: String? = nil,
    thumbnailPath: String? = nil,
    pauseTrigger: Int = 0,
    playerManager: PlayerManager? = nil,
    videoId: String? = nil
  ) {
    _isPlayerReady = isPlayerReady
    self.onTimeUpdate = onTimeUpdate
    self.onPlaybackStateChange = onPlaybackStateChange
    self.videoFiles = videoFiles
    self.selectedVideoFile = selectedVideoFile
    self.startTime = startTime
    self.seekRequest = seekRequest
    self.videoTitle = videoTitle
    self.channelName = channelName
    self.thumbnailPath = thumbnailPath
    self.pauseTrigger = pauseTrigger
    self.playerManager = playerManager
    self.videoId = videoId
  }

  var body: some View {
    ZStack {
      VideoPlayerViewControllerRepresentable(
        isPlayerReady: $isPlayerReady,
        onTimeUpdate: onTimeUpdate,
        onPlaybackStateChange: onPlaybackStateChange,
        videoFiles: videoFiles,
        selectedVideoFile: selectedVideoFile,
        startTime: startTime,
        seekRequest: seekRequest,
        videoTitle: videoTitle,
        channelName: channelName,
        thumbnailPath: thumbnailPath,
        pauseTrigger: pauseTrigger,
        playerManager: playerManager,
        videoId: videoId
      )
      .allowsHitTesting(isPlayerReady)

      if !isPlayerReady {
        Color.black
          .ignoresSafeArea()

        ProgressView()
          .progressViewStyle(.circular)
          .tint(.white)
          .scaleEffect(1.2)
      }
    }
  }
}

private struct VideoPlayerViewControllerRepresentable: UIViewControllerRepresentable {
  @Binding var isPlayerReady: Bool
  var onTimeUpdate: ((Int) -> Void)? = nil
  var onPlaybackStateChange: ((Bool) -> Void)? = nil
  let videoFiles: [TubeSDK.VideoFile]
  let selectedVideoFile: TubeSDK.VideoFile?
  var startTime: Int? = nil
  var seekRequest: SeekRequest? = nil
  var videoTitle: String? = nil
  var channelName: String? = nil
  var thumbnailPath: String? = nil
  var pauseTrigger: Int = 0
  var playerManager: PlayerManager? = nil
  var videoId: String? = nil

  @MainActor
  final class Coordinator: NSObject {
    var parent: VideoPlayerViewControllerRepresentable
    var timeObserver: Any?
    var player: AVPlayer?
    var statusObservation: NSKeyValueObservation?
    var timeControlObservation: NSKeyValueObservation?
    var initialSeekPerformed = false
    var lastSeekRequestId: UUID?
    var hasNotifiedPlayerReady = false
    var lastPauseTrigger: Int = 0
    var isReusedPlayer = false
    var pendingSeekTime: CMTime?

    init(_ parent: VideoPlayerViewControllerRepresentable) {
      self.parent = parent
    }

    func addObserver(to player: AVPlayer) {
      removeObserver()
      self.player = player

      timeControlObservation = player.observe(\.timeControlStatus) { [weak self] player, _ in
        let status = player.timeControlStatus
        Task { @MainActor [weak self] in
          self?.handleTimeControlStatus(status)
        }
      }

      handleTimeControlStatus(player.timeControlStatus)

      let interval = CMTime(seconds: 5.0, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
      timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) {
        [weak self] time in
        let seconds = Int(time.seconds)
        Task { @MainActor [weak self] in
          self?.parent.onTimeUpdate?(seconds)
        }
      }
    }

    private func handleTimeControlStatus(_ status: AVPlayer.TimeControlStatus) {
      let isPlaying = status == .playing
      parent.onPlaybackStateChange?(isPlaying)

      guard isPlaying, !hasNotifiedPlayerReady else { return }

      hasNotifiedPlayerReady = true
      parent.isPlayerReady = true

      if let startTime = parent.startTime, startTime > 0, !initialSeekPerformed {
        initialSeekPerformed = true
        performSeekWhenReady(time: CMTime(seconds: Double(startTime), preferredTimescale: 600))
      }
    }

    func performSeekWhenReady(time: CMTime) {
      guard let player, let item = player.currentItem else { return }

      pendingSeekTime = time

      if item.status == .readyToPlay {
        executePendingSeek()
      } else {
        statusObservation?.invalidate()
        statusObservation = item.observe(\.status) { [weak self] observedItem, _ in
          let status = observedItem.status
          Task { @MainActor [weak self] in
            guard status == .readyToPlay else { return }
            self?.executePendingSeek()
            self?.statusObservation?.invalidate()
            self?.statusObservation = nil
          }
        }
      }
    }

    private func executePendingSeek() {
      guard let player, let time = pendingSeekTime else { return }

      pendingSeekTime = nil
      player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
        player.play()
      }
    }

    func removeObserver() {
      if let observer = timeObserver, let player {
        player.removeTimeObserver(observer)
        timeObserver = nil
      }
      statusObservation?.invalidate()
      statusObservation = nil
      timeControlObservation?.invalidate()
      timeControlObservation = nil
    }
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(self)
  }

  func makeUIViewController(context: Context) -> AVPlayerViewController {
    let session = AVAudioSession.sharedInstance()
    try? session.setCategory(.playback, mode: .moviePlayback)
    try? session.setActive(true)

    let playerViewController = AVPlayerViewController()

    if let videoId, let existingPlayer = playerManager?.existingPlayer(for: videoId) {
      playerViewController.player = existingPlayer
      context.coordinator.isReusedPlayer = true
      context.coordinator.hasNotifiedPlayerReady = true
      context.coordinator.initialSeekPerformed = true
      context.coordinator.addObserver(to: existingPlayer)
      Task { @MainActor in
        isPlayerReady = true
      }
    } else if let player = createPlayerWithCombinedStreams() {
      playerViewController.player = player
      context.coordinator.addObserver(to: player)
      playerManager?.register(player: player, videoId: videoId ?? "")
    }

    #if targetEnvironment(preview)
    #else
      playerViewController.player?.play()
    #endif

    return playerViewController
  }

  static func dismantleUIViewController(
    _ uiViewController: AVPlayerViewController,
    coordinator: Coordinator
  ) {
    coordinator.removeObserver()
  }

  func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
    context.coordinator.parent = self

    if context.coordinator.isReusedPlayer {
      if !isPlayerReady {
        Task { @MainActor in
          isPlayerReady = true
        }
      }
      return
    }

    if pauseTrigger != context.coordinator.lastPauseTrigger {
      context.coordinator.lastPauseTrigger = pauseTrigger
      uiViewController.player?.pause()
    }

    if let req = seekRequest, context.coordinator.lastSeekRequestId != req.id {
      context.coordinator.lastSeekRequestId = req.id
      context.coordinator.performSeekWhenReady(
        time: CMTime(seconds: Double(req.time), preferredTimescale: 600))
    }

    guard let selectedFile = selectedVideoFile,
      let selectedURL = selectedFile.bestPlaybackURL
    else {
      return
    }

    if let currentItem = uiViewController.player?.currentItem,
      let currentURL = (currentItem.asset as? AVURLAsset)?.url
    {
      let currentOriginalURL = getOriginalURL(from: currentURL)

      if currentOriginalURL?.absoluteString == selectedURL.absoluteString {
        if !context.coordinator.initialSeekPerformed, let startTime = startTime, startTime > 0 {
          context.coordinator.performSeekWhenReady(
            time: CMTime(seconds: Double(startTime), preferredTimescale: 600))
          context.coordinator.initialSeekPerformed = true
        }
        return
      }
    }

    context.coordinator.hasNotifiedPlayerReady = false
    isPlayerReady = false

    let currentTime = uiViewController.player?.currentTime()
    let wasPlaying = uiViewController.player?.rate != 0

    if let currentPlayer = uiViewController.player {
      currentPlayer.pause()
      currentPlayer.replaceCurrentItem(with: nil)

      if let currentItem = currentPlayer.currentItem,
        let currentAsset = currentItem.asset as? AVURLAsset
      {
        currentAsset.resourceLoader.setDelegate(nil, queue: nil)
      }
    }

    if let newPlayer = createPlayerWithCombinedStreams() {
      uiViewController.player = newPlayer
      context.coordinator.addObserver(to: newPlayer)
      playerManager?.register(player: newPlayer, videoId: videoId ?? "")

      if let currentTime {
        context.coordinator.performSeekWhenReady(time: currentTime)
      }
      if wasPlaying {
        newPlayer.play()
      }
    }
  }

  private func getOriginalURL(from url: URL) -> URL? {
    if url.scheme == "peertube-hls" {
      var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
      components?.scheme = url.host == "localhost" ? "http" : "https"
      return components?.url
    }
    return url
  }

  private func applyMetadata(to playerItem: AVPlayerItem) {
    var metadataItems: [AVMetadataItem] = []

    if let title = videoTitle {
      let titleItem = AVMutableMetadataItem()
      titleItem.identifier = .commonIdentifierTitle
      titleItem.value = title as NSString
      titleItem.extendedLanguageTag = "und"
      metadataItems.append(titleItem)
    }

    if let channel = channelName {
      let artistItem = AVMutableMetadataItem()
      artistItem.identifier = .commonIdentifierArtist
      artistItem.value = channel as NSString
      artistItem.extendedLanguageTag = "und"
      metadataItems.append(artistItem)
    }

    if let path = thumbnailPath, let url = URL(string: path) {
      Task {
        do {
          let (data, _) = try await URLSession.shared.data(from: url)
          if let image = UIImage(data: data), let pngData = image.pngData() {
            let artworkItem = AVMutableMetadataItem()
            artworkItem.identifier = .commonIdentifierArtwork
            artworkItem.value = pngData as NSData
            artworkItem.dataType = "public.png"
            artworkItem.extendedLanguageTag = "und"

            await MainActor.run {
              var currentMetadata = playerItem.externalMetadata
              currentMetadata.append(artworkItem)
              playerItem.externalMetadata = currentMetadata
            }
          }
        } catch {}
      }
    }

    playerItem.externalMetadata = metadataItems
  }

  private func createPlayerWithCombinedStreams() -> AVPlayer? {
    guard let selectedFile = selectedVideoFile else {
      return nil
    }

    let (primaryFile, audioFile) = VideoFileHelper.findBestVideoAudioCombination(
      from: videoFiles,
      targetVideoFile: selectedFile
    )

    guard let primary = primaryFile,
      let playbackURL = primary.bestPlaybackURL
    else {
      return nil
    }

    if primary.hasCompleteStreams || audioFile == nil {
      let playerItem = AVPlayerItem(url: playbackURL)
      applyMetadata(to: playerItem)
      return AVPlayer(playerItem: playerItem)
    }

    return createPlayerWithResourceLoader(
      videoURL: playbackURL,
      videoFile: primary,
      audioFile: audioFile
    )
  }

  private func createPlayerWithResourceLoader(
    videoURL: URL,
    videoFile: TubeSDK.VideoFile,
    audioFile: TubeSDK.VideoFile?
  ) -> AVPlayer? {
    let delegate = PlaylistLoaderDelegate(
      videoURL,
      videoFile: videoFile,
      audioFile: audioFile
    )

    let playerAsset = AVURLAsset(url: delegate.customSchemeURL)
    playerAsset.resourceLoader.setDelegate(delegate, queue: .main)

    objc_setAssociatedObject(
      playerAsset,
      "PlaylistLoaderDelegate",
      delegate,
      .OBJC_ASSOCIATION_RETAIN_NONATOMIC
    )

    let playerItem = AVPlayerItem(asset: playerAsset)
    applyMetadata(to: playerItem)
    return AVPlayer(playerItem: playerItem)
  }
}

#if DEBUG
  extension VideoPlayerView {
    static var preview: VideoPlayerView {
      let sampleVideoFile = TubeSDK.VideoFile(
        id: 1,
        resolution: TubeSDK.VideoResolutionConstant(id: 1, label: "720p"),
        fileUrl: "https://sample-videos.com/zip/10/mp4/720/mp4/SampleVideo_720x480_1mb.mp4",
        playlistUrl:
          "https://sample-videos.com/zip/10/mp4/720/mp4/SampleVideo_720x480_1mb.mp4",
        hasAudio: true,
        hasVideo: true
      )

      return VideoPlayerView(
        videoFiles: [sampleVideoFile],
        selectedVideoFile: sampleVideoFile
      )
    }
  }
#endif
