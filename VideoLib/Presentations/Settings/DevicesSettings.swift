import Defaults
import SwiftUI

/// One history on all the user's devices: how the exchange with their own server goes. The devices themselves are managed
/// on the Mac.
struct DevicesSettings: View {
    let connect: () -> Void

    @Default(.isLoggedIn) private var isLoggedIn

    private let sync = SyncState.shared

    var body: some View {
        Section {
            if sync.address == nil {
                Button("Подключить", action: connect)
            } else {
                Button {
                    Task { await HistorySync.shared.sync() }
                } label: {
                    LabeledContent("Обновить", value: status)
                }
                .disabled(!isLoggedIn)
                Button("Отключить синхронизацию", role: .destructive) {
                    Task { await HistorySync.shared.disconnect() }
                }
            }
        } header: {
            Text(verbatim: "Общая история")
        } footer: {
            Text(verbatim: footer)
        }
    }

    private var status: String {
        if sync.isRunning { return "Обновляем…" }
        if sync.trouble != nil { return "Не получилось" }
        return sync.lastAt.map { "В \($0.formatted(date: .omitted, time: .shortened))" } ?? "Ещё не обновлялось"
    }

    private var footer: String {
        guard sync.address != nil else { return "История и места остановки будут одинаковыми на Mac и Apple TV. Код показывает КиноЗал на Mac: «Настройки» › «Устройства»." }
        if !isLoggedIn { return "Войдите на сайт: у каждого аккаунта своя история, и без входа она не передаётся." }
        return sync.trouble ?? "При отключении история на этой приставке останется."
    }
}

/// The user's server and the code from a device already connected to it.
struct SyncServerView: View {
    let connected: () -> Void

    @State private var address = ""
    @State private var code = ""
    @State private var isWorking = false
    @State private var failure: String?

    var body: some View {
        EntryPage(
            title: "Общая история", symbol: "arrow.triangle.2.circlepath",
            text: "На Mac откройте «Настройки» › «Устройства» и нажмите «Показать код»: там будут код и адрес сервера. Код действует десять минут."
        ) {
            TextField("Адрес сервера", text: $address)
                .keyboardType(.URL)
                .textContentType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onChange(of: address) { failure = nil }
            TextField("Код", text: $code)
                .keyboardType(.asciiCapable)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
                .onChange(of: code) { failure = nil }
                .onSubmit(connect)
            EntryButton(title: "Подключить", isWorking: isWorking, action: connect)
                .disabled(isWorking || address.trim().isEmpty || code.trim().isEmpty)
            if let failure { EntryProblem(text: failure) }
        }
    }

    private func connect() {
        guard !isWorking, !address.trim().isEmpty, !code.trim().isEmpty else { return }
        guard let server = SyncJournal.server(address) else {
            failure = "Адрес сервера выглядит так: имя.pages.dev"
            return
        }
        isWorking = true
        failure = nil
        Task {
            defer { isWorking = false }
            do {
                try await HistorySync.shared.connect(server, code: code, name: UIDevice.current.name)
                connected()
            } catch {
                failure = (error as? SyncServer.Failure)?.text ?? "Не получилось: \(error.localizedDescription)"
            }
        }
    }
}
