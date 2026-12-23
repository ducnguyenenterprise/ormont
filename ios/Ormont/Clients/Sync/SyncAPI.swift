import Foundation
import OrmontCore

/// The sync server's HTTP API, as described in `docs/api.md`.
struct SyncAPI: Sendable {
  var server: URL
  var session: URLSession = .sync

  func createAccount(email: String, credentials: AccountCredentials, authKey: Data) async throws -> String {
    let body = NewAccount(
      email: email,
      salt: credentials.salt,
      params: Params(credentials.params),
      wrappedDataKey: credentials.wrappedDataKey,
      authKey: authKey
    )
    let response: Token = try await send("POST", "v1/accounts", body: body)
    return response.token
  }

  func challenge(email: String) async throws -> (salt: Data, params: KdfParams) {
    let response: Challenge = try await send("POST", "v1/sessions/challenge", body: Email(email: email))
    return (response.salt, response.params.value)
  }

  func createSession(email: String, authKey: Data) async throws -> (token: String, wrappedDataKey: Data) {
    let response: SignedIn = try await send("POST", "v1/sessions", body: SignIn(email: email, authKey: authKey))
    return (response.token, response.wrappedDataKey)
  }

  func deleteSession(token: String) async throws {
    _ = try await data("DELETE", "v1/sessions/current", token: token)
  }

  func records(since: Int64, limit: Int, token: String) async throws -> Page {
    try await send(
      "GET",
      "v1/records",
      query: [URLQueryItem(name: "since", value: "\(since)"), URLQueryItem(name: "limit", value: "\(limit)")],
      token: token
    )
  }

  func push(_ records: [Outgoing], token: String) async throws -> PushResult {
    try await send("POST", "v1/records", token: token, body: Push(records: records))
  }

  struct Stored: Decodable, Equatable, Sendable {
    var id: UUID
    var seq: Int64
    var sealed: Data
  }

  struct Page: Decodable, Sendable {
    var records: [Stored]
    var nextSince: Int64
    var hasMore: Bool
  }

  struct Outgoing: Encodable, Sendable {
    var id: UUID
    var baseSeq: Int64
    var sealed: Data
  }

  struct PushResult: Decodable, Sendable {
    struct Accepted: Decodable, Sendable {
      var id: UUID
      var seq: Int64
    }

    var accepted: [Accepted]
    var conflicts: [Stored]
  }

  private struct Params: Codable {
    var memoryKib: UInt32
    var iterations: UInt32
    var parallelism: UInt32

    init(_ params: KdfParams) {
      memoryKib = params.memoryKib
      iterations = params.iterations
      parallelism = params.parallelism
    }

    var value: KdfParams {
      KdfParams(memoryKib: memoryKib, iterations: iterations, parallelism: parallelism)
    }
  }

  private struct NewAccount: Encodable {
    var email: String
    var salt: Data
    var params: Params
    var wrappedDataKey: Data
    var authKey: Data
  }

  private struct Email: Encodable {
    var email: String
  }

  private struct Challenge: Decodable {
    var salt: Data
    var params: Params
  }

  private struct SignIn: Encodable {
    var email: String
    var authKey: Data
  }

  private struct Token: Decodable {
    var token: String
  }

  private struct SignedIn: Decodable {
    var token: String
    var wrappedDataKey: Data
  }

  private struct Push: Encodable {
    var records: [Outgoing]
  }

  private struct Failure: Decodable {
    struct Detail: Decodable {
      var code: String
      var message: String
    }

    var error: Detail
  }

  private func send<Response: Decodable>(
    _ method: String,
    _ path: String,
    query: [URLQueryItem] = [],
    token: String? = nil,
    body: (some Encodable)? = String?.none
  ) async throws -> Response {
    let data = try await data(method, path, query: query, token: token, body: body)
    return try JSONDecoder().decode(Response.self, from: data)
  }

  private func data(
    _ method: String,
    _ path: String,
    query: [URLQueryItem] = [],
    token: String? = nil,
    body: (some Encodable)? = String?.none
  ) async throws -> Data {
    var url = server.appending(path: path)
    if !query.isEmpty { url.append(queryItems: query) }

    var request = URLRequest(url: url)
    request.httpMethod = method
    if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    if let body {
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = try JSONEncoder().encode(body)
    }

    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await session.data(for: request)
    } catch is URLError {
      throw SyncError.unreachable
    }

    let status = (response as! HTTPURLResponse).statusCode
    guard !(200..<300).contains(status) else { return data }
    switch status {
    case 401: throw SyncError.unauthorized
    case 409: throw SyncError.emailTaken
    default:
      let failure = try? JSONDecoder().decode(Failure.self, from: data)
      throw SyncError.rejected(failure?.error.message ?? "The server answered with status \(status).")
    }
  }
}

extension URLSession {
  /// Keeps nothing on disk, and gives up quickly: sync is retried later and must never leave a person waiting.
  static let sync: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 10
    return URLSession(configuration: configuration)
  }()
}
