//
//  YKFSmartCardInterfaceExtension.swift
//  PassCrypto
//
//  Created by Mingshen Sun on 12/15/24.
//  Copyright © 2024 Bob Sun. All rights reserved.
//

import CryptoTokenKit
import Foundation
import Gopenpgp
import PassCore
import YubiKit

enum Algorithm {
    case rsa
    case others
}

struct ApplicationRelatedData: Equatable {
    static let unreadableError = AppError.yubiKey(.decipher(message: "Failed to read the card's application related data."))

    let isCommandChaining: Bool
    let decryptionAlgorithm: Algorithm

    init(parsing data: Data) throws {
        guard let outer = TKBERTLVRecord.sequenceOfRecords(from: data)?.first,
              let records = TKBERTLVRecord.sequenceOfRecords(from: outer.value) else {
            throw Self.unreadableError
        }
        var isCommandChaining = false
        var algorithm = Algorithm.others
        for record in records {
            if record.tag == 0x5F52 { // 0x5f52: Historical Bytes
                // Category indicator byte, compact-TLV data objects, 3-byte status indicator.
                let historical = [UInt8](record.value)
                guard historical.count >= 4 else {
                    continue
                }
                guard let dos = TKCompactTLVRecord.sequenceOfRecords(from: Data(historical[1 ..< historical.count - 3])) else {
                    throw Self.unreadableError
                }
                for record2 in dos where record2.tag == 7 && record2.value.count == 3 {
                    isCommandChaining = ([UInt8](record2.value)[2] & 0x80) != 0
                }
            } else if record.tag == 0x73 { // 0x73: Discretionary data objects
                guard let discretionary = TKBERTLVRecord.sequenceOfRecords(from: record.value) else {
                    throw Self.unreadableError
                }
                // 0xC2: Algorithm attributes decryption, 0x01: RSA
                for record2 in discretionary where record2.tag == 0xC2 && record2.value.first == 0x01 {
                    algorithm = .rsa
                }
            }
        }
        self.isCommandChaining = isCommandChaining
        self.decryptionAlgorithm = algorithm
    }
}

extension YKFSmartCardInterface {
    func selectOpenPGPApplication() async throws {
        try await selectApplication(YubiKeyAPDU.selectOpenPGPApplication())
    }

    func verify(password: String) async throws {
        try await executeCommand(YubiKeyAPDU.verify(password: password))
    }

    func getApplicationRelatedData() async throws -> ApplicationRelatedData {
        try await ApplicationRelatedData(parsing: executeCommand(YubiKeyAPDU.getApplicationRelatedData()))
    }

    func decipher(ciphertext: Data) async throws -> Data {
        let applicationRelatedData = try await getApplicationRelatedData()
        guard applicationRelatedData.decryptionAlgorithm == .rsa else {
            throw AppError.yubiKey(.decipher(message: "Encryption key algorithm is not supported. Supported algorithm: RSA."))
        }

        guard let message = createPGPMessage(from: ciphertext)?.getBinary(),
              let mpi1 = PublicKeyEncryptedSessionKey.encryptedMPI1(fromBinaryMessage: message) else {
            throw AppError.yubiKey(.decipher(message: "Failed to get encrypted MPI."))
        }

        let apdus = applicationRelatedData.isCommandChaining ? YubiKeyAPDU.decipherChained(data: mpi1) : YubiKeyAPDU.decipherExtended(data: mpi1)

        for (idx, apdu) in apdus.enumerated() {
            let data = try await executeCommand(apdu)
            // the last response must have the data
            if idx == apdus.endIndex - 1 {
                return data
            }
        }

        throw AppError.yubiKey(.verify(message: "Failed to execute decipher."))
    }
}
