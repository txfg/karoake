// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The two names the engine borrows from the app, so it also builds on its
// own. The app has its own, and this file is never copied into it.

enum AppLanguage: String, CaseIterable {
    case enUS = "en-US"
    case ptBR = "pt-BR"
    case tr, ru, es, sk, de, fr, it, ja, ko, uk
    case zhHans = "zh-Hans"
    case zhTW = "zh-TW"
    case zhHK = "zh-HK"
}

enum FeatureStrings {}
