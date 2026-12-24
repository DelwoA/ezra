import CoreGraphics
import EzraFormatting
import Testing

struct WideOfferTests {
    /// The bar without the clipboard, the microphone and the space around them.
    private func space(onPhone width: CGFloat) -> CGFloat { width - 111 }

    @Test func aLargePhoneKeepsTwoWordsAndASmallOneTheBestGuess() {
        #expect(WideOffer(wanted: 159, in: space(onPhone: 428)).wordCount == 2)
        #expect(WideOffer(wanted: 159, in: space(onPhone: 390)).wordCount == 2)
        #expect(WideOffer(wanted: 138, in: space(onPhone: 320)).wordCount == 1)
        #expect(WideOffer(wanted: 138, in: space(onPhone: 320)).width == 138)
    }

    @Test(arguments: [320, 375, 428, 926] as [CGFloat])
    func theLargestTextStillLeavesRoomForAWord(phone: CGFloat) {
        let space = space(onPhone: phone)
        let offer = WideOffer(wanted: 260, in: space)
        #expect(offer.width > 0)
        #expect((space - offer.width) / CGFloat(offer.wordCount) >= 56)
    }
}
