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
            if LibraryFixture.enabled {
                LibraryView(auth: shikimoriAuth, onOpenDetails: { _ in })
                .frame(minWidth: 1180, minHeight: 720)
                .appTheme(.midnight)
            } else if ShikicinemaFixture.enabled {
                AnimeDetailsView(
                    auth: shikimoriAuth, configuration: .testing(), shikimoriId: 1,
                    repository: ShikicinemaFixture(), onClose: {}, onOpenAnime: { _ in }
                )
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
    }
}
