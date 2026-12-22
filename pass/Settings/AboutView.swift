//
//  AboutView.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassUI
import SwiftUI

struct AboutView: View {
    let open: (URL) -> Void
    let show: (SettingsCoordinator.Page) -> Void

    private var version: String {
        "PassForIos".localize() + " \(Bundle.main.releaseVersionNumber ?? "") (\(Bundle.main.buildVersionNumber ?? ""))"
    }

    var body: some View {
        List {
            SwiftUI.Section {
                DisclosureRow(title: "Website".localize()) { open(URL(string: "https://github.com/mssun/pass-ios.git")!) }
                DisclosureRow(title: "Help".localize()) { open(URL(string: "https://github.com/mssun/passforios/wiki")!) }
                DisclosureRow(title: "ContactDeveloper".localize()) {
                    open(URL(string: "mailto:developer@passforios.mssun.me?subject=Pass%20for%20iOS")!)
                }
            }
            SwiftUI.Section {
                DisclosureRow(title: "OpenSourceComponents".localize()) { show(.openSourceComponents) }
                DisclosureRow(title: "SpecialThanks".localize()) { show(.specialThanks) }
            } header: {
                Text("Acknowledgements".localize())
            } footer: {
                Text(version)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .padding(.top)
            }
        }
        .navigationTitle("AboutTitle".localize())
    }
}

struct OpenSourceComponentsView: View {
    private struct Component {
        let name: String
        let website: String
        let license: String
    }

    private static let components = [
        Component(name: "GopenPGP", website: "https://gopenpgp.org/", license: "https://github.com/ProtonMail/gopenpgp/blob/master/LICENSE"),
        Component(
            name: "KeychainAccess",
            website: "https://github.com/kishikawakatsumi/KeychainAccess",
            license: "https://github.com/kishikawakatsumi/KeychainAccess/blob/master/LICENSE"
        ),
        Component(name: "libgit2", website: "https://libgit2.org", license: "https://github.com/libgit2/libgit2/blob/main/COPYING"),
        Component(name: "libssh2", website: "https://libssh2.org", license: "https://github.com/libssh2/libssh2/blob/master/COPYING"),
        Component(name: "OpenSSL", website: "https://www.openssl.org", license: "https://github.com/openssl/openssl/blob/master/LICENSE.txt"),
        Component(
            name: "EFF's Wordlists",
            website: "https://www.eff.org/deeplinks/2016/07/new-wordlists-random-passphrases",
            license: "http://creativecommons.org/licenses/by/3.0"
        ),
    ]

    let open: (URL) -> Void

    var body: some View {
        List(Self.components, id: \.name) { component in
            HStack {
                Button(component.name) { open(URL(string: component.website)!) }
                    .foregroundStyle(Color.primary)
                Spacer()
                Button {
                    open(URL(string: component.license)!)
                } label: {
                    Image(systemName: "info.circle")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("License")
            }
        }
        .navigationTitle("OpenSourceComponents".localize())
    }
}

struct SpecialThanksView: View {
    private static let thanks = [
        ("Contributors".localize(), "https://github.com/mssun/passforios/graphs/contributors"),
        ("Password Store", "https://passwordstore.org"),
        ("Icon8", "https://icons8.com"),
        ("FlatIcon", "https://www.flaticon.com"),
    ]

    let open: (URL) -> Void

    var body: some View {
        List(Self.thanks, id: \.1) { title, link in
            DisclosureRow(title: title) { open(URL(string: link)!) }
        }
        .navigationTitle("SpecialThanks".localize())
    }
}
