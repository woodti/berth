import BerthCore
import Foundation
import SwiftUI

/// 终端主题配色。
enum TerminalThemeOption: String, CaseIterable, Identifiable {
    case berthAbyss = "berth-abyss"
    case midnightSlate = "midnight-slate"
    case solarizedDark = "solarized-dark"
    case systemPaper = "system-paper"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .berthAbyss: "深海港湾（默认）"
        case .midnightSlate: "静谧石板"
        case .solarizedDark: "Solarized Dark"
        case .systemPaper: "浅色暖纸"
        }
    }

    var backgroundColor: NSColor {
        switch self {
        case .berthAbyss: NSColor(calibratedRed: 0.06, green: 0.09, blue: 0.15, alpha: 0.94)
        case .midnightSlate: NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.14, alpha: 0.95)
        case .solarizedDark: NSColor(calibratedRed: 0.00, green: 0.17, blue: 0.21, alpha: 0.96)
        case .systemPaper: NSColor(calibratedRed: 0.98, green: 0.97, blue: 0.95, alpha: 0.98)
        }
    }

    var foregroundColor: NSColor {
        switch self {
        case .berthAbyss: NSColor(calibratedRed: 0.90, green: 0.94, blue: 0.99, alpha: 1.0)
        case .midnightSlate: NSColor(calibratedRed: 0.91, green: 0.92, blue: 0.95, alpha: 1.0)
        case .solarizedDark: NSColor(calibratedRed: 0.51, green: 0.58, blue: 0.59, alpha: 1.0)
        case .systemPaper: NSColor(calibratedRed: 0.13, green: 0.15, blue: 0.18, alpha: 1.0)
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
}

enum PaneKind {
    case remote(host: HostEntry, spec: ResolvedConnectionSpec, jumpSpecs: [ResolvedConnectionSpec])
    case localShell
}

/// 终端标签页，支持 1~2 个分屏或更多嵌套分屏列表，并支持广播输入与状态监控。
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
