import SwiftUI

private struct RamCacheOption: Identifiable, Hashable {
    let id: Int
    let title: String
}

// встроенный экран настроек внутри главного окна (в единой палитре без старых системных кнопок)
struct SettingsInlineView: View {
    @ObservedObject var vm: AppViewModel
    @StateObject private var updater = AppUpdater()
    @State private var activeTab: SettingsTab = .appearance
    @State private var jacredUrl: String = ""
    @State private var cacheSizeMB: Int = 128
    @State private var isClearingCache: Bool = false
    @State private var logText: String = ""
    @State private var logLineCount: Int = 0

    private let iconColumns = [
        GridItem(.adaptive(minimum: 84, maximum: 96), spacing: 10)
    ]

    private let ramOptions: [RamCacheOption] = [
        RamCacheOption(id: 64, title: "64 МБ"),
        RamCacheOption(id: 128, title: "128 МБ (для 4K)"),
        RamCacheOption(id: 256, title: "256 МБ")
    ]

    var body: some View {
        VStack(spacing: 0) {
            // шапка настроек внутри окна
            HStack(spacing: 12) {
                Button {
                    vm.detailSection = vm.selectedTorrent != nil ? .torrent : .home
                } label: {
                    Label("Назад", systemImage: "chevron.left")
                }
                .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))

                Text("Настройки")
                    .font(.title3)
                    .fontWeight(.semibold)

                Spacer()

                AppSegmentedControl(
                    options: SettingsTab.allCases,
                    selection: $activeTab,
                    title: { $0.title },
                    systemImage: { $0.systemImage }
                )
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 12)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch activeTab {
                    case .appearance:
                        appearanceSection
                    case .system:
                        systemSection
                    case .data:
                        dataSection
                    case .logs:
                        logsSection
                    }
                }
                .padding(18)
                .frame(maxWidth: 760, alignment: .leading)
            }
        }
        .background(AppPalette.canvas)
        .onAppear {
            jacredUrl = vm.appState.jacredUrl
            cacheSizeMB = vm.appState.cacheSizeMB
            vm.calculateAppCacheSize()
            reloadLogs()
        }
        .onChange(of: activeTab) { newTab in
            if newTab == .logs { reloadLogs() }
        }
    }

    // вкладка оформление: тема, пространства и иконка приложения
    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsCard(title: "Тема оформления") {
                AppSegmentedControl(
                    options: AppThemeMode.allCases,
                    selection: Binding(
                        get: { vm.appState.themeMode },
                        set: { vm.setThemeMode($0) }
                    ),
                    title: { $0.title }
                )
                .frame(maxWidth: 380)
            }

            settingsCard(title: "Боковая панель") {
                Toggle("Показывать все вместе без пространств", isOn: Binding(
                    get: { vm.appState.combineWorkspaces },
                    set: { vm.setCombineWorkspaces($0) }
                ))
                .toggleStyle(.switch)
                Text("Объединяет YummyAnime и Торренты в один общий список и скрывает переключатель пространств.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Divider()

                Toggle("Отключить анимации", isOn: Binding(
                    get: { vm.appState.disableAnimations },
                    set: { vm.setDisableAnimations($0) }
                ))
                .toggleStyle(.switch)
                Text("Убирает плавные переходы вкладок, открытия карточек и отклик нажатия кнопок.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            settingsCard(title: "Иконка приложения") {
                Text("Применяется сразу к Dock и сохраняется после перезапуска.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(IconManager.categories, id: \.self) { category in
                    let items = IconManager.allOptions.filter { $0.category == category }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(category)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(.secondary)

                        LazyVGrid(columns: iconColumns, spacing: 10) {
                            ForEach(items) { option in
                                iconCell(option)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
    }

    // вкладка система: источник обложек, легкий режим, ram-кэш, очистка кэша, jacred, iina
    private var systemSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsCard(title: "Источник обложек и карточек") {
                AppSegmentedControl(
                    options: MetadataProvider.allCases,
                    selection: Binding(
                        get: { vm.appState.metadataProvider },
                        set: { vm.setMetadataProvider($0) }
                    ),
                    title: { $0.title }
                )
                .frame(maxWidth: 390)

                HStack(spacing: 10) {
                    Text(vm.appState.metadataProvider.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        Task { await vm.refreshAllPosters() }
                    } label: {
                        Label("Обновить обложки", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                }
            }

            settingsCard(title: "Легкий режим") {
                Toggle("Включить легкий режим", isOn: Binding(
                    get: { vm.appState.lightweightMode },
                    set: { vm.setLightweightMode($0) }
                ))
                .toggleStyle(.switch)
                Text("Снижает нагрев и расход памяти: аппаратное декодирование в IINA без тяжелых шейдеров и меньше торрент-соединений.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Divider()

                Toggle("Показывать кнопку «Таймкоды»", isOn: Binding(
                    get: { vm.appState.showTimecodesButton },
                    set: { vm.setShowTimecodesButton($0) }
                ))
                .toggleStyle(.switch)
                Text("Ручной замер длительности склеек через ffprobe в списке серий.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            settingsCard(title: "Буфер потока TorrServer (RAM)") {
                AppSegmentedControl(
                    options: ramOptions,
                    selection: Binding(
                        get: { ramOptions.first(where: { $0.id == cacheSizeMB }) ?? ramOptions[1] },
                        set: { opt in
                            cacheSizeMB = opt.id
                            Task {
                                await vm.updateServerSettings(jacredUrl: jacredUrl, cacheSizeMB: opt.id)
                            }
                        }
                    ),
                    title: { $0.title }
                )
                .frame(maxWidth: 390)

                Text("Кэш хранится только в оперативной памяти и автоматически очищается, диск не забивается.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            settingsCard(title: "Кэш приложения") {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Занято кэшем: \(vm.cacheSizeText)")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Text("Очищает временные картинки, HTTP-кэш и буфер RAM. История просмотра, статусы и библиотека сохраняются.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        isClearingCache = true
                        Task {
                            await vm.clearAppCache()
                            isClearingCache = false
                        }
                    } label: {
                        if isClearingCache {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Очистить кэш", systemImage: "trash")
                        }
                    }
                    .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                    .disabled(isClearingCache)
                }
            }

            settingsCard(title: "Поиск и плеер") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Адрес JacRed (для расширенного поиска под VPN)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        TextField("https://jacred.xyz", text: $jacredUrl)
                            .textFieldStyle(AppTextFieldStyle())
                            .frame(maxWidth: 340)
                        Button("Сохранить") {
                            Task {
                                await vm.updateServerSettings(jacredUrl: jacredUrl, cacheSizeMB: cacheSizeMB)
                            }
                        }
                        .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                    }
                }

                Divider()

                HStack(spacing: 8) {
                    Image(systemName: IINALauncher.isInstalled ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(IINALauncher.isInstalled ? .green : .orange)
                    Text(IINALauncher.isInstalled ? "IINA найдена (/Applications/IINA.app) - авто-трекинг времени активен" : "IINA не найдена в /Applications")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            settingsCard(title: "Обновление приложения") {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Текущая версия: v\(updater.currentVersion)")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        if let msg = updater.statusMessage {
                            Text(msg)
                                .font(.caption)
                                .foregroundStyle(updater.available != nil ? .green : .secondary)
                        } else {
                            Text("Проверка новых релизов на GitHub с сохранением данных.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button {
                        Task { await updater.checkForUpdates() }
                    } label: {
                        if updater.isChecking {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Проверить обновления", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                    .disabled(updater.isChecking || updater.isDownloading)

                    if let info = updater.available {
                        Button {
                            Task { await updater.downloadAndInstall() }
                        } label: {
                            Label("Обновить до \(info.version)", systemImage: "arrow.down.circle.fill")
                        }
                        .buttonStyle(AppButtonStyle(variant: .primary, compact: true))
                        .disabled(updater.isDownloading)
                    }
                }
                if updater.isDownloading {
                    ProgressView(value: updater.progress)
                        .progressViewStyle(.linear)
                }
            }
        }
    }

    // вкладка данные: профиль yummyanime, экспорт в md и резервная копия json
    private var dataSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsCard(title: "Профиль YummyAnime") {
                let profile = vm.appState.yummyProfile
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(profile.isConnected ? "Подключен: \(profile.nickname)" : "Профиль не подключен")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Text(profile.isConnected
                             ? (profile.mode == .token ? "Двусторонняя синхронизация списков активна." : "Чтение открытых списков по нику/ID.")
                             : "Нажми на иконку профиля внизу боковой панели, чтобы войти без пароля или через аккаунт.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if profile.isConnected {
                        Button {
                            Task { await vm.syncYummyLists() }
                        } label: {
                            Label("Синхронизировать", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                        .disabled(vm.isSyncingYummy)

                        Button {
                            vm.disconnectYummyProfile()
                        } label: {
                            Text("Отключить")
                        }
                        .buttonStyle(AppButtonStyle(variant: .destructive, compact: true))
                    }
                }
            }

            settingsCard(title: "Экспорт истории в Markdown (.md)") {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Читаемый отчет по просмотренному")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Text("Сохраняет названия, статусы, просмотренные серии, точное время остановки, дату и magnet-ссылку торрента.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        vm.exportHistoryMarkdown()
                    } label: {
                        Label("Экспорт в .md", systemImage: "doc.text")
                    }
                    .buttonStyle(AppButtonStyle(variant: .primary, compact: true))
                }
            }

            settingsCard(title: "Резервная копия базы (.json)") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Полная копия прогресса, статусов, планов, таймкодов и библиотеки раздач. При импорте данные объединяются с текущей базой.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button {
                            vm.exportBackupJSON()
                        } label: {
                            Label("Экспорт копии (.json)", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))

                        Button {
                            vm.importBackupJSON()
                        } label: {
                            Label("Импорт копии (.json)", systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                    }
                }
            }
        }
    }

    // вкладка логи: просмотр, экспорт и очистка журнала работы
    private var logsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingsCard(title: "Журнал событий (\(logLineCount) строк)") {
                Text("Записываются запуск TorrServer, поиск раздач, буферизация, запуск IINA и ошибки. Старые записи очищаются автоматически.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    Button {
                        reloadLogs()
                    } label: {
                        Label("Обновить", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))

                    Button {
                        _ = AppLogger.shared.exportLogFile()
                    } label: {
                        Label("Экспортировать логи", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(AppButtonStyle(variant: .primary, compact: true))

                    Spacer()

                    Button {
                        AppLogger.shared.clear()
                        reloadLogs()
                    } label: {
                        Label("Очистить логи", systemImage: "trash")
                    }
                    .buttonStyle(AppButtonStyle(variant: .destructive, compact: true))
                }

                ScrollView([.vertical, .horizontal]) {
                    Text(logText)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(height: 300)
                .background(AppPalette.input)
                .cornerRadius(9)
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(AppPalette.border, lineWidth: 1))
            }
        }
    }

    private func reloadLogs() {
        logText = AppLogger.shared.allText()
        logLineCount = AppLogger.shared.lineCount()
    }

    private func settingsCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline)
                .fontWeight(.semibold)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(AppPalette.surface))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppPalette.border, lineWidth: 1))
    }

    private func iconCell(_ option: AppIconOption) -> some View {
        let isSelected = (vm.appState.selectedIconId == option.id)
        return Button {
            vm.selectIcon(option.id)
        } label: {
            VStack(spacing: 5) {
                if let thumb = IconManager.thumbnail(for: option.id) {
                    Image(nsImage: thumb)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 56, height: 56)
                } else {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.secondary.opacity(0.12))
                        .frame(width: 56, height: 56)
                }
                Text(option.title)
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(isSelected ? Color.accentColor : .primary)
            }
            .padding(7)
            .frame(maxWidth: .infinity)
            .background(isSelected ? Color.accentColor.opacity(0.16) : AppPalette.input)
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isSelected ? Color.accentColor : AppPalette.border, lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}
