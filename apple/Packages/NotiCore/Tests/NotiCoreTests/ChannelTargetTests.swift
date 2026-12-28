import Foundation
import Testing
@testable import NotiCore

@Suite("ChannelTarget validation")
struct ChannelTargetTests {
    @Test func acceptsWebAddressesAndAppLinks() throws {
        #expect(try ChannelTarget.validatedLink("https://status.example.test").host == "status.example.test")
        #expect(try ChannelTarget.validatedLink("  http://status.example.test/a  ").scheme == "http")
        #expect(try ChannelTarget.validatedLink("nodestats://").scheme == "nodestats")
        #expect(try ChannelTarget.validatedLink("Seerr+app://open").scheme?.lowercased() == "seerr+app")
    }

    @Test func refusesCodeFileAndNotiSchemes() {
        for text in ["javascript:alert(1)", "JAVASCRIPT:alert(1)", "data:text/html,hi", "file:///etc/passwd",
                     "noti://channel/x", "NOTI://x", "vbscript:msgbox", "intent://x", "content://x"] {
            #expect(throws: ChannelTarget.ValidationError.self) {
                try ChannelTarget.validatedLink(text)
            }
        }
    }

    @Test func refusesMalformedLinks() {
        for text in ["", "   ", "https://", "https:// a.test", "ht tp://x", "1abc://x", "no-scheme", "https://a.test/\u{7}"] {
            #expect(throws: ChannelTarget.ValidationError.self) {
                try ChannelTarget.validatedLink(text)
            }
        }
    }

    @Test func allowedLinkCheckMatchesValidation() throws {
        #expect(ChannelTarget.isAllowedLink(try #require(URL(string: "https://a.test/x"))))
        #expect(ChannelTarget.isAllowedLink(try #require(URL(string: "nodestats://"))))
        #expect(!ChannelTarget.isAllowedLink(try #require(URL(string: "javascript:alert(1)"))))
        #expect(!ChannelTarget.isAllowedLink(try #require(URL(string: "file:///tmp/x"))))
        #expect(!ChannelTarget.isAllowedLink(try #require(URL(string: "noti://x"))))
    }

    @Test func validatesMacBundleIDs() throws {
        #expect(try ChannelTarget.validatedBundleID("com.apple.Notes") == "com.apple.Notes")
        #expect(try ChannelTarget.validatedBundleID(" com.example.app-2 ") == "com.example.app-2")
        for text in ["", "com.example.app;rm", "a/b", ".leading", "-x", "com.example app"] {
            #expect(throws: ChannelTarget.ValidationError.self) {
                try ChannelTarget.validatedBundleID(text)
            }
        }
    }

    @Test func codableRoundTripForBothKinds() throws {
        let app = ChannelTarget.app(bundleID: "com.example.nodestats", name: "NodeStats")
        let link = ChannelTarget.link(try #require(URL(string: "nodestats://")))
        for target in [app, link] {
            let data = try JSONEncoder().encode(target)
            #expect(try JSONDecoder().decode(ChannelTarget.self, from: data) == target)
        }
    }

    @Test func webAddressOnlyForHTTPLinks() throws {
        #expect(ChannelTarget.link(try #require(URL(string: "https://seerr.example.test"))).webAddress != nil)
        #expect(ChannelTarget.link(try #require(URL(string: "nodestats://"))).webAddress == nil)
        #expect(ChannelTarget.app(bundleID: "com.example.app", name: "App").webAddress == nil)
    }
}

@Suite("ChannelTargetResolver order")
struct ChannelTargetResolverTests {
    private func url(_ text: String) throws -> URL { try #require(URL(string: text)) }

    @Test func withNothingSetTheChannelIsTheOnlyStep() {
        #expect(ChannelTargetResolver.steps(for: TapContext()) == [.showChannel])
    }

    @Test func specificMessageLinkComesFirstThenWebAddressPlusPath() throws {
        let context = TapContext(
            messageURL: try url("https://seerr.example.test/requests/12?from=mail"),
            openPath: "/requests/12",
            explicitTarget: .link(try url("https://seerr.example.test")),
            automaticTarget: nil
        )
        // Step 3 also opens the channel's own web address, after the joined path.
        #expect(ChannelTargetResolver.steps(for: context) == [
            .openURL(try url("https://seerr.example.test/requests/12?from=mail")),
            .openURL(try url("https://seerr.example.test/requests/12")),
            .openURL(try url("https://seerr.example.test")),
            .showChannel,
        ])
    }

    @Test func webAddressPlusPathIsSkippedWithoutWebAddress() throws {
        let context = TapContext(openPath: "/requests/12", explicitTarget: .link(try url("nodestats://")))
        #expect(ChannelTargetResolver.steps(for: context) == [.openURL(try url("nodestats://")), .showChannel])
    }

    @Test func appTargetComesAfterSpecificLinkAndFrontPageAfterAppTarget() throws {
        let context = TapContext(
            messageURL: try url("https://status.example.test/"),
            explicitTarget: .app(bundleID: "com.example.nodestats", name: "NodeStats")
        )
        #expect(ChannelTargetResolver.steps(for: context) == [
            .openApp(bundleID: "com.example.nodestats"),
            .openURL(try url("https://status.example.test/")),
            .showChannel,
        ])
    }

    @Test func explicitTargetWinsOverAutomaticMatch() throws {
        let explicit = TapContext(
            explicitTarget: .link(try url("https://a.test")),
            automaticTarget: .app(bundleID: "com.example.auto", name: "Auto")
        )
        #expect(ChannelTargetResolver.steps(for: explicit) == [.openURL(try url("https://a.test")), .showChannel])

        let automatic = TapContext(automaticTarget: .app(bundleID: "com.example.auto", name: "Auto"))
        #expect(ChannelTargetResolver.steps(for: automatic) == [.openApp(bundleID: "com.example.auto"), .showChannel])
    }

    @Test func frontPageAloneIsStillOpenedAfterTheTarget() throws {
        let context = TapContext(messageURL: try url("https://status.example.test"))
        #expect(ChannelTargetResolver.steps(for: context) == [.openURL(try url("https://status.example.test")), .showChannel])
    }

    @Test func nonHTTPMessageLinkIsIgnored() throws {
        let context = TapContext(messageURL: try url("javascript:alert(1)"), openPath: "/x")
        #expect(ChannelTargetResolver.steps(for: context) == [.showChannel])
    }

    @Test func refusedTargetLinkIsIgnored() throws {
        let context = TapContext(explicitTarget: .link(try url("javascript:alert(1)")))
        #expect(ChannelTargetResolver.steps(for: context) == [.showChannel])
    }

    @Test func openPathWithDoubleSlashOrNoSlashIsIgnored() throws {
        let base = ChannelTarget.link(try url("https://seerr.example.test"))
        for path in ["//evil.test/x", "requests/12", ""] {
            let context = TapContext(openPath: path, explicitTarget: base)
            #expect(ChannelTargetResolver.steps(for: context) == [.openURL(try url("https://seerr.example.test")), .showChannel])
        }
    }

    @Test func duplicateURLsAreTriedOnce() throws {
        let link = try url("https://seerr.example.test/requests/12")
        let context = TapContext(messageURL: link, openPath: "/requests/12", explicitTarget: .link(try url("https://seerr.example.test")))
        #expect(ChannelTargetResolver.steps(for: context) == [
            .openURL(link),
            .openURL(try url("https://seerr.example.test")),
            .showChannel,
        ])
    }

    @Test func specificityFollowsPathAndQuery() throws {
        #expect(!ChannelTargetResolver.isSpecific(try url("https://a.test")))
        #expect(!ChannelTargetResolver.isSpecific(try url("https://a.test/")))
        #expect(ChannelTargetResolver.isSpecific(try url("https://a.test/x")))
        #expect(ChannelTargetResolver.isSpecific(try url("https://a.test/?q=1")))
    }

    @Test func joinKeepsBasePathAndRejectsOtherShapes() throws {
        #expect(ChannelTargetResolver.join(base: try url("https://seerr.test/"), openPath: "/requests/12")
            == (try url("https://seerr.test/requests/12")))
        #expect(ChannelTargetResolver.join(base: try url("https://host.test/app"), openPath: "/x")
            == (try url("https://host.test/app/x")))
        #expect(ChannelTargetResolver.join(base: try url("https://host.test"), openPath: "//other.test/x") == nil)
    }

    @Test(arguments: [
        ("seerr.example.com", "https://seerr.example.com"),
        ("192.168.1.5:5055", "http://192.168.1.5:5055"),
        ("localhost:5055/x", "http://localhost:5055/x"),
        ("nodestats://", "nodestats://"),
        ("tel:123", "tel:123"),
    ])
    func bareHostsGetAScheme(typed: String, expected: String) throws {
        #expect(try ChannelTarget.validatedLink(typed).absoluteString == expected)
    }

    @Test(arguments: ["seerr", "javascript:alert(1)", "a b.com", ".com"])
    func otherTextIsNotTurnedIntoALink(typed: String) {
        #expect(throws: ChannelTarget.ValidationError.self) { try ChannelTarget.validatedLink(typed) }
    }
}
