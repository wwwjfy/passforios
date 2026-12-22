//
//  KeyStore.swift
//  PassStorage
//
//  Created by Danny Moesch on 20.07.19.
//  Copyright © 2019 Bob Sun. All rights reserved.
//

import Foundation

public protocol KeyStore: Sendable {
    /// Stores `string`, or removes the item if it is `nil`.
    func add(string: String?, for key: String) throws
    func contains(key: String) -> Bool
    func get(for key: String) -> String?
    func removeContent(for key: String)
    func removeAllContent()
    func removeAllContent(withPrefix prefix: String)
}
