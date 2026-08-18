import CoreFoundation
import Foundation
import XCTest

@testable import Sipped

@MainActor
final class JSONFormatDocumentationTests: XCTestCase {
  func testDocumentedBackupExamplesUseTheProductionRestorer() throws {
    let names = [
      "backup-v13-minimal.json",
      "backup-v13-complete-two-brand.json",
      "backup-v13-selected-brand.json",
      "backup-v13-preferences-only.json",
      "backup-v13-with-expeditions.json",
      "backup-v13-unknown-identities.json",
      "backup-v13-changed-record-conflict.json",
    ]

    for name in names {
      let url = try backupURL(for: exampleURL(name))
      defer { try? FileManager.default.removeItem(at: url) }
      let analysis = try BackupRestorer.analyze(
        at: url,
        existingCans: []
      )
      XCTAssertEqual(analysis.export.version, 13, name)
    }

    let v16URL = try backupURL(for: exampleURL("backup-v16-with-packaging-variants.json"))
    defer { try? FileManager.default.removeItem(at: v16URL) }
    let v16 = try BackupRestorer.analyze(at: v16URL, existingCans: [])
    XCTAssertEqual(v16.export.version, 16)
    XCTAssertEqual(v16.export.packagingVariants?.variants.count, 1)
    XCTAssertEqual(v16.export.packagingVariants?.links.count, 1)
  }

  func testDocumentedImageExampleBuildsAValidBackupZIP() throws {
    let collectionData = try Data(contentsOf: exampleURL("backup-v13-with-image.json"))
    let encodedAttachment = try String(
      contentsOf: exampleURL("backup-v13-image-attachment.base64"),
      encoding: .utf8
    ).trimmingCharacters(in: .whitespacesAndNewlines)
    let attachment = try XCTUnwrap(Data(base64Encoded: encodedAttachment))
    let photoPath = try XCTUnwrap(
      (JSONSerialization.jsonObject(with: collectionData) as? [String: Any])
        .flatMap { $0["cans"] as? [[String: Any]] }?.first?["photoFilename"] as? String
    )
    let zip = try StoredZipArchive.makeData(entries: [
      ("collection.json", collectionData),
      (photoPath, attachment),
    ])
    let url = try temporaryURL(extension: "zip", data: zip)
    defer { try? FileManager.default.removeItem(at: url) }

    let analysis = try BackupRestorer.analyze(at: url, existingCans: [])
    XCTAssertEqual(analysis.newCans.count, 1)
    XCTAssertEqual(analysis.newCans.first?.1, attachment)
  }

  func testDocumentedExpeditionAndCatalogueExamplesUseProductionValidators() throws {
    let legacy = try ExpeditionPackParser.analyze(
      data: Data(contentsOf: exampleURL("expedition-v1-example.json"))
    )
    XCTAssertEqual(legacy.document.schemaVersion, 1)
    XCTAssertEqual(legacy.resolvedBrandID, .monsterEnergy)

    let current = try ExpeditionPackParser.analyze(
      data: Data(contentsOf: exampleURL("expedition-v2-example.json"))
    )
    XCTAssertEqual(current.document.schemaVersion, 2)
    XCTAssertEqual(current.resolvedBrandID, .redBull)

    let catalogue = try CataloguePackLoader.decode(
      data: Data(contentsOf: exampleURL("catalogue-v1-example.json"))
    )
    XCTAssertEqual(catalogue.schemaVersion, 1)
    XCTAssertEqual(catalogue.brandID.rawValue, "future-energy")
  }

  func testDocumentedInvalidExamplesFailProductionValidation() throws {
    let invalidBackupURL = try backupURL(
      for: invalidExampleURL("backup-v13-cross-brand-selected.json")
    )
    defer { try? FileManager.default.removeItem(at: invalidBackupURL) }
    XCTAssertThrowsError(
      try BackupRestorer.analyze(
        at: invalidBackupURL,
        existingCans: []
      )
    )
    XCTAssertThrowsError(
      try ExpeditionPackParser.analyze(
        data: Data(contentsOf: invalidExampleURL("expedition-v2-mixed-brand.json"))
      )
    )
    XCTAssertThrowsError(
      try CataloguePackLoader.decode(
        data: Data(contentsOf: invalidExampleURL("catalogue-v1-duplicate-drink.json"))
      )
    )
  }

  func testValidExamplesConformToCheckedInSchemas() throws {
    try validateExamples(
      [
        "backup-v13-minimal.json",
        "backup-v13-complete-two-brand.json",
        "backup-v13-selected-brand.json",
        "backup-v13-preferences-only.json",
        "backup-v13-with-image.json",
        "backup-v13-with-expeditions.json",
        "backup-v13-unknown-identities.json",
        "backup-v13-changed-record-conflict.json",
      ],
      schema: "backup-v13.schema.json"
    )
    try validateExamples(["expedition-v2-example.json"], schema: "expedition-v2.schema.json")
    try validateExamples(["catalogue-v1-example.json"], schema: "catalogue-v1.schema.json")
    try validateExamples(
      ["backup-v16-with-packaging-variants.json"],
      schema: "backup-v16.schema.json"
    )
  }

  func testLegacyV13ProjectionStillConformsToCheckedInSchema() throws {
    let can = Can(
      name: "Documentation encoder fixture",
      backupID: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!,
      brandIDRaw: BrandID.redBull.rawValue,
      status: .bought,
      notes: "The production encoder created this document.",
      photoData: Data("schema fixture".utf8),
      dateAdded: Date(timeIntervalSince1970: 1_752_836_400)
    )
    let snapshot = CollectionExporter.makeSnapshot(
      from: [can],
      tags: [],
      selection: .selectedBrand(.redBull)
    )
    let entries = try StoredZipArchive.readEntries(
      from: CollectionExporter.makeZipData(snapshot: snapshot, version: 13)
    )
    let exportedJSON = try XCTUnwrap(entries["collection.json"])
    let validator = try DocumentationJSONSchema(
      data: Data(contentsOf: schemaURL("backup-v13.schema.json"))
    )

    try validator.validate(JSONSerialization.jsonObject(with: exportedJSON))
  }

  private func validateExamples(_ names: [String], schema: String) throws {
    let validator = try DocumentationJSONSchema(data: Data(contentsOf: schemaURL(schema)))
    for name in names {
      let value = try JSONSerialization.jsonObject(with: Data(contentsOf: exampleURL(name)))
      XCTAssertNoThrow(try validator.validate(value), name)
    }
  }

  private var docsURL: URL {
    // Tests resolve repository fixtures from their source location so they work in Xcode and CI
    // without copying documentation into the app bundle.
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("docs", isDirectory: true)
  }

  private func exampleURL(_ name: String) -> URL {
    docsURL.appendingPathComponent("examples", isDirectory: true).appendingPathComponent(name)
  }

  private func invalidExampleURL(_ name: String) -> URL {
    docsURL.appendingPathComponent("examples/invalid", isDirectory: true).appendingPathComponent(name)
  }

  private func schemaURL(_ name: String) -> URL {
    docsURL.appendingPathComponent("schemas", isDirectory: true).appendingPathComponent(name)
  }

  private func temporaryURL(extension fileExtension: String, data: Data) throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
      .appendingPathExtension(fileExtension)
    try data.write(to: url, options: .atomic)
    return url
  }

  private func backupURL(for collectionJSONURL: URL) throws -> URL {
    // Documentation keeps collection.json readable beside its schema; production restore still
    // receives that document only through the required v13 ZIP envelope.
    let archive = try StoredZipArchive.makeData(entries: [
      ("collection.json", try Data(contentsOf: collectionJSONURL))
    ])
    return try temporaryURL(extension: "zip", data: archive)
  }
}

// This deliberately small Draft 2020-12 evaluator supports every assertion used by Sipped's
// checked-in schemas. It keeps schema verification offline and avoids giving tests a second model
// decoder that could accidentally mask drift in the production validators above.
private struct DocumentationJSONSchema {
  private let root: [String: Any]

  init(data: Data) throws {
    root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
  }

  func validate(_ value: Any) throws {
    try validate(value, against: root, path: "$", root: root)
  }

  private func validate(
    _ value: Any,
    against schema: [String: Any],
    path: String,
    root: [String: Any]
  ) throws {
    if let reference = schema["$ref"] as? String {
      try validate(value, against: try resolve(reference, root: root), path: path, root: root)
    }
    if let alternatives = schema["anyOf"] as? [[String: Any]],
      !alternatives.contains(where: { (try? validate(value, against: $0, path: path, root: root)) != nil })
    {
      throw failure(path, "does not match anyOf")
    }
    if let clauses = schema["allOf"] as? [[String: Any]] {
      for clause in clauses { try validate(value, against: clause, path: path, root: root) }
    }
    if let forbidden = schema["not"] as? [String: Any],
      (try? validate(value, against: forbidden, path: path, root: root)) != nil
    {
      throw failure(path, "matches a forbidden schema")
    }
    if let condition = schema["if"] as? [String: Any] {
      let branch = (try? validate(value, against: condition, path: path, root: root)) != nil
        ? schema["then"] : schema["else"]
      if let branch = branch as? [String: Any] {
        try validate(value, against: branch, path: path, root: root)
      }
    }

    if let types = schema["type"] as? [String] {
      guard types.contains(where: { matchesType(value, $0) }) else {
        throw failure(path, "has the wrong type")
      }
    } else if let type = schema["type"] as? String, !matchesType(value, type) {
      throw failure(path, "must be \(type)")
    }
    if let constant = schema["const"], !jsonEqual(value, constant) {
      throw failure(path, "does not equal const")
    }
    if let choices = schema["enum"] as? [Any], !choices.contains(where: { jsonEqual(value, $0) }) {
      throw failure(path, "is not in enum")
    }

    if let object = value as? [String: Any] {
      if let required = schema["required"] as? [String] {
        for key in required where object[key] == nil {
          throw failure(path, "is missing \(key)")
        }
      }
      let properties = schema["properties"] as? [String: [String: Any]] ?? [:]
      for (key, propertySchema) in properties {
        if let child = object[key] {
          try validate(child, against: propertySchema, path: "\(path).\(key)", root: root)
        }
      }
      if let extraSchema = schema["additionalProperties"] as? [String: Any] {
        for key in object.keys where properties[key] == nil {
          try validate(object[key]!, against: extraSchema, path: "\(path).\(key)", root: root)
        }
      } else if schema["additionalProperties"] as? Bool == false {
        let extras = object.keys.filter { properties[$0] == nil }
        guard extras.isEmpty else { throw failure(path, "contains unknown properties") }
      }
    }

    if let array = value as? [Any] {
      if let minimum = schema["minItems"] as? Int, array.count < minimum {
        throw failure(path, "has too few items")
      }
      if schema["uniqueItems"] as? Bool == true {
        let encoded = try array.map { element in
          try JSONSerialization.data(withJSONObject: element, options: [.fragmentsAllowed, .sortedKeys])
        }
        guard Set(encoded).count == encoded.count else { throw failure(path, "has duplicate items") }
      }
      if let itemSchema = schema["items"] as? [String: Any] {
        for (index, element) in array.enumerated() {
          try validate(element, against: itemSchema, path: "\(path)[\(index)]", root: root)
        }
      }
    }

    if let string = value as? String {
      if let minimum = schema["minLength"] as? Int, string.count < minimum {
        throw failure(path, "is too short")
      }
      if let pattern = schema["pattern"] as? String,
        string.range(of: pattern, options: .regularExpression) == nil
      {
        throw failure(path, "does not match pattern")
      }
      if let format = schema["format"] as? String, !matchesFormat(string, format) {
        throw failure(path, "is not a valid \(format)")
      }
    }

    if let number = numericValue(value) {
      if let minimum = (schema["minimum"] as? NSNumber)?.doubleValue, number < minimum {
        throw failure(path, "is below minimum")
      }
      if let maximum = (schema["maximum"] as? NSNumber)?.doubleValue, number > maximum {
        throw failure(path, "is above maximum")
      }
    }
  }

  private func resolve(_ reference: String, root: [String: Any]) throws -> [String: Any] {
    guard reference.hasPrefix("#/" ) else { throw failure("$", "has unsupported ref") }
    var current: Any = root
    for component in reference.dropFirst(2).split(separator: "/") {
      guard let object = current as? [String: Any], let next = object[String(component)] else {
        throw failure("$", "has unresolved ref \(reference)")
      }
      current = next
    }
    return try XCTUnwrap(current as? [String: Any])
  }

  private func matchesType(_ value: Any, _ type: String) -> Bool {
    switch type {
    case "null": return value is NSNull
    case "object": return value is [String: Any]
    case "array": return value is [Any]
    case "string": return value is String
    case "boolean": return isBoolean(value)
    case "number": return numericValue(value) != nil
    case "integer": return numericValue(value).map { $0.rounded() == $0 } ?? false
    default: return false
    }
  }

  private func matchesFormat(_ string: String, _ format: String) -> Bool {
    switch format {
    case "uuid": return UUID(uuidString: string) != nil
    case "date":
      let formatter = DateFormatter()
      formatter.locale = Locale(identifier: "en_US_POSIX")
      formatter.calendar = Calendar(identifier: .gregorian)
      formatter.timeZone = TimeZone(secondsFromGMT: 0)
      formatter.dateFormat = "yyyy-MM-dd"
      return formatter.date(from: string).map { formatter.string(from: $0) == string } ?? false
    case "date-time": return ISO8601DateFormatter().date(from: string) != nil
    case "uri": return URL(string: string)?.scheme != nil
    default: return true
    }
  }

  private func isBoolean(_ value: Any) -> Bool {
    guard let number = value as? NSNumber else { return false }
    return CFGetTypeID(number) == CFBooleanGetTypeID()
  }

  private func numericValue(_ value: Any) -> Double? {
    guard let number = value as? NSNumber, !isBoolean(number) else { return nil }
    return number.doubleValue
  }

  private func jsonEqual(_ lhs: Any, _ rhs: Any) -> Bool {
    (lhs as AnyObject).isEqual(rhs)
  }

  private func failure(_ path: String, _ reason: String) -> NSError {
    NSError(
      domain: "JSONFormatDocumentationTests",
      code: 1,
      userInfo: [NSLocalizedDescriptionKey: "\(path) \(reason)"]
    )
  }
}
