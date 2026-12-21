//
//  AppShellView.swift
//  MyShikiPlayer
//
//  Sticky top bar + content of the selected tab. NavigationSplitView is
//  removed — its sidebar would conflict with the filters column in Catalog.
//
//  Global browser-style history (NavigationHistoryStore) records tab
//  switches and detail openings; TopBar shows back/forward controls with
//  hover-tooltips and live titles pulled from history.
//

import AppKit
import Carbon.HIToolbox
import SwiftUI

struct AppShellView: View {
    @ObservedObject var auth: ShikimoriAuthController
    @ObservedObject var updates: UpdateCheckService
    var initialDetailId: Int? = nil
    var onInitialDetailHandled: () -> Void = {}
    @StateObject private var navigation = NavigationState()
    @StateObject private var history = NavigationHistoryStore()
    @StateObject private var socialNav = SocialNavigationState()
    @State private var didHandleInitialDetail = false
    @State private var pendingSearchFocus = false
    @State private var searchOpenedDetailId: Int?
    @State private var watchRequest: HomeWatchRequest?
    @State private var requestedLibraryTab: AnimeListViewModel.StatusTab?
    @State private var navigationEventsMonitor: Any?
    @AppStorage("app.theme") private var themeId: String = AppTheme.autoOtakuId
    @Environment(\.colorScheme) private var systemScheme

    private var theme: AppTheme {
        AppTheme.resolve(id: themeId, systemScheme: systemScheme)
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                AppTopBar(
                    navigation: navigation,
                    auth: auth,
                    history: history,
                    updates: updates,
                    isDetailVisible: searchOpenedDetailId != nil,
                    onGoBack: { applyHistoryStep(history.goBack()) },
                    onGoForward: { applyHistoryStep(history.goForward()) },
                    onSelectBranch: { branch in selectBranchFromTopBar(branch) }
                )
                // Per the reference (screens-detail.jsx) — TopBar stays visible
                // and the detail screen goes BELOW the header.
                //
                // The branch stays in the view tree behind the detail page
                // instead of being swapped out by an if/else: SwiftUI would
                // tear down its scroll offset, loaded pages and view models,
                // so coming back from a title dropped the user at the top of
                // a freshly reloaded list.
                ZStack {
                    branchView
                        .opacity(searchOpenedDetailId == nil ? 1 : 0)
                        .allowsHitTesting(searchOpenedDetailId == nil)
                        .accessibilityHidden(searchOpenedDetailId != nil)

                    if let id = searchOpenedDetailId, let config = auth.configuration {
                        AnimeDetailsView(
                            auth: auth,
                            configuration: config,
                            shikimoriId: id,
                            onClose: closeDetails,
                            onOpenAnime: { nested in
                                openDetails(nested.id)
                            },
                            onOpenAnimeId: { id in
                                openDetails(id)
                            },
                            onTitleResolved: { resolvedId, title in
                                history.updateDetailTitle(shikimoriId: resolvedId, title: title)
                            },
                            onOpenTopic: openSocialTopic(id:title:),
                            watchRequest: watchRequest,
                            onWatchRequestConsumed: { watchRequest = nil }
                        )
                        // id-trigger: when id changes (opening a "Related" item)
                        // we recreate the View — otherwise the @StateObject VM
                        // gets stuck on the previous shikimoriId.
                        .id(id)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // ⌘[ / ⌘] — Safari-standard back/forward. Invisible buttons,
            // disabled when there is nowhere to go.
            Button { applyHistoryStep(history.goBack()) } label: { EmptyView() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(!history.canGoBack)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)

            Button { applyHistoryStep(history.goForward()) } label: { EmptyView() }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(!history.canGoForward)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .animation(.easeInOut(duration: 0.22), value: searchOpenedDetailId)
        .onAppear {
            seedHistoryIfNeeded()
            installNavigationEventsMonitor()
            handleInitialDetailIfNeeded()
        }
        .onDisappear { removeNavigationEventsMonitor() }
        .onChange(of: auth.isLoggedIn) { _, isLoggedIn in
            guard !isLoggedIn else { return }
            watchRequest = nil
            searchOpenedDetailId = nil
        }
        .onChange(of: navigation.selectedBranch) { _, newBranch in
            if newBranch != .myLists {
                requestedLibraryTab = nil
            }
            guard !history.isNavigating else { return }
            watchRequest = nil
            searchOpenedDetailId = nil
            if newBranch != .social {
                socialNav.closeTopic()
            }
            history.push(.branch(newBranch))
        }
        .onChange(of: searchOpenedDetailId) { _, newId in
            guard !history.isNavigating else { return }
            guard let id = newId else { return }
            history.push(.detail(shikimoriId: id, title: nil))
        }
        .background(theme.bg)
        .appTheme(theme)
    }
}

private extension AppShellView {
    func handleInitialDetailIfNeeded() {
        guard !didHandleInitialDetail else { return }
        guard let id = initialDetailId, id > 0 else { return }
        didHandleInitialDetail = true
        openDetails(id)
        onInitialDetailHandled()
    }

    func openDetails(_ id: Int) {
        watchRequest = nil
        searchOpenedDetailId = id
    }

    func openWatch(_ id: Int) {
        watchRequest = HomeWatchRequest(shikimoriId: id, userId: auth.profile?.id)
        searchOpenedDetailId = id
    }

    func openSearch() {
        pendingSearchFocus = true
        history.performNavigation {
            watchRequest = nil
            searchOpenedDetailId = nil
            socialNav.closeTopic()
            navigation.selectedBranch = .search
        }
        history.push(.branch(.search))
    }

    func openLibrary(status: AnimeListViewModel.StatusTab) {
        requestedLibraryTab = status
        history.performNavigation {
            watchRequest = nil
            searchOpenedDetailId = nil
            socialNav.closeTopic()
            navigation.selectedBranch = .myLists
        }
        history.push(.branch(.myLists))
    }

    func closeDetails() {
        if navigation.selectedBranch == .search, history.canGoBack {
            applyHistoryStep(history.goBack())
            return
        }

        watchRequest = nil
        withAnimation(.easeInOut(duration: 0.2)) {
            searchOpenedDetailId = nil
        }
    }

    /// Bridge for the "Открыть обсуждение" chat-bubbles button on the
    /// AnimeDetails hero: leave the detail overlay, switch to the Social
    /// branch, and hand the topic id (+ best-known title for breadcrumbs)
    /// to `SocialNavigationState`. Pushed onto the browser-style history
    /// so back/forward step through it like any other navigation entry.
    func openSocialTopic(id: Int, title: String?) {
        NetworkLogStore.shared.logUIEvent(
            "shell_open_social_topic_begin id=\(id)"
            + " title=\(title ?? "nil")"
            + " was_branch=\(navigation.selectedBranch)"
            + " was_detail_id=\(searchOpenedDetailId.map(String.init) ?? "nil")"
            + " was_topic_open=\(socialNav.isTopicOpen)"
        )
        history.performNavigation {
            watchRequest = nil
            searchOpenedDetailId = nil
            navigation.selectedBranch = .social
            socialNav.restoreTopic(id: id, title: title)
        }
        NetworkLogStore.shared.logUIEvent(
            "shell_open_social_topic_state branch=\(navigation.selectedBranch)"
            + " topic_open=\(socialNav.isTopicOpen)"
            + " opened_topic_id=\(socialNav.openedTopicId.map(String.init) ?? "nil")"
        )
        history.push(.socialTopic(id: id, title: title))
    }

    /// Top-bar nav-tap handler. Always exits the detail overlay first — when
    /// the tapped branch equals the current one SwiftUI skips
    /// `.onChange(selectedBranch)`, so without this the detail page stays
    /// stuck on top of e.g. the Social tab and the tab button looks dead.
    func selectBranchFromTopBar(_ branch: NavigationState.Branch) {
        // Search is the one branch whose tab doubles as a command: it should
        // focus the field and keep history consistent, exactly like ⌘K.
        if branch == .search {
            openSearch()
            return
        }

        if searchOpenedDetailId != nil {
            watchRequest = nil
            searchOpenedDetailId = nil
        }
        navigation.selectedBranch = branch
    }

    /// On launch we either seed an empty stack or restore the current tab
    /// from persisted history. We don't reopen Detail — that is heavy state;
    /// the user can return to it via back.
    func seedHistoryIfNeeded() {
        guard let current = history.currentEntry else {
            history.push(.branch(navigation.selectedBranch))
            return
        }
        switch current {
        case .branch(let branch):
            if navigation.selectedBranch != branch {
                history.performNavigation {
                    navigation.selectedBranch = branch
                }
            }
        case .detail:
            // Previous session ended on detail — push a new entry for the
            // current default tab; old history stays in the back stack.
            history.push(.branch(navigation.selectedBranch))
        case .socialTab, .socialTopic:
            // Restore the Social sub-state via the regular apply path.
            applyHistoryStep(current)
        }
    }

    func applyHistoryStep(_ entry: NavigationHistoryStore.Entry?) {
        guard let entry else { return }
        pendingSearchFocus = false
        watchRequest = nil
        history.performNavigation {
            switch entry {
            case .branch(let branch):
                searchOpenedDetailId = nil
                socialNav.closeTopic()
                navigation.selectedBranch = branch
            case .detail(let id, _):
                restoreDetailOrigin()
                searchOpenedDetailId = id
            case .socialTab(let tab):
                searchOpenedDetailId = nil
                socialNav.closeTopic()
                socialNav.selectedTab = tab
                navigation.selectedBranch = .social
            case .socialTopic(let id, let title):
                searchOpenedDetailId = nil
                navigation.selectedBranch = .social
                socialNav.restoreTopic(id: id, title: title)
            }
        }
    }

    func restoreDetailOrigin() {
        socialNav.closeTopic()

        switch history.detailOrigin {
        case .branch(let branch):
            navigation.selectedBranch = branch
        case .socialTab(let tab):
            socialNav.selectedTab = tab
            navigation.selectedBranch = .social
        case .socialTopic:
            navigation.selectedBranch = .social
        default:
            break
        }
    }

    // Handle ⌘K even when Esc removed the focused SwiftUI control.
    func installNavigationEventsMonitor() {
        guard navigationEventsMonitor == nil else { return }
        navigationEventsMonitor = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .keyDown]) { event in
            if event.type == .keyDown {
                let modifiers = event.modifierFlags.intersection([.command, .shift, .control, .option])
                let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
                // Non-Latin layouts can report a different character for the K key.
                let isSearchKey = key == "k" || (key.first?.isASCII != true && event.keyCode == kVK_ANSI_K)
                guard event.window?.identifier?.rawValue == "main",
                      modifiers == .command,
                      isSearchKey else { return event }

                openSearch()
                return nil
            }

            switch event.buttonNumber {
            case 3:
                applyHistoryStep(history.goBack())
                return nil
            case 4:
                applyHistoryStep(history.goForward())
                return nil
            default:
                return event
            }
        }
    }

    func removeNavigationEventsMonitor() {
        if let monitor = navigationEventsMonitor {
            NSEvent.removeMonitor(monitor)
            navigationEventsMonitor = nil
        }
    }

    @ViewBuilder
    var branchView: some View {
        switch navigation.selectedBranch {
        case .home:
            HomeView(
                auth: auth,
                onOpenDetails: { openDetails($0) },
                onWatch: { openWatch($0) },
                onOpenSchedule: { navigation.openOngoingsCalendar() }
            )
        case .catalog:
            CatalogView(auth: auth)
        case .ongoings:
            OngoingsView(
                auth: auth,
                tab: $navigation.ongoingsTab,
                onOpenDetails: { openDetails($0) }
            )
        case .social:
            SocialView(
                auth: auth,
                socialNav: socialNav,
                history: history,
                onOpenAnime: { openDetails($0) }
            )
        case .myLists:
            LibraryView(
                auth: auth,
                requestedTab: requestedLibraryTab,
                onRequestedTabConsumed: { requestedLibraryTab = nil },
                onOpenDetails: { openDetails($0) }
            )
        case .history:
            HistoryView(
                auth: auth,
                onOpenDetails: { openDetails($0) }
            )
        case .search:
            SearchView(
                auth: auth,
                focusRequested: $pendingSearchFocus,
                isDetailVisible: searchOpenedDetailId != nil,
                onOpenDetails: { openDetails($0) }
            )
        case .profile:
            ProfileView(
                auth: auth,
                onOpenAnime: { openDetails($0) },
                onSignOut: { auth.signOut() },
                onOpenStatus: { openLibrary(status: $0) }
            )
        }
    }
}
