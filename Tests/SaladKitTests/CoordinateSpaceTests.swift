// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import SaladKit

@Suite("CoordinateSpace")
struct CoordinateSpaceTests {
    let space = CoordinateSpace(primaryHeight: 1000)

    @Test("an element at the top of the primary screen lands at its top in Cocoa")
    func topOfPrimary() {
        let ax = CGRect(x: 10, y: 0, width: 100, height: 20)
        #expect(space.cocoaRect(fromAX: ax) == CGRect(x: 10, y: 980, width: 100, height: 20))
    }

    @Test("uses y + height, not y, so boxes don't shift by their own height")
    func noOffByHeight() {
        let ax = CGRect(x: 0, y: 300, width: 50, height: 40)
        let cocoa = space.cocoaRect(fromAX: ax)
        #expect(cocoa.maxY == CGFloat(700))  // the element's top edge: 1000 − 300
        #expect(cocoa.minY == CGFloat(660))  // its bottom edge: 1000 − (300 + 40)
    }

    @Test("a screen above the primary has negative AX y and Cocoa y above primaryHeight")
    func screenAbove() {
        let ax = CGRect(x: 0, y: -500, width: 80, height: 30)
        #expect(space.cocoaRect(fromAX: ax) == CGRect(x: 0, y: 1470, width: 80, height: 30))
    }

    @Test("a screen below the primary has AX y past primaryHeight and negative Cocoa y")
    func screenBelow() {
        let ax = CGRect(x: 200, y: 1200, width: 10, height: 10)
        #expect(space.cocoaRect(fromAX: ax) == CGRect(x: 200, y: -210, width: 10, height: 10))
    }

    @Test("a screen to the left keeps negative x unchanged")
    func screenLeft() {
        let ax = CGRect(x: -1440, y: 100, width: 10, height: 10)
        #expect(space.cocoaRect(fromAX: ax).minX == -1440)
    }

    @Test("conversion round-trips")
    func roundTrip() {
        let ax = CGRect(x: 33, y: 77, width: 12, height: 9)
        #expect(space.axRect(fromCocoa: space.cocoaRect(fromAX: ax)) == ax)
    }

    @Test("IoU of identical, disjoint and nested rects")
    func iou() {
        let a = CGRect(x: 0, y: 0, width: 10, height: 10)
        #expect(a.iou(a) == 1)
        #expect(a.iou(CGRect(x: 20, y: 20, width: 5, height: 5)) == 0)
        #expect(abs(a.iou(CGRect(x: 0, y: 0, width: 10, height: 5)) - 0.5) < 0.0001)
        #expect(a.iou(.zero) == 0)
    }
}
