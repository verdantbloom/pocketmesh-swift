import Feedback
import SwiftUI

/// The form. Nothing leaves the device before Send is tapped.
struct FeedbackView: View {
    let draft: FeedbackForm.Draft

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var kind: FeedbackReport.Kind? = nil
    @State private var includesPicture = true
    @State private var isSending = false
    @State private var problem: String? = nil
    @State private var outcome: FeedbackSender.Outcome? = nil

    var body: some View {
        NavigationStack {
            Group {
                switch outcome {
                case .sent: thanks("Thank you! Sent.", "We read every message.")
                case .saved:
                    thanks(
                        "Thank you!",
                        "It could not be sent right now. Your message is saved, and will be sent when you next open the app.")
                default: form
                }
            }
            .navigationTitle("Feedback")
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled(isSending || (outcome == nil && !text.isEmpty))
    }

    private var form: some View {
        Form {
            Section("Tell us what you think") {
                TextField("Type here, or just tap one below", text: $text, axis: .vertical)
                    .lineLimit(4...10)
                    .accessibilityIdentifier("feedback-text")
                    .onChange(of: text) {
                        let short = FeedbackReport.clipped(text)
                        if short != text { text = short }
                        problem = nil
                    }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: 8) {
                    ForEach(FeedbackReport.Kind.allCases, id: \.self) { chip($0) }
                }
            }
            Section {
                if let picture = UIImage(data: draft.picture ?? Data()) {
                    Toggle("Include a picture of the screen", isOn: $includesPicture)
                        .accessibilityIdentifier("feedback-picture")
                    if includesPicture {
                        Image(uiImage: picture)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 320)
                            .accessibilityLabel("The picture that will be sent")
                            .accessibilityIdentifier("feedback-preview")
                    }
                } else {
                    Text("There is no picture of the screen this time.")
                }
            } footer: {
                Text("Also sent: the versions of the app and the system, the device model, the window size, a few counts, and the error on screen if there is one.")
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .disabled(isSending)
        .safeAreaInset(edge: .bottom, spacing: 0) { sendBar }
    }

    private func chip(_ kind: FeedbackReport.Kind) -> some View {
        let isChosen = self.kind == kind
        return Button {
            self.kind = isChosen ? nil : kind
            problem = nil
        } label: {
            Text(kind.words).frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(isChosen ? Color.accentColor : Color.secondary)
        .fontWeight(isChosen ? .bold : .regular)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var sendBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let problem { Text(problem).foregroundStyle(.red).accessibilityIdentifier("feedback-problem") }
            Text(sendsPicture
                ? "Your message and picture will be public on GitHub. Leave out anything private."
                : "Your message will be public on GitHub. Leave out anything private.")
                .font(.footnote)
                .accessibilityIdentifier("feedback-public")
            HStack {
                Button("Cancel") { dismiss() }
                    .buttonStyle(.bordered)
                    .disabled(isSending)
                Spacer()
                if isSending { ProgressView() }
                Button("Send", action: send)
                    .buttonStyle(.borderedProminent)
                    .disabled(isSending)
                    .accessibilityIdentifier("feedback-send")
            }
            .controlSize(.large)
        }
        .padding()
        .background(.bar)
    }

    private var sendsPicture: Bool { includesPicture && draft.picture != nil }

    private func thanks(_ title: String, _ message: String) -> some View {
        VStack(spacing: 16) {
            Text(title).font(.title2.bold()).accessibilityIdentifier("feedback-thanks")
            Text(message).multilineTextAlignment(.center).accessibilityIdentifier("feedback-result")
            Button("OK") { dismiss() }.buttonStyle(.borderedProminent).controlSize(.large)
        }
        .padding()
    }

    private func send() {
        let report = FeedbackReport(
            app: AppFeedback.app, text: text, kind: kind, title: DeviceFacts.appName, version: DeviceFacts.appVersion,
            viewport: draft.viewport, system: DeviceFacts.system, state: draft.state,
            picture: sendsPicture ? draft.picture : nil)
        guard let report else {
            problem = "Please type a few words, or tap one of the buttons above."
            return
        }
        problem = nil
        isSending = true
        Task {
            let outcome = await AppFeedback.sender.send(report)
            isSending = false
            switch outcome {
            case .sent, .saved: self.outcome = outcome
            case .refused: problem = "Sorry, this message was not accepted, so it was not sent."
            case .lost: problem = "Sorry, that did not go, and it could not be saved. Please try again."
            }
        }
    }
}

extension FeedbackReport.Kind {
    fileprivate var words: String {
        switch self {
        case .bug: "🐞 Bug"
        case .idea: "💡 Idea"
        case .love: "❤️ Love it"
        case .confusing: "Confusing"
        case .slow: "Too slow"
        }
    }
}

/// Nothing here tells one device from another of the same model.
@MainActor
private enum DeviceFacts {
    static var appName: String { info("CFBundleDisplayName") }
    static var appVersion: String { "\(info("CFBundleShortVersionString")) (\(info("CFBundleVersion")))" }

    /// For example "iOS 26.0, iPhone18,3".
    static var system: String { "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion), \(model)" }

    private static var model: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated + " (Simulator)"
        }
        var names = utsname()
        uname(&names)
        return withUnsafeBytes(of: names.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    private static func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
}
