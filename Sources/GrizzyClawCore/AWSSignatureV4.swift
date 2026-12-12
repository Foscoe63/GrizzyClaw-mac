import CryptoKit
import Foundation

/// IAM credentials for signing Bedrock (or other AWS) HTTP requests.
public struct AWSSigV4Credentials: Sendable, Equatable {
    public var accessKeyId: String
    public var secretAccessKey: String
    public var sessionToken: String?
    public var region: String
    public var service: String

    public init(
        accessKeyId: String,
        secretAccessKey: String,
        sessionToken: String? = nil,
        region: String,
        service: String = "bedrock"
    ) {
        self.accessKeyId = accessKeyId
        self.secretAccessKey = secretAccessKey
        self.sessionToken = sessionToken
        self.region = region
        self.service = service
    }
}

/// AWS Signature Version 4 for REST APIs (Bedrock OpenAI-compat `/openai/v1/chat/completions`).
public enum AWSSignatureV4 {
    public static func sign(
        request: inout URLRequest,
        credentials: AWSSigV4Credentials,
        date: Date = Date()
    ) {
        guard let url = request.url, let host = url.host else { return }
        let method = (request.httpMethod ?? "GET").uppercased()
        let amzDate = amzDateString(date)
        let dateStamp = String(amzDate.prefix(8))
        let payload = request.httpBody ?? Data()
        let payloadHash = hexSHA256(payload)

        request.setValue(host, forHTTPHeaderField: "Host")
        request.setValue(amzDate, forHTTPHeaderField: "X-Amz-Date")
        if let token = credentials.sessionToken, !token.isEmpty {
            request.setValue(token, forHTTPHeaderField: "X-Amz-Security-Token")
        }

        var headers: [(String, String)] = []
        if let all = request.allHTTPHeaderFields {
            for (k, v) in all {
                headers.append((k.lowercased(), v.trimmingCharacters(in: .whitespacesAndNewlines)))
            }
        }
        headers.sort { $0.0 < $1.0 }
        let signedHeaderNames = headers.map(\.0).joined(separator: ";")
        let canonicalHeaders = headers.map { "\($0.0):\($0.1)\n" }.joined()

        let canonicalURI = awsURIEncode(url.path.isEmpty ? "/" : url.path, path: true)
        let canonicalQuery = canonicalQueryString(url)
        let canonicalRequest = [
            method,
            canonicalURI,
            canonicalQuery,
            canonicalHeaders,
            signedHeaderNames,
            payloadHash,
        ].joined(separator: "\n")

        let scope = "\(dateStamp)/\(credentials.region)/\(credentials.service)/aws4_request"
        let stringToSign = [
            "AWS4-HMAC-SHA256",
            amzDate,
            scope,
            hexSHA256(Data(canonicalRequest.utf8)),
        ].joined(separator: "\n")

        let signingKey = derivedSigningKey(
            secret: credentials.secretAccessKey,
            dateStamp: dateStamp,
            region: credentials.region,
            service: credentials.service
        )
        let signature = hex(hmac(signingKey, Data(stringToSign.utf8)))
        let authorization =
            "AWS4-HMAC-SHA256 Credential=\(credentials.accessKeyId)/\(scope), SignedHeaders=\(signedHeaderNames), Signature=\(signature)"
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
    }

    public static func hexSHA256(_ data: Data) -> String {
        hex(Data(SHA256.hash(data: data)))
    }

    private static func derivedSigningKey(secret: String, dateStamp: String, region: String, service: String) -> Data {
        let kDate = hmac(Data("AWS4\(secret)".utf8), Data(dateStamp.utf8))
        let kRegion = hmac(kDate, Data(region.utf8))
        let kService = hmac(kRegion, Data(service.utf8))
        return hmac(kService, Data("aws4_request".utf8))
    }

    private static func hmac(_ key: Data, _ data: Data) -> Data {
        let symmetric = SymmetricKey(data: key)
        let mac = HMAC<SHA256>.authenticationCode(for: data, using: symmetric)
        return Data(mac)
    }

    private static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    private static func amzDateString(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return f.string(from: date)
    }

    private static func canonicalQueryString(_ url: URL) -> String {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems, !items.isEmpty else {
            return ""
        }
        var pairs: [(String, String)] = []
        pairs.reserveCapacity(items.count)
        for item in items {
            let name = awsURIEncode(item.name, path: false)
            let value = awsURIEncode(item.value ?? "", path: false)
            pairs.append((name, value))
        }
        pairs.sort { lhs, rhs in
            if lhs.0 == rhs.0 { return lhs.1 < rhs.1 }
            return lhs.0 < rhs.0
        }
        return pairs.map { pair in "\(pair.0)=\(pair.1)" }.joined(separator: "&")
    }

    /// AWS URI encode: unreserved stay, slash unencoded in paths.
    public static func awsURIEncode(_ value: String, path: Bool) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        if path { allowed.insert(charactersIn: "/") }
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
