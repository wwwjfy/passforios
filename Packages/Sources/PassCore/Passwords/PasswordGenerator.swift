//
//  PasswordGenerator.swift
//  PassCore
//
//  Created by Danny Moesch on 27.02.20.
//  Copyright © 2020 Bob Sun. All rights reserved.
//

import Foundation

public struct PasswordGenerator: Codable, Sendable {
    private static let digits = "0123456789"
    private static let letters = "abcdefghijklmnopqrstuvwxyz"
    private static let capitalLetters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    private static let specialSymbols = "!\"#$%&'()*+,./:;<=>?@[\\]^_`{|}~"

    private static let words: [String] = ["eff_long_wordlist", "eff_short_wordlist"]
        .map { name -> String in
            guard let url = Bundle.module.url(forResource: name, withExtension: "txt"),
                  let data = try? String(contentsOf: url, encoding: .utf8) else {
                return ""
            }
            return data
        }
        .joined(separator: "\n")
        .splitByNewline()

    public var flavor: PasswordGeneratorFlavor
    public var length: Int
    public var varyCases: Bool
    public var useDigits: Bool
    public var useSpecialSymbols: Bool
    public var groups: Int

    public init(
        flavor: PasswordGeneratorFlavor = .random,
        length: Int = 15,
        varyCases: Bool = true,
        useDigits: Bool = true,
        useSpecialSymbols: Bool = true,
        groups: Int = 4
    ) {
        self.flavor = flavor
        self.length = length
        self.varyCases = varyCases
        self.useDigits = useDigits
        self.useSpecialSymbols = useSpecialSymbols
        self.groups = groups
    }

    public var limitedLength: Int {
        let lengthLimits = flavor.lengthLimits
        return max(lengthLimits.min, min(lengthLimits.max, length))
    }

    private var characters: String {
        var characters = Self.letters
        if varyCases {
            characters.append(Self.capitalLetters)
        }
        if useDigits {
            characters.append(Self.digits)
        }
        if useSpecialSymbols {
            characters.append(Self.specialSymbols)
        }
        return characters
    }

    private var delimiters: String {
        var delimiters = ""
        if useDigits {
            delimiters.append(Self.digits)
        }
        if useSpecialSymbols {
            delimiters.append(Self.specialSymbols)
        }
        return delimiters
    }

    public func generate() -> String {
        switch flavor {
        case .random:
            return generateRandom()
        case .xkcd:
            return generateXkcd()
        }
    }

    public func isAcceptable(groups: Int) -> Bool {
        guard flavor == .random, groups > 0, groups < length else {
            return false
        }
        return (length + 1).isMultiple(of: groups)
    }

    private func generateRandom() -> String {
        let currentCharacters = characters
        if groups > 1, isAcceptable(groups: groups) {
            return selectRandomly(count: limitedLength - groups + 1, from: currentCharacters)
                .slices(count: UInt(groups))
                .map { String($0) }
                .joined(separator: "-")
        }
        return String(selectRandomly(count: limitedLength, from: currentCharacters))
    }

    private func generateXkcd() -> String {
        let currentDelimiters = delimiters
        return getRandomDelimiter(from: currentDelimiters) + (0 ..< limitedLength)
            .map { _ in getRandomWord() + getRandomDelimiter(from: currentDelimiters) }
            .joined()
    }

    private func getRandomDelimiter(from delimiters: String) -> String {
        if delimiters.isEmpty {
            return ""
        }
        return String(delimiters.randomElement()!)
    }

    private func getRandomWord() -> String {
        let word = Self.words.randomElement()!
        if varyCases, Bool.random() {
            return word.uppercased()
        }
        return word
    }

    private func selectRandomly(count: Int, from string: String) -> [Character] {
        (0 ..< count).map { _ in string.randomElement()! }
    }
}

extension PasswordGeneratorFlavor: Codable {}
