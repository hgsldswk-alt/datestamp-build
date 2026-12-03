import Foundation

enum Launch {
    static let freePeriod = false
    static let args = ProcessInfo.processInfo.arguments
    static let appStoreID = "__APP_STORE_ID__"
    #if DEBUG
    static let seed = args.contains("-seed")
    static let screenshots = seed && args.contains("-screenshots")
    #else
    static let seed = false
    static let screenshots = false
    #endif
}
