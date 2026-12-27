import CoreImage.CIFilterBuiltins
import Defaults
import SwiftUI

/// One history on all the user's devices: how the exchange through their Yandex Disk goes.
struct DevicesSettings: View {
    let connect: () -> Void

    @Default(.isLoggedIn) private var isLoggedIn

    @State private var code: String?

    private let sync = SyncState.shared

    var body: some View {
        Section {
            if !sync.isConnected {
                Button("Подключить Яндекс Диск", action: connect)
                    .disabled(YandexDisk.client == nil)
            } else {
                if sync.isSignedOut {
                    Button("Войти в Яндекс снова", action: connect)
                } else {
                    Button {
                        Task { await HistorySync.shared.sync() }
                    } label: {
                        LabeledContent("Обновить", value: status)
                    }
                    .disabled(!isLoggedIn)
                }
                Button {
                    Task { code = code == nil ? await HistorySync.shared.code : nil }
                } label: {
                    LabeledContent("Код истории", value: code ?? "Показать")
                }
                Button("Отключить синхронизацию", role: .destructive) {
                    Task {
                        await HistorySync.shared.disconnect()
                        code = nil
                    }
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
        if YandexDisk.client == nil { return "Эта сборка не умеет подключаться к Яндекс Диску." }
        if !sync.isConnected { return "История и места остановки будут одинаковыми на Mac и Apple TV. Они хранятся на вашем Яндекс Диске в зашифрованном виде." }
        if code != nil { return "Введите этот код на другом устройстве, когда будете подключать его к тому же Яндекс Диску. Без кода историю не открыть." }
        if !isLoggedIn { return "Войдите на сайт: у каждого аккаунта своя история, и без входа она не передаётся." }
        return sync.trouble ?? "При отключении история останется на этой приставке и на Диске."
    }
}

/// Signing in to the user's Yandex Disk with the phone; then the history's code, if another device has made one.
struct SyncDiskView: View {
    let connected: () -> Void

    @State private var signIn = YandexDisk.SignIn()
    /// Signed in: the code from Yandex is used up, so another attempt goes on from here.
    @State private var disk: YandexDisk?
    @State private var needsKey = false
    @State private var code = ""
    @State private var key = ""
    @State private var isWorking = false
    @State private var failure: String?

    var body: some View {
        if !needsKey {
            EntryPage(
                title: "Яндекс Диск", symbol: "arrow.triangle.2.circlepath",
                text: "Наведите камеру телефона на код, войдите в Яндекс и разрешите доступ. Яндекс покажет код подтверждения: введите его здесь в течение десяти минут."
            ) {
                if let signIn { QRCode(text: signIn.page.absoluteString) }
                field("Код подтверждения", text: $code, capitals: .never)
                EntryButton(title: "Подключить", isWorking: isWorking, action: connect)
                    .disabled(isWorking || code.trim().isEmpty)
                if let failure { EntryProblem(text: failure) }
            }
        } else {
            EntryPage(
                title: "Код истории", symbol: "lock",
                text: "На этом Диске уже есть история с другого устройства. Её код показан там в настройках синхронизации."
            ) {
                field("Код истории", text: $key, capitals: .characters)
                EntryButton(title: "Продолжить", isWorking: isWorking, action: connect)
                    .disabled(isWorking || key.trim().isEmpty)
                if let failure { EntryProblem(text: failure) }
            }
        }
    }

    private func field(_ title: String, text: Binding<String>, capitals: TextInputAutocapitalization) -> some View {
        TextField(title, text: text)
            .keyboardType(.asciiCapable)
            .autocorrectionDisabled()
            .textInputAutocapitalization(capitals)
            .onChange(of: text.wrappedValue) { failure = nil }
            .onSubmit(connect)
    }

    private func connect() {
        guard !isWorking, !(needsKey ? key : code).trim().isEmpty else { return }
        isWorking = true
        failure = nil
        Task {
            defer { isWorking = false }
            do {
                if disk == nil { disk = try await signIn?.finish(code) }
                guard let disk else { return }
                try await HistorySync.shared.connect(disk, code: needsKey ? key : nil)
                connected()
            } catch YandexDisk.Failure.needsKey {
                needsKey = true
            } catch {
                failure = (error as? YandexDisk.Failure)?.text ?? "Не получилось: \(error.localizedDescription)"
            }
        }
    }
}

/// For the phone's camera: on white, whatever is behind.
private struct QRCode: View {
    let text: String

    var body: some View {
        if let image {
            Image(decorative: image, scale: 1)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .padding(20)
                .frame(width: 380, height: 380)
                .background(.white, in: .rect(cornerRadius: 24))
        }
    }

    private var image: CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "L"
        return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
    }
}
