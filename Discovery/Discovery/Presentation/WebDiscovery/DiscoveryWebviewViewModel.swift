//
//  DiscoveryWebviewViewModel.swift
//  Discovery
//
//  Created by SaeedBashir on 12/16/23.
//

import Foundation
import Core
import SwiftUI
import WebKit

public class DiscoveryWebviewViewModel: ObservableObject {
    @Published var courseDetails: CourseDetails?
    @Published private(set) var showProgress = false
    @Published var showError: Bool = false
    @Published var webViewError: Bool = false

    private weak var xpertChatbotWebView: WKWebView?

    var errorMessage: String? {
        didSet {
            withAnimation {
                showError = errorMessage != nil
            }
        }
    }
    
    let router: DiscoveryRouter
    let config: ConfigProtocol
    let connectivity: ConnectivityProtocol
    private let interactor: DiscoveryInteractorProtocol
    private let analytics: DiscoveryAnalytics
    var request: URLRequest?
    private let storage: CoreStorage
    var sourceScreen: LogistrationSourceScreen
    
    var userloggedIn: Bool {
        return storage.user?.username?.isEmpty == false
    }
    private(set) var datadogManager: WebViewTrackingProtocol
    public init(
        router: DiscoveryRouter,
        config: ConfigProtocol,
        interactor: DiscoveryInteractorProtocol,
        connectivity: ConnectivityProtocol,
        analytics: DiscoveryAnalytics,
        storage: CoreStorage,
        sourceScreen: LogistrationSourceScreen = .default,
        datadogManager: WebViewTrackingProtocol
    ) {
        self.router = router
        self.config = config
        self.interactor = interactor
        self.connectivity = connectivity
        self.analytics = analytics
        self.storage = storage
        self.sourceScreen = sourceScreen
        self.datadogManager = datadogManager
    }

    func xpertChatbotInjection() -> WebviewInjection {
        .xpertChatbot(onReady: { [weak self] webView in
            self?.xpertChatbotWebView = webView
        })
    }

    public func openXpertChatbot() {
        xpertChatbotWebView?.evaluateJavaScript("window.__triggerXpertChatbotAction()")
    }

    @MainActor
    func getCourseDetail(courseID: String) async throws -> CourseDetails? {
        return try await interactor.getCourseDetails(courseID: courseID)
    }
    
    @MainActor
    func enrollTo(courseID: String) async {
        do {
            guard userloggedIn else {
                router.showRegisterScreen(sourceScreen: .discovery)
                return
            }
            
            showProgress = true
            if courseDetails == nil {
                courseDetails = try await getCourseDetail(courseID: courseID)
            }
            
            if courseDetails?.isEnrolled ?? false || courseState == .alreadyEnrolled {
                showProgress = false
                showCourseDetails()
                return
            }
            
            analytics.courseEnrollClicked(courseId: courseID, courseName: courseDetails?.courseTitle ?? "")
            _ = try await interactor.enrollToCourse(courseID: courseID)
            analytics.courseEnrollSuccess(courseId: courseID, courseName: courseDetails?.courseTitle ?? "")
            courseDetails?.isEnrolled = true
            showProgress = false
            NotificationCenter.default.post(name: .onCourseEnrolled, object: courseID)
            showCourseDetails(showTrackSelection: true)
        } catch let error {
            showProgress = false
            if error.isInternetError || error is NoCachedDataError {
                errorMessage = CoreLocalization.Error.slowOrNoInternetConnection
            } else {
                errorMessage = CoreLocalization.Error.unknownError
            }
        }
    }
    
    private var courseState: CourseState? {
        guard courseDetails?.isEnrolled == false else { return nil }
        
        if let enrollmentStart = courseDetails?.enrollmentStart, let enrollmentEnd = courseDetails?.enrollmentEnd {
            let enrollmentsRange = DateInterval(start: enrollmentStart, end: enrollmentEnd)
            if enrollmentsRange.contains(Date()) {
                return .enrollOpen
            } else {
                return .enrollClose
            }
        } else {
            return .enrollOpen
        }
    }
}

extension DiscoveryWebviewViewModel: WebViewNavigationDelegate {
    @MainActor
    public func webView(
        _ webView: WKWebView,
        shouldLoad request: URLRequest,
        navigationAction: WKNavigationAction
    ) async -> Bool {
        guard var URL = request.url else { return false }
//        #if DEBUG
//        URL = CourseInfoSimulation.apply(to: URL, uriScheme: config.URIScheme) // SIMULATION HOOK
//        #endif

        if let urlAction = urlAction(from: URL),
           await handleNavigation(url: URL, urlAction: urlAction) {
            return true
        }
        
        let capturedLink = navigationAction.navigationType == .linkActivated
        let outsideLink = (request.mainDocumentURL?.host != self.request?.url?.host)
        var externalLink = false
        
        if let queryParameters = request.url?.queryParameters,
            let externalLinkValue = queryParameters["external_link"] as? String,
           externalLinkValue.caseInsensitiveCompare("true") == .orderedSame {
            externalLink = true
        }
        
        if let url = request.url, outsideLink || capturedLink || externalLink, UIApplication.shared.canOpenURL(url) {
            openExternally(url: url)
            return true
        }
        
        if let url = request.url {
            datadogManager.enableWebViewTracking(webView, Set([url]))
        }
        return false
    }
    
    private func urlAction(from url: URL) -> WebviewActions? {
        guard isValidAppURLScheme(url),
                let url = WebviewActions(rawValue: url.appURLHost) else { return nil }
        return url
    }
    
    @MainActor
    private func handleNavigation(url: URL, urlAction: WebviewActions) async -> Bool {
        switch urlAction {
        case .courseEnrollment:
            if let urlData = parse(url: url), let courseID = urlData.courseId {
                await enrollTo(courseID: courseID)
            }
        case .courseDetail:
            // Native route when the URL carries a course run key; otherwise the external browser.
            if let courseID = detailCourseID(from: url) {
                analytics.discoveryScreenEvent(event: .viewCourseClicked, biValue: .viewCourseClicked)
                await openNativeCourse(courseID: courseID)
                return true
            }
            guard let pathID = detailPathID(from: url) else {
                // Neither a usable `course_id` nor a `path_id`: don't hand the app's own scheme to iOS.
                errorMessage = CoreLocalization.Error.unknownError
                return true
            }
            analytics.discoveryScreenEvent(event: .viewCourseClicked, biValue: .viewCourseClicked)
            openInBrowser(pathID: pathID, template: config.discovery.webview.courseDetailTemplate)
        case .enrolledCourseDetail:
            return showCourseDetails()
            
        case .programDetail:
            guard let pathID = programDetailPathId(from: url) else { return false }
            analytics.discoveryScreenEvent(event: .discoveryProgramInfo, biValue: .discoveryProgramInfo)
            openInBrowser(pathID: pathID, template: config.discovery.webview.programDetailTemplate)
            
        default:
            break
        }
        
        return true
    }
    
    private func detailPathID(from url: URL) -> String? {
        guard isValidAppURLScheme(url),
              let path = url.queryParameters?[URLParameterKeys.pathId] as? String,
              url.appURLHost == WebviewActions.courseDetail.rawValue else { return nil }
        
        return path
    }
    
    private func detailCourseID(from url: URL) -> String? {
        guard isValidAppURLScheme(url),
              url.appURLHost == WebviewActions.courseDetail.rawValue else { return nil }
        return url.courseRunKey
    }

    /// Opens the native `CourseDetailsView`, which picks its CTA from the learner's state.
    @MainActor
    private func openNativeCourse(courseID: String) async {
        showProgress = true
        defer { showProgress = false }
        do {
            let details = try await interactor.getCourseDetails(courseID: courseID)
            router.showCourseDetais(courseID: details.courseID, title: details.courseTitle)
        } catch {
            if error.isInternetError || error is NoCachedDataError {
                errorMessage = CoreLocalization.Error.slowOrNoInternetConnection
            } else {
                errorMessage = CoreLocalization.Error.unknownError
            }
        }
    }

    @MainActor
    private func openInBrowser(pathID: String, template: String?) {
        guard let template,
              let url = URL(string: template.replacingOccurrences(
                of: URIString.pathPlaceHolder.rawValue,
                with: pathID
              ))
        else {
            errorMessage = CoreLocalization.Error.unknownError
            return
        }
        openExternally(url: url)
    }

    /// Opens the URL in the device's default browser.
    @MainActor
    private func openExternally(url: URL) {
        analytics.externalLinkOpen(url: url.absoluteString, screen: sourceScreen.value ?? "")
        UIApplication.shared.open(url, options: [:])
    }

    private func parse(url: URL) -> (courseId: String?, emailOptIn: Bool)? {
        guard isValidAppURLScheme(url) else { return nil }
        
        let courseId = url.queryParameters?[URLParameterKeys.courseId] as? String
        let emailOptIn = (url.queryParameters?[URLParameterKeys.emailOptIn] as? String).flatMap {Bool($0)}
        
        return (courseId, emailOptIn ?? false)
    }
    
    private func programDetailPathId(from url: URL) -> String? {
        guard isValidAppURLScheme(url),
              let path = url.queryParameters?[URLParameterKeys.pathId] as? String,
              url.appURLHost == WebviewActions.programDetail.rawValue else { return nil }
        
        return path
    }
    
    @discardableResult private func showCourseDetails(showTrackSelection: Bool = false) -> Bool {
        guard let courseDetails = courseDetails else { return false }
        
        router.showCourseScreens(
            courseID: courseDetails.courseID,
            hasAccess: nil,
            courseStart: courseDetails.courseStart,
            courseEnd: courseDetails.courseEnd,
            enrollmentStart: courseDetails.enrollmentStart,
            enrollmentEnd: courseDetails.enrollmentEnd,
            title: courseDetails.courseTitle,
            org: courseDetails.org,
            courseRawImage: courseDetails.courseRawImage,
            coursewareAccess: nil,
            showDates: false,
            lastVisitedBlockID: nil,
            showTrackSelection: showTrackSelection
        )
        
        return true
    }
    
    private func isValidAppURLScheme(_ url: URL) -> Bool {
        return url.scheme ?? "" == config.URIScheme
    }
    
    public func showWebViewError() {
        self.webViewError = true
    }
}

#if DEBUG
// MARK: - Course info simulation (DEBUG builds only)
// Simulates the web sending `course_id` in `edxapp://course_info` before the web change ships.
// Every course card tap gets `courseID` below, whatever card was tapped.
// Hook:   the line marked `SIMULATION HOOK` in `webView(_:shouldLoad:navigationAction:)`.
// Unhook: set `isEnabled = false`, or delete the hook line and this block.
@MainActor
enum CourseInfoSimulation {
    static var isEnabled = true

    // One ID for every tap. Alternatives:
    //   "course-v1:DartmouthX+DT-DA.4X+1T2025"
    //   "course-v1:edx+iap_fbe+2023_T1"
    static var courseID = "course-v1:edx+iap_fbe+2023_T1"

    static func apply(to url: URL, uriScheme: String) -> URL {
        guard isEnabled,
              !courseID.isEmpty,
              url.scheme == uriScheme,
              url.appURLHost == WebviewActions.courseDetail.rawValue,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.queryItems?.contains(where: { $0.name == URLParameterKeys.courseId.rawValue }) != true
        else { return url }

        // Added as-is, not percent-encoded: ":" and "+" stay literal in the query.
        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: URLParameterKeys.courseId.rawValue, value: courseID))
        components.queryItems = items

        let simulated = components.url ?? url
        print("[CourseInfoSimulation] \(url.absoluteString) -> \(simulated.absoluteString)")
        return simulated
    }
}
#endif
