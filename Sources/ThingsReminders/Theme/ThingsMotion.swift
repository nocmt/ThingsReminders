import SwiftUI

enum ThingsMotion {
    static let hover = Animation.easeOut(duration: 0.13)
    static let selection = Animation.easeOut(duration: 0.17)
    static let section = Animation.spring(response: 0.30, dampingFraction: 0.88)
    static let emphasis = Animation.spring(response: 0.24, dampingFraction: 0.78)
}
