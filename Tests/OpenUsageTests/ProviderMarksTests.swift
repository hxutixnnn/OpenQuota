import XCTest
@testable import OpenUsage

@MainActor
final class ProviderMarksTests: XCTestCase {
    func testEveryShippedProviderAndBrandMarkLoadsWithoutFallbacks() throws {
        let providerIDs = Set(ProviderCatalog.make().map(\.provider.icon.providerID))
        for id in providerIDs.union(["openquota"]).sorted() {
            let mark = try XCTUnwrap(ProviderMarks.mark(for: id), "\(id) should load a vector mark")
            XCTAssertFalse(mark.path.isEmpty, "\(id) mark must carry SVG path data")
            XCTAssertGreaterThan(mark.bounds.width, 0, "\(id) mark must parse into non-empty geometry")
            XCTAssertGreaterThan(mark.bounds.height, 0, "\(id) mark must parse into non-empty geometry")
        }
    }

    func testMenuBarBrandIconRendersTemplateImage() throws {
        let image = try XCTUnwrap(MenuBarIcon.image, "MenuBarIcon should render from the bundled openquota mark")
        XCTAssertTrue(image.isTemplate)
        XCTAssertGreaterThan(image.size.width, 0)
        XCTAssertGreaterThan(image.size.height, 0)
    }
}
