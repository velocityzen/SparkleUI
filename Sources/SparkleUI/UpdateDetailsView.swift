import AppKit
import SwiftUI

/// The details of the step of an update, with the release notes of a new
/// version and the buttons that answer the step. The details window and the
/// pill's popover show it.
public struct UpdateDetailsView: View {
    let updates: Updates

    public init(updates: Updates) {
        self.updates = updates
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            content
            footer
        }
        .padding(20)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var state: UpdateState { updates.state }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 56, height: 56)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.title3.weight(.semibold))
                if let detail {
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
            case .available(let release, _):
                if let notes = release.notes, !notes.sections.isEmpty {
                    ReleaseNotesView(notes: notes)
                }

            case .checking, .installing:
                ProgressView()
                    .progressViewStyle(.linear)

            case .downloading(_, let received, let expected):
                VStack(alignment: .leading, spacing: 6) {
                    if let progress = state.progress {
                        ProgressView(value: progress)
                    } else {
                        ProgressView()
                            .progressViewStyle(.linear)
                    }
                    Text(downloaded(received, of: expected))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

            case .preparing:
                if let progress = state.progress {
                    ProgressView(value: progress)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                }

            case .idle, .permission, .readyToRestart, .upToDate, .failed:
                EmptyView()
        }
    }

    @ViewBuilder
    private var footer: some View {
        switch state {
            case .permission:
                buttons {
                    Spacer()
                    Button("Don't Check") { updates.perform(.denyAutomaticChecks) }
                        .keyboardShortcut(.cancelAction)
                    primary("Check Automatically", .allowAutomaticChecks)
                }

            case .available(let release, let isDownloaded):
                if !release.isInformationOnly, updates.allowsAutomaticDownloads {
                    Toggle(
                        "Install updates automatically",
                        isOn: Binding(
                            get: { updates.automaticallyDownloads },
                            set: { updates.setAutomaticallyDownloads($0) }
                        )
                    )
                }
                buttons {
                    Button("Skip This Version") { updates.perform(.skip) }
                    Spacer()
                    Button("Later") { updates.perform(.later) }
                        .keyboardShortcut(.cancelAction)
                    if release.isInformationOnly {
                        primary("Learn More", .learnMore)
                    } else {
                        primary(isDownloaded ? "Install and Restart" : "Install Update", .install)
                    }
                }

            case .checking, .downloading:
                buttons {
                    Spacer()
                    Button("Cancel") { updates.perform(.cancel) }
                        .keyboardShortcut(.cancelAction)
                }

            case .readyToRestart:
                buttons {
                    Spacer()
                    Button("Later") { updates.perform(.later) }
                        .keyboardShortcut(.cancelAction)
                    primary("Restart Now", .install)
                }

            case .upToDate, .failed:
                buttons {
                    Spacer()
                    primary("OK", .dismiss)
                }

            case .idle, .preparing, .installing:
                EmptyView()
        }
    }

    private func buttons(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 8) {
            content()
        }
        .controlSize(.large)
    }

    private func primary(_ label: String, _ action: UpdateAction) -> some View {
        Button(label) { updates.perform(action) }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
    }

    private var title: String {
        let app = updates.appName
        switch state {
            case .idle:
                return app
            case .permission:
                return "Check for updates automatically?"
            case .checking:
                return "Checking for updates…"
            case .available(let release, _):
                return "\(name(release)) is available"
            case .downloading(let release, _, _):
                return "Downloading \(name(release))…"
            case .preparing(let release, _):
                return "Preparing \(name(release))…"
            case .readyToRestart(let release):
                return "\(name(release)) is ready"
            case .installing(let release):
                return "Installing \(name(release))…"
            case .upToDate:
                return "\(app) is up to date"
            case .failed:
                return "The update did not work"
        }
    }

    private var detail: String? {
        let app = updates.appName
        switch state {
            case .permission:
                return
                    "\(app) can look for a new version once a day. It shows a new version, and opens no windows."
            case .available(let release, _):
                return [
                    "You have \(updates.currentVersion)",
                    release.date.map {
                        "Released \($0.formatted(date: .abbreviated, time: .omitted))"
                    },
                    release.size.map(bytes),
                ]
                .compactMap { $0 }
                .joined(separator: " · ")
            case .readyToRestart:
                return "It installs when \(app) quits. Restart \(app) to install it now."
            case .upToDate(let message), .failed(let message):
                return message
            case .idle, .checking, .downloading, .preparing, .installing:
                return nil
        }
    }

    /// "My App 1.3.0", or "the update" when the version is not known.
    private func name(_ release: UpdateRelease) -> String {
        release.version.isEmpty ? "the update" : "\(updates.appName) \(release.version)"
    }

    private func downloaded(_ received: UInt64, of expected: UInt64?) -> String {
        guard let expected, expected > 0 else { return bytes(received) }
        return "\(bytes(min(received, expected))) of \(bytes(expected))"
    }

    private func bytes(_ count: UInt64) -> String {
        Int64(clamping: count).formatted(.byteCount(style: .file))
    }
}

/// The sections of release notes, each a heading and its items, in a box
/// that scrolls.
public struct ReleaseNotesView: View {
    let notes: ReleaseNotes

    public init(notes: ReleaseNotes) {
        self.notes = notes
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(notes.sections.enumerated()), id: \.offset) { _, section in
                    VStack(alignment: .leading, spacing: 6) {
                        if let title = section.title {
                            Text(title)
                                .font(.headline)
                        }
                        ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("•")
                                    .foregroundStyle(.secondary)
                                Text(Self.inlineMarkdown(item))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .textSelection(.enabled)
        }
        .frame(height: 240)
        .background(.background.secondary, in: .rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(.separator)
        }
    }

    /// An item with its inline Markdown, such as `code` and links, or the
    /// plain item if it is not valid Markdown.
    static func inlineMarkdown(_ item: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        return (try? AttributedString(markdown: item, options: options)) ?? AttributedString(item)
    }
}
