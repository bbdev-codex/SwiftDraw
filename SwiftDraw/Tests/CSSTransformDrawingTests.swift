// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import Foundation
import SwiftDraw
import Testing

/// Transforms from a style sheet (CSS Transforms 1 §5 and §6) beside the same transform in an attribute
struct CSSTransformDrawingTests {

    private static let mark = ##"d="M20 30h30v10h-20v20h-10z" fill="#069""##

    @Test(arguments: [
        ("translateX(10px)", "translate(10)"),
        ("translateY(1em)", ""),
        ("translate(10%, 5px)", "translate(10 5)"),
        ("translate3d(5px, 10%, 40px) rotateZ(90deg)", "translate(5 10) rotate(90)"),
        ("scaleX(2)", "scale(2 1)"),
        ("scaleY(50%)", "scale(1 .5)"),
        ("scale3d(2, .5, 4)", "scale(2 .5)"),
        ("ROTATE(45DEG)", "rotate(45)"),
        ("rotateX(60deg)", "scale(1 .5)"),
        ("rotateY(180deg)", "scale(-1 1)"),
        ("rotate3d(0, 0, 2, 30deg)", "rotate(30)"),
        ("skew(45deg, 0deg)", "skewX(45)"),
        ("matrix3d(1, 0, 0, 0, 0, 2, 0, 0, 0, 0, 1, 0, 5, 6, 7, 1)", "matrix(1 0 0 2 5 6)"),
        ("perspective(40px) translateZ(10px) scale(.5)", "scale(.5)"),
    ])
    func functionsOfTheViewBox(_ css: String, _ attribute: String) throws {
        let styled = try DrawnPicture(
            "<style>path { transform: \(css); transform-origin: 50% 50% }</style><path \(Self.mark)/>"
        )
        let plain = try DrawnPicture(
            #"<path \#(Self.mark) transform="translate(50 50) \#(attribute) translate(-50 -50)"/>"#
        )
        #expect(!plain.isEmpty)
        #expect(styled.difference(from: plain) <= 1)
    }

    @Test(arguments: [
        ("", "20 30"),
        ("transform-origin: center", "35 45"),
        ("transform-origin: 100% 0", "50 30"),
        ("transform-origin: 5px 10px", "25 40"),
    ])
    func fillBoxIsTheReferenceBox(_ origin: String, _ point: String) throws {
        let styled = try DrawnPicture(
            "<style>path { transform-box: fill-box; transform: rotate(30deg); \(origin) }</style><path \(Self.mark)/>"
        )
        let plain = try DrawnPicture(#"<path \#(Self.mark) transform="rotate(30 \#(point))"/>"#)
        #expect(styled.difference(from: plain) <= 1)
    }

    @Test
    func percentagesOfTheFillBox() throws {
        let style = "<style>.a { transform-box: fill-box; transform: translate(-50%, 100%) }</style>"
        let styled = try DrawnPicture("\(style)<path class='a' \(Self.mark)/>")
        #expect(try styled == DrawnPicture(#"<path \#(Self.mark) transform="translate(-15 30)"/>"#))
    }

    @Test
    func fillBoxOfAGroupContainsItsTransformedChildren() throws {
        let body =
            #"<rect x="10" y="10" width="10" height="10"/><rect x="20" width="10" height="20" transform="translate(0 20)"/>"#
        let styled = try DrawnPicture(
            "<style>g { transform-box: fill-box; transform-origin: center; transform: scale(2) }</style><g>\(body)</g>"
        )
        let plain = try DrawnPicture(
            #"<g transform="translate(20 25) scale(2) translate(-20 -25)">\#(body)</g>"#
        )
        #expect(!plain.isEmpty)
        #expect(styled.difference(from: plain) <= 1)
    }

    @Test
    func fillBoxOfAUseIncludesItsPosition() throws {
        let shape = ##"<defs><rect id="r" width="20" height="10" fill="#c03"/></defs>"##
        let styled = try DrawnPicture(
            "\(shape)<use href='#r' x='30' y='40' style='transform-box: fill-box; transform: rotate(90deg)'/>"
        )
        let plain = try DrawnPicture(##"\##(shape)<use href="#r" x="30" y="40" transform="rotate(90 30 40)"/>"##)
        #expect(!plain.isEmpty)
        #expect(styled.difference(from: plain) <= 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func nestedFillBoxesAreMeasuredOnce() throws {
        let style = "<style>g { transform-box: fill-box; transform-origin: center; transform: rotate(6deg) }</style>"
        let bar = #"<rect x="20" y="40" width="50" height="10"/>"#
        let picture = try DrawnPicture(
            style + String(repeating: "<g>", count: 15) + bar + String(repeating: "</g>", count: 15)
        )
        // a turned bar keeps its centre, so each group turns around the same point
        let plain = try DrawnPicture(#"<g transform="rotate(90 45 45)">\#(bar)</g>"#)
        #expect(picture.difference(from: plain) <= 2)
    }

    @Test(arguments: [17, 60, 90])
    func deeplyNestedFillBoxesReachALimit(_ depth: Int) throws {
        let source = """
            <svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">
            <style>g { transform-box: fill-box; transform: rotate(6deg) }</style>
            \(String(repeating: "<g>", count: depth))<path \(Self.mark)/>\(String(repeating: "</g>", count: depth))</svg>
            """
        #expect(throws: SVG.LimitError.self) {
            try SVG(parsing: Data(source.utf8), limits: .untrusted, diagnostics: { _ in })
        }
    }

    @Test(arguments: ["transform: rotate(45deg) translate(1em)", "transform: rotate(1px)", "transform: none"])
    func anInvalidOrEmptyListLeavesTheElement(_ css: String) throws {
        let styled = try DrawnPicture("<style>path { \(css) }</style><path \(Self.mark)/>")
        #expect(try styled == DrawnPicture("<path \(Self.mark)/>"))
    }
}
#endif
