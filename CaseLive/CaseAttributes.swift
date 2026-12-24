#if os(iOS) && !targetEnvironment(macCatalyst)
import ActivityKit
import Foundation

struct CaseAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let number: Int
        let start: Date
    }

    let caseID: UUID
}
#endif
