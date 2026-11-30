//
//  URISchemeService.swift
//  OpenEdX
//

import Foundation
import UIKit
import Core
import Discovery

// Handles custom URI scheme links opened from outside the app,
// e.g. edxapp://course_info?path_id=X or edx://program_info?path_id=X.
// The host follows the same convention as the in-webview intercepts (`WebviewActions`).
class URISchemeService: DeepLinkService {
    private weak var manager: DeepLinkManager?
    private var schemes: Set<String> = []

    func configureWith(
        manager: DeepLinkManager,
        config: ConfigProtocol,
        launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) {
        self.manager = manager
        schemes = Set(
            [config.URIScheme, config.webURIScheme]
                .filter { !$0.isEmpty }
                .map { $0.lowercased() }
        )
    }

    func handledURLWith(
        app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any]
    ) -> Bool {
        guard let params = params(from: url) else { return false }
        manager?.processDeepLink(with: params)
        return true
    }

    // Translates a URI scheme URL into a deep link payload. Returns nil if the URL isn't supported.
    func params(from url: URL) -> [AnyHashable: Any]? {
        guard let scheme = url.scheme?.lowercased(),
              schemes.contains(scheme),
              let host = url.host,
              let action = WebviewActions(rawValue: host),
              let type = deepLinkType(for: action) else {
            return nil
        }

        var params: [AnyHashable: Any] = [PayloadKey.screenName.rawValue: type.rawValue]
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        for item in items {
            if let value = item.value, !value.isEmpty {
                params[item.name] = value
            }
        }
        return params
    }

    // `enroll` and `course` are intentionally not mapped.
    private func deepLinkType(for action: WebviewActions) -> DeepLinkType? {
        switch action {
        case .courseDetail:
            return .discoveryCourseDetail
        case .programDetail:
            return .discoveryProgramDetail
        case .enrolledCourseDetail:
            return .courseDashboard
        case .enrolledProgramDetail:
            return .programDetail
        case .courseEnrollment, .courseProgram:
            return nil
        }
    }
}
