/// What happens after a transcription, given the text and whether MyVoice may post Cmd+V.
struct PasteOutcome: Equatable {
    enum Action: Equatable {
        case paste
        case copyOnly
        case nothing
    }

    let action: Action
    let status: String
    let playsErrorSound: Bool
    let pasteBlocked: Bool

    static func decide(text: String, access: KeystrokeAccess.State) -> PasteOutcome {
        let blocked = access == .missing
        if text.isEmpty {
            return PasteOutcome(action: .nothing, status: "Ready", playsErrorSound: false, pasteBlocked: blocked)
        }
        if blocked {
            return PasteOutcome(action: .copyOnly, status: "Copied: press ⌘V to paste",
                                playsErrorSound: true, pasteBlocked: true)
        }
        return PasteOutcome(action: .paste, status: "Ready", playsErrorSound: false, pasteBlocked: false)
    }
}
