//
//  MyShikiPlayerApp.swift
//  MyShikiPlayer
//
//  Created by Anton Korenskoy on 07.04.2026.
//

import SwiftUI

@main
@MainActor
struct MyShikiPlayerApp: App {
    @StateObject private var shikimoriAuth = ShikimoriAuthController()

    var body: some Scene {
        Window("MyShikiPlayer", id: "main") {
            #if DEBUG
            if GuestCatalogFixture.enabled {
                GuestCatalogFixtureHost()
                .frame(minWidth: 960, minHeight: 640)
                .appTheme(.midnight)
            } else if SettingsTransferFixture.enabled {
                SettingsTransferFixtureHost()
                .defaultAppStorage(SettingsTransferFixture.defaults)
                .frame(minWidth: 520, minHeight: 560)
            } else if ThemeSettingsFixture.enabled {
                ThemeSettingsFixtureHost()
                .defaultAppStorage(ThemeSettingsFixture.defaults)
                .frame(minWidth: 520, minHeight: 460)
            } else if UpdateFixture.enabled {
                UpdateFixtureHost(auth: shikimoriAuth)
                .frame(minWidth: 960, minHeight: 760)
                .appTheme(.midnight)
            } else if SeasonFilterFixture.enabled {
                SeasonFilterFixtureHost()
                .appTheme(.midnight)
            } else if GenreFilterFixture.enabled {
                GenreFilterFixtureHost()
                .appTheme(.midnight)
            } else if PlayerCompactFixture.enabled {
                PlayerCompactFixtureHost(auth: shikimoriAuth)
                .frame(minWidth: 360, minHeight: 220)
                .appTheme(.midnight)
            } else if SocialFixture.enabled {
                SocialFixtureHost(auth: shikimoriAuth)
                .frame(minWidth: 1180, minHeight: 720)
                .appTheme(.midnight)
            } else if HomeFixture.enabled {
                HomeFixtureHost(auth: shikimoriAuth)
                .frame(minWidth: 1180, minHeight: 720)
                .appTheme(.midnight)
            } else if LibraryFixture.titleLanguageEnabled {
                LibraryFixtureHost(auth: shikimoriAuth, showsTitleLanguagePicker: true)
                .defaultAppStorage(UserDefaults(suiteName: "MyShikiPlayer.TitleLanguageUITests")!)
                .frame(minWidth: 1180, minHeight: 720)
                .appTheme(.midnight)
            } else if LibraryFixture.profileNavigationEnabled {
                LibraryProfileFixtureHost(auth: shikimoriAuth)
                .frame(minWidth: 1180, minHeight: 720)
                .appTheme(.midnight)
            } else if LibraryFixture.enabled {
                LibraryFixtureHost(auth: shikimoriAuth)
                .frame(minWidth: 1180, minHeight: 720)
                .appTheme(.midnight)
            } else if LibraryFixture.detailsEnabled {
                AnimeDetailsView(
                    auth: shikimoriAuth, configuration: .testing(), shikimoriId: 100,
                    repository: ShikicinemaFixture(), onClose: {}, onOpenAnime: { _ in },
                    currentUserId: LibraryFixture.userId, mutations: LibraryFixture.rateService
                )
                .frame(minWidth: 1180, minHeight: 720)
                .appTheme(.midnight)
            } else if ShikicinemaFixture.enabled {
                ShikicinemaFixtureHost(auth: shikimoriAuth)
                .frame(minWidth: 1180, minHeight: 720)
                .appTheme(.midnight)
            } else if SearchFixture.enabled {
                SearchFixtureHost(auth: shikimoriAuth)
                .frame(minWidth: 1180, minHeight: 720)
                .appTheme(.midnight)
            } else {
                ContentView().environmentObject(shikimoriAuth)
            }
            #else
            ContentView().environmentObject(shikimoriAuth)
            #endif
        }
        .handlesExternalEvents(matching: ["*"])
        .commands {
            CommandGroup(replacing: .help) {
                Button("Сообщить о проблеме") {
                    NSWorkspace.shared.open(SupportActions.feedbackURL)
                }
                Divider()
                Button("Скопировать версию и номер сборки") {
                    SupportActions.copyVersionAndBuild(to: .general)
                }
            }
        }
    }
}
