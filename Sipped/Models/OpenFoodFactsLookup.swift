import Foundation

// Provider values are suggestions only. They never reference Can, a brand, or a model context.
// Quantities describe the whole product (possibly a multipack), not an inferred can size.
nonisolated struct OpenFoodFactsProduct: Equatable, Sendable {
  let code: String
  let name: String?
  let brands: String?
  let quantity: String?
  let productQuantity: Double?
  let productQuantityUnit: String?
  let nutrition: [NutritionSet]

  struct NutritionSet: Equatable, Sendable {
    let source: String?
    let preparation: String?
    let per: String?
    let perQuantity: Double?
    let perUnit: String?
    let nutrients: [String: Nutrient]
    // Keep invalid supplied quantities distinguishable from absent optional 100-ml metadata.
    // Raw presentation still omits unsafe numbers; conversion must nevertheless fail closed.
    var hasInvalidBasisQuantity = false
  }
  struct Nutrient: Equatable, Sendable {
    let value: Double?
    let unit: String?
    let modifier: String?
  }

  var sourceURL: URL { URL(string: "https://world.openfoodfacts.org/product/\(code)")! }
}

// Only an explicit product_not_found response means absence. Other failures remain recoverable;
// cancellation is thrown separately so a cancelled request cannot masquerade as a product result.
nonisolated enum OpenFoodFactsOutcome: Equatable, Sendable {
  case found(OpenFoodFactsProduct)
  case notFound
  case offline
  case timeout
  case rateLimited(retryAfter: TimeInterval)
  case unavailableService
  case invalidResponse
}

nonisolated struct OpenFoodFactsHTTPResponse: Sendable {
  let status: Int
  let data: Data
  let retryAfter: String?
}

nonisolated protocol OpenFoodFactsTransport: Sendable {
  func load(_ request: URLRequest) async throws -> OpenFoodFactsHTTPResponse
}

// Use an ephemeral, cookie-free session with no disk cache or ambient credentials. Redirects
// (including redirects to other product databases) fail closed instead of broadening disclosure.
nonisolated final class OpenFoodFactsURLSessionTransport: NSObject, OpenFoodFactsTransport,
  URLSessionTaskDelegate, @unchecked Sendable {
  static let maximumBytes = 128 * 1024
  private let configuration: URLSessionConfiguration

  init(configuration: URLSessionConfiguration = .ephemeral) {
    configuration.timeoutIntervalForRequest = 12
    configuration.timeoutIntervalForResource = 20
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false
    configuration.urlCredentialStorage = nil
    self.configuration = configuration.copy() as! URLSessionConfiguration
    super.init()
  }

  func urlSession(_ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void) {
    completionHandler(nil)
  }

  func load(_ request: URLRequest) async throws -> OpenFoodFactsHTTPResponse {
    // A session per transport request lets every early exit cancel unread response bytes without
    // cancelling another barcode's request. Even an oversized chunked response is stopped here.
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }
    let (bytes, response) = try await session.bytes(for: request, delegate: self)
    guard let http = response as? HTTPURLResponse else { throw ResponseError.invalid }
    // Service/rate errors need no body, so avoid consuming a potentially large error page.
    guard http.statusCode == 200 || http.statusCode == 404 else {
      return OpenFoodFactsHTTPResponse(status: http.statusCode, data: Data(),
        retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
    }
    guard response.expectedContentLength <= Int64(Self.maximumBytes) else { throw ResponseError.invalid }
    var data = Data()
    for try await byte in bytes {
      try Task.checkCancellation()
      guard data.count < Self.maximumBytes else { throw ResponseError.invalid }
      data.append(byte)
    }
    return OpenFoodFactsHTTPResponse(status: http.statusCode, data: data, retryAfter: nil)
  }

  enum ResponseError: Error { case invalid }
}

nonisolated protocol OpenFoodFactsLookingUp: Sendable {
  func lookup(_ barcode: RetailBarcode) async throws -> OpenFoodFactsOutcome
}

// The client pins v3.6 and requests only documented fields. Both production and staging share
// this decoder; staging's published off/off credentials are supplied only by an explicit config.
nonisolated struct OpenFoodFactsClient: OpenFoodFactsLookingUp {
  enum Environment: Sendable { case production, staging }
  static let fields = "code,product_name,brands,quantity,product_quantity,product_quantity_unit,nutrition,schema_version"
  let transport: any OpenFoodFactsTransport
  let environment: Environment
  let userAgent: String
  let now: @Sendable () -> Date

  init(transport: any OpenFoodFactsTransport = OpenFoodFactsURLSessionTransport(),
    environment: Environment = .production, userAgent: String = "Sipped/1.0 (+https://github.com/gale-k)",
    now: @escaping @Sendable () -> Date = { Date() }) {
    self.transport = transport; self.environment = environment; self.userAgent = userAgent; self.now = now
  }

  func request(for barcode: RetailBarcode) -> URLRequest? {
    guard let key = barcode.canonicalGTIN14 else { return nil }
    // Expand confirmed UPC-E before sending it; the provider treats eight digits as EAN-8.
    let digits = barcode.symbology == .upce ? String(key.suffix(12)) : barcode.digits
    let host = environment == .production ? "world.openfoodfacts.org" : "world.openfoodfacts.net"
    var components = URLComponents(string: "https://\(host)/api/v3.6/product/\(digits).json")!
    components.queryItems = [URLQueryItem(name: "fields", value: Self.fields)]
    var request = URLRequest(url: components.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
    request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    if environment == .staging {
      request.setValue("Basic \(Data("off:off".utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
    }
    return request
  }

  func lookup(_ barcode: RetailBarcode) async throws -> OpenFoodFactsOutcome {
    try Task.checkCancellation()
    guard let request = request(for: barcode) else { return .invalidResponse }
    do {
      let response = try await transport.load(request)
      try Task.checkCancellation()
      switch response.status {
      case 429: return .rateLimited(retryAfter: Self.retryDelay(response.retryAfter, now: now()))
      case 500...599: return .unavailableService
      case 200, 404: return Self.decode(response, barcode: barcode)
      default: return .invalidResponse
      }
    } catch is CancellationError { throw CancellationError() }
    catch let error as URLError {
      if Task.isCancelled || error.code == .cancelled { throw CancellationError() }
      switch error.code {
      case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff: return .offline
      case .timedOut: return .timeout
      default: return .unavailableService
      }
    } catch {
      try Task.checkCancellation()
      return .invalidResponse
    }
  }

  static func retryDelay(_ header: String?, now: Date) -> TimeInterval {
    if let header, let seconds = Double(header), seconds.isFinite, seconds >= 0 { return max(1, seconds) }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
    if let header, let date = formatter.date(from: header) { return max(1, date.timeIntervalSince(now)) }
    return 60
  }

  static func decode(_ response: OpenFoodFactsHTTPResponse, barcode: RetailBarcode) -> OpenFoodFactsOutcome {
    guard response.data.count <= OpenFoodFactsURLSessionTransport.maximumBytes,
      let envelope = try? JSONDecoder().decode(Envelope.self, from: response.data),
      identity(envelope.code, matches: barcode) else { return .invalidResponse }
    if response.status == 404 {
      guard envelope.status == "failure", envelope.result.id == "product_not_found",
        envelope.product == nil else { return .invalidResponse }
      return .notFound
    }
    guard ["success", "success_with_warnings"].contains(envelope.status),
      envelope.result.id == "product_found", (envelope.errors ?? []).isEmpty,
      let product = envelope.product, identity(product.code, matches: barcode),
      product.schemaVersion == nil || product.schemaVersion == 1004 else { return .invalidResponse }
    let sets = (product.nutrition?.inputSets ?? []).map { set in
      OpenFoodFactsProduct.NutritionSet(source: clean(set.source), preparation: clean(set.preparation),
        per: clean(set.per), perQuantity: valid(set.perQuantity?.value), perUnit: clean(set.perUnit),
        nutrients: (set.nutrients?.selected ?? [:])
          .mapValues { OpenFoodFactsProduct.Nutrient(value: valid($0.value?.value),
            unit: clean($0.unit), modifier: clean($0.modifier)) },
        hasInvalidBasisQuantity: set.perQuantity != nil && valid(set.perQuantity?.value) == nil)
    }
    return .found(OpenFoodFactsProduct(code: product.code, name: clean(product.productName),
      brands: clean(product.brands), quantity: clean(product.quantity),
      productQuantity: valid(product.productQuantity?.value), productQuantityUnit: clean(product.productQuantityUnit),
      nutrition: sets))
  }

  private static func identity(_ code: String, matches barcode: RetailBarcode) -> Bool {
    // Returned eight-digit provider codes mean EAN-8; never re-expand them as UPC-E.
    guard code == code.filter({ $0.isASCII && $0.isNumber }),
      let returned = try? RetailBarcode.parse(code, symbology: code.count == 8 ? .ean8 : nil) else { return false }
    return barcode.canonicalGTIN14 != nil && returned.canonicalGTIN14 == barcode.canonicalGTIN14
  }
  private static func clean(_ value: String?) -> String? {
    guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
    return value
  }
  private static func valid(_ value: Double?) -> Double? {
    guard let value, value.isFinite, value >= 0 else { return nil }
    return value
  }

  // Codable ignores additive fields but rejects incompatible types in supported structures.
  // Quantity is documented as a string and served as a number in current live responses.
  private struct Number: Decodable {
    let value: Double?
    init(from decoder: Decoder) throws {
      let container = try decoder.singleValueContainer()
      if let number = try? container.decode(Double.self) { value = number }
      else { value = Double(try container.decode(String.self)) }
    }
  }
  private struct Envelope: Decodable {
    let code: String; let status: String; let result: ResultID; let product: Product?
    let errors: [ResultError]?
  }
  private struct ResultID: Decodable { let id: String }
  private struct ResultError: Decodable { let message: ResultID? }
  private struct Product: Decodable {
    let code: String
    let productName: String?; let brands: String?; let quantity: String?
    let productQuantity: Number?; let productQuantityUnit: String?; let schemaVersion: Int?
    let nutrition: Nutrition?
    enum CodingKeys: String, CodingKey {
      case code, brands, quantity, nutrition
      case productName = "product_name", productQuantity = "product_quantity"
      case productQuantityUnit = "product_quantity_unit", schemaVersion = "schema_version"
    }
  }
  private struct Nutrition: Decodable {
    let inputSets: [NutritionSet]?
    enum CodingKeys: String, CodingKey { case inputSets = "input_sets" }
  }
  private struct NutritionSet: Decodable {
    let source: String?; let preparation: String?; let per: String?
    let perQuantity: Number?; let perUnit: String?; let nutrients: Nutrients?
    enum CodingKeys: String, CodingKey {
      case source, preparation, per, nutrients
      case perQuantity = "per_quantity", perUnit = "per_unit"
    }
  }
  private struct Nutrients: Decodable {
    let selected: [String: Nutrient]
    enum CodingKeys: String, CodingKey { case caffeine, taurine, sugars }
    init(from decoder: Decoder) throws {
      // Ignore unknown nutrient keys before decoding their values, including future object shapes.
      let container = try decoder.container(keyedBy: CodingKeys.self)
      var values: [String: Nutrient] = [:]
      for key in [CodingKeys.caffeine, .taurine, .sugars] {
        if let value = try container.decodeIfPresent(Nutrient.self, forKey: key) { values[key.rawValue] = value }
      }
      selected = values
    }
  }
  private struct Nutrient: Decodable { let value: Number?; let unit: String?; let modifier: String? }
}

// Coalesce by Sipped's canonical GTIN. Every waiter owns its cancellation, and the last waiter
// cancels the transport. Tokens prevent a late, uncooperative transport from filling the cache.
// This small memory cache is advisory: found = 10 minutes, not-found = 60 seconds, all errors = 0.
actor OpenFoodFactsRepository: OpenFoodFactsLookingUp {
  static let shared = OpenFoodFactsRepository()
  private let client: any OpenFoodFactsLookingUp
  private let now: @Sendable () -> Date
  private let capacity: Int
  private var cache: [String: CacheEntry] = [:]
  private var jobs: [String: Job] = [:]
  private var starts: [Date] = []
  private var blockedUntil: Date?
  private var sequence = 0
  private struct CacheEntry { let value: OpenFoodFactsOutcome; let expires: Date; let order: Int }
  private struct Job {
    let token: UUID; let task: Task<Void, Never>
    var waiters: [UUID: CheckedContinuation<OpenFoodFactsOutcome, Error>]
  }
  #if DEBUG
  // Read-only diagnostics allow tests to wait for registered callers without timing-based sleeps.
  var pendingWaiterCount: Int { jobs.values.reduce(0) { $0 + $1.waiters.count } }
  #endif

  init(client: any OpenFoodFactsLookingUp = OpenFoodFactsClient(), capacity: Int = 32,
    now: @escaping @Sendable () -> Date = { Date() }) {
    self.client = client; self.capacity = max(0, capacity); self.now = now
  }

  func lookup(_ barcode: RetailBarcode) async throws -> OpenFoodFactsOutcome {
    try Task.checkCancellation()
    guard let key = barcode.canonicalGTIN14 else { return .invalidResponse }
    let date = now()
    cache = cache.filter { $0.value.expires > date }
    if let entry = cache[key] { return entry.value }
    let waiter = UUID()
    let value: OpenFoodFactsOutcome = try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        guard !Task.isCancelled else { continuation.resume(throwing: CancellationError()); return }
        if var job = jobs[key] {
          job.waiters[waiter] = continuation; jobs[key] = job; return
        }
        // Respect the documented 15 reads/minute and Retry-After without automatic retry loops.
        starts.removeAll { date.timeIntervalSince($0) >= 60 }
        if let until = blockedUntil, until > date {
          continuation.resume(returning: .rateLimited(retryAfter: until.timeIntervalSince(date))); return
        }
        if starts.count >= 15, let oldest = starts.first {
          continuation.resume(returning: .rateLimited(retryAfter: max(1, 60 - date.timeIntervalSince(oldest)))); return
        }
        starts.append(date)
        let token = UUID()
        let task = Task {
          let result: Result<OpenFoodFactsOutcome, Error>
          do { result = .success(try await client.lookup(barcode)) }
          catch { result = .failure(error) }
          complete(key: key, token: token, result: result)
        }
        jobs[key] = Job(token: token, task: task, waiters: [waiter: continuation])
      }
    } onCancel: {
      Task { await self.cancel(key: key, waiter: waiter) }
    }
    try Task.checkCancellation()
    return value
  }

  private func cancel(key: String, waiter: UUID) {
    guard var job = jobs[key], let continuation = job.waiters.removeValue(forKey: waiter) else { return }
    continuation.resume(throwing: CancellationError())
    if job.waiters.isEmpty { jobs.removeValue(forKey: key); job.task.cancel() }
    else { jobs[key] = job }
  }

  private func complete(key: String, token: UUID, result: Result<OpenFoodFactsOutcome, Error>) {
    guard let job = jobs[key], job.token == token else { return }
    jobs.removeValue(forKey: key)
    if case .success(let value) = result {
      let date = now()
      var ttl: TimeInterval = 0
      switch value {
      case .found: ttl = 600
      case .notFound: ttl = 60
      case .rateLimited(let delay):
        // Concurrent requests can receive different Retry-After values. A later, shorter one
        // must not release the cooldown promised by a still-active, longer response.
        let until = date.addingTimeInterval(delay)
        blockedUntil = max(blockedUntil ?? until, until)
      default: break
      }
      if ttl > 0, capacity > 0 {
        sequence += 1
        cache[key] = CacheEntry(value: value, expires: date.addingTimeInterval(ttl), order: sequence)
        if cache.count > capacity, let oldest = cache.min(by: { $0.value.order < $1.value.order })?.key {
          cache.removeValue(forKey: oldest)
        }
      }
    }
    for continuation in job.waiters.values { continuation.resume(with: result) }
  }
}
