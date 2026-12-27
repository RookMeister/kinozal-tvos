import Defaults
import SwiftUI

/// The site's address: typed with the remote or on an iPhone, checked once, then saved.
struct SiteAddressForm: View {
    @State private var text = SiteAddress.isConfigured ? Defaults[.mirror].absoluteString : ""
    @State private var isChecking = false
    @State private var problem: String?
    @State private var isSaved = false

    var body: some View {
        VStack(spacing: 30) {
            TextField("Адрес сайта", text: $text)
                .keyboardType(.URL)
                .textContentType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onChange(of: text) {
                    problem = nil
                    isSaved = false
                }
                .onSubmit(check)

            Button(action: check) {
                if isChecking { ProgressView() } else { Text("Проверить и сохранить") }
            }
            .disabled(isChecking || text.isEmpty)

            if let problem {
                Text(problem)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            } else if isSaved {
                Label("Адрес сохранён", systemImage: "checkmark.circle")
            }
        }
    }

    private func check() {
        guard !isChecking else { return }
        guard let url = SiteAddressCheck.normalize(text) else {
            problem = "Это не похоже на адрес сайта."
            return
        }
        isChecking = true
        problem = nil
        Task {
            let outcome = await SiteAddressCheck.check(url, userAgent: Const.userAgent)
            isChecking = false
            switch outcome {
            case .reachable:
                text = url.absoluteString
                isSaved = true
                Defaults[.mirror] = url
            case let .failed(message):
                problem = message
            }
        }
    }
}
