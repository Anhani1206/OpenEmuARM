// CheatWorksSecrets.template.swift
// ─────────────────────────────────────────────────────────────────────────────
// SETUP INSTRUCTIONS
// ─────────────────────────────────────────────────────────────────────────────
// 1. Copy this file and rename it:
//      CheatWorksSecrets.template.swift  →  CheatWorksSecrets.swift
//
// 2. Replace the placeholder with the client access token issued by the
//    CheatWorks team for the OpenEmuARM registered client. The placeholder
//    remains valid Swift and disables CheatWorks until a token is supplied.
//
// 3. CheatWorksSecrets.swift is gitignored — never commit it.
// ─────────────────────────────────────────────────────────────────────────────

import Foundation

extension CheatWorksConfig {
    /// Client access token issued to the OpenEmuARM app by CheatWorks.
    /// Used only to enroll installations (exchanged for a per-installation reporter token).
    static let clientAccessToken = "YOUR_CHEATWORKS_CLIENT_ACCESS_TOKEN"
}
