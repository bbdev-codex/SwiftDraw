// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Testing

@testable import SwiftDraw

struct LayerTreeLayerLifetimeTests {
    typealias Layer = LayerTree.Layer

    enum Edge: CaseIterable {
        case contents, mask, image

        func attach(_ child: Layer, to parent: Layer) {
            switch self {
            case .contents: parent.contents = [.layer(child)]
            case .mask: parent.mask = child
            case .image: parent.filterImages[2] = child
            }
        }
    }

    @Test(arguments: Edge.allCases)
    func disposingOfADeepChainReleasesEveryLevel(_ edge: Edge) {
        weak var leaf: Layer?
        func buildAndRelease() {
            var top = Layer()
            leaf = top
            for _ in 0..<2_048 {
                let parent = Layer()
                edge.attach(top, to: parent)
                top = parent
            }
            withExtendedLifetime(top) { #expect(leaf != nil) }
        }
        buildAndRelease()
        #expect(leaf == nil)
    }

    @Test(arguments: Edge.allCases)
    func releasingAParentPreservesSharedDescendants(_ edge: Edge) throws {
        let shared = Layer()
        let leaf = Layer()
        shared.contents = [.layer(leaf)]
        shared.mask = leaf
        shared.filterImages[2] = leaf
        weak var dropped: Layer?
        func discardOnePlacement() {
            let top = Layer()
            let placement = Layer()
            edge.attach(placement, to: top)
            edge.attach(shared, to: placement)
            dropped = placement
        }
        discardOnePlacement()
        #expect(dropped == nil)
        let item = try #require(shared.contents.first)
        guard case .layer(let child) = item else {
            Issue.record("Lost a shared layer")
            return
        }
        #expect(child === leaf)
        #expect(shared.mask === leaf)
        #expect(shared.filterImages[2] === leaf)
    }
}
