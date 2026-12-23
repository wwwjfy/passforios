//
//  PasswordYubiKeyDecryptor.swift
//  PassCrypto
//
//  Created by Sun, Mingshen on 1/17/21.
//  Copyright © 2021 Bob Sun. All rights reserved.
//

import Foundation
import Gopenpgp
import PassCore
@preconcurrency import YubiKit

public final class PasswordYubiKeyDecryptor: Sendable {
    let yubiKeyConnection = YubiKeyConnection()

    public init() {}

    public func didDisconnect(completion: @escaping (_ connection: YKFConnectionProtocol?, _ error: Error?) -> Void) {
        yubiKeyConnection.didDisconnect(handler: completion)
    }

    private func handleError(error: Error, forConnection connection: YKFConnectionProtocol) -> Error {
        if (connection as? YKFNFCConnection) != nil {
            YubiKitManager.shared.stopNFCConnection(withErrorMessage: error.localizedDescription)
            return error // Dont pass on the error since we display it in the NFC modal
        }
        return error
    }

    public func yubiKeyDecrypt(encryptedData: Data, pin: String) async throws -> Data {
        let connection = try await yubiKeyConnection.startConnection()

        do {
            guard let smartCard = connection.smartCardInterface else {
                throw AppError.yubiKey(.connection(message: "Failed to get smart card interface."))
            }
            do {
                try await smartCard.selectOpenPGPApplication()
            } catch {
                throw AppError.yubiKey(.connection(message: "Failed to select OpenPGP application"))
            }
            do {
                try await smartCard.verify(password: pin)
            } catch {
                throw AppError.yubiKey(.connection(message: "Failed to verify PIN"))
            }
            guard let deciphered = try? await smartCard.decipher(ciphertext: encryptedData) else {
                throw AppError.yubiKey(.connection(message: "Failed to dicipher data"))
            }
            let decryptedData = try decryptData(deciphered: deciphered, ciphertext: encryptedData)
            if (connection as? YKFNFCConnection) != nil {
                YubiKitManager.shared.stopNFCConnection()
            }
            return decryptedData
        } catch {
            throw handleError(error: error, forConnection: connection)
        }
    }
}

func decryptData(deciphered: Data, ciphertext: Data) throws -> Data {
    let symmetricKeyIDNameDict: [UInt8: String] = [
        2: "3des",
        3: "cast5",
        7: "aes128",
        8: "aes192",
        9: "aes256",
    ]

    guard let algoByte = deciphered.first, let algo = symmetricKeyIDNameDict[algoByte] else {
        throw AppError.yubiKey(.decipher(message: "Failed to new session key."))
    }

    let bytes = [UInt8](deciphered)
    guard bytes.count >= 3 else {
        throw AppError.yubiKey(.decipher(message: "The deciphered session key is too short."))
    }
    let key = bytes[1 ..< bytes.count - 2]
    let checksum = UInt16(bytes[bytes.count - 2]) << 8 | UInt16(bytes[bytes.count - 1])
    guard key.reduce(UInt16(0), { $0 &+ UInt16($1) }) == checksum else {
        throw AppError.yubiKey(.decipher(message: "The deciphered session key has a wrong checksum."))
    }

    guard let session_key = Gopenpgp.CryptoNewSessionKeyFromToken(Data(key), algo) else {
        throw AppError.yubiKey(.decipher(message: "Failed to new session key."))
    }

    do {
        let dataPacket = try createPGPMessage(from: ciphertext)?.splitMessage().dataPacket
        guard let plaintext = try session_key.decrypt(dataPacket).data else {
            throw AppError.yubiKey(.decipher(message: "Failed to decrypt with session key: no data"))
        }
        return plaintext
    } catch let error as AppError {
        throw error
    } catch {
        throw AppError.yubiKey(.decipher(message: "Failed to decrypt with session key: \(error)"))
    }
}
