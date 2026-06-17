import Foundation

enum FlavourTagCloudPreference {
    // AppStorage shares this display preference between Settings and every stats/home placement.
    // The underlying flavour tags still exist and filtering still works when the cloud is hidden.
    static let storageKey = "showFlavourTagCloud"
}
