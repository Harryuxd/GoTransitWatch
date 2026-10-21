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
