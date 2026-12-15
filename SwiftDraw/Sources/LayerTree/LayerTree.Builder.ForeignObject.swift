// SwiftDraw fork • Native labels in foreignObject. See LICENSE.txt.

import SwiftDrawDOM

extension LayerTree.Builder {
    struct LabelIssue: Swift.Error {
        let reason: String

        init(_ reason: String) { self.reason = reason }

        static func message(for error: any Swift.Error) -> String {
            (error as? LabelIssue)?.reason ?? "could not lay out the native label"
        }
    }

    func makeLabelContents(from object: DOM.ForeignObject, with state: State) -> LayerTree.Layer.Contents? {
        do {
            return .layer(try labelLayer(for: object, with: state))
        } catch {
            state.reportMissingLabel("Missing foreignObject content: \(LabelIssue.message(for: error))")
            return nil
        }
    }

    /// A switch draws exactly one direct child. Unsupported foreign content can defer to a
    /// later matching branch. A valid branch hidden by display, clipping or zero size still wins.
    func makeSwitchContents(from element: DOM.Switch, with state: State) -> LayerTree.Layer.Contents {
        var reason: String?
        for child in element.childElements where child.passesConditions(languages: languages) {
            let layer: LayerTree.Layer
            if let object = child as? DOM.ForeignObject {
                let childState = createState(for: child, inheriting: state)
                guard childState.display != .none else { return .layer(.init()) }
                do {
                    let label = try labelLayer(for: object, with: childState)
                    var localImages = [LayerTree.Layer]()
                    guard let base = makeBaseLayer(from: child, with: childState, localImages: &localImages) else {
                        return .layer(.init())
                    }
                    base.contents.appendContents(.layer(label))
                    resolveLocalFilterImages(in: localImages)
                    layer = base.layer
                } catch {
                    // An invisible alternative cannot lose paint or clear an earlier visible failure.
                    if !childState.fullyTransparent { reason = LabelIssue.message(for: error) }
                    if !SVGResourceBudget.spend() { break }
                    continue
                }
            } else {
                layer = makeLayer(from: child, inheriting: state, asChild: true)
            }
            if let reason {
                LogSink.warning("Using SVG switch fallback for foreignObject: \(reason)")
            }
            return .layer(layer)
        }
        if let reason { LogSink.missingContent("Missing foreignObject content: \(reason)") }
        return .layer(.init())
    }

    private func labelLayer(for object: DOM.ForeignObject, with state: State) throws -> LayerTree.Layer {
        guard object.width > 0, object.height > 0 else { return .init() }
        guard [object.x, object.y, object.width, object.height].allSatisfy({ $0.isFinite && abs($0) <= 1_048_576 })
        else { throw LabelIssue("invalid label viewport") }
        guard let content = object.content else {
            throw LabelIssue(object.unsupportedReason ?? "unsupported XHTML")
        }
        if let warning = object.warning { LogSink.warning("Approximating foreignObject: \(warning)") }
        #if canImport(CoreText) && canImport(ImageIO)
        return try LabelLayout(builder: self).layer(for: object, content: content, state: state)
        #else
        throw LabelIssue("native label support requires Core Text and ImageIO")
        #endif
    }
}
