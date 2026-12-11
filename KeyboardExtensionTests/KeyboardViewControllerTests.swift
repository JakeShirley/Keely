import KeyboardCore
import TextEngine
import UIKit
import XCTest

@MainActor
final class KeyboardViewControllerTests: XCTestCase {
    private func makeHostedKeyboard(width: CGFloat = 393) -> (KeyboardViewController, UIWindow) {
        let vc = KeyboardViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 800))
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.frame = CGRect(x: 0, y: 500, width: width, height: 300)
        vc.view.setNeedsLayout()
        vc.view.layoutIfNeeded()
        return (vc, window)
    }

    private func waitForEngine(_ seconds: TimeInterval = 15) {
        let exp = expectation(description: "engine")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            func poll(_ remaining: Int) {
                if remaining == 0 { exp.fulfill(); return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { poll(remaining - 1) }
            }
            poll(Int(seconds * 10))
        }
        wait(for: [exp], timeout: seconds + 2)
    }

    func testRendersAllKeysAndSetsHeight() {
        let (vc, window) = makeHostedKeyboard()
        defer { window.isHidden = true }
        let keyLayers = findKeyLayers(in: vc.view)
        XCTAssertGreaterThanOrEqual(keyLayers.count, 32, "letters page should render ~33 keys")
        let height = vc.requestedHeight
        let expected: CGFloat = 56 + 180 + 33 + 6
        XCTAssertEqual(height, expected, accuracy: 1)
    }

    func testDuoWidthLayoutFitsInsideBounds() {
        let (vc, window) = makeHostedKeyboard(width: 466)
        defer { window.isHidden = true }
        for kl in findKeyLayers(in: vc.view) where !kl.isHidden {
            XCTAssertGreaterThanOrEqual(kl.frame.minX, 0)
            XCTAssertLessThanOrEqual(kl.frame.maxX, 466)
        }
    }

    /// Budget check for the jetsam limit: a cold start (the prebuilt
    /// dictionary is memory-mapped, never compiled on device) must stay well
    /// under the 40 MB extension budget at its *peak*. Named to run first,
    /// before other tests load the engine.
    func test0ColdEngineLoadStaysWithinMemoryBudget() throws {
        let before = try XCTUnwrap(MemoryProbe.physicalFootprint())
        let peakBefore = try XCTUnwrap(MemoryProbe.peakPhysicalFootprint())
        let start = Date()
        let (vc, window) = makeHostedKeyboard()
        defer { window.isHidden = true }
        let ready = expectation(description: "engine ready")
        func poll() {
            if vc.isEngineReady { ready.fulfill() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: poll) }
        }
        poll()
        wait(for: [ready], timeout: 30)
        let loadTime = Date().timeIntervalSince(start)
        let after = try XCTUnwrap(MemoryProbe.physicalFootprint())
        let peakAfter = try XCTUnwrap(MemoryProbe.peakPhysicalFootprint())
        // Growth of the peak above what the process had already reached.
        let peakDelta = peakAfter > max(peakBefore, before) ? peakAfter - max(peakBefore, before) : 0
        let settledDelta = after > before ? after - before : 0
        print("Cold engine load: \(String(format: "%.2f", loadTime)) s, peak +\(MemoryProbe.formatted(peakAfter - min(peakAfter, before))) over baseline, settled +\(MemoryProbe.formatted(settledDelta))")
        XCTAssertLessThan(peakAfter - min(peakAfter, before), MemoryProbe.budgetBytes, "peak during cold load")
        XCTAssertLessThan(settledDelta, 10 * 1024 * 1024, "dictionary should be memory-mapped, not resident")
        _ = peakDelta
    }

    func testProxyTraitMapping() {
        XCTAssertEqual(ProxyDocument.map(UIKeyboardType.emailAddress), .emailAddress)
        XCTAssertEqual(ProxyDocument.map(UIKeyboardType.URL), .url)
        XCTAssertEqual(ProxyDocument.map(UIReturnKeyType.send), .send)
        XCTAssertEqual(ProxyDocument.map(UIReturnKeyType.google), .search)
        XCTAssertEqual(ProxyDocument.map(UITextAutocapitalizationType.none), AutocapitalizationMode.none)
    }

    private func findKeyLayers(in view: UIView) -> [KeyLayer] {
        var out: [KeyLayer] = []
        func walk(_ layer: CALayer) {
            if let k = layer as? KeyLayer { out.append(k) }
            layer.sublayers?.forEach(walk)
        }
        walk(view.layer)
        return out.filter { !$0.isHidden }
    }
}
