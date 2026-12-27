import CoreGraphics
import CoreText
import SwiftUI
import Testing
@testable import NotiCore

@Suite("Noti Theme")
struct ThemeTests {
    // MARK: - Design Tokens (SPEC 2.2)

    @Test("All 15 color tokens match exact SPEC 2.2 sRGB hex values")
    func colorTokensMatchSpecHex() throws {
        let expected: [(String, Color, UInt32)] = [
            ("bg.primary", NotiColor.bgPrimary, 0x000000),
            ("bg.elevated", NotiColor.bgElevated, 0x0A0A0A),
            ("bg.surfaceActive", NotiColor.bgSurfaceActive, 0x121212),
            ("bg.gridLine", NotiColor.gridLine, 0x141414),
            ("border.subtle", NotiColor.borderSubtle, 0x222222),
            ("border.active", NotiColor.borderActive, 0x3A3A3A),
            ("text.primary", NotiColor.textPrimary, 0xFFFFFF),
            ("text.secondary", NotiColor.textSecondary, 0x8A8A8A),
            ("text.muted", NotiColor.textMuted, 0x525252),
            ("action.primaryBg", NotiColor.actionPrimaryBg, 0xFFFFFF),
            ("action.primaryFg", NotiColor.actionPrimaryFg, 0x000000),
            ("status.green", NotiColor.statusGreen, 0x30D158),
            ("status.yellow", NotiColor.statusYellow, 0xFFD60A),
            ("status.red", NotiColor.statusRed, 0xFF453A),
            ("status.idle", NotiColor.statusIdle, 0x48484A)
        ]

        let sRGB = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let environment = EnvironmentValues()

        for (name, color, hex) in expected {
            let resolved = color.resolve(in: environment)
            let cgColor = try #require(
                resolved.cgColor.converted(to: sRGB, intent: .defaultIntent, options: nil),
                "Failed to convert \(name) to sRGB"
            )
            let components = try #require(cgColor.components, "Missing components for \(name)")
            #expect(components.count >= 3, "Expected RGB components for \(name)")

            let r = UInt32((components[0] * 255.0).rounded())
            let g = UInt32((components[1] * 255.0).rounded())
            let b = UInt32((components[2] * 255.0).rounded())
            let actualHex = (r << 16) | (g << 8) | b

            #expect(
                actualHex == hex,
                "\(name): expected 0x\(String(hex, radix: 16, uppercase: true)), got 0x\(String(actualHex, radix: 16, uppercase: true))"
            )
        }
    }

    @Test("Status and AlertLevel color mappings match semantic tokens")
    func semanticColorMappings() {
        #expect(NotiColor.status(.idle) == NotiColor.statusIdle)
        #expect(NotiColor.status(.green) == NotiColor.statusGreen)
        #expect(NotiColor.status(.yellow) == NotiColor.statusYellow)
        #expect(NotiColor.status(.red) == NotiColor.statusRed)

        #expect(NotiColor.level(.green) == NotiColor.statusGreen)
        #expect(NotiColor.level(.yellow) == NotiColor.statusYellow)
        #expect(NotiColor.level(.red) == NotiColor.statusRed)
    }

    @Test("Metrics obey brand constraints and crisp 1 px hairline scaling")
    func metricsConstraints() {
        #expect(NotiMetrics.grid == 24)
        #expect(NotiMetrics.border == 1)
        #expect(NotiMetrics.dot == 8)
        #expect(NotiMetrics.chamfer == 6)
        #expect(NotiMetrics.cornerRadius == 0)
        #expect(NotiMetrics.maxCornerRadius <= 2)
        #expect(NotiMetrics.minHitTarget >= 44)

        #expect(NotiMetrics.hairline(for: 1.0) == 1.0)
        #expect(NotiMetrics.hairline(for: 2.0) == 0.5)
        #expect(abs(NotiMetrics.hairline(for: 3.0) - (1.0 / 3.0)) < 0.0001)
    }

    // MARK: - NotiLogoShape (SPEC 2.4/B)

    @Test("NotiLogoShape even-odd fill covers body and excludes message bars and cut corner")
    func logoShapeEvenOddFill() {
        // Native viewBox size (472 × 432) -> 1:1 mapping with SVG coordinates minus (276, 296).
        let rect = CGRect(x: 0, y: 0, width: 472, height: 432)
        let path = NotiLogoShape().path(in: rect)

        func svgPoint(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x - 276, y: y - 296)
        }

        // Points inside the solid white body
        #expect(path.contains(svgPoint(300, 320), eoFill: true))  // Top-left interior margin
        #expect(path.contains(svgPoint(490, 427), eoFill: true))  // Between bar 1 and bar 2
        #expect(path.contains(svgPoint(490, 511), eoFill: true))  // Between bar 2 and bar 3
        #expect(path.contains(svgPoint(690, 500), eoFill: true))  // Right interior margin
        #expect(path.contains(svgPoint(610, 553), eoFill: true))  // Right of shorter bottom bar
        #expect(path.contains(svgPoint(365, 670), eoFill: true))  // Inside the sharp mechanical tail

        // Points inside the three horizontal message bars (must be empty with eoFill)
        #expect(!path.contains(svgPoint(490, 385), eoFill: true)) // Top bar (340..640, 364..406)
        #expect(!path.contains(svgPoint(490, 469), eoFill: true)) // Middle bar (340..640, 448..490)
        #expect(!path.contains(svgPoint(447, 553), eoFill: true)) // Bottom bar (340..554, 532..574)

        // Point inside the 45° cut top-right corner (must be empty)
        #expect(!path.contains(svgPoint(735, 305), eoFill: true))
        #expect(!path.contains(svgPoint(747, 297), eoFill: true))

        // Point outside the bottom-right below the body (must be empty)
        #expect(!path.contains(svgPoint(600, 700), eoFill: true))
    }

    @Test("NotiLogoShape preserves aspect ratio and centers in non-native rects")
    func logoShapeAspectPreservingAndCentered() {
        let wideRect = CGRect(x: 0, y: 0, width: 944, height: 432)
        let wideBounds = NotiLogoShape().path(in: wideRect).boundingRect
        #expect(abs(wideBounds.width - 472) < 0.01)
        #expect(abs(wideBounds.height - 432) < 0.01)
        #expect(abs(wideBounds.midX - wideRect.midX) < 0.01)
        #expect(abs(wideBounds.midY - wideRect.midY) < 0.01)

        let tallRect = CGRect(x: 0, y: 0, width: 472, height: 864)
        let tallBounds = NotiLogoShape().path(in: tallRect).boundingRect
        #expect(abs(tallBounds.width - 472) < 0.01)
        #expect(abs(tallBounds.height - 432) < 0.01)
        #expect(abs(tallBounds.midX - tallRect.midX) < 0.01)
        #expect(abs(tallBounds.midY - tallRect.midY) < 0.01)

        #expect(NotiLogoShape().path(in: .zero).isEmpty)
    }

    // MARK: - ChamferedShape

    @Test("ChamferedShape clips top-right 45-degree corner and supports inset")
    func chamferedShapeGeometry() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 44)
        let chamfered = ChamferedShape(chamfer: 6).path(in: rect)

        #expect(chamfered.contains(CGPoint(x: 50, y: 22)))
        #expect(chamfered.contains(CGPoint(x: 2, y: 2)))
        #expect(chamfered.contains(CGPoint(x: 98, y: 42)))
        #expect(!chamfered.contains(CGPoint(x: 99, y: 1))) // Cut top-right corner

        let square = ChamferedShape(chamfer: 0).path(in: rect)
        #expect(square.contains(CGPoint(x: 99, y: 1)))

        let insetPath = ChamferedShape(chamfer: 6).inset(by: 2).path(in: rect)
        #expect(abs(insetPath.boundingRect.minX - 2) < 0.01)
        #expect(abs(insetPath.boundingRect.maxX - 98) < 0.01)
        #expect(abs(insetPath.boundingRect.minY - 2) < 0.01)
        #expect(abs(insetPath.boundingRect.maxY - 42) < 0.01)
    }

    // MARK: - NotiFonts

    @Test("NotiFonts registers all seven PostScript names idempotently and thread-safely")
    func fontsResolveAfterRegistration() async {
        #expect(NotiFonts.postScriptNames.count == 7)

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    NotiFonts.register()
                }
            }
        }
        // Call again on caller task to verify idempotence
        NotiFonts.register()

        for expectedName in NotiFonts.postScriptNames {
            let ctFont = CTFontCreateWithName(expectedName as CFString, 14, nil)
            let resolvedName = CTFontCopyPostScriptName(ctFont) as String
            #expect(
                resolvedName == expectedName,
                "Expected PostScript font \(expectedName), resolved \(resolvedName)"
            )
        }
    }
}
