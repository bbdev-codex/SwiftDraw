// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import SwiftDrawDOM

extension LayerTree.Builder {
    private typealias Layer = LayerTree.Layer

    // Each referenced instance and selected switch branch needs a separate root, filter
    // scope and completion step. Traversing a group only adds a slice of its children.
    // This keeps the stack independent of both the depth and width of the expanded tree.
    private final class Walk {
        // A paint server or an embedded image can start another walk. Keep the
        // inherited style in one place while it is suspended. Popping, slicing
        // and pushing a value frame copies a full State onto every worker frame.
        final class Siblings {
            var elements: ArraySlice<DOM.GraphicsElement>
            let inherited: State
            let parent: Layer?
            let filtered: Bool

            init(
                elements: ArraySlice<DOM.GraphicsElement>,
                inherited: State,
                parent: Layer? = nil,
                filtered: Bool = false
            ) {
                self.elements = elements
                self.inherited = inherited
                self.parent = parent
                self.filtered = filtered
            }
        }

        struct Return {
            enum Kind {
                case use(UseInstance)
                case selection(warning: String?)
            }

            let kind: Kind
            let parent: Layer?
            let layer: Layer
            let contents: Layer
        }

        var pending: [Siblings]
        var root: Layer?
        var localImages = [Layer]()
        let asChild: Bool
        let caller: Return?

        init(_ element: DOM.GraphicsElement, _ state: State, asChild: Bool, caller: Return? = nil) {
            self.pending = [Siblings(elements: [element], inherited: state)]
            self.asChild = asChild
            self.caller = caller
        }

        func attach(_ layer: Layer, to parent: Layer?) {
            if let parent {
                parent.appendContents(.layer(layer))
            } else {
                root = layer
            }
        }
    }

    func makeLayer(
        from root: DOM.GraphicsElement,
        inheriting previousState: State,
        asChild: Bool = false,
        addBackground: (LayerTree.Layer) -> Void = { _ in }
    ) -> LayerTree.Layer {
        var walks = [Walk(root, previousState, asChild: asChild)]
        defer {
            // A resource failure can abandon several pending instances at once.
            for walk in walks.reversed() {
                if let caller = walk.caller { leave(caller.kind) }
            }
        }
        while let walk = walks.last {
            if let siblings = walk.pending.last {
                let next = siblings.elements.popFirst()
                if siblings.elements.isEmpty { walk.pending.removeLast() }
                guard let element = next else { continue }
                guard SVGResourceBudget.consume(.layers, 1) else { return Layer() }
                switch visit(element, in: walk, siblings: siblings) {
                case .done: break
                case .descend(let next): walks.append(next)
                case .exhausted: return Layer()
                }
                continue
            }

            // A local feImage can reference the active use. Resolve only after its
            // children's bounds are available, while the original guards still apply.
            let result = walk.root ?? Layer()
            if walk.caller == nil { addBackground(result) }
            resolveLocalFilterImages(in: walk.localImages)
            walks.removeLast()
            guard let caller = walk.caller, let outer = walks.last else { return result }
            leave(caller.kind)
            switch caller.kind {
            case .use(let instance):
                caller.contents.appendContents(.layer(place(result, for: instance)))
            case .selection(let reason):
                if let reason { LogSink.warning("Using SVG switch fallback for foreignObject: \(reason)") }
                caller.contents.appendContents(.layer(result))
            }
            // Flattening a simple layer must wait until its only child is present.
            outer.attach(caller.layer, to: caller.parent)
        }
        return Layer()
    }

    private func leave(_ kind: Walk.Return.Kind) {
        switch kind {
        case .use(let instance): endUse(instance.use)
        case .selection: endSwitch()
        }
    }

    private enum Step {
        case done
        case descend(Walk)
        case exhausted
    }

    private func visit(_ element: DOM.GraphicsElement, in walk: Walk, siblings: Walk.Siblings) -> Step {
        let parent = siblings.parent
        // A symbol can only be drawn as the root of a reference, never as an inline child.
        let isChild = walk.asChild || parent != nil
        let nested = isChild ? element as? DOM.SVG : nil
        guard !(isChild && element is DOM.Symbol), nested?.hasViewport() != false else { return .done }
        let state = createState(for: element, inheriting: siblings.inherited)
        // Discard hidden subtrees before expanding masks, filters, transforms or children.
        guard state.display != .none, element.passesConditions(languages: languages), !isHiddenLeaf(element, state),
            let (layer, contents) = makeBaseLayer(from: element, with: state, localImages: &walk.localImages)
        else { return .done }

        let filtered = siblings.filtered || !layer.filters.isEmpty
        if let use = element as? DOM.Use {
            if let next = expand(use, state: state, parent: parent, layer: layer, contents: contents) {
                return .descend(next)
            }
        } else if let element = element as? DOM.Switch {
            if let next = select(element, state: state, parent: parent, layer: layer, contents: contents) {
                return .descend(next)
            }
        } else if let paint = makeContents(from: element, with: state, filteredLayer: filtered ? contents : nil) {
            contents.appendContents(paint)
        } else if let container = element as? any ContainerElement {
            let children = container.childElements
            guard SVGResourceBudget.spend(children.count) else { return .exhausted }
            if !children.isEmpty {
                walk.pending.append(
                    .init(elements: children[...], inherited: state, parent: contents, filtered: filtered)
                )
            }
        }
        walk.attach(nested.map { makeNestedSVGLayer(layer, svg: $0) } ?? layer, to: parent)
        return .done
    }

    private func expand(_ use: DOM.Use, state: State, parent: Layer?, layer: Layer, contents: Layer) -> Walk? {
        do {
            if let instance = try useInstance(for: use, with: state), beginUse(use) {
                let caller = Walk.Return(kind: .use(instance), parent: parent, layer: layer, contents: contents)
                return Walk(instance.target, instance.inheriting(state), asChild: false, caller: caller)
            }
            contents.appendContents(.layer(.init()))
        } catch {
            // A hidden use can reference a child that restores visibility. Resolve it
            // as usual, but only diagnose an unresolved reference if it would paint.
            if state.visibility == .visible, !state.fullyTransparent, case .invalid(let reason) = error,
                SVGResourceBudget.spend(0)
            {
                LogSink.missingContent(reason)
            }
        }
        return nil
    }

    private func select(_ element: DOM.Switch, state: State, parent: Layer?, layer: Layer, contents: Layer) -> Walk? {
        if beginSwitch() {
            switch selectSwitchChild(from: element, with: state) {
            case .ready(let result):
                endSwitch()
                contents.appendContents(.layer(result))
            case .child(let child, let warning):
                let caller = Walk.Return(
                    kind: .selection(warning: warning),
                    parent: parent,
                    layer: layer,
                    contents: contents
                )
                return Walk(child, state, asChild: true, caller: caller)
            }
        } else {
            contents.appendContents(.layer(.init()))
        }
        return nil
    }
}
