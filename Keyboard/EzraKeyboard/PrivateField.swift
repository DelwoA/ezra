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
        case .password, .newPassword, .oneTimeCode, .creditCardNumber, .creditCardSecurityCode,
            .creditCardType,
            .creditCardExpiration, .creditCardExpirationMonth, .creditCardExpirationYear, .creditCardName,
            .creditCardGivenName, .creditCardMiddleName, .creditCardFamilyName:
            return true
        default: return false
        }
    }

    /// Which keys the field gets. For a phone number iOS shows its own, so that one is only here in case it changes.
    var fieldKind: FieldKind {
        switch keyboardType ?? .default {
        case .URL: .address
        case .webSearch: .webSearch
        case .emailAddress: .mail
        case .twitter: .social
        case .numbersAndPunctuation: .numbers
        case .numberPad, .asciiCapableNumberPad: .digits(sign: nil)
        case .decimalPad: .digits(sign: Locale.current.decimalSeparator ?? ".")
        case .phonePad: .digits(sign: "+")
        case .default, .asciiCapable, .namePhonePad: .text
        @unknown default: .text
        }
    }

    /// Curly quotes and dashes where the app has not switched them off, and where they cannot break anything. A field for
    /// plain characters is for names, codes and commands, so there the app has to ask for them. Whether the field wants
    /// its words corrected says nothing about them.
    var smartPunctuation: SmartPunctuation {
        guard fieldKind.isProse, !isPrivate, !holdsNoWords else {
            return SmartPunctuation(hasQuotes: false, hasDashes: false)
        }
        if keyboardType == .asciiCapable {
            return SmartPunctuation(hasQuotes: smartQuotesType == .yes, hasDashes: smartDashesType == .yes)
        }
        return SmartPunctuation(hasQuotes: smartQuotesType != .no, hasDashes: smartDashesType != .no)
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
