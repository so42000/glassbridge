import Foundation

public enum ReconnectPolicy {
    /// Seconds to wait before the next attempt after `failures` consecutive failures: 1, 2, 4, 8, 16, then 30.
    public static func delay(afterFailures failures: Int) -> Double {
        min(30, Double(1 << min(failures, 5)))
    }

    /// Addresses in try order; the address that last connected goes first.
    public static func addressOrder(_ addresses: [String], preferring preferred: String?) -> [String] {
        guard let preferred, addresses.contains(preferred) else { return addresses }
        return [preferred] + addresses.filter { $0 != preferred }
    }
}
