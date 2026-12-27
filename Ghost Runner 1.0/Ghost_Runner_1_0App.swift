//
//  Ghost_Runner_1_0App.swift
//  Ghost Runner 1.0
//
//  Created by Alexander del Rio on 4/3/26.
//

import SwiftUI

@main
struct Ghost_Runner_1_0App: App {
    init() {
        // Touch the singleton at launch so the audio session and buzzer.wav are ready before the first buzz
        _ = SoundPlayer.shared
        if ProAccess.hidden {
            // A Release build: Pro stays off, whatever an earlier beta left switched on
            UserDefaults.standard.set(false, forKey: ProAccess.enabledKey)
        } else {
            // Who has Pro: checked now and kept up to date as purchases, renewals and expiries come in
            ProSubscription.shared.start()
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                // iPad: one comfortable column in the middle instead of rows stretched edge to edge
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .background(Theme.background.ignoresSafeArea())
                // Always dark; chalk keeps system controls (back button, toolbar) off the accent color
                .preferredColorScheme(.dark)
                .tint(Theme.text)
        }
    }
}
