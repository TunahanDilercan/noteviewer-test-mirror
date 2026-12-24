import Core
import Foundation
import UIKit

/// Where the privacy policy is and who gets feedback, from `Config/Identifiers.xcconfig`.
/// What is not set there is not offered.
struct SupportContacts {
  let privacyPolicy: URL?
  let mail: FeedbackMail?
  let version: String

  @MainActor
  init(bundle: Bundle = .main) {
    func value(_ key: String) -> String {
      bundle.object(forInfoDictionaryKey: key) as? String ?? ""
    }
    let (policy, address) =
      UITestSupport.contacts ?? (value("PrivacyPolicyURL"), value("SupportEmail"))
    version = "\(value("CFBundleShortVersionString")) (\(value("CFBundleVersion")))"
    privacyPolicy = URL(string: policy).flatMap { $0.scheme == "https" ? $0 : nil }
    let device = UIDevice.current
    let mail = FeedbackMail(
      address: address, app: "\(String(localized: .Common.appName)) \(version)",
      system: "\(device.systemName) \(device.systemVersion)", device: Self.modelIdentifier)
    self.mail = mail.url == nil ? nil : mail
  }

  /// For example "iPad16,3": `UIDevice.model` says only "iPad".
  private static var modelIdentifier: String {
    var info = utsname()
    uname(&info)
    return withUnsafeBytes(of: &info.machine) { bytes in
      String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
  }
}
