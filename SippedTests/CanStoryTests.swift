import XCTest
@testable import Sipped

final class CanStoryTests: XCTestCase {
    @MainActor
    func testDefaultStoryIsIncludedInMissingData() {
        // A newly created can inherits the empty model default and should be offered for story completion.
        let can = Can(name: "Default Story", brandIDRaw: "test-story-brand")

        XCTAssertEqual(MissingDataCategory.story.matchingCans(in: [can]).map(\.name), ["Default Story"])
    }

    @MainActor
    func testExplicitlyEmptyStoryIsIncludedInMissingData() {
        // An explicitly saved empty value has the same incomplete meaning as the model default.
        let can = Can(name: "Empty Story", brandIDRaw: "test-story-brand", story: "")

        XCTAssertEqual(MissingDataCategory.story.matchingCans(in: [can]).map(\.name), ["Empty Story"])
    }

    @MainActor
    func testWhitespaceOnlyStoryIsIncludedInMissingData() {
        // Trimming prevents invisible spaces and line breaks from making a story appear complete.
        let can = Can(name: "Whitespace Story", brandIDRaw: "test-story-brand", story: "  \n\t  ")

        XCTAssertEqual(MissingDataCategory.story.matchingCans(in: [can]).map(\.name), ["Whitespace Story"])
    }

    @MainActor
    func testNonWhitespaceStoryIsExcludedFromMissingData() {
        // Any meaningful printed story content completes the missing-data check.
        let can = Can(name: "Complete Story", brandIDRaw: "test-story-brand", story: "  Unleash the beast.  ")

        XCTAssertTrue(MissingDataCategory.story.matchingCans(in: [can]).isEmpty)
    }

    @MainActor
    func testBrandWithStoriesHiddenIsExcludedFromMissingData() {
        let can = Can(name: "Stories hidden", brandIDRaw: "test-story-brand", story: "", hasStory: true)

        XCTAssertTrue(
            MissingDataCategory.story.matchingCans(in: [can], showsStories: false).isEmpty
        )
    }

    @MainActor
    func testPerCanStoryChoiceExcludesOnlyOptedOutSiblingFromMissingData() {
        let expectsStory = Can(
            name: "Printed story can",
            brandIDRaw: "test-story-brand",
            story: "",
            hasStory: true
        )
        let noStory = Can(
            name: "Plain can",
            brandIDRaw: "test-story-brand",
            story: "Preserved dormant text",
            hasStory: false
        )

        XCTAssertEqual(
            MissingDataCategory.story.matchingCans(
                in: [noStory, expectsStory],
                showsStories: true
            ).map(\.name),
            ["Printed story can"]
        )
        XCTAssertEqual(noStory.story, "Preserved dormant text")
    }

    func testAvailableMissingDataCategoriesHideStoryWhenDisabled() {
        XCTAssertTrue(
            MissingDataCategory.availableCategories(showsStories: true).contains(.story)
        )
        XCTAssertFalse(
            MissingDataCategory.availableCategories(showsStories: false).contains(.story)
        )
        XCTAssertEqual(
            MissingDataCategory.availableCategories(showsStories: false).count,
            MissingDataCategory.allCases.count - 1
        )
    }

    @MainActor
    func testLegacyPerCanFlagsRemainAvailableForBackupCompatibility() {
        let can = Can(name: "Textured can", brandIDRaw: "test-story-brand", hasTexture: true)

        XCTAssertTrue(can.hasTexture)
        XCTAssertTrue(can.hasStory)
    }

    @MainActor
    func testMissingDataIgnoresUntriedDrinks() {
        // Untried drinks should not inflate missing-data cleanup counts for tried-drink fields.
        let can = Can(name: "Untried Drink", brandIDRaw: "test-story-brand", status: .bought)

        XCTAssertTrue(MissingDataCategory.allCases.allSatisfy { $0.matchingCans(in: [can]).isEmpty })
    }

    @MainActor
    func testContextMissingDataIncludesDrinksWithoutQuickContext() {
        let can = Can(name: "No Context", brandIDRaw: "test-story-brand", status: .drank)

        XCTAssertEqual(MissingDataCategory.contextTags.matchingCans(in: [can]).map(\.name), ["No Context"])
    }

    @MainActor
    func testContextMissingDataExcludesDrinksWithAnOccasion() {
        let can = Can(name: "Occasion", brandIDRaw: "test-story-brand", status: .drank, occasionTags: [CanOccasion.social.rawValue])

        XCTAssertTrue(MissingDataCategory.contextTags.matchingCans(in: [can]).isEmpty)
    }

    @MainActor
    func testContextMissingDataExcludesDrinksWithAMood() {
        let can = Can(name: "Mood", brandIDRaw: "test-story-brand", status: .drank, moodTags: [CanMood.focused.rawValue])

        XCTAssertTrue(MissingDataCategory.contextTags.matchingCans(in: [can]).isEmpty)
    }

    @MainActor
    func testSnapshotKeepsStorySeparateFromNotes() {
        let can = Can(
            name: "Monster Example",
            brandIDRaw: "test-story-brand",
            notes: "My tasting note",
            story: "The legend on the can",
            hasStory: false,
            hasTexture: true
        )

        let snapshot = CollectionExporter.makeSnapshot(from: [can], tags: [])

        XCTAssertEqual(snapshot.cans.first?.story, "The legend on the can")
        XCTAssertEqual(snapshot.cans.first?.notes, "My tasting note")
        XCTAssertEqual(snapshot.cans.first?.hasStory, false)
        XCTAssertEqual(snapshot.cans.first?.hasTexture, true)
    }

    func testOlderCanExportDefaultsToEmptyStory() throws {
        // Version 10 records have no story key; decoding one proves older collection backups remain importable.
        let json = """
        {
          "name": "Monster Example",
          "status": "Drank",
          "dateAdded": "2026-07-10T12:00:00Z"
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let decoded = try decoder.decode(CanExport.self, from: Data(json.utf8))

        XCTAssertEqual(decoded.story, "")
        XCTAssertTrue(decoded.hasStory)
        XCTAssertFalse(decoded.hasTexture)
    }
}
