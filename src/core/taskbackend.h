#ifndef TASKBACKEND_H
#define TASKBACKEND_H

#include <QObject>
#include <QHash>
#include <QMap>
#include <QMultiHash>
#include <QProcess>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QFileSystemWatcher>
#include <QFuture>
#include <QImage>
#include <QMutex>
#include <QPointer>
#include <QQuickImageProvider>
#include <QVariantList>
#include <QVariantMap>
#include <QWindow>

class QQuickWindow;
class QThread;
class DockAudioClient;
class DockSnapshotWorker;
class DockUnityLauncherService;
class DockBrowserDownloadWatcher;
class PlasmaWaylandManager;

class TaskBackend : public QObject
{
    Q_OBJECT
    friend class DockAppLauncher;
    friend class DockSnapshotWorker;
    Q_PROPERTY(bool activeWindowCoversWorkArea READ activeWindowCoversWorkArea NOTIFY activeWindowCoversWorkAreaChanged)
    Q_PROPERTY(bool activeWindowMaximized READ activeWindowMaximized NOTIFY activeWindowMaximizedChanged)
    Q_PROPERTY(bool activeWindowFullscreen READ activeWindowFullscreen NOTIFY activeWindowFullscreenChanged)
    Q_PROPERTY(bool fullscreenOnMonitor READ fullscreenOnMonitor NOTIFY fullscreenOnMonitorChanged)
    Q_PROPERTY(bool fullscreenBrowserOnMonitor READ fullscreenBrowserOnMonitor NOTIFY fullscreenBrowserOnMonitorChanged)
    Q_PROPERTY(QString fullscreenBrowserClasses READ fullscreenBrowserClasses WRITE setFullscreenBrowserClasses NOTIFY
                   fullscreenBrowserClassesChanged)
    Q_PROPERTY(bool windowManagementAvailable READ windowManagementAvailable CONSTANT)
    Q_PROPERTY(bool screencastAvailable READ screencastAvailable CONSTANT)
    Q_PROPERTY(bool windowThumbnailsAvailable READ windowThumbnailsAvailable CONSTANT)
    Q_PROPERTY(bool isHyprland READ isHyprland CONSTANT)
    Q_PROPERTY(bool windowOverviewOnRefocus READ windowOverviewOnRefocus WRITE setWindowOverviewOnRefocus NOTIFY
                   windowOverviewOnRefocusChanged)
    Q_PROPERTY(QVariantMap notificationBadges READ notificationBadges NOTIFY notificationBadgesChanged)
    Q_PROPERTY(QVariantMap launcherProgress READ launcherProgress NOTIFY launcherProgressChanged)
    Q_PROPERTY(int trashCount READ trashCount NOTIFY trashStateChanged)
    Q_PROPERTY(bool trashIsEmpty READ trashIsEmpty NOTIFY trashStateChanged)
    Q_PROPERTY(bool systemPrefersDark READ systemPrefersDark NOTIFY systemPrefersDarkChanged)
    Q_PROPERTY(QVariantList availableScreens READ availableScreens NOTIFY screensChanged)
    Q_PROPERTY(bool filterByCurrentDesktop READ filterByCurrentDesktop WRITE setFilterByCurrentDesktop NOTIFY
                   filterByCurrentDesktopChanged)
    Q_PROPERTY(bool autoCaptureMinimizedThumbnails READ autoCaptureMinimizedThumbnails WRITE
                   setAutoCaptureMinimizedThumbnails NOTIFY autoCaptureMinimizedThumbnailsChanged)
    Q_PROPERTY(int iconThemeRevision READ iconThemeRevision NOTIFY iconThemeRevisionChanged)

  public:
    explicit TaskBackend(QObject *parent = nullptr, bool deferStartupWork = false);
    ~TaskBackend() override;

    void startDeferredInitialization();

    void setMainWindow(QWindow *win);
    QWindow *mainWindow() const { return m_mainWindow; }

    bool activeWindowCoversWorkArea() const { return m_activeWindowCoversWorkArea; }
    bool activeWindowMaximized() const { return m_activeWindowMaximized; }
    bool activeWindowFullscreen() const { return m_activeWindowFullscreen; }
    bool fullscreenOnMonitor() const { return m_activeWindowFullscreen; }
    bool fullscreenBrowserOnMonitor() const { return m_fullscreenBrowserOnMonitor; }
    QString fullscreenBrowserClasses() const { return m_fullscreenBrowserClasses; }
    void setFullscreenBrowserClasses(const QString &classesCsv);
    bool isDockFullscreenHidden() const { return m_dockFullscreenHidden; }
    bool windowManagementAvailable() const;
    bool screencastAvailable() const;
    bool windowThumbnailsAvailable() const;
    bool isHyprland() const;
    bool isPlasmaWaylandNativeActive() const;
    bool systemPrefersDark() const;
    QVariantList availableScreens() const;
    bool filterByCurrentDesktop() const;
    void setFilterByCurrentDesktop(bool enabled);
    int iconThemeRevision() const { return m_iconThemeRevision; }
    bool eventFilter(QObject *watched, QEvent *event) override;

    Q_INVOKABLE QString detectDistroLogoIcon() const;
    Q_INVOKABLE QVariantMap defaultFileManagerApp() const;
    Q_INVOKABLE QVariantList defaultFirstRunApps() const;
    Q_INVOKABLE bool isLocalDirectory(const QString &urlOrPath) const;
    Q_INVOKABLE QVariantMap parseFolderDropInfo(const QString &urlOrPath) const;
    QVariantMap resolveAppMetadata(const QString &combinedClassLower, const QString &titleLower,
                                   const QString &procCmdLower, const QString &rawAppId) const;

    Q_INVOKABLE void updateExclusiveZone(int size);
    /// Oculta/restaura a superfície LayerShell da doca de forma limpa durante tela cheia.
    Q_INVOKABLE void setDockFullscreenHidden(bool hidden, int restoreExclusiveZone = -1);
    /// 0 = None, 1 = Exclusive, 2 = OnDemand (LayerShellQt::Window::KeyboardInteractivity).
    Q_INVOKABLE void applyLayerShellKeyboardMode(int keyboardMode);
    /// Se false, a doca não pede ativação ao aparecer (menos interferência nas outras janelas).
    Q_INVOKABLE void setLayerShellActivateOnShow(bool activate);
    /// Define a borda Layer Shell: 0 baixo, 1 topo, 2 esquerda, 3 direita.
    Q_INVOKABLE void applyLayerShellEdge(int edge);
    /// Define o monitor alvo ("" = Principal, "__active__" = Monitor ativo, ou nome do output ex.: "DP-1").
    Q_INVOKABLE void applyLayerShellScreen(const QString &screenName);
    Q_INVOKABLE void initLayerShellPopup(QQuickWindow *win,
                                         const QString &scopeName = QStringLiteral("agildodock-appmenu"),
                                         bool acceptFocus = true);
    Q_INVOKABLE void repositionLayerShellPopup(QQuickWindow *win, int edge, int marginX, int marginY);
    Q_INVOKABLE void setBlurRegion(int x, int y, int w, int h, int radius, bool immediate = false,
                                   int trapezoidSlant = 0);
    Q_INVOKABLE void syncHyprBlurIgnoreAlpha(qreal surfaceAlpha);

    // Ha' janela por tras deste rectangulo (coordenadas logicas do ecra')?
    // A lente de vidro usa isto para se apagar: so' consegue refractar o
    // wallpaper, por isso sobre uma janela estaria a inventar.
    Q_INVOKABLE bool areaHasWindowBehind(int x, int y, int w, int h) const;
    /// Habilita ou desabilita blur KWin em qualquer QQuickWindow (ex.: Menu de Aplicativos).
    Q_INVOKABLE void enableWindowBlur(QQuickWindow *win, bool enable = true, int x = 0, int y = 0, int w = 0, int h = 0,
                                      int radius = 24);
    /// Desliga blur KWin (estilo plano ou doca oculta).
    Q_INVOKABLE void clearBlurRegion();
    /// Wayland: remove a faixa superior (em px) da região que recebe ponteiro — cliques passam atrás.
    /// excludeTopPixels <= 0 repõe a superfície completa. Não altera o layout nem os tooltips.
    Q_INVOKABLE void setPointerInputExcludeTop(int excludeTopPixels);
    /// Wayland: restringe a região de ponteiro a um retângulo exato na superfície (w/h <= 0 repõe toda a janela).
    Q_INVOKABLE void setPointerInputRect(int x, int y, int w, int h);
    Q_INVOKABLE QVariantList getUnpinnedApps(const QVariantList &pinnedCmdsVar);
    Q_INVOKABLE QVariantList getAllInstalledApps() const;
    Q_INVOKABLE void forceLaunchApp(const QString &command);
    Q_INVOKABLE void launchApp(const QString &command);
    Q_INVOKABLE void launchAppWithUrls(const QString &command, const QVariantList &urlsOrPaths);
    Q_INVOKABLE bool launchCustomCommand(const QString &command);
    Q_INVOKABLE QVariantList listRecentFolderItems(const QString &folderPathOrCmd, int maxItems = 15) const;
    Q_INVOKABLE void closeApp(const QString &command);
    Q_INVOKABLE void minimizeApp(const QString &command);
    Q_INVOKABLE bool isAppRunning(const QString &command);
    Q_INVOKABLE bool isAppFocused(const QString &command);
    Q_INVOKABLE bool isAppDemandingAttention(const QString &command) const;
    Q_INVOKABLE QVariantList openWindowsForCommand(const QString &command) const;
    Q_INVOKABLE QVariantList minimizedWindows() const;
    Q_INVOKABLE void focusWindowById(const QString &winId);
    Q_INVOKABLE void closeWindowById(const QString &winId);
    Q_INVOKABLE void acquireWindowStream(const QString &uuid);
    Q_INVOKABLE void releaseWindowStream(const QString &uuid);
    Q_INVOKABLE void releaseAllWindowStreams();
    Q_INVOKABLE QVariantMap windowStreamInfo(const QString &uuid) const;
    Q_INVOKABLE void captureWindowSnapshot(const QString &uuid, bool forceRefresh = false);
    Q_INVOKABLE void cacheWindowThumbnail(const QString &uuid, const QVariant &imageVar);
    Q_INVOKABLE bool hasCachedThumbnail(const QString &uuid) const;
    Q_INVOKABLE int thumbnailRevision(const QString &uuid) const;
    QImage cachedWindowThumbnail(const QString &uuid) const;
    Q_INVOKABLE int appWindowCount(const QString &command);
    Q_INVOKABLE void cycleAppWindows(const QString &command, int direction);
    Q_INVOKABLE void adjustVolume(int deltaSteps);
    Q_INVOKABLE void adjustBrightness(int deltaSteps);
    Q_INVOKABLE QVariantList recentItemsForCommand(const QString &command, int maxItems = 5);
    Q_INVOKABLE QVariantMap parseDropInfo(const QString &urlStr);

    /// Informa o Wayland sobre a posição de um ícone para animação de minimizar
    Q_INVOKABLE void reportIconGeometry(const QString &command, int x, int y, int w, int h);
    Q_INVOKABLE void reportWindowGeometryById(const QString &uuid, int x, int y, int w, int h);
    Q_INVOKABLE void reportMinimizedZoneFallbackGeometry(int x, int y, int w, int h);
    Q_INVOKABLE void clearMinimizedZoneFallbackGeometry();

    bool windowOverviewOnRefocus() const { return m_windowOverviewOnRefocus; }
    void setWindowOverviewOnRefocus(bool enabled);
    bool autoCaptureMinimizedThumbnails() const { return m_autoCaptureMinimizedThumbnails; }
    void setAutoCaptureMinimizedThumbnails(bool enabled);
    QVariantMap notificationBadges() const { return m_notificationBadges; }
    QVariantMap launcherProgress() const { return m_launcherProgress; }
    /// Centraliza filtro de apps que não devem aparecer na área dinâmica (ex.: Agildo Monitor).
    Q_INVOKABLE bool shouldHideFromDock(const QString &cmd, const QString &name) const;
    /// Persiste snapshot da lista de apps fixadas com escrita atômica.
    Q_INVOKABLE bool saveDockAppsSnapshot(const QString &dockAppsJson) const;
    /// Recupera snapshot salvo (fallback para .bak se necessário).
    Q_INVOKABLE QString loadDockAppsSnapshot() const;
    /// Persistência genérica para presets/perfis/widgets (JSON).
    Q_INVOKABLE bool writeUserJsonFile(const QString &relativeName, const QString &jsonText) const;
    Q_INVOKABLE QString readUserJsonFile(const QString &relativeName) const;
    /// Backup completo de configurações + apps fixados + perfis + regras em um único arquivo JSON.
    Q_INVOKABLE QVariantMap exportFullBackup(const QString &filePathOrUrl) const;
    Q_INVOKABLE QVariantMap importFullBackup(const QString &filePathOrUrl) const;
    /// Contadores automáticos de notificações não lidas por aplicativo (org.freedesktop.Notifications).
    void recordDesktopNotification(const QString &appName, const QString &desktopEntry);
    Q_INVOKABLE void clearAppNotificationBadge(const QString &command);
    Q_INVOKABLE void clearAllDesktopNotificationBadges();
    /// Contagem leve de lançamentos por app (para a seção "Mais Usados" do Menu de Aplicativos).
    Q_INVOKABLE QVariantMap appLaunchCounts() const;
    Q_INVOKABLE void recordAppLaunch(const QString &command);
    /// Utilitários leves de área de transferência e gerenciador de arquivos para Stacks.
    Q_INVOKABLE void copyTextToClipboard(const QString &text) const;
    Q_INVOKABLE void openContainingFolder(const QString &pathOrUrl) const;
    /// Log de debug com categoria (respeita AGILDO_DOCK_DEBUG e AGILDO_DOCK_DEBUG_CATS).
    Q_INVOKABLE void debugLog(const QString &category, const QString &message) const;
    /// Pausa sinais de progresso durante a animação da onda (evita conflito com blur KWin).
    Q_INVOKABLE void setDockWaveAnimating(bool animating);
    /// Devolve páginas livres do heap ao sistema operacional (glibc malloc_trim).
    Q_INVOKABLE void trimMemory() const;
    /// 0 = ícone do navegador, 1 = pasta Transferências, 2 = Transferências com ícone do arquivo (macOS).
    Q_INVOKABLE void setDownloadProgressDisplayMode(int mode);
    int trashCount() const { return m_trashCount; }
    bool trashIsEmpty() const { return m_trashIsEmpty; }
    Q_INVOKABLE void emptyTrash();
    /// Chamado quando o compositor sinaliza mudanca de janelas (evento, nao polling).
    void notifyExternalWindowsChanged();
    /// Valida se um QScreen é real (ignora placeholder sintético criado durante DPMS/hotplug).
    static bool isUsableWaylandScreen(const QScreen *screen);
    /// Token canônico de comando (reconhece Flatpak, env KEY=VAL, PWAs --app-id e limpa field codes).
    Q_INVOKABLE static QString canonicalAppToken(const QString &command);
    Q_INVOKABLE void moveToTrash(const QVariantList &urlsOrPaths);
    DockAudioClient *audioClient() const { return m_audioClient; }

  signals:
    void windowsUpdated();
    void activeWindowCoversWorkAreaChanged();
    void activeWindowMaximizedChanged();
    void activeWindowFullscreenChanged();
    void fullscreenOnMonitorChanged();
    void fullscreenBrowserOnMonitorChanged();
    void fullscreenBrowserClassesChanged();
    /// Emitido no mesmo tick dos sinais de foreground/dodge (sem coalescing nem adiamento por onda/deslize),
    /// para a barra superior ocultar e revelar em sincronia exata com a doca.
    void foregroundWindowHintsChanged();
    void kwinOverviewExited();
    void windowOverviewOnRefocusChanged();
    void notificationBadgesChanged();
    void launcherProgressChanged();
    /// Só o ícone com cmd correspondente deve reagir (evita repaint global na doca).
    void launcherProgressForCommandChanged(const QString &command);
    void trashStateChanged();
    // Emitido quando a lista de aplicacoes instaladas muda em disco.
    void installedAppsChanged();
    void windowStreamReady(const QString &uuid, quint32 nodeId, quint64 objectSerial);
    void windowStreamClosed(const QString &uuid);
    void windowThumbnailCached(const QString &uuid, int revision);
    void systemPrefersDarkChanged();
    void screensChanged();
    void filterByCurrentDesktopChanged();
    void autoCaptureMinimizedThumbnailsChanged();
    void iconThemeRevisionChanged();
    void dockVolumeAdjusted(int deltaSteps);
    void dockBrightnessAdjusted(int deltaSteps);
    void mainWindowPointerLeft();

  private slots:
    void updateTrashStatus();
    void onKdeIconThemeChanged(int group = 0);
    void onKdeGlobalSettingsChanged(int type, int arg);

  private slots:
    void completeLaunchApp(const QString &command, const QString &winId);
    void completeCloseApp(const QString &command, const QString &winId);
    void flushBlurRegion();
    void mergeUnityLauncherUpdate(const QString &appUri, const QMap<QString, QVariant> &properties);
    void onSniStatusSignal(const QString &status);
    void mergeBrowserDownloadProgress(const QString &command, double progress, bool visible, const QString &filePath,
                                      const QString &fileName);

  private:
    void updateSystemState();
    void pollActiveForegroundHints();
    void syncFromPlasmaWayland();
    bool applyActiveWindowHints(const QString &classLower, const QString &titleLower, const QSize &windowSize);
    void loadKnownApps();
    void loadKnownAppsAsync(bool forceReload = false);
    void ensureKnownAppsLoaded();

    // Vigia as pastas de .desktop e recarrega a lista quando algo la' muda.
    void setupApplicationsWatcher();
    void rebuildExecIndex();

    bool tryShowAppWindowOverview(const QString &command);
    PlasmaWaylandManager *m_waylandManager = nullptr;
    QStringList windowHandlesForCommand(const QString &command, const QHash<QString, QVariantMap> &apps);
    QVariantMap matchRunningLineToApp(const QString &cmdLineLower) const;
    static bool appMatchesRunningCmdLine(const QString &cmdLineLower, const QVariantMap &app);
    bool lactHasVisibleWindow(const QString &command) const;

    static QString readProcCmdlineFile(const QString &path);
    static bool isDolphinScopedCommand(const QString &commandLower);

    void emitWindowsUpdatedCoalesced();
    void setupNotificationBadgeWatcher();
    void refreshNotificationBadgesFromSni();
    void scheduleSniBadgeRefresh();
    void rebuildMergedNotificationBadges();
    QString matchNotificationAppToCommand(const QString &appName, const QString &desktopEntry) const;

  private Q_SLOTS:
    void onSniWatcherChanged(const QString &serviceAndPath);

  private:
    void setupUnityLauncherProgressWatcher();
    void setupBrowserDownloadWatcher();
    void updateBrowserDownloadCommand();
    QString commandForUnityAppUri(const QString &appUri) const;
    void applyLauncherProgressForCommand(const QString &cmd, QVariantMap entry, QVariantMap &next) const;
    void notifyLauncherProgressForCommand(const QString &command, bool urgent = false);
    /// Onde exibir progresso de download de navegador (ver setDownloadProgressDisplayMode).
    QString downloadProgressDockCommand(const QString &sourceCommand) const;
    bool publishLauncherProgressForSource(const QString &sourceCommand, QVariantMap entry);
    void enrichLauncherProgressEntry(QVariantMap &entry) const;
    void reapplyActiveDownloadMetadata();
    static QString iconThemeForDownloadFile(const QString &filePath);
    static QString dockAppsSnapshotPath();
    static QString dockAppsSnapshotBackupPath();
    static QString appDataPathForFile(const QString &relativeName);
    bool debugCategoryEnabled(const QString &category) const;
    bool isOwnDockSurfaceActive() const;

    QHash<QString, QVariantMap> knownApps;
    QMultiHash<QString, QVariantMap> m_appsByExec;
    QList<QVariantMap> m_pwaApps;
    QHash<QString, QString> m_desktopBasenameToCmd;
    QHash<QString, QString> m_desktopEntryToCmd;
    QHash<QString, QString> m_execBasenameToCmd;
    DockUnityLauncherService *m_unityLauncher = nullptr;
    DockBrowserDownloadWatcher *m_browserDownloadWatcher = nullptr;
    DockAudioClient *m_audioClient = nullptr;
    QWindow *m_mainWindow = nullptr;

    QSet<QString> m_runningCmdLines;
    QString m_lastActiveWindowUuid;
    QTimer *m_clearLastActiveTimer = nullptr;
    QTimer *m_overviewExitTimer = nullptr;
    bool m_kwinOverviewWasActive = false;
    QString m_activeAppClass;
    QString m_activeAppTitle;
    bool m_activeWindowCoversWorkArea = false;
    int m_dockEdge = 0;
    int m_lastExclusiveZone = 0;
    bool m_activeWindowMaximized = false;
    bool m_activeWindowFullscreen = false;
    bool m_fullscreenBrowserOnMonitor = false;
    QString m_fullscreenBrowserClasses = QStringLiteral(
        "zen,zen-alpha,zen-browser,app.zen_browser.zen,firefox,firefox-esr,org.mozilla.firefox,chromium,google-chrome,"
        "brave-browser,vivaldi,vivaldi-stable,microsoft-edge,opera,librewolf,floorp");
    QSet<QString> m_fullscreenBrowserClassesSet;
    bool m_dockFullscreenHidden = false;

    /// Evita filas de escaneamentos /proc sobrepostos em máquinas lentas.
    bool m_procScanRunning = false;
    /// Evita varreduras SNI D-Bus sobrepostas.
    bool m_sniBadgeRefreshRunning = false;
    /// Evita releituras sobrepostas do IPC de janelas do Hyprland numa rajada de eventos.
    bool m_externalWindowRefreshRunning = false;
    /// Garante uma nova releitura caso um evento (ex.: openwindow) chegue durante a releitura atual.
    bool m_externalWindowRefreshQueued = false;
    /// Garante no máximo uma releitura única de assentamento (120 ms) quando openwindow chega antes do 1º frame.
    bool m_externalWindowSettlePending = false;
    void runExternalWindowsRefresh(bool isSettleRetry);
    /// Última região de blur aplicada — evita recomposição quando x/y/w/h não mudam.
    bool m_hasLastBlur = false;
    int m_lastBlurX = 0;
    int m_lastBlurY = 0;
    int m_lastBlurW = 0;
    int m_lastBlurH = 0;
    int m_lastBlurRadius = 0;
    int m_lastBlurSlant = 0;
    /// Coalesce várias chamadas QML no mesmo ciclo de eventos antes de falar com o KWin.
    bool m_blurFlushPending = false;
    int m_pendingBlurX = 0;
    int m_pendingBlurY = 0;
    int m_pendingBlurW = 0;
    int m_pendingBlurH = 0;
    int m_pendingBlurRadius = 0;
    int m_pendingBlurSlant = 0;
    /// Descarta conclusões antigas quando há vários cliques rápidos no mesmo comando.
    QHash<QString, quint64> m_launchSeq;
    QHash<QString, quint64> m_closeSeq;
    bool m_debugLogsEnabled = false;
    bool m_windowsUpdatedPending = false;
    bool m_windowOverviewOnRefocus = true;
    QVariantMap m_notificationBadges;
    QVariantMap m_sniBadges;
    QHash<QString, int> m_desktopNotificationBadges;
    struct UnityBadgeState {
        int count = 0;
        bool countVisible = false;
        bool urgent = false;
    };
    QHash<QString, UnityBadgeState> m_unityBadgeStates;
    QHash<QString, int> m_unityLauncherBadges;
    mutable bool m_launchCountsLoaded = false;
    mutable QHash<QString, int> m_appLaunchCounts;
    QVariantMap m_launcherProgress;
    QTimer *m_sniBadgeDebounceTimer = nullptr;
    QTimer *m_progressNotifyTimer = nullptr;
    QSet<QString> m_pendingProgressNotifyCmds;
    void setupTrashWatcher();
    QFileSystemWatcher *m_trashWatcher = nullptr;
    QFileSystemWatcher *m_appsWatcher = nullptr;
    QTimer *m_appsReloadTimer = nullptr;
    int m_trashCount = 0;
    bool m_trashIsEmpty = true;
    bool m_dockWaveAnimating = false;
    bool m_windowsUpdatedDeferredForWave = false;
    int m_downloadProgressDisplayMode = 2;
    bool m_hasPointerMask = false;
    bool m_lastPointerMaskUsesRect = false;
    int m_lastPointerMaskExcludeTop = -1;
    QRect m_lastPointerMaskRect;
    QSize m_lastPointerMaskWindowSize;
    int m_lastPointerMaskAnchors = -1;

    void evictWindowThumbnail(const QString &uuid);
    void storePreparedWindowThumbnail(const QString &uuid, const QImage &preparedImg);
    void flushBlurRegionWithCommit(bool allowManualCommit);
    void startPendingSnapshotStream(const QString &uuid, quint32 nodeId, quint64 objectSerial);
    void cancelPendingSnapshot(const QString &uuid);
    void ensureSnapshotWorker();
    void shutdownSnapshotWorker();
    void onWorkerSnapshotCaptured(const QString &uuid, const QImage &preparedImg);
    void onWorkerSnapshotFailed(const QString &uuid);
    mutable QMutex m_thumbCacheMutex;
    QHash<QString, QImage> m_windowThumbCache;
    QHash<QString, int> m_windowThumbRev;
    QHash<QString, qint64> m_windowThumbTimestampMs;
    QStringList m_windowThumbLru;
    QSet<QString> m_pendingSnapshotUuids;
    QHash<QString, quint64> m_snapshotRequestSeq;
    QSet<QString> m_activeSnapshotUuids;
    QStringList m_hyprSnapshotQueue;
    QThread *m_snapshotThread = nullptr;
    DockSnapshotWorker *m_snapshotWorker = nullptr;
    bool m_autoCaptureMinimizedThumbnails = false;

    QString m_desiredScreenName;
    QString m_appliedScreenName;
    bool m_suspendedForNoScreen = false;
    QTimer *m_screenReapplyTimer = nullptr;
    bool m_filterByCurrentDesktop = false;

    void setupIconThemeWatcher();
    void scheduleIconThemeRefresh(bool force);
    void refreshSystemIconTheme();
    QString readConfiguredIconTheme() const;
    QFileSystemWatcher *m_iconThemeWatcher = nullptr;
    QTimer *m_iconThemeRefreshTimer = nullptr;
    QString m_lastAppliedIconTheme;
    int m_iconThemeRevision = 0;
    bool m_iconThemeRefreshForced = false;
    bool m_knownAppsLoaded = false;
    bool m_knownAppsLoading = false;
    bool m_knownAppsReloadPending = false;
    bool m_deferredInitStarted = false;
    bool m_deferredWatchersStarted = false;
    QFuture<QHash<QString, QVariantMap>> m_knownAppsFuture;
};

class DockWindowThumbProvider : public QQuickImageProvider
{
  public:
    explicit DockWindowThumbProvider(TaskBackend *backend);
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

  private:
    QPointer<TaskBackend> m_backend;
};

#endif // TASKBACKEND_H
