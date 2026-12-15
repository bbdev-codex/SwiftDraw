// SwiftDraw fork • Native labels in foreignObject. See LICENSE.txt.

package extension DOM {
    /// The bounded XHTML subset for diagram labels. No XML nodes, event attributes, or resource
    /// addresses survive conversion to this representation.
    final class ForeignObject: GraphicsElement {
        package static let xhtml = "http://www.w3.org/1999/xhtml"

        package var x: Coordinate = 0
        package var y: Coordinate = 0
        package var width: Coordinate = 0
        package var height: Coordinate = 0
        package var content: Label?
        package var unsupportedReason: String?
        package var warning: String?
    }

    final class Label {
        package enum Node {
            case text(String)
            case element(Label)
            case lineBreak
        }

        package enum Display: String {
            case block, inline, flex, none
            case inlineBlock = "inline-block"
            case inlineFlex = "inline-flex"
            case tableCell = "table-cell"
            case table
        }

        package enum WhiteSpace: String {
            case normal, nowrap, pre
            case preWrap = "pre-wrap"
            case preLine = "pre-line"
            case breakSpaces = "break-spaces"
        }

        package enum Alignment: String {
            case left, center, right, start, end
        }

        package enum FlexDirection: String {
            case row, column
            case rowReverse = "row-reverse"
            case columnReverse = "column-reverse"

            package var isColumn: Bool { self == .column || self == .columnReverse }
            package var isReversed: Bool { self == .rowReverse || self == .columnReverse }
        }

        // Keep flow-relative and flex-relative edges distinct until we know the inherited
        // writing direction, the final flex-direction and the direction of each child.
        package enum FlexAlignment: String {
            case left, center, right, start, end
            case flexStart = "flex-start"
            case flexEnd = "flex-end"
            case selfStart = "self-start"
            case selfEnd = "self-end"
        }

        package enum Vertical: String {
            case top, middle, bottom, baseline, sub
            case superscript = "super"
        }

        package enum Direction: String {
            case ltr, rtl, auto
        }

        package typealias UnicodeBidi = DOM.UnicodeBidi

        package enum LineHeight {
            case inherit
            case normal
            case multiplier(Float)
            case length(DashLength)
        }

        package struct Insets {
            package var top = DashLength.absolute(0)
            package var right = DashLength.absolute(0)
            package var bottom = DashLength.absolute(0)
            package var left = DashLength.absolute(0)
        }

        // Font and paragraph values inherit through the XHTML tree. Relative dimensions and
        // font sizes resolve during layout, after the SVG cascade (including <use>).
        package var fontFamily: [FontFamily]?
        package var fontSize: FontSize?
        package var fontWeight: FontWeight?
        package var fontStyle: FontStyle?
        package var language: String?
        package var color: Color?
        package var letterSpacing: DashLength?
        package var lineHeight: LineHeight?
        package var whiteSpace: WhiteSpace?
        package var breakWords: Bool?
        package var align: Alignment?
        package var direction: Direction?
        package var unicodeBidi = UnicodeBidi.normal
        package var visible: Bool?
        package var underline: Bool?
        package var strike: Bool?

        package var display = Display.inline
        package var vertical = Vertical.baseline
        package var alignItems = FlexAlignment.flexStart
        package var justifyContent = FlexAlignment.flexStart
        package var flexDirection = FlexDirection.row
        package var clip = false
        package var borderBox = false
        package var background: Color?
        package var opacity: Float = 1
        package var margin = Insets()
        package var padding = Insets()
        package var width: DashLength?
        package var height: DashLength?
        package var maxWidth: DashLength?
        package var maxHeight: DashLength?
        package var minWidth: DashLength?
        package var minHeight: DashLength?
        package var children = [Node]()
    }
}
