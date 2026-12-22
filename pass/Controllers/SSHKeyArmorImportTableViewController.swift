//
//  SSHKeyArmorImportTableViewController.swift
//  pass
//
//  Created by Mingshen Sun on 2/4/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import PassStorage
import PassUI
import UIKit

class SSHKeyArmorImportTableViewController: AutoCellHeightUITableViewController, UITextViewDelegate, QRScannerControllerDelegate, EnvironmentReceiving, SettingsCoordinated, SaveReporting {
    var environment: AppEnvironment!
    weak var coordinator: SettingsCoordinator?
    var onSave: (() -> Void)?

    @IBOutlet var armorPrivateKeyTextView: UITextView!
    @IBOutlet var scanPrivateKeyCell: UITableViewCell!

    private var armorPrivateKey: String?

    private var scanner = QRKeyScanner(keyType: .sshPrivate)

    override func viewDidLoad() {
        super.viewDidLoad()
        armorPrivateKeyTextView.delegate = self

        scanPrivateKeyCell?.textLabel?.text = "ScanPrivateKeyQrCodes".localize()
        scanPrivateKeyCell?.selectionStyle = .default
        scanPrivateKeyCell?.accessoryType = .disclosureIndicator
    }

    @IBAction
    private func doneButtonTapped(_: Any) {
        armorPrivateKey = armorPrivateKeyTextView.text
        onSave?()
    }

    func textView(_: UITextView, shouldChangeTextIn _: NSRange, replacementText text: String) -> Bool {
        if text == UIPasteboard.general.string {
            // user pastes something, do the copy here again and clear the pasteboard in 45s
            environment.pasteboard.copy(textToCopy: text)
        }
        return true
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let selectedCell = tableView.cellForRow(at: indexPath)
        if selectedCell == scanPrivateKeyCell {
            scanner = QRKeyScanner(keyType: .sshPrivate)
            coordinator?.scanKeyQRCode(for: self)
        }
        tableView.deselectRow(at: indexPath, animated: true)
    }

    // MARK: - QRScannerControllerDelegate Methods

    func checkScannedOutput(line: String) -> (accepted: Bool, message: String) {
        scanner.add(segment: line).unrolled
    }

    // MARK: - QRScannerControllerDelegate Methods

    func handleScannedOutput(line _: String) {
        armorPrivateKeyTextView.text = scanner.scannedKey
    }
}

extension SSHKeyArmorImportTableViewController: SSHKeyImporter {
    static let keySource = KeySource.armor
    static let label = "AsciiArmorEncryptedKey".localize()

    func isReadyToUse() -> Bool {
        guard !armorPrivateKeyTextView.text.isEmpty else {
            Utils.alert(title: "CannotSave".localize(), message: "SetPrivateKey.".localize(), controller: self)
            return false
        }
        return true
    }

    func importKeys() throws {
        try environment.keyFileManager(for: SSHKey.PRIVATE).importKey(from: armorPrivateKey ?? "")
    }
}
