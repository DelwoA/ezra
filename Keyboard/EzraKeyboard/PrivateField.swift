import UIKit

extension UITextDocumentProxy {
    /// Whether the field says that it is for a password, a code or a card. The clipboard history then adds nothing by
    /// itself.
    ///
    /// Many such fields say nothing, and in a hidden password field iOS shows its own keyboard. So no text for the user
    /// may promise that Ezra knows them.
    var isPrivate: Bool {
        if isSecureTextEntry == true { return true }
        switch textContentType {
        case .password, .newPassword, .oneTimeCode, .creditCardNumber, .creditCardSecurityCode: return true
        default: return false
        }
    }
}
