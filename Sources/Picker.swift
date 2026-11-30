import AppKit
import SwiftUI

enum RememberScope: Hashable { case never, host, source }

final class PickerModel: ObservableObject {
    let url: URL
    let sourceName: String?
    let sourceBundleID: String?
    let targets: [Target]
    @Published var selection = 0
    @Published var remember: RememberScope = .never

    var onPick: (Target, RememberScope) -> Void = { _, _ in }

    init(url: URL, sourceName: String?, sourceBundleID: String?, targets: [Target]) {
        self.url = url
        self.sourceName = sourceName
        self.sourceBundleID = sourceBundleID
        self.targets = targets
    }

    func pick(_ index: Int) {
        guard targets.indices.contains(index) else { return }
        onPick(targets[index], remember)
    }
}

struct PickerView: View {
    @ObservedObject var model: PickerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.url.host ?? model.url.absoluteString)
                    .font(.headline).lineLimit(1)
                Text(model.url.absoluteString)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                    .help(model.url.absoluteString)
                if let source = model.sourceName {
                    Text("Opened from \(source)").font(.caption2).foregroundStyle(.tertiary)
                }
            }

            VStack(spacing: 2) {
                ForEach(Array(model.targets.enumerated()), id: \.element.id) { index, target in
                    TargetRow(target: target, index: index, selected: index == model.selection)
                        .onHover { if $0 { model.selection = index } }
                        .onTapGesture { model.pick(index) }
                        .help(target.id)
                }
            }

            Divider()

            HStack {
                Picker("Remember", selection: $model.remember) {
                    Text("Ask every time").tag(RememberScope.never)
                    if let host = model.url.host {
                        Text("Always use for \(host)").tag(RememberScope.host)
                    }
                    if let source = model.sourceName, model.sourceBundleID != nil {
                        Text("Always use for links from \(source)").tag(RememberScope.source)
                    }
                }
                .labelsHidden().pickerStyle(.menu).controlSize(.small).fixedSize()
                Spacer()
                Text("1–9 · ↑↓ ↩ · esc · ⌘C")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 18)
        .padding(.bottom, 12)
        .frame(width: 380)
    }
}

struct TargetRow: View {
    let target: Target
    let index: Int
    let selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                if let avatar = target.avatar {
                    Image(nsImage: avatar).resizable().frame(width: 28, height: 28).clipShape(Circle())
                    Image(nsImage: target.appIcon).resizable().frame(width: 15, height: 15).offset(x: 4, y: 4)
                } else {
                    Image(nsImage: target.appIcon).resizable().frame(width: 28, height: 28)
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(target.title).lineLimit(1)
                if let subtitle = target.subtitle {
                    Text(subtitle).font(.caption).lineLimit(1)
                        .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
                }
            }
            Spacer()
            if index < 9 {
                Text("\(index + 1)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .foregroundStyle(selected ? Color.white : Color.primary)
        .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.accentColor : Color.clear))
        .contentShape(Rectangle())
    }
}

final class PickerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Owns the floating picker window and its keyboard handling.
final class PickerController: NSObject, NSWindowDelegate {
    private var panel: PickerPanel?
    private var model: PickerModel?
    private var keyMonitor: Any?

    func show(_ model: PickerModel) {
        close()
        self.model = model

        let host = NSHostingController(rootView: PickerView(model: model))
        let panel = PickerPanel(contentRect: .zero,
                                styleMask: [.titled, .fullSizeContentView],
                                backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.contentViewController = host
        panel.setContentSize(host.view.fittingSize)
        panel.delegate = self
        position(panel)
        self.panel = panel

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            (self?.handleKey(event) ?? false) ? nil : event
        }
    }

    func close() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        let p = panel
        panel = nil
        model = nil
        p?.delegate = nil
        p?.orderOut(nil)
    }

    /// Clicking elsewhere dismisses the picker.
    func windowDidResignKey(_ notification: Notification) { close() }

    private func position(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let size = panel.frame.size
        var origin = NSPoint(x: mouse.x - size.width / 2, y: mouse.y - size.height + 20)
        if let vf = screen?.visibleFrame {
            origin.x = min(max(origin.x, vf.minX + 8), vf.maxX - size.width - 8)
            origin.y = min(max(origin.y, vf.minY + 8), vf.maxY - size.height - 8)
        }
        panel.setFrameOrigin(origin)
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard let model else { return false }
        switch event.keyCode {
        case 53: // esc
            close()
        case 36, 76: // return, enter
            model.pick(model.selection)
        case 126: // up
            model.selection = max(0, model.selection - 1)
        case 125: // down
            model.selection = min(model.targets.count - 1, model.selection + 1)
        default:
            let chars = event.charactersIgnoringModifiers ?? ""
            if event.modifierFlags.contains(.command) {
                guard chars == "c" else { return false }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(model.url.absoluteString, forType: .string)
                close()
            } else if let n = Int(chars), (1...9).contains(n), n <= model.targets.count {
                model.pick(n - 1)
            } else {
                return false
            }
        }
        return true
    }
}
