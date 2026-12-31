import AppKit
import BerthCore
import SwiftTerm
import SwiftUI

@MainActor
private func handleCompletionKey(_ event: NSEvent, pane: TerminalPaneModel) -> Bool {
    guard pane.isCompletionVisible else { return false }
    let tabAccepts = UserDefaults.standard.object(forKey: BerthPrefs.tabAcceptsCompletion) as? Bool ?? false
    let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    guard mods.isEmpty else { return false }

    switch event.keyCode {
    case 125: // Down Arrow
        pane.moveCompletionSelection(delta: 1)
        return true
    case 126: // Up Arrow
        pane.moveCompletionSelection(delta: -1)
        return true
    case 124: // Right Arrow 采纳行内灰字建议
        pane.acceptCompletion()
        return true
    case 53: // Esc
        pane.dismissCompletion()
        return true
    case 48 where tabAccepts: // Tab（可选开启）
        pane.acceptCompletion()
        return true
    case 36: // Return（当用户用上下键选择了非首项时确认，否则回车直接提交执行）
        if pane.selectedCompletionIndex > 0 {
            pane.acceptCompletion()
            return true
        }
        return false
    default:
        return false
    }
}

/// 将 `SwiftTerm` 终端容器安全桥接到 SwiftUI（绝不在 `updateNSView` 内同步改写 `@Binding`）。
struct BerthTerminalRepresentable: NSViewRepresentable {
    var pane: TerminalPaneModel
    var isActivePane: Bool
    var palette: ResolvedTerminalPalette
    var fontSize: Double
    var fontName: String
    var onFocusPane: () -> Void
    var onBroadcastBytes: ([UInt8]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(pane: pane, onBroadcastBytes: onBroadcastBytes)
    }

    func makeNSView(context: Context) -> NSView {
        let initialFrame = CGRect(x: 12, y: 10, width: 760, height: 500)
        let container = TerminalHostContainerView(pane: pane, onMouseDown: onFocusPane)
        container.frame = CGRect(x: 0, y: 0, width: 784, height: 520)
        container.updateBackground(palette.background)
        let font = resolvedFont()

        if case .localShell = pane.kind {
            let localView = LocalProcessTerminalView(frame: initialFrame)
            localView.font = font
            localView.ansi256PaletteStrategy = .base16Lab
            localView.installColors(palette.ansi16)
            localView.nativeBackgroundColor = palette.background
            localView.nativeForegroundColor = palette.foreground
            localView.caretColor = palette.caret
            localView.selectedTextBackgroundColor = palette.selection
            localView.terminalDelegate = context.coordinator

            let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
            localView.startProcess(executable: shell, args: ["--login"])

            container.embed(localView)
            pane.attachTerminalView(localView)
            return container
        } else {
            let remoteView = TerminalView(frame: initialFrame)
            remoteView.font = font
            remoteView.ansi256PaletteStrategy = .base16Lab
            remoteView.installColors(palette.ansi16)
            remoteView.nativeBackgroundColor = palette.background
            remoteView.nativeForegroundColor = palette.foreground
            remoteView.caretColor = palette.caret
            remoteView.selectedTextBackgroundColor = palette.selection
            remoteView.terminalDelegate = context.coordinator

            container.embed(remoteView)
            pane.attachTerminalView(remoteView)
            return container
        }
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.pane = pane
        context.coordinator.onBroadcastBytes = onBroadcastBytes
        (nsView as? TerminalHostContainerView)?.updateBackground(palette.background)
        pane.updateAppearanceIfNeeded(palette: palette, font: resolvedFont())

        if isActivePane,
           let tv = pane.terminalView,
           tv.window?.firstResponder !== tv,
           tv.window?.isKeyWindow == true,
           !(tv.window?.firstResponder is NSTextView) {
            DispatchQueue.main.async {
                tv.window?.makeFirstResponder(tv)
            }
        }
    }

    private func resolvedFont() -> NSFont {
        if let custom = NSFont(name: fontName, size: fontSize) {
            return custom
        }
        return NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
    }

    @MainActor
    final class Coordinator: NSObject, TerminalViewDelegate {
        var pane: TerminalPaneModel
        var onBroadcastBytes: ([UInt8]) -> Void

        init(pane: TerminalPaneModel, onBroadcastBytes: @escaping ([UInt8]) -> Void) {
            self.pane = pane
            self.onBroadcastBytes = onBroadcastBytes
        }

        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            pane.updateTerminalSize(cols: newCols, rows: newRows)
        }

        func setTerminalTitle(source: TerminalView, title: String) {
            pane.updateTitleFromTerminal(title)
        }

        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            let bytes = Array(data)
            pane.handleUserBytes(data)
            onBroadcastBytes(bytes)
        }

        func scrolled(source: TerminalView, position: Double) {}

        func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
            request.openDefault()
        }

        func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
            if let url = URL(string: link) {
                NSWorkspace.shared.open(url)
            }
        }

        func bell(source: TerminalView) {}

        func clipboardCopy(source: TerminalView, content: Data) {
            guard let text = String(data: content, encoding: .utf8) else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }

        func clipboardRead(source: TerminalView) -> Data? {
            nil
        }

        func kittyClipboardCapabilities(source: TerminalView) -> KittyClipboardCapabilities {
            []
        }

        func kittyClipboardAvailableMimeTypes(source: TerminalView, location: KittyClipboardLocation) -> [String]? {
            nil
        }

        func kittyClipboardRead(source: TerminalView, location: KittyClipboardLocation, mimeType: String) -> KittyClipboardReadResult? {
            nil
        }

        func kittyClipboardWrite(source: TerminalView, location: KittyClipboardLocation, content: KittyClipboardWriteContent) -> KittyClipboardWriteResult {
            .unsupported
        }

        func kittyClipboardRequestPermission(source: TerminalView, request: KittyClipboardPermissionRequest) -> KittyClipboardPermissionResult {
            .deny
        }

        func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
        func progressReport(source: TerminalView, report: Terminal.ProgressReport) {}
        func notification(source: TerminalView, title: String, body: String) {}
    }
}

private final class TerminalHostContainerView: NSView {
    private weak var pane: TerminalPaneModel?
    private let onMouseDown: () -> Void
    private var keyMonitor: Any?
    private weak var embeddedTerminal: NSView?
    private let contentInset = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 10)

    init(pane: TerminalPaneModel, onMouseDown: @escaping () -> Void) {
        self.pane = pane
        self.onMouseDown = onMouseDown
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateBackground(_ color: NSColor) {
        layer?.backgroundColor = color.cgColor
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil && keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self,
                      let pane = self.pane,
                      let tv = pane.terminalView,
                      self.window === event.window,
                      self.window?.firstResponder === tv else {
                    return event
                }
                return handleCompletionKey(event, pane: pane) ? nil : event
            }
        } else if window == nil, let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    isolated deinit {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    func embed(_ child: NSView) {
        embeddedTerminal = child
        addSubview(child)
        layout()
    }

    override func layout() {
        super.layout()
        guard let child = embeddedTerminal, bounds.width > 120, bounds.height > 80 else { return }
        child.frame = CGRect(
            x: contentInset.left,
            y: contentInset.bottom,
            width: bounds.width - contentInset.left - contentInset.right,
            height: bounds.height - contentInset.top - contentInset.bottom
        )
    }

    override func mouseDown(with event: NSEvent) {
        onMouseDown()
        super.mouseDown(with: event)
    }
}

/// 终端底部 Liquid Glass 4 层自动补全浮层（不遮挡全屏 TUI）。
struct CompletionOverlayView: View {
    var pane: TerminalPaneModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label("智能补全", systemImage: "sparkles")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("→ 采纳 · ↑↓ 选择 · Esc 关闭")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.top, 6)

            Divider().opacity(0.4)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(pane.completionCandidates.enumerated()), id: \.element.id) { idx, item in
                        Button {
                            pane.acceptCompletion(at: idx)
                        } label: {
                            HStack(spacing: 8) {
                                Text(item.source.badgeText)
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(badgeColor(item.source).opacity(0.18), in: Capsule())
                                    .foregroundStyle(badgeColor(item.source))

                                Text(item.displayText)
                                    .font(.system(.callout, design: .monospaced))
                                    .lineLimit(1)

                                Spacer()

                                Text(item.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                idx == pane.selectedCompletionIndex
                                    ? SwiftUI.Color.accentColor.opacity(0.20)
                                    : SwiftUI.Color.clear,
                                in: RoundedRectangle(cornerRadius: 6)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 6)
            }
            .frame(maxHeight: 190)
        }
        .frame(maxWidth: 540)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
    }

    private func badgeColor(_ source: CompletionSource) -> SwiftUI.Color {
        switch source {
        case .history: .blue
        case .spec: .purple
        case .snippet: .orange
        case .remotePath: .mint
        }
    }
}
