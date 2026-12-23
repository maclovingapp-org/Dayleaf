import AppKit
import DayleafCore
import SwiftUI

/// Shown while the journal is locked. Nothing of the journal is visible here.
struct LockView: View {
    @Environment(AppModel.self) private var model
    @State private var passphrase = ""
    @State private var usingRecovery = false
    @State private var recoveryKey = ""
    @State private var newPassphrase = ""
    @State private var shake = false
    @FocusState private var focus: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Field { case passphrase, recovery, newPassphrase }

    var body: some View {
        VStack(spacing: DS.Space.xl) {
            Spacer()
            Glyph(.leaf, size: 44, color: .leafText, weight: 1.2)
            VStack(spacing: DS.Space.s) {
                Text(usingRecovery ? "Use your recovery key" : "Dayleaf is locked")
                    .type(.display).foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(usingRecovery ? "Enter the recovery key you saved when you set up Dayleaf, then choose a new passphrase."
                     : "Enter your passphrase to open your journal.")
                    .type(.ui).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: DS.Space.m) {
                if usingRecovery {
                    TextField("XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX", text: $recoveryKey, prompt: Text("XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX").foregroundStyle(Color.ink3))
                        .focused($focus, equals: .recovery)
                        .fieldChrome(focused: focus == .recovery)
                        .accessibilityLabel("Recovery key")
                    SecureField("New passphrase, at least 8 characters", text: $newPassphrase, prompt: Text("New passphrase, at least 8 characters").foregroundStyle(Color.ink3))
                        .focused($focus, equals: .newPassphrase)
                        .fieldChrome(focused: focus == .newPassphrase)
                        .onSubmit(submit)
                        .accessibilityLabel("New passphrase")
                } else {
                    SecureField("Passphrase", text: $passphrase, prompt: Text("Passphrase").foregroundStyle(Color.ink3))
                        .focused($focus, equals: .passphrase)
                        .fieldChrome(focused: focus == .passphrase, error: model.unlockError != nil)
                        .onSubmit(submit)
                        .accessibilityLabel("Passphrase")
                }
                if let error = model.unlockError {
                    NoticeLine(text: error, tone: .error)
                }
                HStack {
                    if model.settings.useTouchID && !usingRecovery {
                        Button {
                            Task { await model.unlockWithTouchID() }
                        } label: {
                            HStack(spacing: DS.Space.s) {
                                Glyph(.fingerprint, size: 15, color: .ink)
                                Text("Touch ID")
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                    Spacer()
                    Button(usingRecovery ? "Open and Set Passphrase" : "Unlock", action: submit)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.phase == .unlocking || (usingRecovery ? recoveryKey.isEmpty || newPassphrase.count < 8 : passphrase.isEmpty))
                }
                if model.phase == .unlocking {
                    Text("Opening…").type(.small).foregroundStyle(Color.ink2)
                }
            }
            .frame(width: 380)
            .offset(x: shake ? -8 : 0)
            Button(usingRecovery ? "Use my passphrase instead" : "Forgot your passphrase?") {
                usingRecovery.toggle()
                model.unlockError = nil
                focus = usingRecovery ? .recovery : .passphrase
            }
            .buttonStyle(.borderless)
            Spacer()
            HStack(spacing: DS.Space.s) {
                Glyph(.quick, size: 13, color: .ink2)
                Text("You can still write a quick note with \(model.settings.quickEntryShortcut.display). It joins your journal when you unlock.")
                    .type(.small).foregroundStyle(Color.ink2)
            }
            .padding(.bottom, DS.Space.xl)
        }
        .padding(.horizontal, DS.Space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            focus = .passphrase
            #if DEBUG
            LaunchProbe.mark("passphrase-field")
            #endif
        }
        .onChange(of: model.unlockError) { _, error in
            guard error != nil, !reduceMotion else { return }
            withAnimation(.spring(duration: 0.12, bounce: 0.6).repeatCount(3, autoreverses: true)) { shake = true }
            Task {
                try? await Task.sleep(for: .milliseconds(360))
                shake = false
            }
            passphrase = ""
        }
    }

    private func submit() {
        if usingRecovery {
            Task {
                if await model.unlock(recoveryKey: recoveryKey, newPassphrase: newPassphrase) {
                    recoveryKey = ""
                    newPassphrase = ""
                    model.notice = "Your new passphrase is set. Your recovery key still works."
                }
            }
        } else {
            let text = passphrase
            Task { await model.unlock(passphrase: text) }
        }
    }
}

/// First run: choose a passphrase, store the recovery key, optionally turn on Touch ID.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @State private var step = Step.passphrase
    @State private var passphrase = ""
    @State private var confirm = ""
    @State private var recovery = ""
    @State private var stored = false
    @State private var working = false
    @State private var error: String?
    @FocusState private var focus: Int?

    enum Step { case passphrase, recovery, touchID }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.xl) {
            Spacer()
            HStack(spacing: DS.Space.s) {
                ForEach(0..<3) { i in
                    Capsule(style: .circular).fill(i <= stepIndex ? Color.leaf : Color.rule).frame(width: 28, height: 4)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(stepIndex + 1) of 3")
            switch step {
            case .passphrase: passphraseStep
            case .recovery: recoveryStep
            case .touchID: touchIDStep
            }
            Spacer()
        }
        .frame(width: 460)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { focus = 0 }
    }

    private var stepIndex: Int {
        switch step {
        case .passphrase: 0
        case .recovery: 1
        case .touchID: 2
        }
    }

    private var passphraseStep: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            Text("Choose a passphrase").type(.display).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            Text("Dayleaf encrypts everything you write with it. Use a few words that you’ll remember and nobody would guess.")
                .type(.ui).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
            SecureField("Passphrase, at least 8 characters", text: $passphrase, prompt: Text("Passphrase, at least 8 characters").foregroundStyle(Color.ink3))
                .focused($focus, equals: 0)
                .fieldChrome(focused: focus == 0)
                .accessibilityLabel("Passphrase")
            SecureField("The same passphrase again", text: $confirm, prompt: Text("The same passphrase again").foregroundStyle(Color.ink3))
                .focused($focus, equals: 1)
                .fieldChrome(focused: focus == 1, error: !confirm.isEmpty && confirm != passphrase && confirm.count >= passphrase.count)
                .onSubmit(createLibrary)
                .accessibilityLabel("Confirm passphrase")
            Text(strengthText).type(.small).foregroundStyle(Color.ink2)
            NoticeLine(text: "If you forget this passphrase and lose your recovery key, nobody can open your journal, not even Macloving.",
                       tone: .warning)
            if let error { NoticeLine(text: error, tone: .error) }
            HStack {
                Spacer()
                Button(working ? "Creating…" : "Continue", action: createLibrary)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(working || passphrase.count < 8 || confirm != passphrase)
            }
        }
    }

    private var strengthText: String {
        let words = passphrase.split(whereSeparator: { $0 == " " || $0 == "-" }).count
        if passphrase.isEmpty { return "Longer is stronger. Four ordinary words make a good passphrase." }
        if passphrase.count < 8 { return "\(8 - passphrase.count) more characters to go." }
        if passphrase.count >= 20 || words >= 4 { return "Strong." }
        if passphrase.count >= 12 { return "Good. A few more words make it stronger." }
        return "Acceptable. Longer would be stronger."
    }

    private var recoveryStep: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            Text("Save your recovery key").type(.display).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            Text("It opens your journal if you forget your passphrase. Keep it somewhere safe outside this Mac: printed, or in a password manager. Dayleaf shows it only now.")
                .type(.ui).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
            RecoveryKeyBox(key: recovery)
            HStack(spacing: DS.Space.s) {
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(recovery, forType: .string)
                    model.notice = "Recovery key copied. Paste it somewhere safe, then clear your clipboard."
                }
                .buttonStyle(.bordered)
                Button("Save as File…") { RecoveryKeyActions.save(recovery) }
                    .buttonStyle(.bordered)
                Button("Print…") { RecoveryKeyActions.print(recovery) }
                    .buttonStyle(.bordered)
            }
            Toggle("I’ve stored my recovery key somewhere safe", isOn: $stored)
                .toggleStyle(LeafCheckboxStyle())
            HStack {
                Spacer()
                Button("Continue") {
                    step = BiometricUnlock.isAvailable ? .touchID : .touchID
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!stored)
            }
        }
    }

    private var touchIDStep: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            Text("Unlock with Touch ID?").type(.display).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            Text("Dayleaf can keep its key in your Mac’s Keychain, released only to your fingerprint. Your passphrase always works too.")
                .type(.ui).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
            if let reason = BiometricUnlock.unavailableReason {
                NoticeLine(text: reason)
            }
            if let error { NoticeLine(text: error, tone: .error) }
            HStack {
                Spacer()
                Button("Not Now") { finish(touchID: false) }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)
                Button("Use Touch ID") { finish(touchID: true) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!BiometricUnlock.isAvailable)
            }
        }
    }

    private func createLibrary() {
        guard passphrase.count >= 8, passphrase == confirm, !working else { return }
        working = true
        error = nil
        Task {
            do {
                recovery = try await model.createLibrary(passphrase: passphrase)
                passphrase = ""
                confirm = ""
                step = .recovery
            } catch {
                self.error = "Dayleaf couldn’t create its journal folder."
            }
            working = false
        }
    }

    private func finish(touchID: Bool) {
        Task {
            if touchID, let library = model.library {
                do {
                    try BiometricUnlock.store(try await library.masterKeyData())
                    model.settings.useTouchID = true
                } catch {
                    self.error = "Touch ID couldn’t be set up. You can turn it on later in Settings."
                    return
                }
            }
            recovery = ""
            await model.finishSetup()
        }
    }
}

/// The recovery key, large and spaced, selectable.
struct RecoveryKeyBox: View {
    let key: String
    var body: some View {
        Text(key)
            .font(Font(Fonts.ui(size: 17, weight: .semibold)))
            .tracking(1.5)
            .monospacedDigit()
            .foregroundStyle(Color.ink)
            .textSelection(.enabled)
            .padding(DS.Space.l)
            .frame(maxWidth: .infinity)
            .background(Color.well, in: RoundedRectangle(cornerRadius: DS.Radius.card))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.card).strokeBorder(Color.controlEdge, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            .accessibilityLabel("Recovery key")
            .accessibilityValue(key.map(String.init).joined(separator: " "))
    }
}

@MainActor
enum RecoveryKeyActions {
    static var document: String { "Dayleaf recovery key" }

    static func text(_ key: String) -> String {
        """
        Dayleaf recovery key

        \(key)

        This key opens your Dayleaf journal if you forget your passphrase.
        Keep it somewhere safe and private. Anyone with it and your Mac can read your journal.
        Created \(Date().formatted(date: .long, time: .omitted)).
        """
    }

    static func save(_ key: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Dayleaf Recovery Key.txt"
        panel.message = "Save it somewhere other than this Mac, such as a USB drive you keep safe."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? text(key).write(to: url, atomically: true, encoding: .utf8)
    }

    static func print(_ key: String) {
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 468, height: 300))
        view.textStorage?.setAttributedString(NSAttributedString(string: text(key), attributes: [.font: Fonts.reading(size: 14)]))
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.topMargin = 72
        info.leftMargin = 72
        NSPrintOperation(view: view, printInfo: info).run()
    }
}
