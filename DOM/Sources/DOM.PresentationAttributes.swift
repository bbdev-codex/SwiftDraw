//
//  DOM.PresentationAttributes.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 19/8/22.
//  Copyright 2022 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/SwiftDraw
//
//  This software is provided 'as-is', without any express or implied
//  warranty.  In no event will the authors be held liable for any damages
//  arising from the use of this software.
//
//  Permission is granted to anyone to use this software for any purpose,
//  including commercial applications, and to alter it and redistribute it
//  freely, subject to the following restrictions:
//
//  1. The origin of this software must not be misrepresented; you must not
//  claim that you wrote the original software. If you use this software
//  in a product, an acknowledgment in the product documentation would be
//  appreciated but is not required.
//
//  2. Altered source versions must be plainly marked as such, and must not be
//  misrepresented as being the original software.
//
//  3. This notice may not be removed or altered from any source distribution.
//

// SwiftDraw fork change. Represent blending, text and shape presentation attributes.

import Foundation

package extension DOM {

    // PresentationAttributes cascade;
    // element.attributes --> .element() --> .class() ---> .id() ---> element.style ---> layerTree.state
    // (parsed documents: element.attributes --> matched rules --> element.style --> !important rules --> !important style)

    /// CSS Compositing and Blending. The blend functions are shared with feBlend.
    enum MixBlendMode: Hashable {
        case blend(Filter.BlendMode)
        case plusLighter

        init?(css: String) {
            switch css.lowercased() {
            case "plus-lighter": self = .plusLighter
            case "initial", "unset": self = .blend(.normal)
            case let token:
                guard let mode = Filter.BlendMode(rawValue: token) else { return nil }
                self = .blend(mode)
            }
        }
    }

    /// SwiftDraw fork change. SVG 2 §8.13. The other effects are still at risk there, and no browser has them.
    enum VectorEffect: String, Sendable {
        case none
        case nonScalingStroke = "non-scaling-stroke"

        init?(css: String) {
            let value = XMLParser.Attributes.removingImportant(from: css)
            self.init(rawValue: value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }
    }

    /// SVG 2 §13.10.1. Keep explicit inheritance distinct from a missing
    /// declaration so it can override an earlier hint on the same element.
    enum ShapeRendering: String, Sendable {
        case auto
        case optimizeSpeed
        case crispEdges
        case geometricPrecision
        case inherit

        init?(css: String) {
            switch css.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "auto", "initial": self = .auto
            case "optimizespeed": self = .optimizeSpeed
            case "crispedges": self = .crispEdges
            case "geometricprecision": self = .geometricPrecision
            // Only author styles participate in this cascade.
            case "inherit", "unset", "revert": self = .inherit
            default: return nil
            }
        }
    }

    struct PresentationAttributes {
        // SwiftDraw fork change. Missing and invalid-at-computed-value-time
        // declarations are distinct until the entire cascade has been merged.
        var resets = Set<String>()

        package var mixBlendMode: MixBlendMode?
        package var isolation: Bool?
        /// CSS background of the outer SVG viewport. This property is not inherited.
        package var backgroundColor: DOM.Color?
        package var opacity: DOM.Float?
        package var display: DOM.DisplayMode?
        package var visibility: DOM.Visibility?
        package var color: DOM.Color?

        package var stroke: DOM.Fill?
        package var strokeWidth: DOM.DashLength?
        package var strokeOpacity: DOM.Float?
        package var strokeLineCap: DOM.LineCap?
        package var strokeLineJoin: DOM.LineJoin?
        package var strokeMiterLimit: DOM.Float?
        package var strokeDashArray: [DOM.DashLength]?
        package var strokeDashOffset: DOM.DashLength?

        package var fill: DOM.Fill?
        package var fillOpacity: DOM.Float?
        package var fillRule: DOM.FillRule?

        package var fontFamily: [DOM.FontFamily]?
        package var fontSize: FontSize?
        package var lineHeight: Label.LineHeight?
        package var fontWeight: FontWeight?
        package var fontStyle: FontStyle?
        package var textAnchor: TextAnchor?
        package var textDecoration: TextDecoration?
        package var writingMode: WritingMode?
        package var textOrientation: TextOrientation?
        /// SVG 2 §5.11.3. Inherit the language with the text style. Only
        /// XML can set it. An empty tag forgets the enclosing language.
        package var language: String?
        package var direction: TextDirection?
        package var unicodeBidi: UnicodeBidi?
        package var dominantBaseline: TextBaseline?
        /// not inherited: the baseline of a `<tspan>` itself, when not its `dominant-baseline`
        package var alignmentBaseline: TextBaseline?
        package var baselineShift: BaselineShift?
        /// CSS `letter-spacing` and `word-spacing`; `normal` is a length of 0
        package var letterSpacing: DashLength?
        package var wordSpacing: DashLength?
        package var whiteSpace: WhiteSpace?
        package var textTransform: TextTransform?

        package var transform: [DOM.Transform]?
        package var transformOrigin: DOM.TransformOrigin?
        package var transformBox: DOM.TransformBox?
        package var clipPath: DOM.URL?
        package var clipRule: DOM.FillRule?
        package var mask: DOM.URL?
        package var maskType: DOM.MaskType?
        /// inherited: gradients and masks use the value in effect on the `<linearGradient>`, `<radialGradient>` or `<mask>`
        package var colorInterpolation: DOM.ColorInterpolation?
        // url() references and filter functions in order; empty for `none`
        package var filter: [DOM.FilterValue]?
        package var overflow: DOM.Overflow?

        package var markerStart: DOM.URL?
        package var markerMid: DOM.URL?
        package var markerEnd: DOM.URL?
        package var paintOrder: DOM.PaintOrder?
        package var shapeRendering: DOM.ShapeRendering?
        package var vectorEffect: DOM.VectorEffect?

        package var stopColor: DOM.Color?
        package var stopOpacity: DOM.Float?
    }

    static func presentationAttributes(
        for element: DOM.GraphicsElement,
        styles: [StyleSheet]
    ) -> PresentationAttributes {
        cascade(
            attributes: element.attributes,
            matched: element.matchedStyle,
            selectors: makeSelectors(for: element),
            style: element.style,
            importantStyle: element.importantStyle,
            styles: styles
        )
    }

    /// The cascade of a `<clipPath>` itself (SD8), in the same order as other elements.
    static func presentationAttributes(
        for clipPath: ClipPath,
        styles: [StyleSheet]
    ) -> PresentationAttributes {
        cascade(
            attributes: clipPath.attributes,
            matched: clipPath.matchedStyle,
            selectors: makeSelectors(elementName: "clipPath", class: clipPath.class, id: clipPath.id),
            style: clipPath.style,
            importantStyle: clipPath.importantStyle,
            styles: styles
        )
    }

    private static func cascade(
        attributes: PresentationAttributes,
        matched: StyleSheet.Matched?,
        selectors: @autoclosure () -> [StyleSheet.Selector],
        style: PresentationAttributes,
        importantStyle: PresentationAttributes,
        styles: [StyleSheet]
    ) -> PresentationAttributes {
        var attributes = attributes

        if let matched {
            // parsed documents: every selector form, by specificity then source order (CSS Cascade 3 §6)
            attributes = attributes.applyingAttributes(matched.attributes)
        } else {
            // elements built in code: element name, class and id rules
            for selector in selectors() {
                let new = makeAttributes(for: selector, styles: styles)
                attributes = attributes.applyingAttributes(new)
            }
        }

        attributes = attributes.applyingAttributes(style)

        if let matched {
            // `!important` stylesheet declarations override style=""
            attributes = attributes.applyingAttributes(matched.importantAttributes)
        }

        // and `!important` in style="" overrides them (CSS Cascade 3 §6.1)
        return attributes.applyingAttributes(importantStyle)
    }

    static func makeSelectors(for element: DOM.GraphicsElement) -> [StyleSheet.Selector] {
        makeSelectors(elementName: element.elementName, class: element.class, id: element.id)
    }

    static func makeSelectors(elementName: String?, class: String?, id: String?) -> [StyleSheet.Selector] {
        var selectors = [StyleSheet.Selector]()

        if let elementName {
            selectors.append(.element(elementName))
        }

        if let classes = `class`?.split(separator: " ") {
            selectors.append(
                contentsOf:
                    classes
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .map(StyleSheet.Selector.class)
            )
        }

        if let id {
            selectors.append(.id(id.trimmingCharacters(in: .whitespacesAndNewlines)))
        }

        return selectors
    }

    static func makeAttributes(for selector: StyleSheet.Selector, styles: [StyleSheet]) -> PresentationAttributes {
        var attributes = PresentationAttributes()

        for sheet in styles {
            if let att = sheet.attributes[selector] {
                attributes = attributes.applyingAttributes(att)
            }
        }

        return attributes
    }
}

extension DOM.PresentationAttributes {

    /// CSS Custom Properties §3.1. An unset field already means inheritance
    /// or the initial value to the layer builder. Carry a reset only when a
    /// winning declaration failed after substitution. A later valid declaration
    /// still overrides it, including one from a higher priority origin.
    mutating func resetInvalidProperties(_ names: Set<String>, using source: Self) {
        for name in names {
            switch name {
            case "mix-blend-mode" where source.mixBlendMode == nil: mixBlendMode = nil
            case "isolation" where source.isolation == nil: isolation = nil
            case "background-color" where source.backgroundColor == nil: backgroundColor = nil
            case "opacity" where source.opacity == nil: opacity = nil
            case "display" where source.display == nil: display = nil
            case "visibility" where source.visibility == nil: visibility = nil
            case "color" where source.color == nil: color = nil
            case "stroke" where source.stroke == nil: stroke = nil
            case "stroke-width" where source.strokeWidth == nil: strokeWidth = nil
            case "stroke-opacity" where source.strokeOpacity == nil: strokeOpacity = nil
            case "stroke-linecap" where source.strokeLineCap == nil: strokeLineCap = nil
            case "stroke-linejoin" where source.strokeLineJoin == nil: strokeLineJoin = nil
            case "stroke-miterlimit" where source.strokeMiterLimit == nil: strokeMiterLimit = nil
            case "stroke-dasharray" where source.strokeDashArray == nil: strokeDashArray = nil
            case "stroke-dashoffset" where source.strokeDashOffset == nil: strokeDashOffset = nil
            case "fill" where source.fill == nil: fill = nil
            case "fill-opacity" where source.fillOpacity == nil: fillOpacity = nil
            case "fill-rule" where source.fillRule == nil: fillRule = nil
            case "font-family" where source.fontFamily == nil: fontFamily = nil
            case "font-size" where source.fontSize == nil: fontSize = nil
            case "line-height" where source.lineHeight == nil: lineHeight = nil
            case "font-weight" where source.fontWeight == nil: fontWeight = nil
            case "font-style" where source.fontStyle == nil: fontStyle = nil
            case "text-anchor" where source.textAnchor == nil: textAnchor = nil
            case "text-decoration-line" where source.textDecoration == nil: textDecoration = nil
            case "writing-mode" where source.writingMode == nil: writingMode = nil
            case "text-orientation" where source.textOrientation == nil: textOrientation = nil
            case "direction" where source.direction == nil: direction = nil
            case "unicode-bidi" where source.unicodeBidi == nil: unicodeBidi = nil
            case "dominant-baseline" where source.dominantBaseline == nil: dominantBaseline = nil
            case "alignment-baseline" where source.alignmentBaseline == nil: alignmentBaseline = nil
            case "baseline-shift" where source.baselineShift == nil: baselineShift = nil
            case "letter-spacing" where source.letterSpacing == nil: letterSpacing = nil
            case "word-spacing" where source.wordSpacing == nil: wordSpacing = nil
            case "white-space" where source.whiteSpace == nil: whiteSpace = nil
            case "text-transform" where source.textTransform == nil: textTransform = nil
            case "transform" where source.transform == nil: transform = nil
            case "transform-origin" where source.transformOrigin == nil: transformOrigin = nil
            case "transform-box" where source.transformBox == nil: transformBox = nil
            case "clip-path" where source.clipPath == nil: clipPath = nil
            case "clip-rule" where source.clipRule == nil: clipRule = nil
            case "mask" where source.mask == nil: mask = nil
            case "mask-type" where source.maskType == nil: maskType = nil
            case "color-interpolation" where source.colorInterpolation == nil: colorInterpolation = nil
            case "filter" where source.filter == nil: filter = nil
            case "overflow" where source.overflow == nil: overflow = nil
            case "marker-start" where source.markerStart == nil: markerStart = nil
            case "marker-mid" where source.markerMid == nil: markerMid = nil
            case "marker-end" where source.markerEnd == nil: markerEnd = nil
            case "paint-order" where source.paintOrder == nil: paintOrder = nil
            case "shape-rendering" where source.shapeRendering == nil: shapeRendering = nil
            case "vector-effect" where source.vectorEffect == nil: vectorEffect = nil
            case "stop-color" where source.stopColor == nil: stopColor = nil
            case "stop-opacity" where source.stopOpacity == nil: stopOpacity = nil
            default: continue
            }
            resets.insert(name)
        }
    }

    func applyingAttributes(_ att: Self) -> Self {
        var merged = DOM.PresentationAttributes()

        merged.mixBlendMode = att.mixBlendMode ?? mixBlendMode
        merged.isolation = att.isolation ?? isolation
        merged.backgroundColor = att.backgroundColor ?? backgroundColor
        merged.opacity = att.opacity ?? opacity
        merged.display = att.display ?? display
        merged.visibility = att.visibility ?? visibility
        merged.color = att.color ?? color

        merged.stroke = att.stroke ?? stroke
        merged.strokeWidth = att.strokeWidth ?? strokeWidth
        merged.strokeOpacity = att.strokeOpacity ?? strokeOpacity
        merged.strokeLineCap = att.strokeLineCap ?? strokeLineCap
        merged.strokeLineJoin = att.strokeLineJoin ?? strokeLineJoin
        merged.strokeMiterLimit = att.strokeMiterLimit ?? strokeMiterLimit
        merged.strokeDashArray = att.strokeDashArray ?? strokeDashArray
        merged.strokeDashOffset = att.strokeDashOffset ?? strokeDashOffset

        merged.fill = att.fill ?? fill
        merged.fillOpacity = att.fillOpacity ?? fillOpacity
        merged.fillRule = att.fillRule ?? fillRule

        merged.fontFamily = att.fontFamily ?? fontFamily
        merged.fontSize = att.fontSize ?? fontSize
        merged.lineHeight = att.lineHeight ?? lineHeight
        merged.fontWeight = att.fontWeight ?? fontWeight
        merged.fontStyle = att.fontStyle ?? fontStyle
        merged.textAnchor = att.textAnchor ?? textAnchor
        merged.textDecoration = att.textDecoration ?? textDecoration
        merged.writingMode = att.writingMode ?? writingMode
        merged.textOrientation = att.textOrientation ?? textOrientation
        merged.language = att.language ?? language
        merged.direction = att.direction ?? direction
        merged.unicodeBidi = att.unicodeBidi ?? unicodeBidi
        merged.dominantBaseline = att.dominantBaseline ?? dominantBaseline
        merged.alignmentBaseline = att.alignmentBaseline ?? alignmentBaseline
        merged.baselineShift = att.baselineShift ?? baselineShift
        merged.letterSpacing = att.letterSpacing ?? letterSpacing
        merged.wordSpacing = att.wordSpacing ?? wordSpacing
        merged.whiteSpace = att.whiteSpace ?? whiteSpace
        merged.textTransform = att.textTransform ?? textTransform

        merged.transform = att.transform ?? transform
        merged.transformOrigin = att.transformOrigin ?? transformOrigin
        merged.transformBox = att.transformBox ?? transformBox
        merged.clipPath = att.clipPath ?? clipPath
        merged.clipRule = att.clipRule ?? clipRule
        merged.mask = att.mask ?? mask
        merged.maskType = att.maskType ?? maskType
        merged.colorInterpolation = att.colorInterpolation ?? colorInterpolation
        merged.filter = att.filter ?? filter
        merged.overflow = att.overflow ?? overflow

        merged.markerStart = att.markerStart ?? markerStart
        merged.markerMid = att.markerMid ?? markerMid
        merged.markerEnd = att.markerEnd ?? markerEnd
        merged.paintOrder = att.paintOrder ?? paintOrder
        merged.shapeRendering = att.shapeRendering ?? shapeRendering
        merged.vectorEffect = att.vectorEffect ?? vectorEffect

        merged.stopColor = att.stopColor ?? stopColor
        merged.stopOpacity = att.stopOpacity ?? stopOpacity

        merged.resets = resets
        if !att.resets.isEmpty { merged.resetInvalidProperties(att.resets, using: att) }
        return merged
    }
}

extension DOM.GraphicsElement {

    var elementName: String? {
        switch self {
        case is DOM.Line:
            return "line"
        case is DOM.Circle:
            return "circle"
        case is DOM.Ellipse:
            return "ellipse"
        case is DOM.Rect:
            return "rect"
        case is DOM.Polyline:
            return "polyline"
        case is DOM.Polygon:
            return "polygon"
        case is DOM.Path:
            return "path"
        case is DOM.Text:
            return "text"
        case is DOM.Image:
            return "image"
        case is DOM.ForeignObject:
            return "foreignObject"
        case is DOM.Group:
            return "g"
        case is DOM.Anchor:
            return "a"
        case is DOM.SVG:
            return "svg"
        case is DOM.Mask:
            return "mask"
        case is DOM.Symbol:
            return "symbol"
        case is DOM.Marker:
            return "marker"
        default:
            return nil
        }
    }
}
