import SwiftUI
import XCTest
@testable import GrizzyClawUI

@MainActor
final class NewViewsSmokeTests: XCTestCase {
    func testGooglePreferencesViewBuilds() {
        let host = NSHostingController(rootView: GooglePreferencesView())
        _ = host.view
        XCTAssertNotNil(host.view)
    }

    func testMarketplacePickerBuilds() {
        let view = MCPMarketplacePickerView(
            existingNamesLowercased: [], optionalRemoteMarketplaceURL: nil,
            onAdd: { _ in }, onClose: {})
        let host = NSHostingController(rootView: view)
        _ = host.view
        XCTAssertNotNil(host.view)
    }
}
