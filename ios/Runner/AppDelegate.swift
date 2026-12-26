import AVFoundation
import Flutter
import UIKit

@main
@MainActor
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "daybreak/alarms", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    let store = AlarmStore.shared
    store.changed = { channel.invokeMethod("changed", arguments: nil) }
    store.observe()
    NotificationCenter.default.addObserver(
      self, selector: #selector(resumeChallenge(_:)), name: UIApplication.didBecomeActiveNotification, object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(pauseChallenge(_:)), name: UIApplication.willResignActiveNotification, object: nil)
    channel.setMethodCallHandler { call, result in
      Task { @MainActor in
        let arguments = call.arguments as? [String: Any] ?? [:]
        do {
          switch call.method {
          case "settings":
            if let url = URL(string: UIApplication.openSettingsURLString) {
              await UIApplication.shared.open(url)
            }
            result(nil)
          case "preview":
            try store.audio.preview(arguments["sound"] as? String ?? "stop")
            result(nil)
          default:
            result(try await store.call(call.method, args: arguments))
          }
        } catch {
          result(FlutterError(code: "alarm", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  @objc private func resumeChallenge(_ notification: Notification) {
    AlarmStore.shared.changed?()
  }

  @objc private func pauseChallenge(_ notification: Notification) {
    AlarmStore.shared.audio.stop()
  }
}

/// AlarmKit owns every scheduled alert. This player is only for sound previews
/// and for an explicitly opened challenge while Daybreak is in the foreground.
@MainActor
final class ChallengeAudio {
  private var player: AVAudioPlayer?
  private var playing: String?
  private var deadline: Task<Void, Never>?

  func stop() {
    deadline?.cancel()
    deadline = nil
    player?.stop()
    player = nil
    playing = nil
  }

  private func play(_ sound: String, repeatSound: Bool) throws {
    guard let url = Bundle.main.url(forResource: sound, withExtension: "wav") else {
      throw AlarmFailure("Preview unavailable for this sound.")
    }
    let audio = try AVAudioPlayer(contentsOf: url)
    audio.numberOfLoops = repeatSound ? -1 : 0
    guard audio.play() else { throw AlarmFailure("Unable to play sound.") }
    player = audio
  }

  func preview(_ sound: String) throws {
    stop()
    if sound == "stop" { return }
    guard sound == "dawn" || sound == "pulse" else {
      throw AlarmFailure("Use a test alarm to hear the system sound.")
    }
    try play(sound, repeatSound: false)
  }

  func update(for entry: AlarmEntry?) {
    guard UIApplication.shared.applicationState == .active,
          let entry, let session = entry.session, session.active, session.opened,
          !session.silent else {
      if playing != nil { stop() }
      return
    }
    let wait = session.quietUntil?.timeIntervalSinceNow ?? 0
    if playing == session.occurrence && player?.isPlaying == true && wait <= 0 { return }
    stop()
    playing = session.occurrence
    deadline = Task {
      if wait > 0 {
        do {
          try await Task.sleep(for: .seconds(wait))
        } catch { return }
      }
      guard !Task.isCancelled, UIApplication.shared.applicationState == .active else { return }
      // The AlarmKit default tone is not exposed to audio players.
      try? play(entry.rule.sound == "pulse" ? "pulse" : "dawn", repeatSound: true)
    }
  }
}
