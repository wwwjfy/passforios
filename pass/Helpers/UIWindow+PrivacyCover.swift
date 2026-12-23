//
//  UIWindow+PrivacyCover.swift
//  pass
//
//  Created by Mingshen Sun on 18/1/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import UIKit

private enum ViewTag: Int {
    case blur = 100, appicon
}

extension UIWindow {
    func showPrivacyCover() {
        // Display a blur effect view
        let blurEffect = UIBlurEffect(style: UIBlurEffect.Style.light)
        let blurEffectView = UIVisualEffectView(effect: blurEffect)
        blurEffectView.frame = bounds
        blurEffectView.tag = ViewTag.blur.rawValue
        blurEffectView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(blurEffectView)

        // Display the Pass icon in the middle of the screen
        let iconsDictionary = Bundle.main.infoDictionary?["CFBundleIcons"] as? NSDictionary
        let primaryIconsDictionary = iconsDictionary?["CFBundlePrimaryIcon"] as? NSDictionary
        let iconFiles = primaryIconsDictionary!["CFBundleIconFiles"] as! NSArray
        let appIcon = UIImage(named: iconFiles.lastObject as! String)
        let appIconView = UIImageView(image: appIcon)
        appIconView.layer.cornerRadius = (appIcon?.size.height)! / 5
        appIconView.layer.masksToBounds = true
        appIconView.center = CGPoint(x: bounds.midX, y: bounds.midY)
        appIconView.autoresizingMask = [.flexibleTopMargin, .flexibleBottomMargin, .flexibleLeftMargin, .flexibleRightMargin]
        appIconView.tag = ViewTag.appicon.rawValue
        addSubview(appIconView)
    }

    func hidePrivacyCover() {
        viewWithTag(ViewTag.appicon.rawValue)?.removeFromSuperview()
        viewWithTag(ViewTag.blur.rawValue)?.removeFromSuperview()
    }
}
