//
//  MainScreenView.swift
//  OpenEdX
//
//  Created by Vladimir Chekyrta on 15.09.2022.
//

import SwiftUI
import Discovery
import Core
import Swinject
import Dashboard
import Profile
import WhatsNew
import SwiftUIIntrospect
import Theme

struct MainScreenView: View {
    
    @State private var disableAllTabs: Bool = false
    @State private var updateAvailable: Bool = false
    
    @ObservedObject private(set) var viewModel: MainScreenViewModel
    
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var idiom: UIUserInterfaceIdiom { UIDevice.current.userInterfaceIdiom }
    
    private var supportsElevatedTabBar: Bool {
        if #available(iOS 18.0, *) {
            return idiom == .pad && sizeClass == .regular
        }
        
        return false
    }
    
    init(viewModel: MainScreenViewModel) {
        self.viewModel = viewModel
        UITabBar.appearance().isTranslucent = false
        UITabBar.appearance().barTintColor = Theme.UIColors.tabbarActiveColor
        UITabBar.appearance().backgroundColor = Theme.UIColors.tabbarBGColor
        UITabBar.appearance().unselectedItemTintColor = Theme.UIColors.tabbarInactiveColor
        
        UITabBarItem.appearance().setTitleTextAttributes(
            [NSAttributedString.Key.font: Theme.UIFonts.labelSmall()],
            for: .normal
        )
    }
    
    var body: some View {
        TabView(selection: $viewModel.selection) {
            switch viewModel.config.dashboard.type {
            case .list:
                ZStack {
                    ListDashboardView(
                        viewModel: Container.shared.resolve(ListDashboardViewModel.self)!,
                        router: Container.shared.resolve(DashboardRouter.self)!
                    )
                    
                    if updateAvailable {
                        UpdateNotificationView(config: viewModel.config)
                    }
                    registerBanner
                }
                .tabItem {
                    CoreAssets.dashboard.swiftUIImage.renderingMode(.template)
                    Text(CoreLocalization.Mainscreen.dashboard)
                }
                .tag(MainTab.dashboard)
                .accessibilityIdentifier("dashboard_tabitem")
                .animation(.easeInOut, value: viewModel.showRegisterBanner)
                if viewModel.config.program.enabled {
                    ZStack {
                        if viewModel.config.program.type == .webview {
                            ProgramWebviewView(
                                viewModel: Container.shared.resolve(ProgramWebviewViewModel.self)!,
                                router: Container.shared.resolve(DiscoveryRouter.self)!
                            )
                        } else if viewModel.config.program.type == .native {
                            Text(CoreLocalization.Mainscreen.inDeveloping)
                        }
                        
                        if updateAvailable {
                            UpdateNotificationView(config: viewModel.config)
                        }
                    }
                    .tabItem {
                        CoreAssets.programs.swiftUIImage.renderingMode(.template)
                        Text(CoreLocalization.Mainscreen.programs)
                    }
                    .tag(MainTab.programs)
                }
            case .gallery:
                ZStack {
                    mainTab(
                        PrimaryCourseDashboardView(
                            viewModel: Container.shared.resolve(PrimaryCourseDashboardViewModel.self)!,
                            router: Container.shared.resolve(DashboardRouter.self)!,
                            supportsElevatedTabBar: supportsElevatedTabBar,
                            selectedMenu: $viewModel.dashboardMenu,
                            topBarButtons: { notificationBell },
                            programView: ProgramWebviewView(
                                viewModel: Container.shared.resolve(ProgramWebviewViewModel.self)!,
                                router: Container.shared.resolve(DiscoveryRouter.self)!
                            ),
                            onRefresh: {
                                Task {
                                    await viewModel.refreshNotificationBellIndicator()
                                }
                            },
                            openDiscoveryPage: { viewModel.selection = .discovery }
                        )
                        .onAppear {
                            Task {
                                await viewModel.refreshNotificationBellIndicator()
                            }
                        }
                    )
                    if updateAvailable {
                        UpdateNotificationView(config: viewModel.config)
                    }
                    registerBanner
                }
                .tabItem {
                    if viewModel.selection == .dashboard {
                        CoreAssets.learnActive.swiftUIImage.renderingMode(.template)
                    } else {
                        CoreAssets.learnInactive.swiftUIImage.renderingMode(.template)
                    }
                    Text(CoreLocalization.Mainscreen.learn)
                }
                .tag(MainTab.dashboard)
                .accessibilityIdentifier("dashboard_tabitem")
                .animation(.easeInOut, value: viewModel.showRegisterBanner)
            }
            
            if viewModel.config.discovery.enabled {
                ZStack {
                    if viewModel.config.discovery.type == .native {
                        DiscoveryView(
                            viewModel: Container.shared.resolve(DiscoveryViewModel.self)!,
                            router: Container.shared.resolve(DiscoveryRouter.self)!,
                            sourceScreen: viewModel.sourceScreen
                        )
                    } else if viewModel.config.discovery.type == .webview {
                        mainTab(
                            DiscoveryWebview(
                                viewModel: viewModel.discoveryWebviewViewModel,
                                router: Container.shared.resolve(DiscoveryRouter.self)!,
                                supportsElevatedTabBar: supportsElevatedTabBar,
                                subscriptionBannerViewModel: Container.shared.resolve(
                                    SubscriptionAlertBannerViewModel.self,
                                    argument: SubscriptionBannerScreen.discovery
                                )!
                            )
                        )
                    }
                    
                    if updateAvailable {
                        UpdateNotificationView(config: viewModel.config)
                    }
                }
                .tabItem {
                    CoreAssets.discover.swiftUIImage.renderingMode(.template)
                    Text(CoreLocalization.Mainscreen.discovery)
                }
                .tag(MainTab.discovery)
                .accessibilityIdentifier("discovery_tabitem")
            }
            
            VStack {
                mainTab(
                    ProfileView(
                        viewModel: Container.shared.resolve(ProfileViewModel.self)!,
                        supportsElevatedTabBar: supportsElevatedTabBar,
                        subscriptionBannerViewModel: Container.shared.resolve(
                            SubscriptionAlertBannerViewModel.self,
                            argument: SubscriptionBannerScreen.profile
                        )!
                    )
                )
            }
            .tabItem {
                if viewModel.selection == .profile {
                    CoreAssets.profileActive.swiftUIImage.renderingMode(.template)
                } else {
                    CoreAssets.profileInactive.swiftUIImage.renderingMode(.template)
                }
                Text(CoreLocalization.Mainscreen.profile)
            }
            .tag(MainTab.profile)
            .accessibilityIdentifier("profile_tabitem")
        }
        .hideNavigationBar(
            supportsElevatedTabBar ? true :
                viewModel.selection == .dashboard
        )
        .navigationBarBackButtonHidden(viewModel.selection == .dashboard)
        .navigationTitle(titleBar())
        .toolbar { toolbarContent }
        .onReceive(NotificationCenter.default.publisher(for: .onAppUpgradeAccountSettingsTapped)) { _ in
            viewModel.selection = .profile
            disableAllTabs = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .onNewVersionAvaliable)) { _ in
            updateAvailable = true
        }
        .onChange(of: viewModel.selection) { _ in
            if disableAllTabs {
                viewModel.selection = .profile
            }
        }
        .onChange(of: viewModel.selection, perform: { selection in
            switch selection {
            case .discovery:
                viewModel.trackMainDiscoveryTabClicked()
            case .dashboard:
                viewModel.trackMainDashboardLearnTabClicked()
            case .programs:
                viewModel.trackMainProgramsTabClicked()
            case .profile:
                viewModel.trackMainProfileTabClicked()
            }
        })
        .onFirstAppear {
            Task {
                await viewModel.prefetchDataForOffline()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                viewModel.checkIfNeedToShowRegisterBanner()
            }
            viewModel.trackMainDashboardLearnTabClicked()
            viewModel.trackMainDashboardMyCoursesClicked()
        }
        .accentColor(Theme.Colors.accentXColor)
    }
    
    @ViewBuilder
    private func mainTab<Content: View>(
        _ content: Content
    ) -> some View {
        if #available(iOS 16.0, *), supportsElevatedTabBar {
            NavigationStack {
                content
                    .toolbar { toolbarContent }
            }
        } else {
            content
        }
    }

    @ViewBuilder
    private var notificationBell: some View {
        if viewModel.config.pushNotificationsEnabled {
            NotificationBellButton(
                indicator: $viewModel.notificationBellIndicator,
                action: {
                    viewModel.trackNotificationBellClicked()
                    viewModel.hideNotificationBellIndicator()

                    let router = Container.shared.resolve(Router.self)!
                    router.showNotificationsScreen()
                }
            )
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing, content: {
            switch viewModel.selection {
            case .dashboard:
                notificationBell
            case .discovery:
                if viewModel.config.discovery.type == .webview {
                    Button(action: {
                        viewModel.discoveryWebviewViewModel.openXpertChatbot()
                    }, label: {
                        CoreAssets.xpertLogo.swiftUIImage
                            .renderingMode(.original)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 24)
                    })
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("xpert_chatbot_button")
                    .foregroundColor(Theme.Colors.accentColor)
                    .hidden()
                }
            case .profile:
                Button(action: {
                    let router = Container.shared.resolve(ProfileRouter.self)!
                    router.showSettings()
                }, label: {
                    CoreAssets.settings.swiftUIImage.renderingMode(.template)
                        .foregroundColor(Theme.Colors.accentColor)
                })
                .accessibilityIdentifier("edit_profile_button")
            default:
                EmptyView()
            }
        })
    }
    
    @ViewBuilder
    private var registerBanner: some View {
        if viewModel.showRegisterBanner {
            VStack {
                SnackBarView(
                    message: viewModel.registerBannerText,
                    textColor: Theme.Colors.primaryButtonTextColor,
                    bgColor: Theme.Colors.accentColor
                )
                Spacer()
            }.transition(.move(edge: .top))
                .onAppear {
                    doAfter(Theme.Timeout.snackbarMessageLongTimeout) {
                        viewModel.registerBannerWasShowed()
                    }
                }
        }
    }
    
    private func titleBar() -> String {
        switch viewModel.selection {
        case .discovery:
            return DiscoveryLocalization.title
        case .dashboard:
            return viewModel.config.dashboard.type == .list
            ? DashboardLocalization.title
            : DashboardLocalization.Learn.title
        case .programs:
            return CoreLocalization.Mainscreen.programs
        case .profile:
            return ProfileLocalization.title
        }
    }
}
