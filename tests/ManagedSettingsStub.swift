import Foundation

struct ApplicationToken: Codable, Hashable { var value: String }
typealias ActivityCategoryToken = String
typealias WebDomainToken = String
struct FamilyActivitySelection: Codable {
    var applicationTokens: Set<ApplicationToken> = []
    var categoryTokens: Set<ActivityCategoryToken> = []
    var webDomainTokens: Set<WebDomainToken> = []
}
enum CategoryPolicy<Token: Hashable>: Equatable {
    case specific(Set<ActivityCategoryToken>)
    case all(except: Set<Token>)
}
final class MockShieldSettings {
    var applications: Set<ApplicationToken>?
    var applicationCategories: CategoryPolicy<ApplicationToken>?
    var webDomains: Set<WebDomainToken>?
    var webDomainCategories: CategoryPolicy<WebDomainToken>?
}
final class MockApplicationSettings { var denyAppRemoval: Bool? }
final class MockSettingsStore {
    var shield = MockShieldSettings()
    var application = MockApplicationSettings()
    func clearAllSettings() { shield = MockShieldSettings(); application = MockApplicationSettings() }
}
/// Extension launch starts undetermined; reading this must not erase the shields.
enum AuthorizationStatus { case notDetermined, approved }
final class AuthorizationCenter {
    static let shared = AuthorizationCenter()
    var reads = 0
    var authorizationStatus: AuthorizationStatus { reads += 1; return .notDetermined }
}
