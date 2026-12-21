//
//  PasswordChange.swift
//  PassCore
//
//  Created by Danny Moesch on 01.12.2018.
//  Copyright © 2018 Bob Sun. All rights reserved.
//

public enum PasswordChange: Int, Sendable {
    case path = 0x01
    case content = 0x02
    case none = 0x00
}
