@preconcurrency import Foundation
import Darwin

struct PDFDownloadProgress: Equatable, Sendable {
    var receivedBytes: Int64
    var expectedBytes: Int64?

    var fractionCompleted: Double? {
        guard let expectedBytes, expectedBytes > 0 else { return nil }
        return min(1, max(0, Double(receivedBytes) / Double(expectedBytes)))
    }
}

struct PDFDownloadedFile: Equatable, Sendable {
    /// An owned temporary file. The caller must move it into Application
    /// Support or delete it when the provisional import is discarded.
    var temporaryFileURL: URL
    var requestedURL: URL
    var finalURL: URL
    var suggestedFilename: String
    var mimeType: String?
    var byteCount: Int64
}

typealias PDFDownloadProgressHandler = @Sendable (PDFDownloadProgress) async -> Void

enum PDFDownloadError: Error, Equatable, Sendable {
    case invalidURL
    case insecureURL
    case unsafeRedirect(String)
    case tooManyRedirects
    case authenticationRequired
    case httpStatus(Int)
    case htmlResponse
    case notPDF
    case responseTooLarge(actualBytes: Int64, limitBytes: Int64)
    case invalidResponse
    case temporaryStorage(String)
    case network(String)
    case cancelled
}

extension PDFDownloadError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Enter a complete link to a PDF."
        case .insecureURL:
            return "PDF links must use HTTPS."
        case .unsafeRedirect(let destination):
            return "The PDF link redirected to an unsafe address: \(destination)"
        case .tooManyRedirects:
            return "The PDF link redirected too many times."
        case .authenticationRequired:
            return "This PDF requires a sign-in. Download it in your browser, then attach the file to Skim."
        case .httpStatus(let status):
            return "The PDF server returned HTTP \(status)."
        case .htmlResponse:
            return "That link opened a web page instead of a PDF. Download the PDF, then attach it to Skim."
        case .notPDF:
            return "The downloaded file does not appear to be a PDF."
        case .responseTooLarge(let actual, let limit):
            return "The download is \(Self.formatBytes(actual)); Skim's PDF limit is \(Self.formatBytes(limit))."
        case .invalidResponse:
            return "The PDF server returned an invalid response."
        case .temporaryStorage(let detail):
            return "Skim could not store the PDF download. \(detail)"
        case .network(let detail):
            return "The PDF could not be downloaded. \(detail)"
        case .cancelled:
            return "PDF download was cancelled."
        }
    }

    private static func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// Downloads only direct, public HTTPS PDFs. The session is ephemeral, has no
/// cookie or credential store, and writes incrementally to a private temp file.
actor PDFDownloadService {
    struct Configuration: Sendable {
        var maximumBytes = PDFImportLimits.maximumFileSizeBytes
        var maximumRedirects = 10
        var requestTimeout: TimeInterval = 60
        var resourceTimeout: TimeInterval = 5 * 60

        static let standard = Configuration()
    }

    private let configuration: Configuration

    init(configuration: Configuration = .standard) {
        self.configuration = configuration
    }

    func download(
        from requestedURL: URL,
        progress: PDFDownloadProgressHandler? = nil
    ) async throws -> PDFDownloadedFile {
        do {
            try Task.checkCancellation()
            try Self.validateRemoteURL(requestedURL)

            let redirectState = PDFRedirectState(maximumRedirects: configuration.maximumRedirects)
            let redirectDelegate = PDFRedirectDelegate(state: redirectState)
            let sessionConfiguration = URLSessionConfiguration.ephemeral
            sessionConfiguration.httpCookieStorage = nil
            sessionConfiguration.urlCredentialStorage = nil
            sessionConfiguration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            sessionConfiguration.timeoutIntervalForRequest = configuration.requestTimeout
            sessionConfiguration.timeoutIntervalForResource = configuration.resourceTimeout
            sessionConfiguration.waitsForConnectivity = false
            sessionConfiguration.httpShouldSetCookies = false
            let session = URLSession(
                configuration: sessionConfiguration,
                delegate: redirectDelegate,
                delegateQueue: nil)
            defer { session.invalidateAndCancel() }

            var request = URLRequest(url: requestedURL)
            request.httpMethod = "GET"
            request.timeoutInterval = configuration.requestTimeout
            request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            request.setValue(
                "application/pdf, application/octet-stream;q=0.8",
                forHTTPHeaderField: "Accept")

            let (bytes, response): (URLSession.AsyncBytes, URLResponse)
            do {
                (bytes, response) = try await session.bytes(for: request)
            } catch is CancellationError {
                throw PDFDownloadError.cancelled
            } catch {
                if let redirectFailure = redirectState.currentFailure {
                    throw redirectFailure
                }
                throw PDFDownloadError.network(error.localizedDescription)
            }

            if let redirectFailure = redirectState.currentFailure {
                throw redirectFailure
            }
            guard let http = response as? HTTPURLResponse,
                  let finalURL = http.url else {
                throw PDFDownloadError.invalidResponse
            }
            try Self.validateRemoteURL(finalURL)

            switch http.statusCode {
            case 200...299:
                break
            case 401, 403:
                throw PDFDownloadError.authenticationRequired
            default:
                throw PDFDownloadError.httpStatus(http.statusCode)
            }

            let mimeType = http.mimeType?.lowercased()
            if Self.isHTMLMIMEType(mimeType) {
                throw PDFDownloadError.htmlResponse
            }
            let expected = response.expectedContentLength > 0
                ? response.expectedContentLength
                : nil
            if let expected, expected > configuration.maximumBytes {
                throw PDFDownloadError.responseTooLarge(
                    actualBytes: expected,
                    limitBytes: configuration.maximumBytes)
            }

            let temporaryURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("skim-pdf-\(UUID().uuidString)")
                .appendingPathExtension("pdf")
            guard FileManager.default.createFile(
                atPath: temporaryURL.path,
                contents: nil,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            else {
                throw PDFDownloadError.temporaryStorage("A temporary file could not be created.")
            }

            var shouldDeleteTemporaryFile = true
            defer {
                if shouldDeleteTemporaryFile {
                    try? FileManager.default.removeItem(at: temporaryURL)
                }
            }
            let handle: FileHandle
            do {
                handle = try FileHandle(forWritingTo: temporaryURL)
            } catch {
                throw PDFDownloadError.temporaryStorage(error.localizedDescription)
            }
            defer { try? handle.close() }

            var prefix = Data()
            prefix.reserveCapacity(1_024)
            var writeBuffer = Data()
            writeBuffer.reserveCapacity(64 * 1_024)
            var received: Int64 = 0
            var lastReported: Int64 = 0

            do {
                for try await byte in bytes {
                    try Task.checkCancellation()
                    received += 1
                    guard received <= configuration.maximumBytes else {
                        throw PDFDownloadError.responseTooLarge(
                            actualBytes: received,
                            limitBytes: configuration.maximumBytes)
                    }
                    if prefix.count < 1_024 { prefix.append(byte) }
                    writeBuffer.append(byte)
                    if writeBuffer.count >= 64 * 1_024 {
                        do {
                            try handle.write(contentsOf: writeBuffer)
                        } catch {
                            throw PDFDownloadError.temporaryStorage(error.localizedDescription)
                        }
                        writeBuffer.removeAll(keepingCapacity: true)
                    }
                    if received - lastReported >= 256 * 1_024 {
                        lastReported = received
                        await progress?(PDFDownloadProgress(
                            receivedBytes: received,
                            expectedBytes: expected))
                    }
                }
                if !writeBuffer.isEmpty {
                    do {
                        try handle.write(contentsOf: writeBuffer)
                    } catch {
                        throw PDFDownloadError.temporaryStorage(error.localizedDescription)
                    }
                }
                do {
                    try handle.synchronize()
                } catch {
                    throw PDFDownloadError.temporaryStorage(error.localizedDescription)
                }
            } catch is CancellationError {
                throw PDFDownloadError.cancelled
            } catch let error as PDFDownloadError {
                throw error
            } catch {
                throw PDFDownloadError.network(error.localizedDescription)
            }

            guard received > 0 else { throw PDFDownloadError.notPDF }
            if Self.looksLikeHTML(prefix) { throw PDFDownloadError.htmlResponse }
            let hasSignature = prefix.range(of: Data("%PDF-".utf8)) != nil
            let declaresPDF = Self.isPDFMIMEType(mimeType)
            guard hasSignature || declaresPDF else { throw PDFDownloadError.notPDF }

            await progress?(PDFDownloadProgress(
                receivedBytes: received,
                expectedBytes: expected))
            shouldDeleteTemporaryFile = false
            return PDFDownloadedFile(
                temporaryFileURL: temporaryURL,
                requestedURL: Self.redactedForStorage(requestedURL),
                finalURL: Self.redactedForStorage(finalURL),
                suggestedFilename: Self.safeFilename(
                    http.value(forHTTPHeaderField: "Content-Disposition")?
                        .localizedCaseInsensitiveContains("filename") == true
                        ? response.suggestedFilename
                        : nil),
                mimeType: mimeType,
                byteCount: received)
        } catch is CancellationError {
            throw PDFDownloadError.cancelled
        }
    }

    static func validateRemoteURL(_ url: URL) throws {
        guard let scheme = url.scheme?.lowercased(), url.host != nil else {
            throw PDFDownloadError.invalidURL
        }
        guard scheme == "https" else { throw PDFDownloadError.insecureURL }
        guard url.user == nil, url.password == nil else {
            throw PDFDownloadError.authenticationRequired
        }
        guard let host = url.host, !Self.isLocalOrReservedHost(host) else {
            throw PDFDownloadError.unsafeRedirect(Self.safeDestinationLabel(for: url))
        }
        switch Self.resolvedHostSafety(host) {
        case .publicOnly:
            break
        case .containsReservedAddress:
            throw PDFDownloadError.unsafeRedirect(Self.safeDestinationLabel(for: url))
        case .unresolved:
            throw PDFDownloadError.network("The PDF host could not be resolved safely.")
        }
    }

    /// Persist only the HTTPS origin. Paths can contain capability tokens just
    /// as readily as queries, so none of the request target survives in the
    /// local SQLite library. Invalid input collapses to a constant safe origin;
    /// it is never returned verbatim as a fallback.
    static func redactedForStorage(_ url: URL) -> URL {
        let fallback = URL(string: "https://redacted.invalid")!
        guard let source = URLComponents(url: url, resolvingAgainstBaseURL: false),
              source.scheme?.lowercased() == "https",
              let host = source.host,
              !host.isEmpty else { return fallback }
        var origin = URLComponents()
        origin.scheme = "https"
        origin.host = host
        origin.port = source.port
        return origin.url ?? fallback
    }

    fileprivate static func safeDestinationLabel(for url: URL) -> String {
        url.host.map { "https://\($0)" } ?? "unknown destination"
    }

    fileprivate static func isLocalOrReservedHost(_ rawHost: String) -> Bool {
        let host = rawHost.lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: ".[]"))
        if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local") {
            return true
        }
        let octets = host.split(separator: ".", omittingEmptySubsequences: false)
            .compactMap { UInt8($0) }
        if octets.count == 4 {
            let a = octets[0], b = octets[1], c = octets[2]
            return a == 0 || a == 10 || a == 127 || a >= 224
                || (a == 100 && (64...127).contains(b))
                || (a == 169 && b == 254)
                || (a == 172 && (16...31).contains(b))
                || (a == 192 && (b == 168 || (b == 0 && (c == 0 || c == 2))))
                || (a == 198 && (b == 18 || b == 19 || (b == 51 && c == 100)))
                || (a == 203 && b == 0 && c == 113)
        }
        if host.contains(":") {
            return host == "::" || host == "::1"
                || host.hasPrefix("fc") || host.hasPrefix("fd")
                || host.hasPrefix("fe8") || host.hasPrefix("fe9")
                || host.hasPrefix("fea") || host.hasPrefix("feb")
                || host.hasPrefix("fec") || host.hasPrefix("fed")
                || host.hasPrefix("fee") || host.hasPrefix("fef")
                || host.hasPrefix("ff") || host.hasPrefix("100:")
                || host.hasPrefix("64:ff9b:1:")
                || host.hasPrefix("2001:db8")
                || host.hasPrefix("2001:2:")
        }
        return false
    }

    fileprivate enum ResolvedHostSafety {
        case publicOnly
        case containsReservedAddress
        case unresolved
    }

    /// Resolve every destination before URLSession reaches it. Hostname spelling
    /// checks alone miss integer/octal IPv4 forms, IPv4-mapped IPv6, and public
    /// names that resolve into the device's private network. Rejecting a host if
    /// *any* answer is special-use also avoids happy-eyeballs falling back to an
    /// address that was not intended to be reachable by the importer.
    fileprivate static func resolvedHostSafety(_ host: String) -> ResolvedHostSafety {
        var hints = addrinfo()
        hints.ai_flags = AI_ADDRCONFIG
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_protocol = IPPROTO_TCP

        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else {
            return .unresolved
        }
        defer { freeaddrinfo(first) }

        var foundAddress = false
        var cursor: UnsafeMutablePointer<addrinfo>? = first
        while let current = cursor {
            defer { cursor = current.pointee.ai_next }
            guard let socketAddress = current.pointee.ai_addr else { continue }
            switch current.pointee.ai_family {
            case AF_INET:
                foundAddress = true
                let address = socketAddress.withMemoryRebound(
                    to: sockaddr_in.self,
                    capacity: 1) { $0.pointee.sin_addr.s_addr }
                if isReservedIPv4(UInt32(bigEndian: address)) {
                    return .containsReservedAddress
                }
            case AF_INET6:
                foundAddress = true
                let address = socketAddress.withMemoryRebound(
                    to: sockaddr_in6.self,
                    capacity: 1) { $0.pointee.sin6_addr }
                let bytes = withUnsafeBytes(of: address) { Array($0.prefix(16)) }
                if isReservedIPv6(bytes) {
                    return .containsReservedAddress
                }
            default:
                continue
            }
        }
        return foundAddress ? .publicOnly : .unresolved
    }

    private static func isReservedIPv4(_ value: UInt32) -> Bool {
        let a = UInt8((value >> 24) & 0xff)
        let b = UInt8((value >> 16) & 0xff)
        let c = UInt8((value >> 8) & 0xff)
        return a == 0 || a == 10 || a == 127 || a >= 224
            || (a == 100 && (64...127).contains(b))
            || (a == 169 && b == 254)
            || (a == 172 && (16...31).contains(b))
            || (a == 192 && b == 0 && c == 0)
            || (a == 192 && b == 0 && c == 2)
            || (a == 192 && b == 168)
            || (a == 198 && (b == 18 || b == 19))
            || (a == 198 && b == 51 && c == 100)
            || (a == 203 && b == 0 && c == 113)
    }

    private static func isReservedIPv6(_ bytes: [UInt8]) -> Bool {
        guard bytes.count == 16 else { return true }
        let allZero = bytes.allSatisfy { $0 == 0 }
        let loopback = bytes.dropLast().allSatisfy { $0 == 0 } && bytes.last == 1
        let uniqueLocal = bytes[0] & 0xfe == 0xfc
        let linkLocal = bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80
        let deprecatedSiteLocal = bytes[0] == 0xfe && bytes[1] & 0xc0 == 0xc0
        let multicast = bytes[0] == 0xff
        let documentation = bytes[0...3].elementsEqual([0x20, 0x01, 0x0d, 0xb8])
        let discardOnly = bytes[0...7].elementsEqual([0x01, 0x00, 0, 0, 0, 0, 0, 0])
        let localNAT64 = bytes[0...5].elementsEqual([0x00, 0x64, 0xff, 0x9b, 0x00, 0x01])
        let benchmarking = bytes[0...5].elementsEqual([0x20, 0x01, 0x00, 0x02, 0, 0])
        let teredo = bytes[0...3].elementsEqual([0x20, 0x01, 0, 0])
        let orchid = bytes[0] == 0x20 && bytes[1] == 0x01
            && bytes[2] == 0
            && (bytes[3] & 0xf0 == 0x10 || bytes[3] & 0xf0 == 0x20)
        let compatibleIPv4 = bytes[0..<12].allSatisfy { $0 == 0 }
        let mappedIPv4 = bytes[0..<10].allSatisfy { $0 == 0 }
            && bytes[10] == 0xff && bytes[11] == 0xff
        if mappedIPv4 {
            let value = UInt32(bytes[12]) << 24
                | UInt32(bytes[13]) << 16
                | UInt32(bytes[14]) << 8
                | UInt32(bytes[15])
            return isReservedIPv4(value)
        }
        let wellKnownNAT64 = bytes[0...11].elementsEqual([
            0x00, 0x64, 0xff, 0x9b, 0, 0, 0, 0, 0, 0, 0, 0,
        ])
        if wellKnownNAT64 {
            let value = UInt32(bytes[12]) << 24
                | UInt32(bytes[13]) << 16
                | UInt32(bytes[14]) << 8
                | UInt32(bytes[15])
            if isReservedIPv4(value) { return true }
        }
        let sixToFour = bytes[0] == 0x20 && bytes[1] == 0x02
        if sixToFour {
            let value = UInt32(bytes[2]) << 24
                | UInt32(bytes[3]) << 16
                | UInt32(bytes[4]) << 8
                | UInt32(bytes[5])
            if isReservedIPv4(value) { return true }
        }
        return allZero || loopback || compatibleIPv4
            || uniqueLocal || linkLocal || deprecatedSiteLocal || multicast
            || documentation || discardOnly || localNAT64 || benchmarking
            || teredo || orchid
    }

    private static func isPDFMIMEType(_ mimeType: String?) -> Bool {
        mimeType == "application/pdf" || mimeType == "application/x-pdf"
    }

    private static func isHTMLMIMEType(_ mimeType: String?) -> Bool {
        mimeType == "text/html" || mimeType == "application/xhtml+xml"
    }

    private static func looksLikeHTML(_ data: Data) -> Bool {
        guard let text = String(data: data.prefix(1_024), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() else { return false }
        return text.hasPrefix("<!doctype html")
            || text.hasPrefix("<html")
            || text.hasPrefix("<head")
            || text.hasPrefix("<body")
    }

    private static func safeFilename(_ suggested: String?) -> String {
        var candidate = suggested?.trimmingCharacters(in: .whitespacesAndNewlines)
        if candidate?.isEmpty != false { candidate = "Imported PDF.pdf" }
        let invalid = CharacterSet(charactersIn: "/\\:\0")
        candidate = candidate?.components(separatedBy: invalid).joined(separator: "-")
        candidate = candidate?.components(separatedBy: .controlCharacters).joined()
        if candidate?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
            candidate = "Imported PDF.pdf"
        }
        candidate = candidate.map { String($0.prefix(240)) }
        if candidate?.lowercased().hasSuffix(".pdf") != true {
            candidate?.append(".pdf")
        }
        return candidate ?? "Imported PDF.pdf"
    }
}

// MARK: - Redirect policy

private final class PDFRedirectState: @unchecked Sendable {
    let maximumRedirects: Int
    private let lock = NSLock()
    private var count = 0
    private var failure: PDFDownloadError?

    init(maximumRedirects: Int) {
        self.maximumRedirects = maximumRedirects
    }

    var currentFailure: PDFDownloadError? {
        lock.lock()
        defer { lock.unlock() }
        return failure
    }

    func permits(_ request: URLRequest) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        guard count <= maximumRedirects else {
            failure = .tooManyRedirects
            return false
        }
        guard let url = request.url,
              url.scheme?.lowercased() == "https",
              let host = url.host,
              url.user == nil,
              url.password == nil,
              !PDFDownloadService.isLocalOrReservedHost(host) else {
            failure = .unsafeRedirect(
                request.url.map(PDFDownloadService.safeDestinationLabel(for:))
                    ?? "unknown destination")
            return false
        }
        switch PDFDownloadService.resolvedHostSafety(host) {
        case .publicOnly:
            return true
        case .containsReservedAddress:
            failure = .unsafeRedirect(PDFDownloadService.safeDestinationLabel(for: url))
        case .unresolved:
            failure = .network("The redirected PDF host could not be resolved safely.")
        }
        return false
    }
}

private final class PDFRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let state: PDFRedirectState

    init(state: PDFRedirectState) {
        self.state = state
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(state.permits(request) ? request : nil)
    }
}
