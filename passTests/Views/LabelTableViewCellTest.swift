//
//  LabelTableViewCellTest.swift
//  passTests
//

import PassCore
import PassStorage
import UIKit
import XCTest

@testable import Pass

@MainActor
final class LabelTableViewCellTest: XCTestCase {
    private let reveal = #selector(LabelTableViewCell.revealPassword)
    private let conceal = #selector(LabelTableViewCell.concealPassword)
    private let nextHOTP = #selector(LabelTableViewCell.getNextHOTP)
    private let openLink = #selector(LabelTableViewCell.openLink)

    private func makeCell(title: String, content: String = "content") throws -> LabelTableViewCell {
        let nib = UINib(nibName: "LabelTableViewCell", bundle: Bundle(for: LabelTableViewCell.self))
        let cell = try XCTUnwrap(nib.instantiate(withOwner: nil).first as? LabelTableViewCell)
        cell.cellData = LabelTableViewCellData(title: title, content: content)
        return cell
    }

    private func menu(of cell: LabelTableViewCell) throws -> UIMenu {
        let interaction = UIEditMenuInteraction(delegate: cell)
        let configuration = UIEditMenuConfiguration(identifier: nil, sourcePoint: .zero)
        return try XCTUnwrap(cell.editMenuInteraction(interaction, menuFor: configuration, suggestedActions: []))
    }

    private func enabledCommands(of cell: LabelTableViewCell) throws -> [Selector] {
        try menu(of: cell).children
            .compactMap { ($0 as? UICommand)?.action }
            .filter { cell.canPerformAction($0, withSender: nil) }
    }

    func testMenuOffersAllCustomCommands() throws {
        let cell = try makeCell(title: "password")

        let actions = try menu(of: cell).children.compactMap { ($0 as? UICommand)?.action }

        XCTAssertEqual(actions, [reveal, conceal, nextHOTP, openLink])
    }

    func testMenuKeepsSuggestedActions() throws {
        let cell = try makeCell(title: "password")
        let copy = UICommand(title: "Copy", action: #selector(UIResponderStandardEditActions.copy(_:)))

        let menu = cell.editMenuInteraction(
            UIEditMenuInteraction(delegate: cell),
            menuFor: UIEditMenuConfiguration(identifier: nil, sourcePoint: .zero),
            suggestedActions: [copy]
        )

        XCTAssertTrue(menu?.children.first === copy)
    }

    func testPasswordCellCommands() throws {
        let cell = try makeCell(title: "password")
        XCTAssertEqual(try enabledCommands(of: cell), [reveal])

        cell.revealPassword(nil)
        XCTAssertEqual(try enabledCommands(of: cell), [conceal])
    }

    func testHOTPCellCommands() throws {
        let cell = try makeCell(title: "HmacBased".localize())
        XCTAssertEqual(try enabledCommands(of: cell), [reveal, nextHOTP])

        cell.revealPassword(nil)
        XCTAssertEqual(try enabledCommands(of: cell), [conceal, nextHOTP])
    }

    func testURLCellCommands() throws {
        let cell = try makeCell(title: "url")
        XCTAssertEqual(try enabledCommands(of: cell), [openLink])
    }

    func testOtherCellHasOnlyCopy() throws {
        let cell = try makeCell(title: "username")
        XCTAssertEqual(try enabledCommands(of: cell), [])
        XCTAssertTrue(cell.canPerformAction(#selector(UIResponderStandardEditActions.copy(_:)), withSender: nil))
    }

    func testPresentEditMenuAttachesInteraction() throws {
        let cell = try makeCell(title: "password")

        cell.presentEditMenu()

        XCTAssertTrue(cell.contentView.interactions.contains { $0 is UIEditMenuInteraction })
    }
}
