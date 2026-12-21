#ifndef DOCK_TOPBAR_BACKEND_H
#define DOCK_TOPBAR_BACKEND_H

#include <QDBusAbstractAdaptor>
#include <QHash>
#include <QImage>
#include <QMutex>
#include <QObject>
#include <QPointer>
#include <QQuickImageProvider>
#include <QQuickWindow>
#include <QRect>
#include <QRegion>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

class QDBusMessage;
class QFileSystemWatcher;
class QNetworkAccessManager;
class KModifierKeyInfo;
class TaskBackend;
class DockNotificationAdaptor;
class DockStatusNotifierWatcherAdaptor;
class DockHardwareMonitor;

class DockTopBarBackend : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(bool globalMenuEnabled READ globalMenuEnabled WRITE setGlobalMenuEnabled NOTIFY globalMenuEnabledChanged)

    // Janela ativa & Menu Global (com.canonical.dbusmenu)
    Q_PROPERTY(QString activeAppName READ activeAppName NOTIFY activeAppChanged)
    Q_PROPERTY(QString activeAppIcon READ activeAppIcon NOTIFY activeAppChanged)
    Q_PROPERTY(QString activeAppCmd READ activeAppCmd NOTIFY activeAppChanged)
    Q_PROPERTY(QString activeWindowUuid READ activeWindowUuid NOTIFY activeAppChanged)
    Q_PROPERTY(QString activeWindowTitle READ activeWindowTitle NOTIFY activeAppChanged)
    Q_PROPERTY(bool activeWindowFullscreen READ activeWindowFullscreen NOTIFY activeAppChanged)
    Q_PROPERTY(bool activeWindowMaximized READ activeWindowMaximized NOTIFY activeAppChanged)
    Q_PROPERTY(bool activeWindowOverlapsTopBar READ activeWindowOverlapsTopBar NOTIFY activeAppChanged)
    Q_PROPERTY(bool hasGlobalMenu READ hasGlobalMenu NOTIFY globalMenuChanged)
    Q_PROPERTY(QVariantList globalMenuItems READ globalMenuItems NOTIFY globalMenuChanged)
    Q_PROPERTY(QVariantList popupMenuItems READ popupMenuItems NOTIFY popupMenuChanged)
    Q_PROPERTY(int activePopupMenuId READ activePopupMenuId NOTIFY popupMenuChanged)

    // Áreas de trabalho virtuais
    Q_PROPERTY(QVariantList virtualDesktops READ virtualDesktops NOTIFY virtualDesktopsChanged)

    // Bandeja do sistema (SNI / StatusNotifierWatcher)
    Q_PROPERTY(QVariantList trayItems READ trayItems NOTIFY trayItemsChanged)

    // Centro de Controle: Áudio, Brilho, Energia, Bloqueio de Tela, Rede, Bluetooth, Mídia, Bateria, Notificações
    Q_PROPERTY(int volumePercent READ volumePercent NOTIFY audioChanged)
    Q_PROPERTY(bool volumeMuted READ volumeMuted NOTIFY audioChanged)
    Q_PROPERTY(QVariantList audioOutputs READ audioOutputs NOTIFY audioOutputsChanged)
    Q_PROPERTY(QString defaultAudioOutputName READ defaultAudioOutputName NOTIFY audioOutputsChanged)
    Q_PROPERTY(bool hasBrightness READ hasBrightness NOTIFY brightnessChanged)
    Q_PROPERTY(int brightnessPercent READ brightnessPercent NOTIFY brightnessChanged)
    Q_PROPERTY(QString brightnessDisplayLabel READ brightnessDisplayLabel NOTIFY brightnessChanged)
    Q_PROPERTY(bool nightLightAvailable READ nightLightAvailable NOTIFY nightLightChanged)
    Q_PROPERTY(bool nightLightActive READ nightLightActive NOTIFY nightLightChanged)
    Q_PROPERTY(int nightLightTemperature READ nightLightTemperature NOTIFY nightLightChanged)
    Q_PROPERTY(bool hasPowerProfiles READ hasPowerProfiles NOTIFY powerProfileChanged)
    Q_PROPERTY(QString powerProfile READ powerProfile NOTIFY powerProfileChanged)
    Q_PROPERTY(QStringList powerProfileChoices READ powerProfileChoices NOTIFY powerProfileChanged)
    Q_PROPERTY(bool screenLockInhibited READ screenLockInhibited NOTIFY screenLockInhibitedChanged)
    Q_PROPERTY(bool doNotDisturb READ doNotDisturb WRITE setDoNotDisturb NOTIFY notificationsChanged)
    Q_PROPERTY(QVariantList notifications READ notifications NOTIFY notificationsChanged)
    Q_PROPERTY(int unreadNotificationCount READ unreadNotificationCount NOTIFY notificationsChanged)
    Q_PROPERTY(QVariantMap activeToast READ activeToast NOTIFY activeToastChanged)
    Q_PROPERTY(bool notificationServerOwned READ notificationServerOwned NOTIFY notificationsChanged)
    Q_PROPERTY(bool networkConnected READ networkConnected NOTIFY networkChanged)
    Q_PROPERTY(QString networkType READ networkType NOTIFY networkChanged)
    Q_PROPERTY(QString networkName READ networkName NOTIFY networkChanged)
    Q_PROPERTY(QString networkIcon READ networkIcon NOTIFY networkChanged)
    Q_PROPERTY(bool bluetoothAvailable READ bluetoothAvailable NOTIFY bluetoothChanged)
    Q_PROPERTY(bool bluetoothPowered READ bluetoothPowered NOTIFY bluetoothChanged)
    Q_PROPERTY(QVariantList bluetoothDevices READ bluetoothDevices NOTIFY bluetoothChanged)
    Q_PROPERTY(QVariantList wifiNetworks READ wifiNetworks NOTIFY networkDetailsChanged)
    Q_PROPERTY(QVariantList vpnConnections READ vpnConnections NOTIFY networkDetailsChanged)
    Q_PROPERTY(bool networkDetailsBusy READ networkDetailsBusy NOTIFY networkDetailsChanged)
    Q_PROPERTY(QObject *hardware READ hardware CONSTANT)
    Q_PROPERTY(bool hardwareMonitorEnabled READ hardwareMonitorEnabled WRITE setHardwareMonitorEnabled NOTIFY
                   hardwareMonitorEnabledChanged)
    Q_PROPERTY(bool osdEnabled READ osdEnabled WRITE setOsdEnabled NOTIFY osdEnabledChanged)
    Q_PROPERTY(QVariantMap osdState READ osdState NOTIFY osdStateChanged)
    Q_PROPERTY(bool weatherEnabled READ weatherEnabled WRITE setWeatherEnabled NOTIFY weatherChanged)
    Q_PROPERTY(bool weatherLoaded READ weatherLoaded NOTIFY weatherChanged)
    Q_PROPERTY(bool weatherLoading READ weatherLoading NOTIFY weatherChanged)
    Q_PROPERTY(int weatherTempC READ weatherTempC NOTIFY weatherChanged)
    Q_PROPERTY(int weatherMinC READ weatherMinC NOTIFY weatherChanged)
    Q_PROPERTY(int weatherMaxC READ weatherMaxC NOTIFY weatherChanged)
    Q_PROPERTY(QString weatherCondition READ weatherCondition NOTIFY weatherChanged)
    Q_PROPERTY(QString weatherIconName READ weatherIconName NOTIFY weatherChanged)
    Q_PROPERTY(QString weatherCity READ weatherCity NOTIFY weatherChanged)
    Q_PROPERTY(QString weatherManualCity READ weatherManualCity WRITE setWeatherManualCity NOTIFY weatherChanged)
    Q_PROPERTY(bool focusRunning READ focusRunning NOTIFY focusTimerChanged)
    Q_PROPERTY(bool focusPaused READ focusPaused NOTIFY focusTimerChanged)
    Q_PROPERTY(int focusRemainingSec READ focusRemainingSec NOTIFY focusTimerChanged)
    Q_PROPERTY(int focusDurationSec READ focusDurationSec NOTIFY focusTimerChanged)
    Q_PROPERTY(QString focusTimeText READ focusTimeText NOTIFY focusTimerChanged)
    Q_PROPERTY(bool mediaActive READ mediaActive NOTIFY mediaChanged)
    Q_PROPERTY(bool mediaPlaying READ mediaPlaying NOTIFY mediaChanged)
    Q_PROPERTY(QString mediaTitle READ mediaTitle NOTIFY mediaChanged)
    Q_PROPERTY(QString mediaArtist READ mediaArtist NOTIFY mediaChanged)
    Q_PROPERTY(QString mediaArtUrl READ mediaArtUrl NOTIFY mediaChanged)
    Q_PROPERTY(QString mediaPlayerName READ mediaPlayerName NOTIFY mediaChanged)
    Q_PROPERTY(qint64 mediaLengthUs READ mediaLengthUs NOTIFY mediaChanged)
    Q_PROPERTY(qint64 mediaPositionUs READ mediaPositionUs NOTIFY mediaPositionChanged)
    Q_PROPERTY(bool mediaCanSeek READ mediaCanSeek NOTIFY mediaChanged)
    Q_PROPERTY(QVariantList mediaPlayers READ mediaPlayers NOTIFY mediaChanged)
    Q_PROPERTY(QString activeMediaPlayerService READ activeMediaPlayerService NOTIFY mediaChanged)
    Q_PROPERTY(bool hasBattery READ hasBattery NOTIFY batteryChanged)
    Q_PROPERTY(int batteryPercent READ batteryPercent NOTIFY batteryChanged)
    Q_PROPERTY(bool batteryCharging READ batteryCharging NOTIFY batteryChanged)

    // Informações do sistema (para o menu da distro)
    Q_PROPERTY(QString distroPrettyName READ distroPrettyName CONSTANT)
    Q_PROPERTY(QString kernelVersion READ kernelVersion CONSTANT)
    Q_PROPERTY(QString memorySummary READ memorySummary CONSTANT)
    Q_PROPERTY(bool showDesktopSupported READ showDesktopSupported CONSTANT)
    Q_PROPERTY(QString hyprSubmap READ hyprSubmap NOTIFY hyprSubmapChanged)
    Q_PROPERTY(bool hyprGameMode READ hyprGameMode NOTIFY hyprGameModeChanged)
    Q_PROPERTY(bool hyprZenMode READ hyprZenMode NOTIFY hyprZenModeChanged)
    Q_PROPERTY(QString hyprSpecialWorkspace READ hyprSpecialWorkspace NOTIFY hyprSpecialWorkspaceChanged)

  public:
    explicit DockTopBarBackend(TaskBackend *taskBackend, QObject *parent = nullptr);
    ~DockTopBarBackend() override;

    bool enabled() const { return m_enabled; }
    void setEnabled(bool on);
    bool globalMenuEnabled() const { return m_globalMenuEnabled; }
    void setGlobalMenuEnabled(bool on);

    QString activeAppName() const { return m_activeAppName; }
    QString activeAppIcon() const { return m_activeAppIcon; }
    QString activeAppCmd() const { return m_activeAppCmd; }
    QString activeWindowUuid() const { return m_activeWindowUuid; }
    QString activeWindowTitle() const { return m_activeWindowTitle; }
    bool activeWindowFullscreen() const { return m_activeWindowFullscreen; }
    bool activeWindowMaximized() const { return m_activeWindowMaximized; }
    bool activeWindowOverlapsTopBar() const { return m_activeWindowOverlapsTopBar; }
    bool hasGlobalMenu() const { return !m_globalMenuItems.isEmpty(); }
    QVariantList globalMenuItems() const { return m_globalMenuItems; }
    QVariantList popupMenuItems() const { return m_popupMenuItems; }
    int activePopupMenuId() const { return m_activePopupMenuId; }

    QVariantList virtualDesktops() const { return m_virtualDesktops; }
    QVariantList trayItems() const { return m_trayItems; }

    int volumePercent() const { return m_volumePercent; }
    bool volumeMuted() const { return m_volumeMuted; }
    QVariantList audioOutputs() const { return m_audioOutputs; }
    QString defaultAudioOutputName() const { return m_defaultAudioOutputName; }
    bool hasBrightness() const { return m_hasBrightness; }
    int brightnessPercent() const { return m_brightnessPercent; }
    QString brightnessDisplayLabel() const { return m_brightnessDisplayLabel; }
    bool nightLightAvailable() const { return m_nightLightAvailable; }
    bool nightLightActive() const { return m_nightLightActive; }
    int nightLightTemperature() const { return m_nightLightTemperature; }
    bool hasPowerProfiles() const { return !m_powerProfileChoices.isEmpty(); }
    QString powerProfile() const { return m_powerProfile; }
    QStringList powerProfileChoices() const { return m_powerProfileChoices; }
    bool screenLockInhibited() const { return m_screenLockInhibited; }
    bool doNotDisturb() const { return m_doNotDisturb; }
    void setDoNotDisturb(bool on);
    QVariantList notifications() const { return m_notifications; }
    int unreadNotificationCount() const { return m_unreadNotificationCount; }
    QVariantMap activeToast() const { return m_activeToast; }
    bool notificationServerOwned() const { return m_notificationServerOwned; }
    bool networkConnected() const { return m_networkConnected; }
    QString networkType() const { return m_networkType; }
    QString networkName() const { return m_networkName; }
    QString networkIcon() const { return m_networkIcon; }
    bool bluetoothAvailable() const { return m_bluetoothAvailable; }
    bool bluetoothPowered() const { return m_bluetoothPowered; }
    QVariantList bluetoothDevices() const { return m_bluetoothDevices; }
    QVariantList wifiNetworks() const { return m_wifiNetworks; }
    QVariantList vpnConnections() const { return m_vpnConnections; }
    bool networkDetailsBusy() const { return m_networkDetailsBusy; }
    QObject *hardware() const;
    bool hardwareMonitorEnabled() const { return m_hardwareMonitorEnabled; }
    void setHardwareMonitorEnabled(bool on);
    bool osdEnabled() const { return m_osdEnabled; }
    void setOsdEnabled(bool on);
    QVariantMap osdState() const { return m_osdState; }
    bool weatherEnabled() const { return m_weatherEnabled; }
    void setWeatherEnabled(bool on);
    bool weatherLoaded() const { return m_weatherLoaded; }
    bool weatherLoading() const { return m_weatherLoading; }
    int weatherTempC() const { return m_weatherTempC; }
    int weatherMinC() const { return m_weatherMinC; }
    int weatherMaxC() const { return m_weatherMaxC; }
    QString weatherCondition() const { return m_weatherCondition; }
    QString weatherIconName() const { return m_weatherIconName; }
    QString weatherCity() const { return m_weatherCity; }
    QString weatherManualCity() const { return m_weatherManualCity; }
    void setWeatherManualCity(const QString &city);
    bool focusRunning() const { return m_focusRunning; }
    bool focusPaused() const { return m_focusPaused; }
    int focusRemainingSec() const { return m_focusRemainingSec; }
    int focusDurationSec() const { return m_focusDurationSec; }
    QString focusTimeText() const;
    bool mediaActive() const { return m_mediaActive; }
    bool mediaPlaying() const { return m_mediaPlaying; }
    QString mediaTitle() const { return m_mediaTitle; }
    QString mediaArtist() const { return m_mediaArtist; }
    QString mediaArtUrl() const { return m_mediaArtUrl; }
    QString mediaPlayerName() const { return m_mediaPlayerName; }
    qint64 mediaLengthUs() const { return m_mediaLengthUs; }
    qint64 mediaPositionUs() const { return m_mediaPositionUs; }
    bool mediaCanSeek() const { return m_mediaCanSeek; }
    QVariantList mediaPlayers() const { return m_mediaPlayers; }
    QString activeMediaPlayerService() const { return m_activeMprisService; }
    bool hasBattery() const { return m_hasBattery; }
    int batteryPercent() const { return m_batteryPercent; }
    bool batteryCharging() const { return m_batteryCharging; }

    QString distroPrettyName() const { return m_distroPrettyName; }
    QString kernelVersion() const { return m_kernelVersion; }
    QString memorySummary() const { return m_memorySummary; }
    QString hyprSubmap() const { return m_hyprSubmap; }
    void setHyprSubmap(const QString &submap);
    bool hyprGameMode() const { return m_hyprGameMode; }
    bool hyprZenMode() const { return m_hyprZenMode; }
    void setHyprGameModeState(bool active);
    void setHyprZenModeState(bool active);
    void initAgildoWinWatcher();
    void syncAgildoWinState();
    QString hyprSpecialWorkspace() const { return m_hyprSpecialWorkspace; }
    void setHyprSpecialWorkspace(const QString &name);
    void refreshHyprlandWorkspaces();

    QImage sniPixmapForKey(const QString &key) const;

    // Utilitário puro testável para labels com mnemónicos dbusmenu ("_Arquivo" -> "Arquivo").
    static QString cleanMenuLabel(const QString &raw);
    // Utilitário puro testável para limpar marcação HTML simples em corpos de notificação FreeDesktop.
    static QString stripNotificationMarkup(const QString &raw);
    // Utilitário puro testável para extrair saídas de áudio do JSON do `pactl -f json list sinks`.
    static QVariantList parsePactlSinksJson(const QByteArray &jsonData, const QString &defaultSinkName);
    // Utilitários puros testáveis para Wi-Fi, VPN, Open-Meteo e detecção de código 2FA/OTP.
    static QVariantList parseNmcliWifiOutput(const QString &raw);
    static QVariantList parseNmcliVpnOutput(const QString &raw);
    static bool parseOpenMeteoJson(const QByteArray &raw, int &tempC, int &minC, int &maxC, int &wmoCode, bool &isDay);
    static bool parseOpenMeteoGeocodeJson(const QByteArray &raw, double &lat, double &lon, QString &resolvedName);
    static QString extractOtpCode(const QString &summary, const QString &body);

    // LayerShell e blur da barra superior e seus popups
    Q_INVOKABLE void configureTopBarWindow(QQuickWindow *win, bool floating, int barHeight, int topMargin,
                                           int sideMargin, const QString &screenName, bool autoHide, bool reserveSpace,
                                           bool retractedSensorStrip = false, int exclusiveGap = 0);
    Q_INVOKABLE void setTopBarMapped(QQuickWindow *win, bool mapped, bool floating, int barHeight, int topMargin,
                                     int sideMargin, const QString &screenName, bool autoHide, bool reserveSpace,
                                     int exclusiveGap = 0);
    Q_INVOKABLE void setBarSurfaceHidden(bool hidden);
    Q_INVOKABLE void setTopBarSensorMask(QQuickWindow *win, bool sensorOnly, int sensorHeight,
                                         bool deferCommit = false);
    Q_INVOKABLE void initTopBarPopup(QQuickWindow *win, const QString &scopeName, bool nonInteractive = false);
    Q_INVOKABLE void positionTopBarPopup(QQuickWindow *win, int marginLeft, int marginTop, bool anchorRight = false,
                                         int marginRight = 0, int desiredWidth = 0, int desiredHeight = 0,
                                         bool anchorBottom = false);
    Q_INVOKABLE void positionTopBarPopupOverlay(QQuickWindow *win, int topInset = 0, int bottomInset = 0);
    Q_INVOKABLE void positionOsdWindow(QQuickWindow *win, int desiredWidth, int desiredHeight, int bottomMargin = 104);
    Q_INVOKABLE void setTopBarBlur(QQuickWindow *win, bool enable, int x = 0, int y = 0, int w = 0, int h = 0,
                                   int radius = 0);
    Q_INVOKABLE void setTopBarBlurRects(QQuickWindow *win, const QVariantList &rects, int radius = 0);
    Q_INVOKABLE void syncHyprBlurIgnoreAlpha(qreal surfaceAlpha);

    // Menu Global & Janela ativa
    Q_INVOKABLE void refreshActiveWindow();
    void syncForegroundWindowHints();
    Q_INVOKABLE void requestGlobalMenuPopup(int menuId);
    Q_INVOKABLE void requestDbusMenuPopup(const QString &service, const QString &menuPath, int parentId = 0);
    Q_INVOKABLE void requestNestedSubmenu(int submenuId);
    Q_INVOKABLE void triggerActivePopupItem(int itemId);
    Q_INVOKABLE void closeActivePopupMenu();
    Q_INVOKABLE void minimizeActiveWindow();
    Q_INVOKABLE void closeActiveWindow();
    Q_INVOKABLE void newWindowForActiveApp();
    Q_INVOKABLE void resetHyprSubmap();
    Q_INVOKABLE void toggleHyprGameMode();
    Q_INVOKABLE void toggleHyprZenMode();
    Q_INVOKABLE void toggleHyprSpecialWorkspace(const QString &name = QString());
    Q_INVOKABLE void toggleActiveWindowFloating();
    Q_INVOKABLE void toggleActiveWindowPin();
    Q_INVOKABLE void toggleActiveWindowFullscreen();
    Q_INVOKABLE void moveActiveWindowToWorkspace(int workspaceId);

    // Workspaces & Gestos da Barra
    Q_INVOKABLE void activateVirtualDesktop(const QString &desktopId);
    Q_INVOKABLE void switchVirtualDesktopDelta(int delta);
    Q_INVOKABLE void triggerWindowOverview();
    bool showDesktopSupported() const;
    Q_INVOKABLE void toggleShowDesktop();
    Q_INVOKABLE void openSearch();
    Q_INVOKABLE void takeScreenshot(const QString &mode = QStringLiteral("region"));

    // Bandeja do sistema (SNI)
    Q_INVOKABLE void refreshTrayItems();
    Q_INVOKABLE void activateTrayItem(const QString &service, const QString &path, int x, int y);
    Q_INVOKABLE void secondaryActivateTrayItem(const QString &service, const QString &path, int x, int y);
    Q_INVOKABLE void openTrayContextMenu(const QString &service, const QString &path, int x, int y);
    Q_INVOKABLE void scrollTrayItem(const QString &service, const QString &path, int delta,
                                    const QString &orientation = QStringLiteral("vertical"));

    // Centro de controle & sistema
    Q_INVOKABLE void refreshControlCenter();
    Q_INVOKABLE void setVolumePercent(int percent);
    Q_INVOKABLE void adjustVolumeStep(int deltaSteps);
    Q_INVOKABLE void toggleMute();
    Q_INVOKABLE void refreshAudioOutputs();
    Q_INVOKABLE void setDefaultAudioOutput(const QString &sinkName);
    Q_INVOKABLE void setBrightnessPercent(int percent);
    Q_INVOKABLE void toggleNightLight();
    Q_INVOKABLE void setNightLightTemperature(int kelvin);
    Q_INVOKABLE void setPowerProfile(const QString &profile);
    Q_INVOKABLE void setScreenLockInhibited(bool inhibited);
    Q_INVOKABLE void toggleScreenLockInhibited();
    Q_INVOKABLE void toggleDoNotDisturb();
    Q_INVOKABLE void markNotificationsRead();
    Q_INVOKABLE void dismissNotification(uint id);
    Q_INVOKABLE void dismissActiveToast();
    Q_INVOKABLE void clearAllNotifications();
    Q_INVOKABLE void invokeNotificationAction(uint id, const QString &actionKey = QStringLiteral("default"));
    Q_INVOKABLE void setToastHoverPaused(bool paused);
    Q_INVOKABLE void setControlCenterOpen(bool open);
    Q_INVOKABLE void setTopBarPopupOpen(bool open);
    Q_INVOKABLE void triggerOsd(const QString &icon, const QString &label, int value,
                                const QString &valueText = QString(), bool muted = false);
    Q_INVOKABLE void dismissOsd();
    Q_INVOKABLE void copyToClipboard(const QString &text, const QString &osdLabel = QString());
    Q_INVOKABLE void toggleBluetooth();
    Q_INVOKABLE void refreshBluetoothDevices();
    Q_INVOKABLE void toggleBluetoothDevice(const QString &devicePath, bool connect);
    Q_INVOKABLE void refreshNetworkDetails(bool rescan = false);
    Q_INVOKABLE void connectWifiNetwork(const QString &ssid);
    Q_INVOKABLE void toggleVpnConnection(const QString &name, bool currentlyActive);
    Q_INVOKABLE void refreshWeather(bool force = false);
    Q_INVOKABLE void startFocusTimer(int minutes, bool autoDnd = true);
    Q_INVOKABLE void togglePauseFocusTimer();
    Q_INVOKABLE void stopFocusTimer();
    Q_INVOKABLE void mediaPlayPause();
    Q_INVOKABLE void mediaNext();
    Q_INVOKABLE void mediaPrevious();
    Q_INVOKABLE void selectMediaPlayer(const QString &serviceName);
    Q_INVOKABLE void seekMediaToRatio(double ratio);
    Q_INVOKABLE void refreshMediaPosition();

    // Ações do menu da distro
    Q_INVOKABLE void lockScreen();
    Q_INVOKABLE void suspendSystem();
    Q_INVOKABLE void rebootSystem();
    Q_INVOKABLE void shutdownSystem();
    Q_INVOKABLE void logoutSession();
    Q_INVOKABLE void openSystemSettings(const QString &module = QString());
    Q_INVOKABLE void openAboutSystem();
    Q_INVOKABLE void openSystemMonitor();

  Q_SIGNALS:
    void enabledChanged();
    void globalMenuEnabledChanged();
    void activeAppChanged();
    void globalMenuChanged();
    void popupMenuChanged();
    void nestedSubmenuReady(int submenuId, const QVariantList &items);
    void trayMenuReady(const QString &service, const QString &menuPath);
    void virtualDesktopsChanged();
    void trayItemsChanged();
    void audioChanged();
    void audioOutputsChanged();
    void brightnessChanged();
    void nightLightChanged();
    void powerProfileChanged();
    void screenLockInhibitedChanged();
    void notificationsChanged();
    void activeToastChanged();
    void networkChanged();
    void networkDetailsChanged();
    void bluetoothChanged();
    void hardwareMonitorEnabledChanged();
    void osdEnabledChanged();
    void osdStateChanged();
    void weatherChanged();
    void focusTimerChanged();
    void mediaChanged();
    void mediaPositionChanged();
    void batteryChanged();
    void hyprSubmapChanged();
    void hyprGameModeChanged();
    void hyprZenModeChanged();
    void hyprSpecialWorkspaceChanged();

  private Q_SLOTS:
    void onSniItemRegistered(const QString &serviceAndPath);
    void onSniItemUnregistered(const QString &serviceAndPath);
    void onSniItemUpdated(const QDBusMessage &msg);
    void onDbusNameOwnerChanged(const QString &name, const QString &oldOwner, const QString &newOwner);
    void onMprisPropertiesChanged(const QString &iface, const QVariantMap &changed, const QStringList &invalidated);
    void onActiveMenuLayoutUpdated(uint revision, int parentId);
    void onNetworkStateChanged();
    void onBluetoothPropertiesChanged(const QString &iface, const QVariantMap &changed, const QStringList &invalidated);
    void onScreenBrightnessChanged(const QString &displayName, int brightness, const QString &clientName,
                                   const QString &context);
    void onScreenBrightnessRangeChanged(const QString &displayName, int maxBrightness, int brightness);
    void onPowerProfileChanged(const QString &profile);
    void onUPowerProfilesChanged(const QString &iface, const QVariantMap &changed, const QStringList &invalidated);
    void onUPowerDisplayDeviceChanged(const QString &iface, const QVariantMap &changed, const QStringList &invalidated);
    void onNightLightPropertiesChanged(const QString &iface, const QVariantMap &changed,
                                       const QStringList &invalidated);
    void flushPendingBrightness();
    void commitPendingNightLightTemp();

  private:
    friend class DockNotificationAdaptor;
    friend class DockStatusNotifierWatcherAdaptor;
    void initWatchersIfNeeded();
    void syncAppMenuViewRegistration();
    void syncNotificationServerRegistration();
    void syncSniWatcherRegistration();
    void handleSniWatcherRegisterItem(const QString &serviceOrPath, const QString &callerService);
    void handleSniWatcherOwnerLost(const QString &dbusName);
    void loadStaticSystemInfo();
    uint handleIncomingNotification(const QString &appName, uint replacesId, const QString &appIcon,
                                    const QString &summary, const QString &body, const QStringList &actions,
                                    const QVariantMap &hints, int expireTimeout);
    void handleCloseNotification(uint id, uint reason);
    void refreshBrightnessLegacy();
    void refreshNightLight();
    void refreshPowerProfile();
    void refreshPowerProfileUPower();
    void releaseInhibitions();

    // Global menu internals
    void bindActiveAppMenu(const QString &service, const QString &path);
    void fetchTopLevelMenuItems(const QString &service, const QString &path);
    void fetchDbusMenuSubtree(const QString &service, const QString &path, int parentId, bool isTrayPopup);

    // SNI internals
    void fetchSingleSniItem(const QString &serviceAndPath);
    void rebuildTrayItemsList();
    void registerExternalSniHost();
    void unregisterExternalSniHost();

    // Status internals
    void refreshAudio();
    void refreshBrightness();
    void refreshNetwork();
    void refreshBluetooth();
    void refreshMprisPlayers();
    void queryMprisPlayer(const QString &serviceName);
    void refreshBattery();
    void refreshBatteryFromSysfsFallback();
    void fetchWeatherForCoordinates(double lat, double lon, quint64 requestSeq);
    void syncWeatherTimerState();
    void pollCapsLockLed();
    void discoverCapsLockLedPath();
    void syncCapsLockTimerState();
    void onFocusTimerTick();
    void syncHardwareMonitorState();
    void refreshActiveWindowInternal(bool refreshWorkspaces);

    QPointer<TaskBackend> m_taskBackend;
    QPointer<QQuickWindow> m_topBarWindow;
    bool m_enabled = false;
    bool m_globalMenuEnabled = true;
    bool m_appMenuViewRegistered = false;
    bool m_watchersInitialized = false;

    // Active window + app menu state
    QString m_activeAppName;
    QString m_activeAppIcon;
    QString m_activeAppCmd;
    QString m_activeWindowUuid;
    QString m_activeWindowTitle;
    bool m_activeWindowFullscreen = false;
    bool m_activeWindowMaximized = false;
    bool m_activeWindowOverlapsTopBar = false;

    QString m_menuService;
    QString m_menuPath;
    quint64 m_topLevelFetchSeq = 0;
    quint64 m_popupFetchSeq = 0;
    QVariantList m_globalMenuItems;
    QVariantList m_popupMenuItems;
    int m_activePopupMenuId = -1;
    QString m_activePopupService;
    QString m_activePopupPath;

    // Virtual desktops
    QVariantList m_virtualDesktops;

    // SNI tray
    struct SniEntry {
        QString key;
        QString service;
        QString uniqueOwner;
        QString path;
        QString id;
        QString title;
        QString status;
        QString iconName;
        QString menuPath;
        bool itemIsMenu = false;
        bool hasPixmap = false;
        int pixmapRev = 0;
        bool signalsConnected = false;
    };
    void disconnectSniSignals(const SniEntry &entry);
    QHash<QString, SniEntry> m_sniEntries;
    QStringList m_sniOrder;
    QVariantList m_trayItems;
    mutable QMutex m_sniPixmapMutex;
    QHash<QString, QImage> m_sniPixmaps;
    QTimer *m_trayRebuildTimer = nullptr;
    bool m_sniWatcherOwned = false;
    QString m_sniHostServiceName;
    QObject *m_sniWatcherObject = nullptr;
    DockStatusNotifierWatcherAdaptor *m_sniWatcherAdaptor = nullptr;
    QStringList m_ownedSniItems;

    // Audio / Brightness / Network / Bluetooth / MPRIS / Battery
    int m_volumePercent = 100;
    bool m_volumeMuted = false;
    QVariantList m_audioOutputs;
    QString m_defaultAudioOutputName;

    bool m_nightLightAvailable = false;
    bool m_nightLightActive = false;
    int m_nightLightTemperature = 4200;
    int m_pendingNightLightTemp = -1;
    QTimer *m_nightLightTempTimer = nullptr;

    bool m_hasBrightness = false;
    int m_brightnessPercent = 100;
    int m_brightnessMax = 0;
    QString m_brightnessDisplayName;
    QString m_brightnessDisplayLabel;
    bool m_brightnessUsesModernApi = false;
    int m_pendingBrightnessPercent = -1;
    QTimer *m_brightnessApplyTimer = nullptr;

    QString m_powerProfile;
    QStringList m_powerProfileChoices;
    bool m_powerProfileUsesPowerDevil = false;

    bool m_screenLockInhibited = false;
    uint m_screenSaverInhibitCookie = 0;
    uint m_powerInhibitCookie = 0;

    bool m_doNotDisturb = false;
    bool m_notificationServerOwned = false;
    DockNotificationAdaptor *m_notificationAdaptor = nullptr;
    uint m_nextNotificationId = 1;
    QVariantList m_notifications;
    int m_unreadNotificationCount = 0;
    QVariantMap m_activeToast;
    QTimer *m_toastHideTimer = nullptr;
    bool m_toastHoverPaused = false;

    bool m_networkConnected = false;
    QString m_networkType = QStringLiteral("offline");
    QString m_networkName;
    QString m_networkIcon = QStringLiteral("network-offline-symbolic");

    bool m_bluetoothAvailable = false;
    bool m_bluetoothPowered = false;
    QString m_bluetoothAdapterPath;
    QVariantList m_bluetoothDevices;

    QVariantList m_wifiNetworks;
    QVariantList m_vpnConnections;
    bool m_networkDetailsBusy = false;
    QString m_wifiDevicePath;
    QHash<QString, QString> m_wifiApPaths;
    QHash<QString, bool> m_wifiApSecured;
    QHash<QString, QString> m_savedWifiSettingsPaths;
    QHash<QString, QString> m_vpnSettingsPaths;
    QHash<QString, QString> m_vpnActivePaths;

    DockHardwareMonitor *m_hardware = nullptr;
    bool m_hardwareMonitorEnabled = true;

    bool m_osdEnabled = true;
    bool m_osdHydrated = false;
    bool m_controlCenterOpen = false;
    bool m_topBarPopupOpen = false;
    quint64 m_osdSeq = 0;
    QVariantMap m_osdState;
    QTimer *m_osdHideTimer = nullptr;

    QNetworkAccessManager *m_netManager = nullptr;
    bool m_weatherEnabled = false;
    bool m_weatherLoaded = false;
    bool m_weatherLoading = false;
    int m_weatherTempC = 0;
    int m_weatherMinC = 0;
    int m_weatherMaxC = 0;
    QString m_weatherCondition;
    QString m_weatherIconName = QStringLiteral("weather-clear-symbolic");
    QString m_weatherCity;
    QString m_weatherManualCity;
    QString m_weatherGeocodedQuery;
    double m_weatherLat = 0.0;
    double m_weatherLon = 0.0;
    bool m_hasWeatherCoords = false;
    qint64 m_lastWeatherFetchMs = 0;
    quint64 m_weatherRequestSeq = 0;
    QTimer *m_weatherRefreshTimer = nullptr;

    KModifierKeyInfo *m_modifierKeyInfo = nullptr;
    bool m_capsLockUsesNativeModifier = false;
    QByteArray m_capsLockLedPath;
    int m_lastCapsLockState = -1;
    int m_capsLockRescanCounter = 0;
    QTimer *m_capsLockTimer = nullptr;

    bool m_focusRunning = false;
    bool m_focusPaused = false;
    int m_focusDurationSec = 25 * 60;
    int m_focusRemainingSec = 0;
    bool m_focusAutoDndActive = false;
    bool m_focusPrevDndState = false;
    QTimer *m_focusTimer = nullptr;

    QStringList m_mprisServices;
    QString m_activeMprisService;
    bool m_mediaActive = false;
    bool m_mediaPlaying = false;
    QString m_mediaTitle;
    QString m_mediaArtist;
    QString m_mediaArtUrl;
    QString m_mediaPlayerName;
    QString m_mediaTrackId;
    qint64 m_mediaLengthUs = 0;
    qint64 m_mediaPositionUs = 0;
    bool m_mediaCanSeek = false;
    QVariantList m_mediaPlayers;

    bool m_hasBattery = false;
    int m_batteryPercent = 100;
    bool m_batteryCharging = false;

    QString m_distroPrettyName;
    QString m_kernelVersion;
    QString m_memorySummary;
    QString m_hyprSubmap;
    bool m_hyprGameMode = false;
    bool m_hyprZenMode = false;
    QFileSystemWatcher *m_agildoWinWatcher = nullptr;
    QString m_hyprSpecialWorkspace;
    QStringList m_hyprShowDesktopAddresses;
    int m_hyprShowDesktopWorkspace = -1;

    QString m_appliedBarScreenName;
    bool m_barSurfaceHidden = false;
    bool m_lastTopBarBlurEnabled = false;
    QRect m_lastTopBarBlurRect;
    QRegion m_lastTopBarBlurRegion;
    int m_lastTopBarBlurRadius = -1;
    bool m_hasTopBarSensorMask = false;
    bool m_lastTopBarSensorOnly = false;
    int m_lastTopBarSensorH = -1;
    QSize m_lastTopBarMaskWinSize;
};

class DockNotificationAdaptor : public QDBusAbstractAdaptor
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.Notifications")

  public:
    explicit DockNotificationAdaptor(DockTopBarBackend *parent);

  public Q_SLOTS:
    QStringList GetCapabilities();
    QString GetServerInformation(QString &vendor, QString &version, QString &spec_version);
    uint Notify(const QString &app_name, uint replaces_id, const QString &app_icon, const QString &summary,
                const QString &body, const QStringList &actions, const QVariantMap &hints, int expire_timeout);
    void CloseNotification(uint id);

  Q_SIGNALS:
    void NotificationClosed(uint id, uint reason);
    void ActionInvoked(uint id, const QString &action_key);

  private:
    DockTopBarBackend *m_backend = nullptr;
};

class DockStatusNotifierWatcherAdaptor : public QDBusAbstractAdaptor
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.kde.StatusNotifierWatcher")
    Q_PROPERTY(QStringList RegisteredStatusNotifierItems READ registeredStatusNotifierItems)
    Q_PROPERTY(bool IsStatusNotifierHostRegistered READ isStatusNotifierHostRegistered)
    Q_PROPERTY(int ProtocolVersion READ protocolVersion)

  public:
    DockStatusNotifierWatcherAdaptor(QObject *dbusObject, DockTopBarBackend *backend);

    QStringList registeredStatusNotifierItems() const;
    bool isStatusNotifierHostRegistered() const;
    int protocolVersion() const;

  public Q_SLOTS:
    void RegisterStatusNotifierItem(const QString &service, const QDBusMessage &message);
    void RegisterStatusNotifierHost(const QString &service);

  Q_SIGNALS:
    void StatusNotifierItemRegistered(const QString &service);
    void StatusNotifierItemUnregistered(const QString &service);
    void StatusNotifierHostRegistered();
    void StatusNotifierHostUnregistered();

  private:
    DockTopBarBackend *m_backend = nullptr;
};

class DockSniIconProvider : public QQuickImageProvider
{
  public:
    explicit DockSniIconProvider(DockTopBarBackend *backend);
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

  private:
    QPointer<DockTopBarBackend> m_backend;
};

#endif // DOCK_TOPBAR_BACKEND_H
