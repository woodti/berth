import BerthCore
import Foundation
import SwiftUI

enum SidebarDestination: String, CaseIterable, Identifiable {
    case workbench
    case keys
    case tunnels
    case snippets

    var id: String { rawValue }

    var title: String {
        switch self {
        case .workbench: "工作台"
        case .keys: "密钥库"
        case .tunnels: "隧道"
        case .snippets: "片段库"
        }
    }

    var systemImage: String {
        switch self {
        case .workbench: "terminal"
        case .keys: "key.fill"
        case .tunnels: "point.3.connected.trianglepath.dotted"
        case .snippets: "text.badge.star"
        }
    }
}

enum InspectorSection: String, CaseIterable, Identifiable {
    case sftp
    case tunnels
    case snippets
    case monitor

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sftp: "文件"
        case .tunnels: "转发"
        case .snippets: "片段"
        case .monitor: "概览"
        }
    }

    var systemImage: String {
        switch self {
        case .sftp: "folder"
        case .tunnels: "point.3.connected.trianglepath.dotted"
        case .snippets: "text.badge.star"
        case .monitor: "waveform.path.ecg"
        }
    }
}

enum SplitOrientation: String, Sendable {
    case horizontal
    case vertical
}

enum SessionStatus: Equatable {
    case connecting
    case connected
    case disconnected(String?)
    case localReady

    var isConnected: Bool {
        switch self {
        case .connected, .localReady: true
        case .connecting, .disconnected: false
        }
    }

    var label: String {
        switch self {
        case .connecting: "正在连接"
        case .connected: "SSH 已连接"
        case .disconnected: "连接已断开"
        case .localReady: "本地 Shell"
        }
    }
}

enum PaneKind {
    case remote(host: HostEntry, spec: ResolvedConnectionSpec, jumpSpecs: [ResolvedConnectionSpec])
    case localShell
}

/// 终端标签页，支持多分屏、广播输入与 Agent 状态汇总。
@MainActor @Observable
final class TerminalTabModel: Identifiable {
    let id = UUID()
    var title: String
    var environment: HostEnvironment
    var panes: [TerminalPaneModel]
    var activePaneID: UUID
    var splitOrientation: SplitOrientation = .horizontal
    var isBroadcastEnabled: Bool = false

    init(title: String, environment: HostEnvironment, initialPane: TerminalPaneModel) {
        self.title = title
        self.environment = environment
        self.panes = [initialPane]
        self.activePaneID = initialPane.id
    }

    var activePane: TerminalPaneModel? {
        panes.first(where: { $0.id == activePaneID }) ?? panes.first
    }

    var aggregatedAgentState: AgentObservation? {
        panes.compactMap(\.agentObservation).first(where: { $0.agentName != nil })
    }
}

extension HostEnvironment {
    var badgeColor: Color {
        switch self {
        case .development: .green
        case .staging: .orange
        case .production: .red
        case .sandbox: .blue
        }
    }
}
