import Foundation
import HegelTesting
import Sparkle
import Testing

@testable import SparkleUI

/// `Updates` with Sparkle's real updater.
@Suite
@MainActor
struct UpdaterExamples {
    /// Sparkle's updater does not start for an app with no `SUPublicEDKey`
    /// in its Info.plist. `Updates` keeps Sparkle's error, and cannot check
    /// for updates. Sparkle stops before it writes the app's defaults.
    @Test
    func startErrorIsKept() throws {
        let app = try Self.app(info: [
            "CFBundleIdentifier": "org.sparkle-project.SparkleUITests.NoKey",
            "CFBundleName": "No Key",
            "CFBundleVersion": "1",
            "CFBundleShortVersionString": "1.0",
            "CFBundlePackageType": "APPL",
            "SUFeedURL": "https://example.com/appcast.xml",
        ])
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        let bundle = try #require(Bundle(url: app))

        let updates = Updates(presentation: .window, bundle: bundle)
        let error = try #require(updates.startError) as NSError
        #expect(error.domain == SUSparkleErrorDomain)
        #expect(error.code == Int(SUError.noPublicDSAFoundError.rawValue))
        #expect(!updates.canCheckForUpdates)
    }

    /// An app bundle with `info` as its Info.plist, in a new temporary
    /// folder.
    static func app(info: [String: String]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "SparkleUITests-\(UUID().uuidString)")
        let app = folder.appending(path: "\(info["CFBundleName"] ?? "App").app")
        let contents = app.appending(path: "Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist = try PropertyListSerialization.data(
            fromPropertyList: info,
            format: .xml,
            options: 0
        )
        try plist.write(to: contents.appending(path: "Info.plist"))
        return app
    }
}

/// `UpdateDriver`: Sparkle's calls, given to `Updates`, and the user's
/// answers, given back to Sparkle in Sparkle's types.
@Suite(.hegel)
@MainActor
struct UpdateDriverProperties {
    /// An appcast item of a test.
    struct Item: AppcastItem {
        var displayVersionString: String
        var date: Date?
        var contentLength: UInt64
        var isInformationOnlyUpdate: Bool
        var infoURL: URL?
        var itemDescription: String?
        var itemDescriptionFormat: String?
    }

    static let items: Gen<Item> = {
        let versions: Gen<String> = .oneOf(
            .element(of: ["1.3.0", "", "2.0 (beta 2)"]),
            .string(count: 0...12)
        )
        let dates: Gen<Date?> = .optional(
            Gen<Double>.double(in: -1e10...1e10).map(Date.init(timeIntervalSince1970:))
        )
        let lengths: Gen<UInt64> = .oneOf(.just(0), Run.lengths)
        let pages: Gen<URL?> = .optional(
            Gen<String>.element(of: ["https://example.com/1.3.0", "file:///Applications/Other.app"])
                .map { URL(string: $0)! }
        )
        let descriptions: Gen<String?> = .optional(
            .oneOf(.element(of: ["", " \n", "- Fixes", "<p>Fixes</p>"]), .string(count: 0...12))
        )
        let formats: Gen<String?> = .optional(
            .element(of: ["markdown", "plain-text", "html", "HTML", "rtf"])
        )
        let release = Hegel.zip(versions, dates, lengths, .bool(), pages)
        return Hegel.zip(release, descriptions, formats).map { release, description, format in
            Item(
                displayVersionString: release.0,
                date: release.1,
                contentLength: release.2,
                isInformationOnlyUpdate: release.3,
                infoURL: release.4,
                itemDescription: description,
                itemDescriptionFormat: format
            )
        }
    }()

    /// The release of an appcast item has the item's version, date,
    /// information-only flag and page as they are. Its size is the item's
    /// length, or none for a length of 0, which Sparkle gives when the feed
    /// has none. It has no notes: they come apart, unread.
    @Test
    func releaseIsTheAppcastItem() throws {
        try property(reaching: ["size", "no size"]) { tc in
            let item = try tc.draw(Self.items, named: "item")
            let release = UpdateRelease(item)
            try tc.event(item.contentLength == 0 ? "no size" : "size")

            #expect(release.version == item.displayVersionString)
            #expect(release.date == item.date)
            #expect(release.size == (item.contentLength == 0 ? nil : item.contentLength))
            #expect(release.isInformationOnly == item.isInformationOnlyUpdate)
            #expect(release.infoURL == item.infoURL)
            #expect(release.notes == nil)
        }
    }

    /// The notes of an appcast item are its description in its format, as
    /// they are. An item with no description, or only white space, has no
    /// notes.
    @Test
    func itemNotesAreItsDescription() throws {
        try property(reaching: ["notes", "no notes"]) { tc in
            let item = try tc.draw(Self.items, named: "item")
            let notes = UnreadNotes(item)
            guard let text = item.itemDescription, !text.allSatisfy(\.isWhitespace) else {
                try tc.event("no notes")
                #expect(notes == nil)
                return
            }
            try tc.event("notes")
            #expect(notes?.text == text)
            #expect(notes?.format == item.itemDescriptionFormat)
        }
    }

    /// The answer to Sparkle's question about automatic checks is the
    /// user's, and never sends the Mac's system profile.
    @Test(arguments: [(UpdateAction.allowAutomaticChecks, true), (.denyAutomaticChecks, false)])
    func permissionReplyCarriesTheAnswer(action: UpdateAction, allowed: Bool) throws {
        let run = Run(presentation: .menuBar)
        let driver = UpdateDriver(updates: run.updates)
        var responses: [SUUpdatePermissionResponse] = []
        driver.show(SPUUpdatePermissionRequest(systemProfile: [])) { responses.append($0) }
        run.updates.perform(action)

        let response = try #require(responses.first)
        #expect(responses.count == 1)
        #expect(response.automaticUpdateChecks == allowed)
        #expect(!response.sendSystemProfile)
    }

    /// The answer to an update that is ready is Sparkle's choice for the
    /// user's action: install for Restart Now, and dismiss for Later.
    @Test(arguments: [(UpdateAction.install, SPUUserUpdateChoice.install), (.later, .dismiss)])
    func readyReplyCarriesTheChoice(action: UpdateAction, choice: SPUUserUpdateChoice) {
        let run = Run(presentation: .menuBar)
        let driver = UpdateDriver(updates: run.updates)
        var replies: [SPUUserUpdateChoice] = []
        driver.showReady { replies.append($0) }
        run.updates.perform(action)
        #expect(replies == [choice])
    }

    /// Each answer to Sparkle is the choice of the same name.
    @Test(arguments: [
        (UpdateChoice.install, SPUUserUpdateChoice.install), (.dismiss, .dismiss), (.skip, .skip),
    ])
    func choicesAreSparklesChoices(choice: UpdateChoice, sparkle: SPUUserUpdateChoice) {
        #expect(SPUUserUpdateChoice(choice) == sparkle)
    }

    /// Sparkle downloaded an update at each stage after the first.
    @Test(arguments: [
        (SPUUserUpdateStage.notDownloaded, false), (.downloaded, true), (.installing, true),
    ])
    func stagesSayWhetherSparkleDownloaded(stage: SPUUserUpdateStage, isDownloaded: Bool) {
        #expect(stage.isDownloaded == isDownloaded)
    }

    /// When no update is found, the details show the error's suggestion,
    /// such as "My App 1.2.0 is the newest version.", with no white space
    /// at its ends, or the description when the suggestion has no text.
    /// The title already says that the app is up to date.
    @Test
    func notFoundShowsTheSuggestion() throws {
        try property(reaching: ["suggestion", "description"]) { tc in
            let text = Gen<String>.oneOf(
                .element(of: [
                    "", " ", "You're up to date!", " My App 1.2.0 is the newest version.\n",
                ]),
                .string(count: 0...20)
            )
            let description = try tc.draw(text, named: "description")
            let suggestion = try tc.draw(.optional(text), named: "suggestion")
            var userInfo: [String: Any] = [NSLocalizedDescriptionKey: description]
            userInfo[NSLocalizedRecoverySuggestionErrorKey] = suggestion
            let error = NSError(domain: SUSparkleErrorDomain, code: 1001, userInfo: userInfo)

            let run = Run(presentation: .window)
            UpdateDriver(updates: run.updates).showUpdateNotFoundWithError(error) {}

            let tidy = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
            let more = suggestion.map(tidy) ?? ""
            try tc.event(more.isEmpty ? "description" : "suggestion")
            let expected = more.isEmpty ? tidy(error.localizedDescription) : more
            #expect(run.updates.state == .upToDate(message: expected))
        }
    }

    /// An error of Sparkle shows its message: the description, then the
    /// suggestion.
    @Test
    func updaterErrorShowsItsMessage() {
        let error = NSError(
            domain: SUSparkleErrorDomain,
            code: 2001,
            userInfo: [
                NSLocalizedDescriptionKey: "An error occurred in retrieving update information.",
                NSLocalizedRecoverySuggestionErrorKey: "Please try again later.",
            ]
        )
        let run = Run(presentation: .window)
        var acknowledged = 0
        UpdateDriver(updates: run.updates).showUpdaterError(error) { acknowledged += 1 }
        #expect(
            run.updates.state
                == .failed(
                    message:
                        "An error occurred in retrieving update information. Please try again later."
                )
        )
        run.updates.perform(.dismiss)
        #expect(acknowledged == 1)
    }
}
