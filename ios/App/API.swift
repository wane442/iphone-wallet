import Foundation
import Security

struct Bucket: Codable, Identifiable {
    let name: String
    let total: Int
    var id: String { name }
}
struct Summary: Codable {
    let month: String
    let total, budget, remaining, today: Int
    let cards, categories, daily: [Bucket]
    let reviewCount, count: Int
}
struct Transaction: Codable, Identifiable {
    let eventId, occurredAt, card, merchant: String
    let amount: Int
    let kind, category: String
    var id: String { eventId }
    var refund: Bool { kind == "refund" }
}
struct Review: Codable, Identifiable {
    let eventId, occurredAt, app, reason, raw: String
    var id: String { eventId }
}
struct MonthData: Codable {
    let summary: Summary
    let transactions: [Transaction]
    let review: [Review]
}
struct EntryInput: Encodable {
    var card, merchant: String
    var amount: Int
    var kind, occurredAt, category: String
    var eventId: String? = nil
}
enum APIError: LocalizedError {
    case invalidURL, unauthorized, response(Int), noData, keychain(OSStatus)
    var errorDescription: String? {
        switch self {
        case .invalidURL: return "HTTPS 서버 주소를 확인하세요."
        case .unauthorized: return "관리자 인증키가 올바르지 않습니다."
        case .response(let code): return "서버 응답 오류 (\(code))"
        case .noData: return "서버에 연결할 수 없습니다."
        case .keychain(let code): return "인증키 저장 오류 (\(code))"
        }
    }
}
enum Secrets {
    static let service = "kr.wane.finance.config"
    static func read() -> String {
        let query: [String: Any] = [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:"admin",kSecReturnData as String:true,kSecMatchLimit as String:kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary,&result) == errSecSuccess,let data=result as? Data else { return "" }
        return String(data:data,encoding:.utf8) ?? ""
    }
    static func save(_ token: String) throws {
        let query: [String:Any] = [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:"admin"]
        if token.isEmpty {
            let status=SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw APIError.keychain(status) }
            return
        }
        let attrs: [String:Any] = [kSecValueData as String:Data(token.utf8),kSecAttrAccessible as String:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status=SecItemUpdate(query as CFDictionary,attrs as CFDictionary)
        if status == errSecItemNotFound {
            status=SecItemAdd(query.merging(attrs){_,new in new} as CFDictionary,nil)
        }
        guard status == errSecSuccess else { throw APIError.keychain(status) }
    }
}
struct FinanceAPI {
    let base: String
    let token: String
    private func url(_ path:String) throws -> URL {
        guard let u=URL(string:base.trimmingCharacters(in:CharacterSet(charactersIn:"/"))+path),u.scheme=="https",u.host != nil,u.user == nil,u.password == nil else { throw APIError.invalidURL }
        return u
    }
    func request(_ path:String, method:String="GET", data:Data?=nil) async throws -> Data {
        var r=URLRequest(url:try url(path),cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:20)
        r.httpMethod=method
        r.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
        if let data {r.httpBody=data;r.setValue("application/json",forHTTPHeaderField:"Content-Type")}
        let (d,response)=try await URLSession.shared.data(for:r)
        guard let response=response as? HTTPURLResponse else {throw APIError.noData}
        if response.statusCode==401 {throw APIError.unauthorized}
        guard (200..<300).contains(response.statusCode) else {throw APIError.response(response.statusCode)}
        return d
    }
    func load(month:String) async throws -> MonthData {
        let d=try await request("/v1/month?month="+month)
        let decoder=JSONDecoder();decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(MonthData.self,from:d)
    }
    func save(entry:EntryInput,id:String?) async throws {
        let enc=JSONEncoder(); enc.keyEncodingStrategy = .convertToSnakeCase
        _ = try await request(id.map{"/v1/entries/"+$0} ?? "/v1/manual",method:id == nil ? "POST" : "PUT",data:enc.encode(entry))
    }
    func ignore(id:String) async throws {
        _ = try await request("/v1/entries/"+id+"/ignore",method:"POST",data:Data("{\"reason\":\"사용자 제외\"}".utf8))
    }
    func budget(month:String,amount:Int) async throws {
        _ = try await request("/v1/budget/"+month,method:"PUT",data:JSONEncoder().encode(["amount":amount]))
    }
}
func koreanMonth(_ date:Date = Date()) -> String {
    let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX"); f.timeZone=TimeZone(identifier:"Asia/Seoul"); f.dateFormat="yyyy-MM"; return f.string(from:date)
}
