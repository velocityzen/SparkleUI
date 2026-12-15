import AppKit
import SwiftUI

// MARK: - In a window

/// An update in the app's window, for `Updates.Presentation.window`: a small
/// pill that shows the step, such as "Update Available: 1.2.1". At a step
/// that needs the user, a click opens the details in a popover. During
/// progress, the pill is a label, and its × cancels a check or a download.
/// It shows nothing while no update goes on.
public struct UpdatePill: View {
    let updates: Updates

    public init(updates: Updates) {
        self.updates = updates
    }

    public var body: some View {
        ZStack {
            if updates.state != .idle {
                pill
                    .help(updates.state.summary)
                    .popover(
                        isPresented: Binding(
                            get: { updates.isPopoverShown },
                            set: { isShown in
                                if !isShown {
                                    updates.detailsClosed()
                                }
                            }
                        ),
                        arrowEdge: .bottom
                    ) {
                        UpdateDetailsView(updates: updates)
                    }
            }
        }
        .onAppear { updates.pillAppeared(true) }
        .onDisappear { updates.pillAppeared(false) }
    }

    /// During progress, a label, with a cancel button for a check or a
    /// download. At the other steps, a button that opens the details.
    @ViewBuilder private var pill: some View {
        let state = updates.state
        if state.isProgress {
            HStack(spacing: 6) {
                label
                if state.canCancel {
                    let cancel = String(
                        localized: "Cancel",
                        bundle: .module,
                        comment: "A button: stops a check or a download."
                    )
                    Button {
                        updates.perform(.cancel)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(cancel)
                    .help(cancel)
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, state.canCancel ? 5 : 10)
            .padding(.vertical, 4)
            .background(.quaternary, in: .capsule)
        } else {
            Button(action: updates.showDetails) {
                label
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .foregroundStyle(state.needsAttention ? Color.white : Color.primary)
                    .background(
                        state.needsAttention ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary),
                        in: .capsule
                    )
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
        }
    }

    /// The step, such as "Downloading Update… 29%", with its symbol.
    private var label: some View {
        Label(updates.state.summary, systemImage: updates.state.symbol)
            .font(.callout.weight(.medium))
            .monospacedDigit()
            .lineLimit(1)
    }
}

// MARK: - In the menu bar

/// The items of an update in a menu, for `Updates.Presentation.menuBar`:
/// `UpdateStatusMenuItem` and `CheckForUpdatesButton`.
public struct UpdateMenuItems: View {
    let updates: Updates

    public init(updates: Updates) {
        self.updates = updates
    }

    public var body: some View {
        UpdateStatusMenuItem(updates: updates)
        CheckForUpdatesButton(updates: updates)
    }
}

/// The step of an update in a menu, such as "Update Available: 1.2.1…",
/// which opens the details. It shows nothing while no update goes on.
public struct UpdateStatusMenuItem: View {
    let updates: Updates

    public init(updates: Updates) {
        self.updates = updates
    }

    public var body: some View {
        if updates.state != .idle {
            Button(action: updates.showDetails) {
                Label(updates.state.summary + "…", systemImage: updates.state.symbol)
                    .labelStyle(.titleAndIcon)
            }
        }
    }
}

/// Check for Updates…, which is off while Sparkle cannot check.
public struct CheckForUpdatesButton: View {
    let updates: Updates

    public init(updates: Updates) {
        self.updates = updates
    }

    public var body: some View {
        Button(
            String(
                localized: "Check for Updates…",
                bundle: .module,
                comment: "A menu item: checks for updates now."
            ),
            action: updates.checkForUpdates
        )
        .disabled(!updates.canCheckForUpdates)
    }
}

extension Updates {
    /// The app's menu bar icon, for `Presentation.menuBar`: `icon` as it is,
    /// or in gold while an update waits, with a sweep of light over it when
    /// the update arrives, unless the user asks for less motion. `icon` is a
    /// template image, as menu bar icons are.
    public func menuBarIcon(_ icon: NSImage) -> Image {
        guard presentation == .menuBar, state.needsAttention else {
            return Image(nsImage: icon)
        }
        return Image(nsImage: MenuBarShine.image(icon, sweep: shineSweep))
    }
}

/// Draws a menu bar icon that shines.
enum MenuBarShine {
    /// `icon` filled with a gold gradient, with a band of light across it at
    /// `sweep`, from 0 at the left to 1 at the right. The gold is deeper on a
    /// light menu bar, where pale gold is hard to see. `isDark` is the menu
    /// bar's appearance, or nil to use the appearance that it is drawn in.
    static func image(_ icon: NSImage, sweep: Double?, isDark: Bool? = nil) -> NSImage {
        let image = NSImage(size: icon.size, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let isDark =
                isDark
                ?? (NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
            icon.draw(in: rect)

            // Each color only where the icon is: the icon's alpha stays.
            context.setBlendMode(.sourceAtop)
            let gold: [CGColor] =
                isDark
                ? [NSColor.systemYellow.cgColor, NSColor.systemOrange.cgColor]
                : [
                    CGColor(srgbRed: 0.93, green: 0.62, blue: 0, alpha: 1),
                    CGColor(srgbRed: 0.85, green: 0.36, blue: 0.02, alpha: 1),
                ]
            if let gradient = CGGradient(colorsSpace: nil, colors: gold as CFArray, locations: nil)
            {
                context.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: rect.minX, y: rect.maxY),
                    end: CGPoint(x: rect.maxX, y: rect.minY),
                    options: []
                )
            }

            if let sweep {
                drawBand(at: sweep, in: rect, context: context, isDark: isDark)
            }
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = icon.accessibilityDescription
        return image
    }

    /// Draws the band of light at `sweep`. The band leans to the right, by
    /// half the height of `rect` from its bottom to its top. It moves from
    /// beyond the left edge, at 0, to beyond the right edge, at 1.
    private static func drawBand(
        at sweep: Double,
        in rect: CGRect,
        context: CGContext,
        isDark: Bool
    ) {
        let light =
            isDark
            ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.95)
            : CGColor(srgbRed: 1, green: 0.86, blue: 0.3, alpha: 0.95)
        let clear = light.copy(alpha: 0) ?? light
        guard
            let band = CGGradient(
                colorsSpace: nil,
                colors: [clear, light, clear] as CFArray,
                locations: [0, 0.5, 1]
            )
        else { return }

        let width = rect.width * 0.5
        let slope = 0.5
        let lean = rect.height * slope
        let left = rect.minX - width - lean + sweep * (rect.width + width + lean)
        // A gradient paints lines at a right angle to its axis. The axis is
        // at a right angle to the band's edges, and its length makes each
        // row of `rect` cross the band over `width`.
        let length = width / (1 + slope * slope)
        context.drawLinearGradient(
            band,
            start: CGPoint(x: left, y: rect.minY),
            end: CGPoint(x: left + length, y: rect.minY - slope * length),
            options: []
        )
    }
}

// MARK: - The details window

/// The window of the details, for the steps that the user asks to see when
/// no pill is on screen. It opens in front, because the user asked for it.
/// Closing it hides the details: an update that waits keeps waiting.
///
/// The window takes the size of the details, with its top edge in place.
/// SwiftUI reports the size after each layout, and the window changes its
/// size after that layout ends. The window never asks SwiftUI for a size
/// while AppKit updates its constraints: a hosting controller with the
/// `.preferredContentSize` option did that, and on a change of step each
/// answer asked for one more pass, until AppKit stopped the app.
@MainActor
final class UpdateWindow: NSObject, NSWindowDelegate {
    private weak var updates: Updates?
    private var window: NSWindow?

    init(updates: Updates) {
        self.updates = updates
    }

    func show() {
        guard let updates else { return }
        if window == nil {
            let details = UpdateDetailsView(updates: updates)
            let size = NSHostingController(rootView: details).sizeThatFits(
                in: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
            )
            let window = NSWindow(
                contentRect: CGRect(origin: .zero, size: size),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            let view = NSHostingView(
                rootView: details.onGeometryChange(for: CGSize.self) {
                    $0.size
                } action: { [weak self] size in
                    // After this layout ends, in the next pass of the run loop.
                    RunLoop.main.perform(inModes: [.common]) {
                        MainActor.assumeIsolated { self?.fit(size) }
                    }
                }
            )
            // No constraints and no size from the view: `fit` sizes the window.
            view.sizingOptions = []
            window.contentView = view
            window.title = String(
                localized: "Software Update",
                bundle: .module,
                comment: "The title of the window with the details of an update."
            )
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// Gives the window's content `size`, with the window's top edge in place.
    func fit(_ size: CGSize) {
        window?.fitContent(to: size)
    }

    func hide() {
        window?.close()
        window = nil
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // The user closed it. `Updates` hides it, through `hide()`.
        updates?.detailsClosed()
        return false
    }
}

extension NSWindow {
    /// Gives the window's content `size`, rounded up to whole points, with
    /// the window's top-left corner in place. A size within a point of the
    /// content's size, less than a point wide or high, or not finite,
    /// changes nothing. A window on screen animates the change.
    func fitContent(to size: CGSize) {
        guard size.width >= 1, size.height >= 1, size.width.isFinite, size.height.isFinite else {
            return
        }
        let content = contentRect(forFrameRect: frame)
        guard abs(content.width - size.width) >= 1 || abs(content.height - size.height) >= 1 else {
            return
        }
        let size = CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
        var fitted = frameRect(forContentRect: CGRect(origin: content.origin, size: size))
        fitted.origin.y = frame.maxY - fitted.height
        if isVisible {
            animator().setFrame(fitted, display: true)
        } else {
            setFrame(fitted, display: false)
        }
    }
}
