import Foundation
import Testing
@testable import Go_Transit_Tracker

struct SearchTextTests {
    @Test func ignoresPunctuationAndCase() {
        #expect(SearchText.matches("St. Catharines GO", query: "ST catharines"))
        #expect(SearchText.matches("St. Catharines GO", query: "st.catharines"))
        #expect(SearchText.matches("Hwy. 407 Bus Terminal", query: "hwy 407"))
    }

    @Test func expandsSpelledOutWords() {
        #expect(SearchText.matches("St. Catharines GO", query: "Saint Catharines"))
        #expect(SearchText.matches("Highway 407 Bus Terminal", query: "hwy 407"))
    }

    @Test func foldsAccentsAndApostrophes() {
        #expect(SearchText.matches("Montréal", query: "montreal"))
        #expect(SearchText.matches("O'Connor Dr", query: "oconnor"))
    }

    @Test func stillRejectsUnrelatedText() {
        #expect(!SearchText.matches("St. Catharines GO", query: "oakville"))
    }
}


@MainActor
struct SearchHistoryTests {
    private func recent(from: String = "UN", to: String = "OS") -> ShellRecentSearch {
        ShellRecentSearch(fromCode: from, fromName: from, toCode: to, toName: to,
            routeCode: nil, routeName: nil, routeKind: nil, directionCode: nil,
            directionName: nil, modeRaw: "both", routeLabel: nil, timestamp: Date())
    }

    @Test func clearHistoryRemovesBothStoresAndStaysClearedAfterReload() {
        let suite = "SearchHistory-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.recordShellRecentSearch(recent())
        settings.recordRecentRouteKey("BR|UN")
        settings.favoriteRouteKeys = ["UN|OS"]
        settings.clearShellRecentSearches()
        #expect(settings.shellRecentSearches.isEmpty)
        #expect(settings.recentRouteKeys.isEmpty)
        let restored = AppSettings(defaults: defaults)
        #expect(restored.shellRecentSearches.isEmpty)
        #expect(restored.recentRouteKeys.isEmpty)
        #expect(restored.favoriteRouteKeys == ["UN|OS"])
        restored.recordShellRecentSearch(recent(from: "BR", to: "UN"))
        #expect(restored.shellRecentSearches.count == 1)
        #expect(restored.recentRouteKeys == ["BR|UN"])
    }

    @Test func deletingLastStructuredSearchDoesNotRestoreItFromLegacyHistory() {
        let suite = "SearchHistory-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let item = recent()
        settings.recordShellRecentSearch(item)
        settings.removeShellRecentSearch(item)
        #expect(settings.shellRecentSearches.isEmpty)
        #expect(AppSettings(defaults: defaults).recentRouteKeys.isEmpty)
    }

    @Test func deletingLegacyRowRemovesOnlyItsMatchingRoute() {
        let suite = "SearchHistory-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.recordRecentRouteKey("UN|OS")
        settings.recordRecentRouteKey("BR|UN")
        settings.removeShellRecentSearch(recent())
        #expect(AppSettings(defaults: defaults).recentRouteKeys == ["BR|UN"])
    }
}
