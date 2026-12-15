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
                Text(updates.detailsTitle)
                    .font(.title3.weight(.semibold))
                if let subtitle = updates.detailsSubtitle {
                    Text(subtitle)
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

            case .downloading:
                VStack(alignment: .leading, spacing: 6) {
                    if let progress = state.progress {
                        ProgressView(value: progress)
                    } else {
                        ProgressView()
                            .progressViewStyle(.linear)
                    }
                    Text(state.downloadedText ?? "")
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
                    Button(
                        String(
                            localized: "Don't Check",
                            bundle: .module,
                            comment: "A button: the app does not check for updates on its own."
                        )
                    ) { updates.perform(.denyAutomaticChecks) }
                    .keyboardShortcut(.cancelAction)
                    primary(
                        String(
                            localized: "Check Automatically",
                            bundle: .module,
                            comment: "A button: the app checks for updates on its own."
                        ),
                        .allowAutomaticChecks
                    )
                }

            case .available(let release, let isDownloaded):
                if !release.isInformationOnly, updates.allowsAutomaticDownloads {
                    Toggle(
                        String(
                            localized: "Install updates automatically",
                            bundle: .module,
                            comment:
                                "A checkbox: the app downloads and installs updates on its own."
                        ),
                        isOn: Binding(
                            get: { updates.automaticallyDownloads },
                            set: { updates.setAutomaticallyDownloads($0) }
                        )
                    )
                }
                buttons {
                    Button(
                        String(
                            localized: "Skip This Version",
                            bundle: .module,
                            comment: "A button: the app does not offer this version again."
                        )
                    ) { updates.perform(.skip) }
                    Spacer()
                    later
                    if release.isInformationOnly {
                        primary(
                            String(
                                localized: "Learn More",
                                bundle: .module,
                                comment:
                                    "A button: opens the page of a version that the app cannot install."
                            ),
                            .learnMore
                        )
                    } else if isDownloaded {
                        primary(
                            String(
                                localized: "Install and Restart",
                                bundle: .module,
                                comment:
                                    "A button: installs a downloaded update, and opens the app again."
                            ),
                            .install
                        )
                    } else {
                        primary(
                            String(
                                localized: "Install Update",
                                bundle: .module,
                                comment: "A button: downloads and installs an update."
                            ),
                            .install
                        )
                    }
                }

            case .checking, .downloading:
                buttons {
                    Spacer()
                    Button(
                        String(
                            localized: "Cancel",
                            bundle: .module,
                            comment: "A button: stops a check or a download."
                        )
                    ) { updates.perform(.cancel) }
                    .keyboardShortcut(.cancelAction)
                }

            case .readyToRestart:
                buttons {
                    Spacer()
                    later
                    primary(
                        String(
                            localized: "Restart Now",
                            bundle: .module,
                            comment:
                                "A button: installs an update that is ready, and opens the app again."
                        ),
                        .install
                    )
                }

            case .upToDate, .failed:
                buttons {
                    Spacer()
                    primary(
                        String(
                            localized: "OK",
                            bundle: .module,
                            comment: "A button: closes a message."
                        ),
                        .dismiss
                    )
                }

            case .idle, .preparing, .installing:
                EmptyView()
        }
    }

    /// Later, which closes the details. An update keeps waiting.
    private var later: some View {
        Button(
            String(
                localized: "Later",
                bundle: .module,
                comment: "A button: closes an update, which keeps waiting."
            )
        ) { updates.perform(.later) }
        .keyboardShortcut(.cancelAction)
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
}

/// The sections of release notes, each a heading and its items, in a box
/// that scrolls. A link in the notes opens only a web page or an email
/// address.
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
                                Text(verbatim: "•")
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
        // A link opens only a web page or an email address.
        .environment(\.openURL, OpenURLAction { $0.isWebOrMailLink ? .systemAction : .discarded })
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
