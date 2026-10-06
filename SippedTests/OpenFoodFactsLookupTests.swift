import Foundation
import XCTest

@testable import Sipped

// All ordinary tests use local fixtures. The separate opt-in smoke test uses the provider's
// designated staging host and public barcodes, never a private collection or production writes.
@MainActor final class OpenFoodFactsLookupTests: XCTestCase {
  private let code = "5060166690007"
  private var barcode: RetailBarcode { try! SavedBarcodeLookupPolicy.barcode(code) }

  func testStructuredV36MappingKeepsRawUnitsSourcesAndWholeMultipackQuantity() throws {
    let data = fixture(product: """
      "product_name":" Example ","brands":"Brand","quantity":"6 x 250 ml",
      "product_quantity":"1500","product_quantity_unit":"ml","schema_version":1004,
      "nutrition":{"input_sets":[{"source":"packaging","preparation":"as_sold","per":"100ml",
      "per_quantity":100,"per_unit":"ml","nutrients":{"caffeine":{"value":0.032,"unit":"g"},
      "sugars":{"value":0,"unit":"g"},"future-nutrient":["new shape"]}}]},"future_field":true
      """)
    guard case .found(let product) = decode(data) else { return XCTFail("Expected product") }
    XCTAssertEqual(product.name, "Example")
    XCTAssertEqual(product.quantity, "6 x 250 ml")
    XCTAssertEqual(product.productQuantity, 1500)
    XCTAssertEqual(product.nutrition.first?.per, "100ml")
    XCTAssertEqual(product.nutrition.first?.source, "packaging")
    XCTAssertEqual(product.nutrition.first?.nutrients["caffeine"]?.value, 0.032)
    XCTAssertEqual(product.nutrition.first?.nutrients["sugars"]?.value, 0)
    XCTAssertNil(product.nutrition.first?.nutrients["taurine"])
    XCTAssertEqual(product.sourceURL.absoluteString, "https://world.openfoodfacts.org/product/\(code)")
  }

  func testMissingNullAndBlankOptionalFieldsRemainAbsent() {
    for content in ["", "\"product_name\":null,\"quantity\":\" \"", "\"nutrition\":null"] {
      guard case .found(let product) = decode(fixture(product: content)) else { return XCTFail("Expected partial product") }
      XCTAssertNil(product.name); XCTAssertNil(product.brands); XCTAssertNil(product.quantity)
      XCTAssertNil(product.productQuantity); XCTAssertTrue(product.nutrition.isEmpty)
    }
  }

  func testInvalidNumericSuggestionsAreNotDefaultsAndServingBasisIsPreserved() {
    let data = fixture(product: """
      "product_quantity":-5,"nutrition":{"input_sets":[{"source":"estimate","preparation":"prepared",
      "per":"serving","per_quantity":"250","per_unit":"ml","nutrients":{
      "caffeine":{"value":"NaN","unit":"g"},"taurine":{"value":-1,"unit":"mg"},
      "sugars":{"value":2.5,"unit":"g","modifier":"<"}}}]}
      """)
    guard case .found(let product) = decode(data), let set = product.nutrition.first else { return XCTFail("Expected product") }
    XCTAssertNil(product.productQuantity)
    XCTAssertEqual(set.perQuantity, 250); XCTAssertEqual(set.preparation, "prepared")
    XCTAssertEqual(set.source, "estimate"); XCTAssertEqual(set.per, "serving")
    XCTAssertNil(set.nutrients["caffeine"]?.value); XCTAssertNil(set.nutrients["taurine"]?.value)
    XCTAssertEqual(set.nutrients["sugars"]?.modifier, "<")
  }

  func testInvalidRedundant100mlQuantityCannotDisappearIntoAValidBasis() {
    for invalid in ["-100", "\"NaN\"", "\"not-a-number\""] {
      guard case .found(let product) = decode(fixture(product: """
        "nutrition":{"input_sets":[{"source":"packaging","preparation":"as_sold","per":"100ml",
        "per_quantity":\(invalid),"nutrients":{"caffeine":{"value":32,"unit":"mg"}}}]}
        """)) else { return XCTFail("Expected detached product") }
      XCTAssertTrue(product.nutrition[0].hasInvalidBasisQuantity)
      XCTAssertNil(BarcodeNutritionMapper.preview(sets: product.nutrition, selectedSet: 0,
        confirmedSize: 250, metric: .caffeine).suggestion)
    }
  }

  func testNotFoundRequires404FailureAndMatchingPublicIdentity() {
    let missing = Data("{\"code\":\"\(code)\",\"status\":\"failure\",\"result\":{\"id\":\"product_not_found\"}}".utf8)
    XCTAssertEqual(decode(missing, status: 404), .notFound)
    XCTAssertEqual(decode(missing, status: 200), .invalidResponse)
    XCTAssertEqual(decode(Data("{}".utf8), status: 404), .invalidResponse)
    XCTAssertEqual(decode(fixture(), status: 404), .invalidResponse)
    XCTAssertEqual(decode(missing, barcode: try! SavedBarcodeLookupPolicy.barcode("012345678905"), status: 404), .invalidResponse)
  }

  func testProviderIdentityUsesSippedGTINRulesIncludingUPCEAndPackagingIndicator() throws {
    let upca = try SavedBarcodeLookupPolicy.barcode("012345678905")
    XCTAssertFound(decode(fixture(code: "0012345678905"), barcode: upca))
    XCTAssertEqual(decode(fixture(code: "10123456789057"), barcode: upca), .invalidResponse)
    let ean8 = try SavedBarcodeLookupPolicy.barcode("01234565", symbology: .ean8)
    let upce = try SavedBarcodeLookupPolicy.barcode("01234565", symbology: .upce)
    XCTAssertFound(decode(fixture(code: "01234565"), barcode: ean8))
    XCTAssertEqual(decode(fixture(code: "01234565"), barcode: upce), .invalidResponse)
    XCTAssertFound(decode(fixture(code: "0012345000065"), barcode: upce))
    let mismatched = fixture().replacingUTF8("\"product\":{\"code\":\"\(code)\"", with: "\"product\":{\"code\":\"0012345678905\"")
    XCTAssertEqual(decode(mismatched), .invalidResponse)
  }

  func testMalformedOversizedWrongSchemaAndIncompatibleFieldsFailSafely() {
    for data in [Data("not JSON".utf8), Data(repeating: 32, count: 128 * 1024 + 1),
      fixture(product: "\"product_name\":[]"), fixture(product: "\"schema_version\":1005"),
      fixture(product: "\"nutrition\":[]"), fixture(product: "\"nutrition\":{\"input_sets\":{}}"),
      fixture(product: "\"nutrition\":{\"input_sets\":[{\"nutrients\":{\"caffeine\":[]}}]}")] {
      XCTAssertEqual(decode(data), .invalidResponse)
    }
  }

  func testRequestContainsOnlyBarcodeAndAllowlistedPublicMetadata() throws {
    let client = OpenFoodFactsClient(transport: FixtureTransport(response: response(fixture())))
    let request = try XCTUnwrap(client.request(for: barcode))
    XCTAssertEqual(request.httpMethod, "GET"); XCTAssertNil(request.httpBody)
    XCTAssertEqual(request.url?.host, "world.openfoodfacts.org")
    XCTAssertEqual(request.url?.path, "/api/v3.6/product/\(code).json")
    XCTAssertEqual(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems,
      [URLQueryItem(name: "fields", value: OpenFoodFactsClient.fields)])
    XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "Sipped/1.0 (+https://github.com/gale-k)")
    XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
    let upce = try SavedBarcodeLookupPolicy.barcode("01234565", symbology: .upce)
    XCTAssertEqual(client.request(for: upce)?.url?.path, "/api/v3.6/product/012345000065.json")
    let ambiguous = try RetailBarcode.parse("01234565")
    XCTAssertNil(client.request(for: ambiguous))
  }

  func testTransportErrorsAndHTTPFailuresStayDistinct() async throws {
    for (error, expected) in [(URLError.Code.notConnectedToInternet, OpenFoodFactsOutcome.offline),
      (.networkConnectionLost, .offline), (.timedOut, .timeout), (.cannotConnectToHost, .unavailableService)] {
      let outcome = try await OpenFoodFactsClient(transport: FixtureTransport(error: URLError(error))).lookup(barcode)
      XCTAssertEqual(outcome, expected)
    }
    for (status, expected) in [(429, OpenFoodFactsOutcome.rateLimited(retryAfter: 12)),
      (503, .unavailableService), (500, .unavailableService), (302, .invalidResponse), (403, .invalidResponse)] {
      let outcome = try await OpenFoodFactsClient(transport: FixtureTransport(
        response: response(Data(), status: status, retry: "12"))).lookup(barcode)
      XCTAssertEqual(outcome, expected)
    }
    do {
      _ = try await OpenFoodFactsClient(transport: FixtureTransport(error: URLError(.cancelled))).lookup(barcode)
      XCTFail("Cancellation must throw")
    } catch is CancellationError {} catch { XCTFail("Unexpected \(error)") }
  }

  func testRetryAfterSupportsSecondsDateAndSafeDefault() {
    let now = Date(timeIntervalSince1970: 0)
    XCTAssertEqual(OpenFoodFactsClient.retryDelay("42", now: now), 42)
    XCTAssertEqual(OpenFoodFactsClient.retryDelay("Thu, 01 Jan 1970 00:01:30 GMT", now: now), 90)
    for header in [nil, "garbage", "-2", "NaN", "inf"] {
      XCTAssertEqual(OpenFoodFactsClient.retryDelay(header, now: now), 60)
    }
  }

  func testURLSessionTransportStreamsSupportedJSONAndRejectsDeclaredAndChunkedOversize() async throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [LocalProviderURLProtocol.self]
    let client = OpenFoodFactsClient(transport: OpenFoodFactsURLSessionTransport(configuration: configuration))
    LocalProviderURLProtocol.set(status: 200, chunks: [fixture()])
    XCTAssertFound(try await client.lookup(barcode))
    LocalProviderURLProtocol.set(status: 200, chunks: [fixture()], contentLength: 128 * 1024 + 1)
    var result = try await client.lookup(barcode); XCTAssertEqual(result, .invalidResponse)
    LocalProviderURLProtocol.set(status: 200, chunks: [Data(repeating: 32, count: 128 * 1024), Data([32])])
    result = try await client.lookup(barcode); XCTAssertEqual(result, .invalidResponse)
    LocalProviderURLProtocol.set(status: 429, chunks: [Data(repeating: 32, count: 256 * 1024)], retry: "30")
    result = try await client.lookup(barcode); XCTAssertEqual(result, .rateLimited(retryAfter: 30))
  }

  func testCoalescingCancelsOnlyDepartingWaiterAndCachesSuccessfulResult() async throws {
    let client = ControlledLookup()
    let repository = OpenFoodFactsRepository(client: client)
    let first = Task { try await repository.lookup(barcode) }
    let second = Task { try await repository.lookup(try SavedBarcodeLookupPolicy.barcode("05060166690007")) }
    try await wait { await repository.pendingWaiterCount == 2 }
    let calls = await client.count; XCTAssertEqual(calls, 1)
    first.cancel()
    try await wait { await repository.pendingWaiterCount == 1 }
    await client.release(0, outcome: .notFound)
    let result = try await second.value; XCTAssertEqual(result, .notFound)
    do { _ = try await first.value; XCTFail("Cancelled waiter published") } catch is CancellationError {}
    let cached = try await repository.lookup(barcode); XCTAssertEqual(cached, .notFound)
    let after = await client.count; XCTAssertEqual(after, 1)
  }

  func testLastWaiterCancellationRejectsLateResponseAndAllowsFreshSameCodeRequest() async throws {
    let client = ControlledLookup()
    let repository = OpenFoodFactsRepository(client: client)
    let old = Task { try await repository.lookup(barcode) }
    try await wait { await client.count == 1 }
    old.cancel()
    try await wait { await repository.pendingWaiterCount == 0 }
    let new = Task { try await repository.lookup(barcode) }
    try await wait { await client.count == 2 }
    // This transport deliberately ignores cancellation; its response must not finish the new job.
    await client.release(0, outcome: .notFound)
    await client.release(1, outcome: .offline)
    let result = try await new.value; XCTAssertEqual(result, .offline)
    do { _ = try await old.value; XCTFail("Cancelled request published") } catch is CancellationError {}
    let retry = Task { try await repository.lookup(barcode) }
    try await wait { await client.count == 3 }
    await client.release(2, outcome: .notFound)
    _ = try await retry.value
  }

  func testCacheTTLAndCapacityAndTransientFailuresAreNotAbsence() async throws {
    let clock = TestClock()
    let client = ImmediateLookup(outcomes: [.notFound, .offline, .notFound, .notFound, .notFound])
    let repository = OpenFoodFactsRepository(client: client, capacity: 1, now: { clock.now })
    _ = try await repository.lookup(barcode)
    clock.advance(59); _ = try await repository.lookup(barcode)
    var calls = await client.count; XCTAssertEqual(calls, 1)
    clock.advance(2)
    let offline = try await repository.lookup(barcode); XCTAssertEqual(offline, .offline)
    let recovered = try await repository.lookup(barcode); XCTAssertEqual(recovered, .notFound)
    _ = try await repository.lookup(try SavedBarcodeLookupPolicy.barcode("012345678905"))
    _ = try await repository.lookup(barcode)
    calls = await client.count; XCTAssertEqual(calls, 5) // The capacity-one eviction forced a fresh request.
    let foundClient = ImmediateLookup(outcomes: [.found(sample()), .found(sample())])
    let foundRepository = OpenFoodFactsRepository(client: foundClient, now: { clock.now })
    _ = try await foundRepository.lookup(barcode)
    clock.advance(599); _ = try await foundRepository.lookup(barcode)
    calls = await foundClient.count; XCTAssertEqual(calls, 1)
    clock.advance(2); _ = try await foundRepository.lookup(barcode)
    calls = await foundClient.count; XCTAssertEqual(calls, 2)
  }

  func testRateLimitBlocksRequestsWithoutCachingPermanentFailure() async throws {
    let clock = TestClock()
    let client = ImmediateLookup(outcomes: [.rateLimited(retryAfter: 90), .notFound])
    let repository = OpenFoodFactsRepository(client: client, now: { clock.now })
    _ = try await repository.lookup(barcode)
    clock.advance(20)
    let limited = try await repository.lookup(barcode); XCTAssertEqual(limited, .rateLimited(retryAfter: 70))
    var calls = await client.count; XCTAssertEqual(calls, 1)
    clock.advance(71)
    let result = try await repository.lookup(barcode); XCTAssertEqual(result, .notFound)
    calls = await client.count; XCTAssertEqual(calls, 2)
  }

  func testLocalRollingRateBudgetLimitsDistinctCodesAndRecovers() async throws {
    let clock = TestClock()
    let client = ImmediateLookup(outcomes: [.offline])
    let repository = OpenFoodFactsRepository(client: client, now: { clock.now })
    for _ in 0..<15 { _ = try await repository.lookup(barcode) }
    let limited = try await repository.lookup(barcode); XCTAssertEqual(limited, .rateLimited(retryAfter: 60))
    var calls = await client.count; XCTAssertEqual(calls, 15)
    clock.advance(61); _ = try await repository.lookup(barcode)
    calls = await client.count; XCTAssertEqual(calls, 16)
  }

  func testConcurrentRateResponsesCannotShortenExistingCooldown() async throws {
    let clock = TestClock()
    let client = ControlledLookup()
    let repository = OpenFoodFactsRepository(client: client, now: { clock.now })
    let first = Task { try await repository.lookup(barcode) }
    try await wait { await client.count == 1 }
    let second = Task { try await repository.lookup(try SavedBarcodeLookupPolicy.barcode("012345678905")) }
    try await wait { await client.count == 2 }
    await client.release(0, outcome: .rateLimited(retryAfter: 90))
    _ = try await first.value
    await client.release(1, outcome: .rateLimited(retryAfter: 10))
    _ = try await second.value
    let result = try await repository.lookup(barcode)
    XCTAssertEqual(result, .rateLimited(retryAfter: 90))
    let calls = await client.count; XCTAssertEqual(calls, 2)
  }

  func testSessionReplacementCancelAndCloseCannotPublishOutOfOrder() async throws {
    let client = ControlledLookup()
    let session = OpenFoodFactsLookupSession(repository: client)
    XCTAssertEqual(session.phase, .idle)
    session.start(barcode)
    try await wait { await client.count == 1 }
    session.start(try SavedBarcodeLookupPolicy.barcode("012345678905"))
    try await wait { await client.count == 2 }
    await client.release(1, outcome: .offline)
    try await wait { session.phase == .result(.offline) }
    await client.release(0, outcome: .found(sample()))
    try await Task.sleep(for: .milliseconds(20))
    XCTAssertEqual(session.phase, .result(.offline))
    session.start(barcode)
    try await wait { await client.count == 3 }
    session.reset()
    await client.release(2, outcome: .notFound)
    try await Task.sleep(for: .milliseconds(20))
    XCTAssertEqual(session.phase, .idle)
  }

  func testLiveStagingSmoke() async throws {
    guard ProcessInfo.processInfo.environment["SIPPED_OFF_LIVE_SMOKE"] == "1" else {
      throw XCTSkip("Live provider smoke is opt-in; all other tests are offline fixtures.")
    }
    let client = OpenFoodFactsClient(environment: .staging)
    let result = try await client.lookup(barcode)
    guard case .found(let product) = result else { return XCTFail("Staging result: \(result)") }
    XCTAssertEqual(product.code, code)
    XCTAssertNotNil(product.name)
    // This synthetic valid code is checked read-only. The test does not create a missing product.
    let absent = try await client.lookup(try SavedBarcodeLookupPolicy.barcode("9765432101237"))
    XCTAssertEqual(absent, .notFound)
  }

  private func fixture(code: String? = nil, product: String = "") -> Data {
    let code = code ?? self.code
    let extra = product.isEmpty ? "" : ",\(product)"
    return Data("{\"code\":\"\(code)\",\"status\":\"success\",\"result\":{\"id\":\"product_found\"},\"errors\":[],\"product\":{\"code\":\"\(code)\"\(extra)}}".utf8)
  }
  private func response(_ data: Data, status: Int = 200, retry: String? = nil) -> OpenFoodFactsHTTPResponse {
    OpenFoodFactsHTTPResponse(status: status, data: data, retryAfter: retry)
  }
  private func decode(_ data: Data, barcode: RetailBarcode? = nil, status: Int = 200) -> OpenFoodFactsOutcome {
    OpenFoodFactsClient.decode(response(data, status: status), barcode: barcode ?? self.barcode)
  }
  private func sample() -> OpenFoodFactsProduct {
    OpenFoodFactsProduct(code: code, name: "Example", brands: nil, quantity: nil,
      productQuantity: nil, productQuantityUnit: nil, nutrition: [])
  }
  private func XCTAssertFound(_ value: OpenFoodFactsOutcome, file: StaticString = #filePath, line: UInt = #line) {
    if case .found = value {} else { XCTFail("Expected found, got \(value)", file: file, line: line) }
  }
  private func wait(_ ready: @MainActor () async -> Bool) async throws {
    for _ in 0..<5000 {
      if await ready() { return }
      try await Task.sleep(for: .milliseconds(1))
    }
    throw NSError(domain: "Fixture did not reach expected state", code: 1)
  }
}

private nonisolated struct FixtureTransport: OpenFoodFactsTransport {
  var response: OpenFoodFactsHTTPResponse = .init(status: 200, data: Data(), retryAfter: nil)
  var error: URLError?
  func load(_ request: URLRequest) async throws -> OpenFoodFactsHTTPResponse {
    if let error { throw error }; return response
  }
}

// Suspended fixture requests intentionally ignore cancellation, reproducing late network delivery.
private actor ControlledLookup: OpenFoodFactsLookingUp {
  private(set) var count = 0
  private var pending: [Int: CheckedContinuation<OpenFoodFactsOutcome, Never>] = [:]
  func lookup(_ barcode: RetailBarcode) async throws -> OpenFoodFactsOutcome {
    let index = count; count += 1
    return await withCheckedContinuation { pending[index] = $0 }
  }
  func release(_ index: Int, outcome: OpenFoodFactsOutcome) { pending.removeValue(forKey: index)?.resume(returning: outcome) }
}

private actor ImmediateLookup: OpenFoodFactsLookingUp {
  let outcomes: [OpenFoodFactsOutcome]
  private(set) var count = 0
  init(outcomes: [OpenFoodFactsOutcome]) { self.outcomes = outcomes }
  func lookup(_ barcode: RetailBarcode) async throws -> OpenFoodFactsOutcome {
    let value = outcomes[min(count, outcomes.count - 1)]; count += 1; return value
  }
}

private nonisolated final class TestClock: @unchecked Sendable {
  private let lock = NSLock()
  private var date = Date(timeIntervalSince1970: 0)
  var now: Date { lock.withLock { date } }
  func advance(_ interval: TimeInterval) { lock.withLock { date.addTimeInterval(interval) } }
}

private nonisolated extension Data {
  func replacingUTF8(_ text: String, with replacement: String) -> Data {
    Data(String(decoding: self, as: UTF8.self).replacingOccurrences(of: text, with: replacement).utf8)
  }
}

// URLProtocol feeds the real ephemeral URLSession locally, including a response without a
// Content-Length. This verifies the streaming limit independently of the decoder's size check.
private nonisolated final class LocalProviderURLProtocol: URLProtocol, @unchecked Sendable {
  private struct Stub: Sendable { let status: Int; let chunks: [Data]; let length: Int?; let retry: String? }
  private static let lock = NSLock()
  private static var stub = Stub(status: 200, chunks: [], length: nil, retry: nil)
  static func set(status: Int, chunks: [Data], contentLength: Int? = nil, retry: String? = nil) {
    lock.withLock { stub = Stub(status: status, chunks: chunks, length: contentLength, retry: retry) }
  }
  override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "world.openfoodfacts.org" }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    let stub = Self.lock.withLock { Self.stub }
    var headers = ["Content-Type": "application/json"]
    if let length = stub.length { headers["Content-Length"] = String(length) }
    if let retry = stub.retry { headers["Retry-After"] = retry }
    let response = HTTPURLResponse(url: request.url!, statusCode: stub.status, httpVersion: "HTTP/1.1", headerFields: headers)!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    for chunk in stub.chunks { client?.urlProtocol(self, didLoad: chunk) }
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}
