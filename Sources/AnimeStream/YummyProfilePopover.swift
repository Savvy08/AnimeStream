import SwiftUI

private enum YummyAuthTabOption: Int, Identifiable, CaseIterable {
    case publicProfile = 0
    case account = 1

    var id: Int { rawValue }
    var title: String {
        self == .publicProfile ? "Без пароля" : "Аккаунт"
    }
}

// компактный поповер профиля yummyanime в нашей палитре
struct YummyProfilePopoverView: View {
    @ObservedObject var vm: AppViewModel
    @State private var authTab: YummyAuthTabOption = .publicProfile
    @State private var identifierInput: String = ""
    @State private var loginInput: String = ""
    @State private var passwordInput: String = ""
    @State private var tokenInput: String = ""
    @State private var useTokenDirectly: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if vm.appState.yummyProfile.isConnected {
                connectedView
            } else {
                connectFormView
            }
        }
        .padding(14)
        .frame(width: 288)
        .background(AppPalette.surface)
    }

    private var connectedView: some View {
        let profile = vm.appState.yummyProfile
        let watching = vm.appState.yummyLibrary.filter { $0.status == .watching }.count
        let completed = vm.appState.yummyLibrary.filter { $0.status == .completed }.count
        let planned = vm.appState.yummyLibrary.filter { $0.status == .planned }.count
        let onHold = vm.appState.yummyLibrary.filter { $0.status == .onHold }.count

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if let urlStr = profile.avatarURL, let url = URL(string: urlStr) {
                    CachedPosterView(url: url, pixelSize: 100)
                        .frame(width: 36, height: 36)
                        .clipShape(Circle())
                } else {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.nickname)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                    Text(profile.mode == .token ? "Аккаунт (двусторонний синк)" : "Открытый профиль (чтение)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            HStack(spacing: 6) {
                statPill("Смотрю", watching)
                statPill("Готово", completed)
                statPill("Планы", planned)
                statPill("Пауза", onHold)
            }

            if let err = vm.yummyAuthError {
                Text(err)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }

            HStack(spacing: 8) {
                Button {
                    Task { await vm.syncYummyLists() }
                } label: {
                    if vm.isSyncingYummy {
                        ProgressView().controlSize(.small)
                            .frame(maxWidth: .infinity)
                    } else {
                        Label("Синхронизировать", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(AppButtonStyle(variant: .primary, compact: true))
                .disabled(vm.isSyncingYummy)

                Button {
                    vm.disconnectYummyProfile()
                } label: {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                }
                .buttonStyle(AppButtonStyle(variant: .destructive, compact: true))
                .help("Отключить профиль")
            }
        }
    }

    private var connectFormView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Профиль YummyAnime")
                .font(.subheadline)
                .fontWeight(.semibold)

            AppSegmentedControl(
                options: YummyAuthTabOption.allCases,
                selection: $authTab,
                title: { $0.title }
            )

            if authTab == .publicProfile {
                TextField("Ник или ID (напр. 12345)", text: $identifierInput)
                    .textFieldStyle(AppTextFieldStyle())
                Text("Загружает открытые списки. Без пароля.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Toggle("Войти по токену", isOn: $useTokenDirectly)
                    .toggleStyle(AppCheckboxToggleStyle())
                    .font(.caption)

                if useTokenDirectly {
                    SecureField("Bearer токен", text: $tokenInput)
                        .textFieldStyle(AppTextFieldStyle())
                } else {
                    TextField("Логин или email", text: $loginInput)
                        .textFieldStyle(AppTextFieldStyle())
                    SecureField("Пароль", text: $passwordInput)
                        .textFieldStyle(AppTextFieldStyle())
                }
                Text("Синхронизирует списки в обе стороны.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if let err = vm.yummyAuthError {
                Text(err)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(3)
            }

            Button {
                Task {
                    if authTab == .publicProfile {
                        await vm.connectYummyPublic(identifier: identifierInput)
                    } else if useTokenDirectly {
                        await vm.connectYummyToken(tokenInput)
                    } else {
                        await vm.connectYummyLogin(login: loginInput, password: passwordInput)
                    }
                }
            } label: {
                if vm.isSyncingYummy {
                    ProgressView().controlSize(.small)
                        .frame(maxWidth: .infinity)
                } else {
                    Text("Подключить")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(AppButtonStyle(variant: .primary, compact: true))
            .disabled(vm.isSyncingYummy)
        }
    }

    private func statPill(_ title: String, _ count: Int) -> some View {
        VStack(spacing: 1) {
            Text("\(count)")
                .font(.caption)
                .fontWeight(.semibold)
                .monospacedDigit()
            Text(title)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .background(AppPalette.input)
        .cornerRadius(6)
    }
}
