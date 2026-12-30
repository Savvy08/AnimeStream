import SwiftUI

private struct RamCacheOption: Identifiable, Hashable {
    let id: Int
    let title: String
}

// встроенный экран настроек внутри главного окна (в единой палитре без старых системных кнопок)
struct SettingsInlineView: View {
    @ObservedObject var vm: AppViewModel
    @ObservedObject private var updater = AppUpdater.shared
    @State private var activeTab: SettingsTab = .appearance
    @State private var jacredUrl: String = ""
    @State private var jacredMirrorUrl: String = ""
    @State private var cacheSizeMB: Int = RamBufferPolicy.standardBufferMB
    @State private var ramSliderValue: Double = Double(RamBufferPolicy.standardBufferMB)
    @State private var cpuSliderValue: Double = Double(CpuCorePolicy.standardCores)
    @State private var rateSliderValue: Double = DownloadRatePolicy.sliderValue(for: DownloadRatePolicy.presetLimitMB(for: .balanced))
    @State private var showCpuInfoPopover: Bool = false
    @State private var isClearingCache: Bool = false
    @State private var logText: String = ""
    @State private var logLineCount: Int = 0

    private let iconColumns = [
        GridItem(.adaptive(minimum: 70, maximum: 82), spacing: 8)
    ]

    private let ramOptions: [RamCacheOption] = RamBufferPolicy.presetsMB.map {
        RamCacheOption(id: $0, title: "\($0) МБ")
    }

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
            jacredMirrorUrl = vm.appState.jacredMirrorUrl
            cacheSizeMB = vm.appState.cacheSizeMB
            ramSliderValue = Double(vm.appState.cacheSizeMB)
            cpuSliderValue = Double(vm.appState.cpuCoreLimit)
            rateSliderValue = DownloadRatePolicy.sliderValue(for: vm.appState.downloadRateLimitMB)
            vm.calculateAppCacheSize()
            reloadLogs()
        }
        .onChange(of: vm.appState.cpuCoreLimit) { newCores in
            cpuSliderValue = Double(newCores)
        }
        .onChange(of: vm.appState.downloadRateLimitMB) { newRate in
            rateSliderValue = DownloadRatePolicy.sliderValue(for: newRate)
        }
        .onChange(of: vm.appState.cacheSizeMB) { newCache in
            cacheSizeMB = newCache
            ramSliderValue = Double(newCache)
        }
        .onChange(of: activeTab) { newTab in
            if newTab == .logs { reloadLogs() }
        }
    }

    // вкладка оформление: тема, компактные иконки и раздел интерфейс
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

            settingsCard(title: "Иконка приложения") {
                Text("Применяется сразу к Dock и сохраняется после перезапуска.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(IconManager.categories, id: \.self) { category in
                    let items = IconManager.allOptions.filter { $0.category == category }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(category)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(.secondary)

                        LazyVGrid(columns: iconColumns, spacing: 8) {
                            ForEach(items) { option in
                                iconCell(option)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }

            settingsCard(title: "Интерфейс") {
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

            settingsCard(title: "Легкий режим и охлаждение") {
                AppOptionalSegmentedControl(
                    options: PerformanceMode.allCases,
                    selection: (vm.appState.isManualCpuMode || vm.appState.isManualRateLimit) ? nil : vm.appState.performanceMode,
                    title: { $0.title }
                ) { mode in
                    cpuSliderValue = Double(CpuCorePolicy.presetCores(for: mode))
                    rateSliderValue = DownloadRatePolicy.sliderValue(for: DownloadRatePolicy.presetLimitMB(for: mode))
                    vm.setPerformanceMode(mode)
                }
                .frame(maxWidth: 420)

                Text(vm.appState.performanceMode.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Divider()

                // выбор количества ядер cpu со стандартным значением и ручной настройкой
                VStack(alignment: .leading, spacing: 8) {
                    let totalCores = CpuCorePolicy.totalCores
                    let selectedCores = Int(cpuSliderValue.rounded())
                    HStack(spacing: 8) {
                        Text("Ядер CPU: \(selectedCores) из \(totalCores)")
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .monospacedDigit()

                        Text("Стандарт: \(CpuCorePolicy.standardCores)")
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.16))
                            .foregroundStyle(Color.accentColor)
                            .cornerRadius(5)

                        Button {
                            showCpuInfoPopover.toggle()
                        } label: {
                            Image(systemName: "info.circle")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Что дает выбор ядер")
                        .popover(isPresented: $showCpuInfoPopover, arrowEdge: .trailing) {
                            cpuInfoPopover
                        }

                        if vm.appState.isManualCpuMode {
                            Text("Ручная настройка")
                                .font(.caption2)
                                .fontWeight(.semibold)
                                .foregroundStyle(.orange)
                        }

                        Spacer()

                        if vm.appState.isManualCpuMode || vm.appState.isManualRateLimit || selectedCores != CpuCorePolicy.standardCores {
                            Button("Стандарт") {
                                cpuSliderValue = Double(CpuCorePolicy.standardCores)
                                rateSliderValue = DownloadRatePolicy.sliderValue(for: DownloadRatePolicy.presetLimitMB(for: .balanced))
                                vm.setPerformanceMode(.balanced)
                            }
                            .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                        }
                    }

                    if totalCores > 1 {
                        HStack(spacing: 10) {
                            Text("1")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            AppSlider(
                                value: $cpuSliderValue,
                                range: 1...Double(totalCores),
                                step: 1,
                                tint: vm.appState.isManualCpuMode ? .orange : .accentColor
                            ) { finalVal in
                                vm.setCpuCoreLimitManual(Int(finalVal.rounded()))
                            }
                            Text("\(totalCores)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }

                    Text("Ограничивает потоки TorrServer и программного декодера IINA.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if vm.hasPendingCoreRestart {
                        HStack(spacing: 10) {
                            Text("Новые параметры применятся после закрытия IINA.")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Закрыть IINA") {
                                Task { await vm.closeActivePlayerAndApply() }
                            }
                            .buttonStyle(AppButtonStyle(variant: .destructive, compact: true))
                        }
                    } else if vm.paramsAppliedNotice {
                        Text("Параметры применены.")
                            .font(.caption2)
                            .foregroundStyle(.green)
                    }
                }

                Divider()

                // ручная настройка скорости канала torrserver
                VStack(alignment: .leading, spacing: 8) {
                    let selectedRateMB = DownloadRatePolicy.limitMB(from: rateSliderValue)
                    HStack(spacing: 8) {
                        Text("Лимит скорости: \(DownloadRatePolicy.label(for: selectedRateMB))")
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .monospacedDigit()

                        Text("Стандарт: \(DownloadRatePolicy.presetLimitMB(for: .balanced)) МБ/с")
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.16))
                            .foregroundStyle(Color.accentColor)
                            .cornerRadius(5)

                        if vm.appState.isManualRateLimit {
                            Text("Ручная настройка")
                                .font(.caption2)
                                .fontWeight(.semibold)
                                .foregroundStyle(.orange)
                        }

                        Spacer()
                    }

                    HStack(spacing: 10) {
                        Text("\(DownloadRatePolicy.minLimitMB) МБ/с")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        AppSlider(
                            value: $rateSliderValue,
                            range: Double(DownloadRatePolicy.minLimitMB)...Double(DownloadRatePolicy.unlimitedSliderValue),
                            step: Double(DownloadRatePolicy.stepMB),
                            tint: vm.appState.isManualRateLimit ? .orange : .accentColor
                        ) { finalVal in
                            vm.setDownloadRateLimitManual(DownloadRatePolicy.limitMB(from: finalVal))
                        }
                        Text("Без лимита")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Text("Ограничивает скорость скачивания торрента. Снижает нагрузку на процессор и VPN.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()

                Toggle("Ленивый старт TorrServer", isOn: Binding(
                    get: { vm.appState.lazyTorrServerStart },
                    set: { vm.setLazyTorrServerStart($0) }
                ))
                .toggleStyle(.switch)
                Text("Не запускает TorrServer при старте. Включается сам, когда открываешь торрент или жмешь «Смотреть».")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            settingsCard(title: "Буфер потока TorrServer") {
                let selectedRam = RamBufferPolicy.clamped(Int(ramSliderValue.rounded()))
                let activeRamPreset = ramOptions.first(where: { $0.id == selectedRam })
                let isManualRam = (activeRamPreset == nil)

                AppOptionalSegmentedControl(
                    options: ramOptions,
                    selection: activeRamPreset,
                    title: { $0.title }
                ) { opt in
                    cacheSizeMB = opt.id
                    ramSliderValue = Double(opt.id)
                    Task {
                        await vm.updateServerSettings(jacredUrl: jacredUrl, jacredMirrorUrl: jacredMirrorUrl, cacheSizeMB: opt.id)
                    }
                }
                .frame(maxWidth: 440)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text("Буфер: \(selectedRam) МБ")
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .monospacedDigit()

                        Text("ОЗУ: \(RamBufferPolicy.totalSystemRamGB) ГБ")
                            .font(.caption2)
                            .fontWeight(.medium)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.16))
                            .foregroundStyle(.secondary)
                            .cornerRadius(5)

                        Text("Стандарт: \(RamBufferPolicy.standardBufferMB) МБ")
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.16))
                            .foregroundStyle(Color.accentColor)
                            .cornerRadius(5)

                        if isManualRam {
                            Text("Ручная настройка")
                                .font(.caption2)
                                .fontWeight(.semibold)
                                .foregroundStyle(.orange)
                        }

                        Spacer()
                    }

                    HStack(spacing: 10) {
                        Text("\(RamBufferPolicy.minBufferMB) МБ")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        AppSlider(
                            value: $ramSliderValue,
                            range: Double(RamBufferPolicy.minBufferMB)...Double(RamBufferPolicy.maxBufferMB),
                            step: Double(RamBufferPolicy.stepMB),
                            tint: isManualRam ? .orange : .accentColor
                        ) { finalVal in
                            let target = RamBufferPolicy.clamped(Int(finalVal.rounded()))
                            cacheSizeMB = target
                            ramSliderValue = Double(target)
                            Task {
                                await vm.updateServerSettings(jacredUrl: jacredUrl, jacredMirrorUrl: jacredMirrorUrl, cacheSizeMB: target)
                            }
                        }
                        Text("\(RamBufferPolicy.maxBufferMB) МБ")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    Text("Сколько памяти TorrServer держит под запас видео вперед. Больше буфер - реже подгрузки на 4K и при перемотке; кэш автоматически очищается после закрытия плеера.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Divider()

                    Toggle("Хранить буфер на диске", isOn: Binding(
                        get: { vm.appState.useDiskCache },
                        set: { vm.setUseDiskCache($0) }
                    ))
                    .toggleStyle(.switch)
                    Text("Экономит оперативную память за счет SSD. Очищается после закрытия плеера и кнопкой «Очистить кэш».")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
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
                    Text("JacRed - внешний агрегатор поиска торрентов (RuTracker, Rutor, NNM-Club). Если основной адрес недоступен, используется зеркало.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        TextField("https://jacred.xyz", text: $jacredUrl)
                            .textFieldStyle(AppTextFieldStyle())
                            .frame(maxWidth: 340)
                        Button("Сохранить") {
                            Task {
                                await vm.updateServerSettings(jacredUrl: jacredUrl, jacredMirrorUrl: jacredMirrorUrl, cacheSizeMB: cacheSizeMB)
                            }
                        }
                        .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                    }
                    TextField("Запасное зеркало (опционально)", text: $jacredMirrorUrl)
                        .textFieldStyle(AppTextFieldStyle())
                        .frame(maxWidth: 340)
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

                Divider()

                Toggle("Проверять обновления автоматически", isOn: Binding(
                    get: { vm.appState.autoCheckUpdates },
                    set: { vm.setAutoCheckUpdates($0) }
                ))
                .toggleStyle(.switch)
                Text("Тихая проверка новых версий при запуске. При обновлении библиотека, прогресс и настройки сохраняются.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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

    private var cpuInfoPopover: some View {
        let tiers = CpuCorePolicy.tierDescriptions()
        return VStack(alignment: .leading, spacing: 8) {
            Text("Ядра CPU (в системе: \(CpuCorePolicy.totalCores))")
                .font(.subheadline)
                .fontWeight(.semibold)

            VStack(alignment: .leading, spacing: 6) {
                Text("Минимум: \(tiers.low)")
                Text("Средне: \(tiers.mid)")
                Text("Максимум: \(tiers.high)")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(width: 300, alignment: .leading)
        .background(AppPalette.surface)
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
            VStack(spacing: 4) {
                if let thumb = IconManager.thumbnail(for: option.id) {
                    Image(nsImage: thumb)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 42, height: 42)
                } else {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.secondary.opacity(0.12))
                        .frame(width: 42, height: 42)
                }
                Text(option.title)
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .foregroundStyle(isSelected ? Color.accentColor : .primary)
            }
            .padding(5)
            .frame(maxWidth: .infinity)
            .background(isSelected ? Color.accentColor.opacity(0.16) : AppPalette.input)
            .cornerRadius(9)
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(isSelected ? Color.accentColor : AppPalette.border, lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}
