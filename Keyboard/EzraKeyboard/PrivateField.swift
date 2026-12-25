import EzraFormatting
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

    /// Which letters the field wants as capitals. Addresses and passwords never do, whatever the app has left as it
    /// was.
    var capitals: Capitals {
        guard isSecureTextEntry != true, keyboardType != .URL, keyboardType != .emailAddress else {
            return .none
        }
        switch autocapitalizationType ?? .sentences {
        case .none: return .none
        case .words: return .words
        case .sentences: return .sentences
        case .allCharacters: return .all
        @unknown default: return .none
        }
    }
}
