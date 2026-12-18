// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import Foundation
import Testing

/// SVG 2 §5.5: `x` and `y` append a translation to the `transform` of a `use`, and its clip, mask and filter apply
/// in the translated space. Each `use` is drawn beside a group with the same attributes in that space.
struct UsePositionDrawingTests {

    private static let definitions = """
        <defs>
          <path id="mark" d="M0 0h40v10h-20v30h-20z" fill="#069"/>
          <clipPath id="user"><circle cx="15" cy="10" r="15"/></clipPath>
          <clipPath id="box" clipPathUnits="objectBoundingBox"><circle cx=".5" cy=".5" r=".4"/></clipPath>
          <mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="30" height="30">
            <rect width="20" height="25" fill="#fff"/><rect x="20" width="10" height="30" fill="#888"/>
          </mask>
          <filter id="f" filterUnits="userSpaceOnUse" x="0" y="0" width="30" height="20"><feOffset dx="4"/></filter>
        </defs>
        """

    @Test(arguments: ["clip-path", "mask", "filter"], ["user", "box", "m", "f"])
    func resourcesMoveWithTheInstance(_ property: String, _ id: String) throws {
        let kinds = ["user": "clip-path", "box": "clip-path", "m": "mask", "f": "filter"]
        guard kinds[id] == property else { return }
        let attribute = #"\#(property)="url(#\#(id))""#
        let used = try DrawnPicture(
            Self.definitions + ##"<use href="#mark" x="30" y="20" transform="rotate(10)" \##(attribute)/>"##
        )
        let group = try DrawnPicture(
            Self.definitions
                + ##"<g transform="rotate(10) translate(30 20)" \##(attribute)><use href="#mark"/></g>"##
        )
        #expect(!group.isEmpty)
        #expect(used.difference(from: group) <= 1)
        #expect(
            try used.difference(from: DrawnPicture(Self.definitions + ##"<use href="#mark" x="30" y="20"/>"##)) > 100
        )
    }

    @Test
    func allOfThemTogether() throws {
        let attributes = #"clip-path="url(#user)" mask="url(#m)" filter="url(#f)" opacity=".8""#
        let used = try DrawnPicture(Self.definitions + ##"<use href="#mark" x="30" y="20" \##(attributes)/>"##)
        let group = try DrawnPicture(
            Self.definitions + ##"<g transform="translate(30 20)" \##(attributes)><use href="#mark"/></g>"##
        )
        #expect(!group.isEmpty)
        #expect(used.difference(from: group) <= 1)
    }
}
#endif
