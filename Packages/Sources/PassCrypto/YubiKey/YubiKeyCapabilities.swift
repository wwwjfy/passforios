//
//  YubiKeyCapabilities.swift
//  PassCrypto
//

import YubiKit

public enum YubiKeyCapabilities {
    public static var supportsNFC: Bool {
        YubiKitDeviceCapabilities.supportsISO7816NFCTags
    }
}
