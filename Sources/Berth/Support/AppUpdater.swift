import AppKit
import Observation
import Sparkle
import SwiftUI

/// 应用内更新（Sparkle 2）。检查、下载、EdDSA 校验、开发者签名验证与重启替换均由 Sparkle 处理。
@MainActor @Observable
final class AppUpdater: NSObject {
    static let shared = AppUpdater()

    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observers: [NSKeyValueObservation] = []

    private(set) var canCheck = false
    private(set) var automaticallyChecksForUpdates = false
    private(set) var automaticallyDownloadsUpdates = false
    private(set) var pendingVersion: String?

    var isAvailable: Bool { controller != nil }

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    }

    func start() {
        let info = Bundle.main.infoDictionary ?? [:]
        guard controller == nil,
              let feed = info["SUFeedURL"] as? String, !feed.isEmpty, feed != "__FEED_URL__",
              let key = info["SUPublicEDKey"] as? String, !key.isEmpty, key != "__UPDATE_PUBLIC_KEY__"
        else { return }

        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: self
        )
        self.controller = controller
        observers = [
            observe(controller.updater, \.canCheckForUpdates) { $0.canCheck = $1 },
            observe(controller.updater, \.automaticallyChecksForUpdates) { $0.automaticallyChecksForUpdates = $1 },
            observe(controller.updater, \.automaticallyDownloadsUpdates) { $0.automaticallyDownloadsUpdates = $1 },
        ]
    }

    func checkForUpdates() {
        NSApp.activate()
        controller?.updater.checkForUpdates()
    }

    func setAutomaticallyChecksForUpdates(_ enabled: Bool) {
        controller?.updater.automaticallyChecksForUpdates = enabled
        if !enabled {
            controller?.updater.automaticallyDownloadsUpdates = false
        }
    }

    func setAutomaticallyDownloadsUpdates(_ enabled: Bool) {
        controller?.updater.automaticallyDownloadsUpdates = enabled
    }

    private func observe(
        _ updater: SPUUpdater,
        _ key: KeyPath<SPUUpdater, Bool>,
        _ apply: @escaping @MainActor @Sendable (AppUpdater, Bool) -> Void
    ) -> NSKeyValueObservation {
        updater.observe(key, options: [.initial, .new]) { [weak self] _, change in
            guard let value = change.newValue else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                apply(self, value)
            }
        }
    }
}

extension AppUpdater: @preconcurrency SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem,
        andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        if !handleShowingUpdate {
            pendingVersion = update.displayVersionString
        }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        pendingVersion = nil
    }

    func standardUserDriverWillFinishUpdateSession() {
        pendingVersion = nil
    }
}

struct CheckForUpdatesButton: View {
    var updater = AppUpdater.shared

    var body: some View {
        Button(updater.pendingVersion.map { "更新到 \($0)…" } ?? "检查更新…") {
            updater.checkForUpdates()
        }
        .disabled(!updater.canCheck)
    }
}
