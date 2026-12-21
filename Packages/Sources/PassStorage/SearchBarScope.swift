//
//  SearchBarScope.swift
//  PassStorage
//
//  Created by Danny Moesch on 05.03.19.
//  Copyright © 2019 Bob Sun. All rights reserved.
//

import PassCore

public enum SearchBarScope: Int, Sendable {
    case current
    case all

    public var localizedName: String {
        switch self {
        case .current:
            return "Current".localize()
        case .all:
            return "All".localize()
        }
    }
}

extension SearchBarScope: CaseIterable {}
