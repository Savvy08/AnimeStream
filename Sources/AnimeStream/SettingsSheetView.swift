import SwiftUI

// встроенный экран настроек внутри главного окна (по вкладкам, плавный скролл)
struct SettingsInlineView: View {
    @ObservedObject var vm: AppViewModel
    @State private var activeTab: SettingsTab = .appearance
    @State private var jacredUrl: String = ""
    @State private var cacheSizeMB: Int = 128
    @State private var isClearingCache: Bool = false
    @State private var logText: String = ""
    @State private var logLineCount: Int = 0

    private let iconColumns = [
        GridItem(.adaptive(minimum: 84, maximum: 96), spacing: 10)
    ]

    var body: some View {
        VStack(spacing: 0) {
            // шапка настроек внутри окна
            HStack(spacing: 12) {
                Button {
                    vm.detailSection = .torrent
                } label: {
                    Label("Назад", systemImage: "chevron.left")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Text("Настройки")
                    .font(.title3)
                    .fontWeight(.semibold)

                Spacer()

                // вкладки разделов настроек
                Picker("Раздел", selection: $activeTab) {
                    ForEach(SettingsTab.allCases) { tab in
                        Label(tab.title, systemImage: tab.systemImage).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 400)
            }
            .padding(14)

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
                .frame(maxWidth: 740, alignment: .leading)
            }
        }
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

    // вкладка оформление: тема, вкладки и иконка приложения
    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsCard(title: "Тема оформления") {
                Picker("Тема", selection: Binding(
                    get: { vm.appState.themeMode },
                    set: { vm.setThemeMode($0) }
                )) {
                    ForEach(AppThemeMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 360)
            }

            settingsCard(title: "Боковая панель") {
                Toggle("Показывать вкладку «Все»", isOn: Binding(
                    get: { vm.appState.showAllTab },
                    set: { vm.setShowAllTab($0) }
                ))
                .toggleStyle(.switch)
                Text("По умолчанию в библиотеке отображаются только «Смотрю», «Просмотрено» и «Планы».")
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

    // вкладка система: ram-кэш, очистка кэша, jacred, iina
    private var systemSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsCard(title: "Буфер потока TorrServer (RAM)") {
                Picker("RAM кэш", selection: $cacheSizeMB) {
                    Text("64 МБ").tag(64)
                    Text("128 МБ (для 4K)").tag(128)
                    Text("256 МБ").tag(256)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 360)
                .onChange(of: cacheSizeMB) { newValue in
                    Task {
                        await vm.updateServerSettings(jacredUrl: jacredUrl, cacheSizeMB: newValue)
                    }
                }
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
                    .buttonStyle(.bordered)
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
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 320)
                        Button("Сохранить") {
                            Task {
                                await vm.updateServerSettings(jacredUrl: jacredUrl, cacheSizeMB: cacheSizeMB)
                            }
                        }
                        .buttonStyle(.bordered)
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
        }
    }

    // вкладка данные: экспорт в md и резервная копия json
    private var dataSection: some View {
        VStack(alignment: .leading, spacing: 18) {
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
                    .buttonStyle(.borderedProminent)
                }
            }

            settingsCard(title: "Резервная копия базы (.json)") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Полная копия прогресса, статусов, закладок, планов, таймкодов и библиотеки раздач. При импорте данные объединяются с текущей базой.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button {
                            vm.exportBackupJSON()
                        } label: {
                            Label("Экспорт копии (.json)", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.bordered)

                        Button {
                            vm.importBackupJSON()
                        } label: {
                            Label("Импорт копии (.json)", systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(.bordered)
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
                    .buttonStyle(.bordered)

                    Button {
                        _ = AppLogger.shared.exportLogFile()
                    } label: {
                        Label("Экспортировать логи", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderedProminent)

                    Spacer()

                    Button(role: .destructive) {
                        AppLogger.shared.clear()
                        reloadLogs()
                    } label: {
                        Label("Очистить логи", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                }

                ScrollView([.vertical, .horizontal]) {
                    Text(logText)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(height: 300)
                .background(Color(nsColor: .textBackgroundColor))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2), lineWidth: 1))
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
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor).opacity(0.65)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.14), lineWidth: 1))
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
            .background(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.12), lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}
