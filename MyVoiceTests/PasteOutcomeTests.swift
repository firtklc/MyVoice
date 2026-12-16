import Testing
@testable import MyVoice

struct PasteOutcomeTests {
    @Test func textWithAccessPastes() {
        let o = PasteOutcome.decide(text: "hello", access: .granted)
        #expect(o.action == .paste)
        #expect(o.status == "Ready")
        #expect(o.playsErrorSound == false)
        #expect(o.pasteBlocked == false)
    }

    @Test func textWithoutAccessOnlyCopiesAndSaysSo() {
        let o = PasteOutcome.decide(text: "hello", access: .missing)
        #expect(o.action == .copyOnly)
        #expect(o.status == "Copied: press ⌘V to paste")
        #expect(o.playsErrorSound == true)
        #expect(o.pasteBlocked == true)
    }

    /// Nothing was said: touch neither the clipboard nor the speaker, but keep the
    /// menu's blocked state current.
    @Test func emptyTextWithoutAccessDoesNothingButStaysBlocked() {
        let o = PasteOutcome.decide(text: "", access: .missing)
        #expect(o.action == .nothing)
        #expect(o.status == "Ready")
        #expect(o.playsErrorSound == false)
        #expect(o.pasteBlocked == true)
    }

    @Test func emptyTextWithAccessDoesNothing() {
        let o = PasteOutcome.decide(text: "", access: .granted)
        #expect(o.action == .nothing)
        #expect(o.pasteBlocked == false)
    }
}
