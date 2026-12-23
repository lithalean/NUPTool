//
//  X360Screen.swift
//  NUPTool
//
//  Experimental: Xbox 360 disc → NUP, for approved and tested titles only. Each title is a
//  per-game recompilation (rexglue codegen + a Switch build), so an arbitrary .iso cannot work;
//  a title is listed here once its port has been made and tested by hand (Docs/X360.md).
//

import Foundation
import MetalUI

/// A title whose Xbox 360 → NUP port is known.
struct X360Title: Identifiable {
    enum Status {
        /// Ported, tested and approved: NUPTool can make its NUP from the player's disc.
        case approved
        /// Made by hand and being tested; not offered yet.
        case testing
    }

    let id: String
    let name: String
    let status: Status
    let note: String

    /// The titles ported so far. None is approved yet: the by-hand pipelines move in once one is.
    static let known: [X360Title] = [
        X360Title(id: "usf4", name: "Ultra Street Fighter IV", status: .testing,
                  note: "NUP made by hand (usf4-nx); Docs/USF4_EXPERIMENT.md in NXNative."),
        X360Title(id: "fnv", name: "Fallout: New Vegas", status: .testing,
                  note: "NUP made by hand (fnv-nx, with TU5); Docs/FNV_EXPERIMENT.md in NXNative."),
        X360Title(id: "dai", name: "Dragon Age: Inquisition", status: .testing,
                  note: "In progress (dai-nx): reaches data loading; Docs/DAI_EXPERIMENT.md in NXNative."),
    ]
}

@MainActor
final class X360Screen: NUPPage {
    let interaction: NXNInteraction

    init(interaction: NXNInteraction) {
        self.interaction = interaction
    }

    func widgets(in rect: MUIRect, interactive: Bool, context: MUIContext) -> [any MUIWidget] {
        let list = NUPList(interaction: interaction, interactive: interactive)
        var items: [NUPItem] = [
            .notice(id: "experimental", text: "Experimental. Only approved, tested titles can be made into a NUP; any other disc is refused.",
                    color: NUPList.warning),
            .header("Titles"),
        ]
        for title in X360Title.known {
            let approved = title.status == .approved
            items.append(.status(id: title.id, glyph: approved ? "✓" : "◷", glyphColor: approved ? NUPList.success : NXNStyle.secondary,
                                 title: title.name, details: [.init(text: title.note)],
                                 tag: approved ? "Approved" : "Testing", tagColor: approved ? NUPList.success : NXNStyle.secondary, actions: []))
        }
        return [MUIScrollView(id: "x360.list", frame: rect) { origin in
            list.content(items, origin: origin, width: rect.width, context: context)
        }]
    }
}
