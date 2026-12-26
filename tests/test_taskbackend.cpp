#include "taskbackend.h"

#include <QTest>
#include <QSignalSpy>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileDevice>
#include <QFileInfo>
#include <QImage>
#include <QLocalSocket>
#include <QLockFile>
#include <QProcess>
#include <QProcessEnvironment>
#include <QQuickWindow>
#include <QSet>
#include <QSettings>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QThread>
#include <QTimer>
#include <QUrl>
#include <QtConcurrent/QtConcurrentRun>

#include <atomic>
#include <memory>
#include <signal.h>
#include <vector>

#include <LayerShellQt/Window>

#include "dock_app_launcher.h"
#include "dock_audio_client.h"
#include "dock_config_manager.h"
#include "dock_hardware_monitor.h"
#include "dock_hyprland_helper.h"
#include "dock_icon_provider.h"
#include "dock_ipc_server.h"
#include "dock_process_scanner.h"
#include "dock_topbar_backend.h"
#include "dock_unity_launcher.h"
#include "dock_window_management.h"

class TestTaskBackend : public QObject
{
    Q_OBJECT

  private slots:
    void initTestCase();
    void cleanupTestCase();
    void parseDropInfoFileUrl();
    void parseDropInfoQuoted();
    void shouldHideFromDockSelf();
    void userJsonFileReadWrite();
    void hyprlandClientMatching();
    void hyprlandDolphinMatching();
    void detectDistroLogoIconNonEmpty();
    void defaultFirstRunAppsHasEntries();
    void folderDropAndRecentItems();
    void windowThumbProviderPercentEncodedAndBlankRejection();
    void topBarMenuLabelAndSniProvider();
    void fullscreenAndMaximizedGeometryHelpers();
    void hardwareMonitorParsers();
    void networkAndWeatherParsers();
    void fullBackupExportImportRoundtrip();
    void fullBackupRejectsCorruptEmbeddedJsonAtomically();
    void processScannerCmdlineAndMatching();
    void appLauncherResolvePlan();
    void customCommandValidationAndUrlLaunch();
    void ipcServerSecurityAndFraming();
    void ipcInstanceLockAndRecovery();
    void weatherDisabledByDefault();
    void monochromeIconTintPreservesLuminanceDetails();
    void resolveAppMetadataMatchesDesktopAndFallback();
    void parseDropInfoIgnoresDesktopActionSections();
    void audioClientHelpersAndSinkIcons();
    void parseDesktopLaunchInfoReadsMainSectionOnly();
    void deferredStartupLoadsKnownAppsAsync();
    void startDetachedInAppScopeDoubleForkAndEnv();
    void layerShellPopupAnchorsAndFullscreenOverlay();
    void parseDropInfoFallsBackWhenCustomIconUnreadable();
    void canonicalAppTokenAndFlatpakDeduplication();
    void knownAppsIncludesDiscordTelegramObsidian();
    void unityLauncherCountBadgesEndToEnd();
    void trayMenuRequestDoesNotPoisonActivePopupMenuId();
    void usableWaylandScreenGuard();
    void hyprlandFullscreenBrowserAllowlistAndFailSafe();
};

static std::unique_ptr<QTemporaryDir> s_testEnvDir;

static int initAppDetails()
{
    s_testEnvDir = std::make_unique<QTemporaryDir>();
    if (s_testEnvDir->isValid()) {
        QDir(s_testEnvDir->path()).mkpath(QStringLiteral("config"));
        QDir(s_testEnvDir->path()).mkpath(QStringLiteral("data/applications"));
        qputenv("XDG_CONFIG_HOME", (s_testEnvDir->path() + QStringLiteral("/config")).toUtf8());
        qputenv("XDG_DATA_HOME", (s_testEnvDir->path() + QStringLiteral("/data")).toUtf8());
    }
    QCoreApplication::setOrganizationName(QStringLiteral("AgildoSoft"));
    QCoreApplication::setApplicationName(QStringLiteral("AgildoDock"));
    return 0;
}
static int s_dummyInit = initAppDetails();

void TestTaskBackend::initTestCase() {}

void TestTaskBackend::cleanupTestCase()
{
    s_testEnvDir.reset();
}

void TestTaskBackend::parseDropInfoFileUrl()
{
    TaskBackend backend;
    QVariantMap res = backend.parseDropInfo(QStringLiteral("file:///usr/share/applications/org.kde.dolphin.desktop"));
    QCOMPARE(res.value(QStringLiteral("desktopPath")).toString(),
             QStringLiteral("/usr/share/applications/org.kde.dolphin.desktop"));
}

void TestTaskBackend::parseDropInfoQuoted()
{
    TaskBackend backend;
    QVariantMap res = backend.parseDropInfo(QStringLiteral("\"/usr/share/applications/org.kde.konsole.desktop\""));
    QCOMPARE(res.value(QStringLiteral("desktopPath")).toString(),
             QStringLiteral("/usr/share/applications/org.kde.konsole.desktop"));
}

void TestTaskBackend::shouldHideFromDockSelf()
{
    TaskBackend backend;
    QVERIFY(backend.shouldHideFromDock(QStringLiteral("agildodock"), QStringLiteral("Agildo Dock")));
    QVERIFY(backend.shouldHideFromDock(QStringLiteral("agildomonitor"), QStringLiteral("Agildo Monitor")));
    QVERIFY(!backend.shouldHideFromDock(QStringLiteral("dolphin"), QStringLiteral("Dolphin")));
}

void TestTaskBackend::userJsonFileReadWrite()
{
    TaskBackend backend;
    const QString testFile = QStringLiteral("test_unit_data.json");
    const QString testContent = QStringLiteral("{\"test\": 123}");

    QVERIFY(backend.writeUserJsonFile(testFile, testContent));
    const QString readBack = backend.readUserJsonFile(testFile);
    QCOMPARE(readBack, testContent);
}

void TestTaskBackend::hyprlandClientMatching()
{
    HyprClient zenClient;
    zenClient.address = QStringLiteral("0x1234");
    zenClient.cls = QStringLiteral("zen-beta");
    zenClient.initialClass = QStringLiteral("zen-beta");
    zenClient.title = QStringLiteral("Google - Zen Browser");
    zenClient.mapped = true;

    QHash<QString, QVariantMap> knownApps;
    QVariantMap zenApp;
    zenApp[QStringLiteral("cmd")] = QStringLiteral("zen-browser");
    zenApp[QStringLiteral("name")] = QStringLiteral("Zen Browser");
    zenApp[QStringLiteral("wmclass")] = QStringLiteral("zen-beta");
    knownApps.insert(QStringLiteral("zen-browser"), zenApp);

    QVERIFY(DockHyprlandHelper::clientMatchesCommand(zenClient, QStringLiteral("zen-browser"), knownApps));
    QVERIFY(!DockHyprlandHelper::clientMatchesCommand(zenClient, QStringLiteral("dolphin"), knownApps));

    // Regressão: título de outro app contendo o nome do app (ex.: Antigravity com "iLoader" no título)
    // não pode casar com o comando do iloader.
    QVariantMap iloaderApp;
    iloaderApp[QStringLiteral("cmd")] = QStringLiteral("iloader");
    iloaderApp[QStringLiteral("name")] = QStringLiteral("iloader");
    iloaderApp[QStringLiteral("wmclass")] = QStringLiteral("iloader");
    knownApps.insert(QStringLiteral("iloader"), iloaderApp);

    HyprClient antigravityClient;
    antigravityClient.address = QStringLiteral("0x9999");
    antigravityClient.cls = QStringLiteral("antigravity-app");
    antigravityClient.initialClass = QStringLiteral("antigravity-app");
    antigravityClient.title = QStringLiteral("Atualização do iLoader - Antigravity");
    antigravityClient.mapped = true;

    HyprClient iloaderClient;
    iloaderClient.address = QStringLiteral("0x9998");
    iloaderClient.cls = QStringLiteral("iloader");
    iloaderClient.initialClass = QStringLiteral("iloader");
    iloaderClient.title = QStringLiteral("iloader");
    iloaderClient.mapped = true;

    QVERIFY(!DockHyprlandHelper::clientMatchesCommand(antigravityClient, QStringLiteral("iloader"), knownApps));
    QVERIFY(DockHyprlandHelper::clientMatchesCommand(iloaderClient, QStringLiteral("iloader"), knownApps));
}

void TestTaskBackend::hyprlandDolphinMatching()
{
    QHash<QString, QVariantMap> knownApps;

    // 1. Janela de Downloads
    HyprClient downloadsClient;
    downloadsClient.address = QStringLiteral("0x5678");
    downloadsClient.cls = QStringLiteral("org.kde.dolphin");
    downloadsClient.initialClass = QStringLiteral("org.kde.dolphin");
    downloadsClient.title = QStringLiteral("Downloads — Dolphin");
    downloadsClient.mapped = true;

    QVERIFY(
        DockHyprlandHelper::clientMatchesCommand(downloadsClient, QStringLiteral("dolphin ~/Downloads"), knownApps));
    QVERIFY(!DockHyprlandHelper::clientMatchesCommand(downloadsClient, QStringLiteral("dolphin"), knownApps));
    QVERIFY(!DockHyprlandHelper::clientMatchesCommand(downloadsClient, QStringLiteral("dolphin trash:/"), knownApps));

    // 2. Janela de pasta comum (Home / Geral)
    HyprClient homeClient;
    homeClient.address = QStringLiteral("0x5679");
    homeClient.cls = QStringLiteral("org.kde.dolphin");
    homeClient.initialClass = QStringLiteral("org.kde.dolphin");
    homeClient.title = QStringLiteral("Pasta pessoal — Dolphin");
    homeClient.mapped = true;

    QVERIFY(DockHyprlandHelper::clientMatchesCommand(homeClient, QStringLiteral("dolphin"), knownApps));
    QVERIFY(!DockHyprlandHelper::clientMatchesCommand(homeClient, QStringLiteral("dolphin ~/Downloads"), knownApps));
    QVERIFY(!DockHyprlandHelper::clientMatchesCommand(homeClient, QStringLiteral("dolphin trash:/"), knownApps));

    // 3. Janela da Lixeira
    HyprClient trashClient;
    trashClient.address = QStringLiteral("0x5680");
    trashClient.cls = QStringLiteral("org.kde.dolphin");
    trashClient.initialClass = QStringLiteral("org.kde.dolphin");
    trashClient.title = QStringLiteral("Lixeira — Dolphin");
    trashClient.mapped = true;

    QVERIFY(DockHyprlandHelper::clientMatchesCommand(trashClient, QStringLiteral("dolphin trash:/"), knownApps));
    QVERIFY(!DockHyprlandHelper::clientMatchesCommand(trashClient, QStringLiteral("dolphin"), knownApps));
    QVERIFY(!DockHyprlandHelper::clientMatchesCommand(trashClient, QStringLiteral("dolphin ~/Downloads"), knownApps));
}

void TestTaskBackend::detectDistroLogoIconNonEmpty()
{
    TaskBackend backend;
    const QString logo = backend.detectDistroLogoIcon();
    QVERIFY(!logo.isEmpty());
}

void TestTaskBackend::defaultFirstRunAppsHasEntries()
{
    TaskBackend backend;
    const QVariantMap fm = backend.defaultFileManagerApp();
    QVERIFY(!fm.value(QStringLiteral("name")).toString().isEmpty());
    QVERIFY(!fm.value(QStringLiteral("icon")).toString().isEmpty());
    QVERIFY(!fm.value(QStringLiteral("cmd")).toString().isEmpty());

    const QVariantList apps = backend.defaultFirstRunApps();
    QVERIFY(!apps.isEmpty());
    QCOMPARE(apps.first().toMap().value(QStringLiteral("cmd")).toString(), fm.value(QStringLiteral("cmd")).toString());

    QSet<QString> seenCmds;
    for (const QVariant &v : apps) {
        const QVariantMap item = v.toMap();
        const QString name = item.value(QStringLiteral("name")).toString();
        const QString cmd = item.value(QStringLiteral("cmd")).toString();
        QVERIFY(!name.isEmpty());
        QVERIFY(!cmd.isEmpty());
        QVERIFY(!seenCmds.contains(cmd));
        seenCmds.insert(cmd);
    }
}

void TestTaskBackend::folderDropAndRecentItems()
{
    QTemporaryDir tempDir;
    QVERIFY(tempDir.isValid());

    const QString dirPath = tempDir.path();
    QDir dir(dirPath);
    QVERIFY(dir.mkdir(QStringLiteral("Projetos")));

    QFile note(dirPath + QStringLiteral("/notas.txt"));
    QVERIFY(note.open(QIODevice::WriteOnly));
    note.write("hello agildodock");
    note.close();

    QFile hidden(dirPath + QStringLiteral("/.oculto"));
    QVERIFY(hidden.open(QIODevice::WriteOnly));
    hidden.write("secret");
    hidden.close();

    TaskBackend backend;
    const QString dirUrl = QUrl::fromLocalFile(dirPath).toString();
    QVERIFY(backend.isLocalDirectory(dirPath));
    QVERIFY(backend.isLocalDirectory(dirUrl));
    QVERIFY(!backend.isLocalDirectory(dirPath + QStringLiteral("/notas.txt")));
    QVERIFY(!backend.isLocalDirectory(dirPath + QStringLiteral("/nao-existe-dir")));

    const QVariantMap info = backend.parseFolderDropInfo(dirUrl);
    QCOMPARE(info.value(QStringLiteral("isFolderStack")).toBool(), true);
    QCOMPARE(info.value(QStringLiteral("folderPath")).toString(), QFileInfo(dirPath).canonicalFilePath());
    QVERIFY(info.value(QStringLiteral("cmd")).toString().contains(QStringLiteral("dolphin")));
    QVERIFY(!info.value(QStringLiteral("name")).toString().isEmpty());

    const QVariantList items = backend.listRecentFolderItems(info.value(QStringLiteral("cmd")).toString(), 10);
    QCOMPARE(items.size(), 2); // notas.txt + Projetos (ignora .oculto)

    const QVariantList missingItems =
        backend.listRecentFolderItems(dirPath + QStringLiteral("/pasta-que-nao-existe"), 10);
    QVERIFY(missingItems.isEmpty());
}

void TestTaskBackend::windowThumbProviderPercentEncodedAndBlankRejection()
{
    TaskBackend backend;
    DockWindowThumbProvider provider(&backend);

    // 1. Frame 100% preto deve ser rejeitado pelo cache.
    QImage blackImg(64, 48, QImage::Format_ARGB32_Premultiplied);
    blackImg.fill(Qt::black);
    const QString blankUuid = QStringLiteral("{00000000-0000-0000-0000-000000000001}");
    backend.cacheWindowThumbnail(blankUuid, QVariant::fromValue(blackImg));
    QVERIFY(!backend.hasCachedThumbnail(blankUuid));

    // 2. Frame com conteúdo real deve ser armazenado e recuperado via UUID percent-encoded.
    QImage realImg(120, 80, QImage::Format_ARGB32_Premultiplied);
    realImg.fill(QColor(42, 130, 218));
    const QString realUuid = QStringLiteral("{abcdef12-3456-7890-abcd-ef1234567890}");
    backend.cacheWindowThumbnail(realUuid, QVariant::fromValue(realImg));
    QVERIFY(backend.hasCachedThumbnail(realUuid));
    QCOMPARE(backend.thumbnailRevision(realUuid), 1);

    QSize outSize;
    const QImage fetched =
        provider.requestImage(QStringLiteral("%7Babcdef12-3456-7890-abcd-ef1234567890%7D?v=1"), &outSize, QSize());
    QVERIFY(!fetched.isNull());
    QCOMPARE(fetched.size(), QSize(120, 80));
    QCOMPARE(outSize, QSize(120, 80));

    // 2b. Re-captura da mesma janela deve incrementar revisão e devolver o novo conteúdo atualizado.
    QImage updatedImg(120, 80, QImage::Format_ARGB32_Premultiplied);
    updatedImg.fill(QColor(220, 48, 48));
    backend.cacheWindowThumbnail(realUuid, QVariant::fromValue(updatedImg));
    QCOMPARE(backend.thumbnailRevision(realUuid), 2);
    const QImage fetched2 =
        provider.requestImage(QStringLiteral("%7Babcdef12-3456-7890-abcd-ef1234567890%7D?v=2"), &outSize, QSize());
    QVERIFY(!fetched2.isNull());
    QCOMPARE(qRed(fetched2.pixel(10, 10)), 220);

    // 3. UUID inexistente deve devolver QImage nulo (para o QML exibir fallback).
    QSize missSize;
    const QImage missing = provider.requestImage(QStringLiteral("%7Bmissing-uuid%7D"), &missSize, QSize());
    QVERIFY(missing.isNull());
    QVERIFY(!missSize.isValid());
}

void TestTaskBackend::topBarMenuLabelAndSniProvider()
{
    QCOMPARE(DockTopBarBackend::cleanMenuLabel(QStringLiteral("_Arquivo")), QStringLiteral("Arquivo"));
    QCOMPARE(DockTopBarBackend::cleanMenuLabel(QStringLiteral("&Editar")), QStringLiteral("Editar"));
    QCOMPARE(DockTopBarBackend::cleanMenuLabel(QStringLiteral("Buscar & Substituir")),
             QStringLiteral("Buscar & Substituir"));
    QCOMPARE(DockTopBarBackend::cleanMenuLabel(QStringLiteral("Salvar _Como…")), QStringLiteral("Salvar Como…"));
    QCOMPARE(DockTopBarBackend::cleanMenuLabel(QStringLiteral("Foo__Bar")), QStringLiteral("Foo_Bar"));

    QCOMPARE(
        DockTopBarBackend::stripNotificationMarkup(QStringLiteral("<b>Download</b> concluído<br/>Arquivo &amp; pasta")),
        QStringLiteral("Download concluído\nArquivo & pasta"));
    QCOMPARE(DockTopBarBackend::stripNotificationMarkup(QStringLiteral("Texto simples   com  espaços")),
             QStringLiteral("Texto simples com espaços"));

    const QByteArray sampleSinks = R"([
        {
            "name": "alsa_output.pci-0000_03_00.1.hdmi-stereo",
            "description": "Navi 21/23 HDMI/DP Audio Controller Digital Stereo",
            "properties": {
                "node.nick": "Beyond TV",
                "device.icon_name": "audio-card-pci"
            }
        },
        {
            "name": "bluez_output.AA_BB_CC_DD_EE_FF.1",
            "description": "Galaxy Buds Pro",
            "properties": {
                "device.icon_name": "audio-headphones-bluetooth",
                "device.bus": "bluetooth"
            }
        }
    ])";
    const QVariantList sinks =
        DockTopBarBackend::parsePactlSinksJson(sampleSinks, QStringLiteral("alsa_output.pci-0000_03_00.1.hdmi-stereo"));
    QCOMPARE(sinks.size(), 2);
    QCOMPARE(sinks.at(0).toMap().value(QStringLiteral("label")).toString(), QStringLiteral("Beyond TV"));
    QCOMPARE(sinks.at(0).toMap().value(QStringLiteral("iconName")).toString(),
             QStringLiteral("audio-speakers-symbolic"));
    QCOMPARE(sinks.at(0).toMap().value(QStringLiteral("active")).toBool(), true);
    QCOMPARE(sinks.at(1).toMap().value(QStringLiteral("label")).toString(), QStringLiteral("Galaxy Buds Pro"));
    QCOMPARE(sinks.at(1).toMap().value(QStringLiteral("iconName")).toString(),
             QStringLiteral("audio-headphones-symbolic"));
    QCOMPARE(sinks.at(1).toMap().value(QStringLiteral("active")).toBool(), false);
    QVERIFY(DockTopBarBackend::parsePactlSinksJson(QByteArray("{invalid"), QString()).isEmpty());

    TaskBackend taskBackend;
    DockTopBarBackend topBar(&taskBackend);
    QVERIFY(!topBar.distroPrettyName().isEmpty());
    QVERIFY(!topBar.kernelVersion().isEmpty());

    DockSniIconProvider sniProvider(&topBar);
    QSize sz;
    const QImage miss = sniProvider.requestImage(QStringLiteral("%3A1.999%2FStatusNotifierItem"), &sz, QSize());
    QVERIFY(miss.isNull());
    QVERIFY(!sz.isValid());
}

void TestTaskBackend::fullscreenAndMaximizedGeometryHelpers()
{
    const QRect primaryScreen(0, 0, 1707, 960);
    const QRect secondaryScreen(1707, 0, 1920, 1080);

    // Janela maximizada respeitando barra superior (24px) e doca (63px) NÃO é tela cheia borderless
    const QRect maximizedBetweenBars(0, 24, 1707, 873);
    QVERIFY(!DockWindowManagement::windowGeometryCoversScreen(maximizedBetweenBars, primaryScreen));
    QVERIFY(DockWindowManagement::windowBelongsToScreen(maximizedBetweenBars, primaryScreen));
    QVERIFY(!DockWindowManagement::windowBelongsToScreen(maximizedBetweenBars, secondaryScreen));
    QVERIFY(DockWindowManagement::activeWindowProbablyCoversWorkArea(maximizedBetweenBars.size(), primaryScreen.size(),
                                                                     0.94, 0.86));

    // Janela borderless fullscreen cobrindo 100% do monitor (ex.: jogo/player sem state_fullscreen)
    const QRect borderlessFull(0, 0, 1707, 960);
    const QRect borderlessTolerance(1, 1, 1705, 958);
    QVERIFY(DockWindowManagement::windowGeometryCoversScreen(borderlessFull, primaryScreen));
    QVERIFY(DockWindowManagement::windowGeometryCoversScreen(borderlessTolerance, primaryScreen));
    QVERIFY(!DockWindowManagement::windowGeometryCoversScreen(borderlessFull, secondaryScreen));

    // Isolamento multi-monitor: tela cheia no monitor secundário não pertence ao monitor primário
    const QRect secondaryFull(1707, 0, 1920, 1080);
    QVERIFY(DockWindowManagement::windowBelongsToScreen(secondaryFull, secondaryScreen));
    QVERIFY(!DockWindowManagement::windowBelongsToScreen(secondaryFull, primaryScreen));
    QVERIFY(DockWindowManagement::windowGeometryCoversScreen(secondaryFull, secondaryScreen));

    // Fallback seguro para geometria vazia
    QVERIFY(DockWindowManagement::windowBelongsToScreen(QRect(), primaryScreen));
    QVERIFY(!DockWindowManagement::windowGeometryCoversScreen(QRect(), primaryScreen));

    // Desviar da janela ativa (tiling lado a lado e flutuantes em Hyprland)
    const QRect hyprScreen(0, 0, 1920, 1080);
    const QRect tiledLeft(10, 10, 945, 1060);
    const QRect tiledRight(965, 10, 945, 1060);
    const QRect floatingCenter(510, 180, 900, 720);
    const QRect floatingNearBottom(510, 420, 900, 620);
    QVERIFY(DockWindowManagement::windowIntersectsDockEdge(tiledLeft, hyprScreen, 0, 88));
    QVERIFY(DockWindowManagement::windowIntersectsDockEdge(tiledRight, hyprScreen, 0, 88));
    QVERIFY(!DockWindowManagement::windowIntersectsDockEdge(floatingCenter, hyprScreen, 0, 88));
    QVERIFY(DockWindowManagement::windowIntersectsDockEdge(floatingNearBottom, hyprScreen, 0, 88));
    QVERIFY(DockWindowManagement::windowIntersectsDockEdge(tiledLeft, hyprScreen, 2, 88));
    QVERIFY(!DockWindowManagement::windowIntersectsDockEdge(tiledRight, hyprScreen, 2, 88));
    QVERIFY(DockWindowManagement::windowIntersectsDockEdge(tiledRight, hyprScreen, 3, 88));
    QVERIFY(DockWindowManagement::windowIntersectsDockEdge(tiledLeft, hyprScreen, 1, 56));
    QVERIFY(!DockWindowManagement::windowIntersectsDockEdge(floatingCenter, hyprScreen, 1, 56));
    QVERIFY(!DockWindowManagement::windowIntersectsDockEdge(QRect(), hyprScreen, 0, 88));
}

void TestTaskBackend::hardwareMonitorParsers()
{
    QCOMPARE(DockHardwareMonitor::formatCompactNetRate(0.0), QStringLiteral("0B/s"));
    QCOMPARE(DockHardwareMonitor::formatCompactNetRate(512.0), QStringLiteral("512B/s"));
    QCOMPARE(DockHardwareMonitor::formatCompactNetRate(3072.0), QStringLiteral("3KB/s"));
    QCOMPARE(DockHardwareMonitor::formatCompactNetRate(1.5 * 1024.0 * 1024.0), QStringLiteral("1.5MB/s"));

    const QVariantList spark = DockHardwareMonitor::normalizeSparkline({20.0, 50.0, 80.0}, 0.0, 100.0);
    QCOMPARE(spark.size(), 3);
    QVERIFY(qAbs(spark.at(0).toDouble() - 0.2) < 0.01);
    QVERIFY(qAbs(spark.at(2).toDouble() - 0.8) < 0.01);

    const QByteArray memSample = "MemTotal:        8000000 kB\n"
                                 "MemFree:         2000000 kB\n"
                                 "MemAvailable:    5600000 kB\n";
    int pct = 0;
    double usedGb = 0.0;
    double totalGb = 0.0;
    QVERIFY(DockHardwareMonitor::parseProcMeminfo(memSample, pct, usedGb, totalGb));
    QCOMPARE(pct, 30);
    QVERIFY(totalGb > 7.5 && totalGb < 7.8);
    QVERIFY(usedGb > 2.2 && usedGb < 2.4);

    const QByteArray cpuSample = "cpu  100 10 40 800 50 0 0 0 0 0\ncpu0 50 5 20 400 25 0 0 0 0 0\n";
    quint64 totalTicks = 0;
    quint64 idleTicks = 0;
    QVERIFY(DockHardwareMonitor::parseProcStatCpu(cpuSample, totalTicks, idleTicks));
    QCOMPARE(totalTicks, static_cast<quint64>(1000));
    QCOMPARE(idleTicks, static_cast<quint64>(850));

    const QByteArray netSample = "Inter-|   Receive |  Transmit\n"
                                 " face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets\n"
                                 "    lo: 999999 10 0 0 0 0 0 0 999999 10\n"
                                 "  enp3: 4096 10 0 0 0 0 0 0 1024 5\n"
                                 " wlan0: 2048 10 0 0 0 0 0 0  512 5\n";
    quint64 rx = 0;
    quint64 tx = 0;
    QVERIFY(DockHardwareMonitor::parseProcNetDev(netSample, rx, tx));
    QCOMPARE(rx, static_cast<quint64>(6144));
    QCOMPARE(tx, static_cast<quint64>(1536));
}

void TestTaskBackend::networkAndWeatherParsers()
{
    const QString wifiRaw = QStringLiteral("yes:Casa\\:5G:88:WPA2\n"
                                           "no:Vizinho:42:WPA2\n"
                                           "no:Casa\\:5G:65:WPA2\n"
                                           "no::90:--\n");
    const QVariantList wifis = DockTopBarBackend::parseNmcliWifiOutput(wifiRaw);
    QCOMPARE(wifis.size(), 2);
    QCOMPARE(wifis.at(0).toMap().value(QStringLiteral("ssid")).toString(), QStringLiteral("Casa:5G"));
    QCOMPARE(wifis.at(0).toMap().value(QStringLiteral("active")).toBool(), true);
    QCOMPARE(wifis.at(0).toMap().value(QStringLiteral("signal")).toInt(), 88);
    QCOMPARE(wifis.at(1).toMap().value(QStringLiteral("ssid")).toString(), QStringLiteral("Vizinho"));

    const QString vpnRaw = QStringLiteral("Ethernet 1:802-3-ethernet:yes\n"
                                          "WorkVPN:wireguard:yes\n"
                                          "HomeVPN:vpn:no\n");
    const QVariantList vpns = DockTopBarBackend::parseNmcliVpnOutput(vpnRaw);
    QCOMPARE(vpns.size(), 2);
    QCOMPARE(vpns.at(0).toMap().value(QStringLiteral("name")).toString(), QStringLiteral("WorkVPN"));
    QCOMPARE(vpns.at(0).toMap().value(QStringLiteral("active")).toBool(), true);
    QCOMPARE(vpns.at(1).toMap().value(QStringLiteral("name")).toString(), QStringLiteral("HomeVPN"));
    QCOMPARE(vpns.at(1).toMap().value(QStringLiteral("active")).toBool(), false);

    const QByteArray meteoJson = R"({
        "current": {"temperature_2m": 26.4, "weather_code": 2, "is_day": 1},
        "daily": {"temperature_2m_min": [18.7], "temperature_2m_max": [30.2]}
    })";
    int tempC = 0;
    int minC = 0;
    int maxC = 0;
    int wmo = -1;
    bool isDay = false;
    QVERIFY(DockTopBarBackend::parseOpenMeteoJson(meteoJson, tempC, minC, maxC, wmo, isDay));
    QCOMPARE(tempC, 26);
    QCOMPARE(minC, 19);
    QCOMPARE(maxC, 30);
    QCOMPARE(wmo, 2);
    QCOMPARE(isDay, true);

    const QByteArray geocodeJson = R"({"results":[{"name":"São Paulo","latitude":-23.5475,"longitude":-46.6361}]})";
    double gLat = 0.0;
    double gLon = 0.0;
    QString gName;
    QVERIFY(DockTopBarBackend::parseOpenMeteoGeocodeJson(geocodeJson, gLat, gLon, gName));
    QCOMPARE(gName, QStringLiteral("São Paulo"));
    QVERIFY(gLat < -23.0 && gLon < -46.0);

    // Detecção de códigos 2FA/OTP (positivos e prevenção de falsos positivos)
    QCOMPARE(DockTopBarBackend::extractOtpCode(QStringLiteral("Código de verificação"),
                                               QStringLiteral("Seu código é 482910")),
             QStringLiteral("482910"));
    QCOMPARE(
        DockTopBarBackend::extractOtpCode(QStringLiteral("Login"), QStringLiteral("Use token 731-904 para confirmar")),
        QStringLiteral("731904"));
    QCOMPARE(DockTopBarBackend::extractOtpCode(QStringLiteral("Relatório 2026"),
                                               QStringLiteral("Saldo atualizado: 1500 reais")),
             QString());
}

void TestTaskBackend::fullBackupExportImportRoundtrip()
{
    QTemporaryDir tmpDir;
    QVERIFY(tmpDir.isValid());
    const QString backupFile = tmpDir.filePath(QStringLiteral("backup_test.json"));

    QVERIFY(DockConfigManager::writeUserJsonFile(QStringLiteral("profiles.json"),
                                                 QStringLiteral("{\"Trabalho\":{\"themeMode\":2}}")));
    const QVariantMap expRes = DockConfigManager::exportFullBackup(backupFile);
    QVERIFY(expRes.value(QStringLiteral("ok")).toBool());
    QVERIFY(QFile::exists(backupFile));

    const QVariantMap impRes = DockConfigManager::importFullBackup(QUrl::fromLocalFile(backupFile).toString());
    QVERIFY(impRes.value(QStringLiteral("ok")).toBool());
    QVERIFY(impRes.value(QStringLiteral("filesCount")).toInt() >= 1);

    const QVariantMap badRes = DockConfigManager::importFullBackup(tmpDir.filePath(QStringLiteral("missing.json")));
    QVERIFY(!badRes.value(QStringLiteral("ok")).toBool());
}

void TestTaskBackend::processScannerCmdlineAndMatching()
{
    const QChar nul = QLatin1Char('\0');

    // 1. Buffer > 1024 bytes com preservação de separadores '\0' internos (removendo apenas finais).
    QTemporaryDir tmpDir;
    QVERIFY(tmpDir.isValid());
    const QString fakeCmdlinePath = tmpDir.filePath(QStringLiteral("cmdline"));
    QFile cmdFile(fakeCmdlinePath);
    QVERIFY(cmdFile.open(QIODevice::WriteOnly));
    QByteArray rawCmdline;
    rawCmdline.append("/opt/google/chrome/chrome");
    rawCmdline.append('\0');
    rawCmdline.append("--padding=");
    rawCmdline.append(QByteArray(1400, 'x'));
    rawCmdline.append('\0');
    rawCmdline.append("--app-id=longbufpwa987");
    rawCmdline.append('\0');
    rawCmdline.append('\0');
    QCOMPARE(cmdFile.write(rawCmdline), rawCmdline.size());
    cmdFile.close();

    const QString parsedLong = DockProcessScanner::readProcCmdlineFile(fakeCmdlinePath);
    QVERIFY(parsedLong.size() > 1024);
    QVERIFY(parsedLong.contains(nul));
    QVERIFY(!parsedLong.endsWith(nul));

    QVariantMap longPwaApp;
    longPwaApp.insert(QStringLiteral("cmd"), QStringLiteral("google-chrome-stable --app-id=longbufpwa987"));
    QVERIFY(DockProcessScanner::appMatchesRunningCmdLine(parsedLong, longPwaApp));

    // 2. Prevenção de falsos positivos: Steam (jogo dentro da pasta Steam) vs binário real.
    QVariantMap steamApp;
    steamApp.insert(QStringLiteral("cmd"), QStringLiteral("steam"));
    QVERIFY(!DockProcessScanner::appMatchesRunningCmdLine(
        QStringLiteral("/home/user/.local/share/steam/steamapps/common/hades/hades.exe"), steamApp));
    QVERIFY(DockProcessScanner::appMatchesRunningCmdLine(
        QStringLiteral("/usr/lib/steam/steam") + nul + QStringLiteral("-silent"), steamApp));

    // 3. Prevenção de falsos positivos: code vs code-insiders.
    QVariantMap codeApp;
    codeApp.insert(QStringLiteral("cmd"), QStringLiteral("code"));
    QVariantMap codeInsidersApp;
    codeInsidersApp.insert(QStringLiteral("cmd"), QStringLiteral("code-insiders"));
    const QString insidersLine =
        QStringLiteral("/usr/share/code-insiders/code-insiders") + nul + QStringLiteral("--unity-launch");
    QVERIFY(!DockProcessScanner::appMatchesRunningCmdLine(insidersLine, codeApp));
    QVERIFY(DockProcessScanner::appMatchesRunningCmdLine(insidersLine, codeInsidersApp));

    // 4. env VAR=val e interpretadores Python (sem falso positivo em outros scripts Python).
    QCOMPARE(DockProcessScanner::commandExecBasename(QStringLiteral("env QT_SCALE=1 /usr/bin/kcalc %u")),
             QStringLiteral("kcalc"));
    QCOMPARE(DockProcessScanner::commandExecBasename(QStringLiteral("env FOO=1 python3 -u /opt/app/agildomonitor.py")),
             QStringLiteral("agildomonitor"));
    QVERIFY(DockProcessScanner::commandExecBasename(QStringLiteral("python3")).isEmpty());
    QCOMPARE(DockProcessScanner::primaryExecToken(QStringLiteral("/usr/bin/env") + nul + QStringLiteral("foo=1") + nul +
                                                  QStringLiteral("/usr/bin/kcalc")),
             QStringLiteral("kcalc"));
    QCOMPARE(DockProcessScanner::primaryExecToken(QStringLiteral("/usr/bin/python3") + nul + QStringLiteral("-u") +
                                                  nul + QStringLiteral("/opt/app/agildomonitor.py")),
             QStringLiteral("agildomonitor"));

    QVariantMap pyApp;
    pyApp.insert(QStringLiteral("cmd"), QStringLiteral("python3 /usr/bin/agildomonitor"));
    QVERIFY(!DockProcessScanner::appMatchesRunningCmdLine(
        QStringLiteral("/usr/bin/python3") + nul + QStringLiteral("/usr/bin/other_script.py"), pyApp));
    QVERIFY(!DockProcessScanner::appMatchesRunningCmdLine(
        QStringLiteral("/usr/bin/python3") + nul + QStringLiteral("-c") + nul + QStringLiteral("agildomonitor"),
        pyApp));
    QVERIFY(DockProcessScanner::appMatchesRunningCmdLine(QStringLiteral("/usr/bin/python3") + nul +
                                                             QStringLiteral("-u") + nul +
                                                             QStringLiteral("/opt/app/agildomonitor.py"),
                                                         pyApp));

    QVariantMap genericPyApp;
    genericPyApp.insert(QStringLiteral("cmd"), QStringLiteral("python3"));
    QVERIFY(!DockProcessScanner::appMatchesRunningCmdLine(
        QStringLiteral("/usr/bin/python3") + nul + QStringLiteral("/usr/bin/other_script.py"), genericPyApp));

    // 5. Aliases de navegadores e filtro de --app-id=, --type=renderer, --type=zygote.
    QVariantMap chromeApp;
    chromeApp.insert(QStringLiteral("cmd"), QStringLiteral("google-chrome-stable"));
    QVERIFY(DockProcessScanner::appMatchesRunningCmdLine(
        QStringLiteral("/opt/google/chrome/chrome") + nul + QStringLiteral("--ozone-platform=wayland"), chromeApp));
    QVERIFY(!DockProcessScanner::appMatchesRunningCmdLine(
        QStringLiteral("/opt/google/chrome/chrome") + nul + QStringLiteral("--type=renderer"), chromeApp));
    QVERIFY(!DockProcessScanner::appMatchesRunningCmdLine(
        QStringLiteral("/opt/google/chrome/chrome") + nul + QStringLiteral("--type=zygote"), chromeApp));
    QVERIFY(!DockProcessScanner::appMatchesRunningCmdLine(
        QStringLiteral("/opt/google/chrome/chrome") + nul + QStringLiteral("--app-id=abc123"), chromeApp));

    QVariantMap firefoxApp;
    firefoxApp.insert(QStringLiteral("cmd"), QStringLiteral("firefox"));
    QVERIFY(DockProcessScanner::appMatchesRunningCmdLine(
        QStringLiteral("/usr/lib/firefox/firefox-bin") + nul + QStringLiteral("-new-window"), firefoxApp));

    QVariantMap edgeApp;
    edgeApp.insert(QStringLiteral("cmd"), QStringLiteral("microsoft-edge-stable"));
    QVERIFY(DockProcessScanner::appMatchesRunningCmdLine(QStringLiteral("/opt/microsoft/msedge/msedge"), edgeApp));

    QVariantMap braveApp;
    braveApp.insert(QStringLiteral("cmd"), QStringLiteral("brave-browser"));
    QVERIFY(DockProcessScanner::appMatchesRunningCmdLine(QStringLiteral("/usr/lib/brave-bin/brave"), braveApp));

    QVariantMap zenApp;
    zenApp.insert(QStringLiteral("cmd"), QStringLiteral("zen-browser"));
    QVERIFY(DockProcessScanner::appMatchesRunningCmdLine(QStringLiteral("/opt/zen/zen-bin"), zenApp));

    // 6. PWA --app-id= exige token exato.
    QVariantMap pwaApp;
    pwaApp.insert(QStringLiteral("cmd"), QStringLiteral("google-chrome-stable --app-id=abc123"));
    QVERIFY(DockProcessScanner::appMatchesRunningCmdLine(QStringLiteral("/opt/google/chrome/chrome") + nul +
                                                             QStringLiteral("--profile-directory=default") + nul +
                                                             QStringLiteral("--app-id=abc123"),
                                                         pwaApp));
    QVERIFY(!DockProcessScanner::appMatchesRunningCmdLine(
        QStringLiteral("/opt/google/chrome/chrome") + nul + QStringLiteral("--app-id=abc123456"), pwaApp));
    QVERIFY(!DockProcessScanner::appMatchesRunningCmdLine(QStringLiteral("/opt/google/chrome/chrome"), pwaApp));

    // 7. Daemons ignorados centralizados.
    QVERIFY(DockProcessScanner::isIgnoredBackgroundProcess(QStringLiteral("/usr/bin/noctalia")));
    QVERIFY(DockProcessScanner::isIgnoredBackgroundProcess(QStringLiteral("/usr/bin/lact-daemon")));
    QVERIFY(DockProcessScanner::isIgnoredBackgroundProcess(QStringLiteral("/usr/bin/lact") + nul +
                                                           QStringLiteral("daemon")));
    QVERIFY(DockProcessScanner::isIgnoredBackgroundProcess(QStringLiteral("/usr/bin/lact daemon")));
    QVERIFY(
        !DockProcessScanner::isIgnoredBackgroundProcess(QStringLiteral("/usr/bin/lact") + nul + QStringLiteral("gui")));
    QVERIFY(!DockProcessScanner::isIgnoredBackgroundProcess(QStringLiteral("/usr/bin/dolphin") + nul +
                                                            QStringLiteral("/home/u/downloads")));

    QVariantMap lactApp;
    lactApp.insert(QStringLiteral("cmd"), QStringLiteral("lact gui"));
    QVERIFY(!DockProcessScanner::appMatchesRunningCmdLine(
        QStringLiteral("/usr/bin/lact") + nul + QStringLiteral("daemon"), lactApp));
    QVERIFY(DockProcessScanner::appMatchesRunningCmdLine(QStringLiteral("/usr/bin/lact") + nul + QStringLiteral("gui"),
                                                         lactApp));
}

void TestTaskBackend::appLauncherResolvePlan()
{
    const QString desktop = QStringLiteral("/usr/share/applications/org.kde.dolphin.desktop");

    // 1. Preferência por kioclient quando disponível.
    const auto kioPlan = DockAppLauncher::resolveLaunchPlan(
        QStringLiteral("dolphin %u"), desktop, QStringLiteral("/usr/bin/kioclient"), QStringLiteral("/usr/bin/gio"));
    QCOMPARE(kioPlan.program, QStringLiteral("/usr/bin/kioclient"));
    QCOMPARE(kioPlan.arguments, QStringList({QStringLiteral("exec"), desktop}));

    // 2. Fallback para gio quando kioclient está ausente.
    const auto gioPlan = DockAppLauncher::resolveLaunchPlan(QStringLiteral("dolphin %u"), desktop, QString(),
                                                            QStringLiteral("/usr/bin/gio"));
    QCOMPARE(gioPlan.program, QStringLiteral("/usr/bin/gio"));
    QCOMPARE(gioPlan.arguments, QStringList({QStringLiteral("launch"), desktop}));

    // 3. Fallback direto via QProcess::splitCommand removendo field codes e expandindo ~ / ~/.
    const auto directPlan = DockAppLauncher::resolveLaunchPlan(
        QStringLiteral("dolphin ~/Downloads ~ %f %F %u %U %d %D %n %N %i %c %k %v %m"), desktop, QString(), QString());
    QCOMPARE(directPlan.program, QStringLiteral("dolphin"));
    QCOMPARE(directPlan.arguments, QStringList({QDir::homePath() + QStringLiteral("/Downloads"), QDir::homePath()}));

    // 4. parseExecCommand preserva argumentos entre aspas com espaços.
    const auto quotedPlan =
        DockAppLauncher::parseExecCommand(QStringLiteral("\"/opt/My App/app\" --dir \"~/My Docs\" %U"));
    QCOMPARE(quotedPlan.program, QStringLiteral("/opt/My App/app"));
    QCOMPARE(quotedPlan.arguments,
             QStringList({QStringLiteral("--dir"), QDir::homePath() + QStringLiteral("/My Docs")}));

    // 5. Operadores de shell usam sh -c.
    const auto andPlan =
        DockAppLauncher::resolveLaunchPlan(QStringLiteral("echo hi && ls"), QString(), QString(), QString());
    QCOMPARE(andPlan.program, QStringLiteral("sh"));
    QCOMPARE(andPlan.arguments, QStringList({QStringLiteral("-c"), QStringLiteral("echo hi && ls")}));

    const auto pipePlan =
        DockAppLauncher::resolveLaunchPlan(QStringLiteral("cat /tmp/a | grep b"), QString(), QString(), QString());
    QCOMPARE(pipePlan.program, QStringLiteral("sh"));
    QCOMPARE(pipePlan.arguments, QStringList({QStringLiteral("-c"), QStringLiteral("cat /tmp/a | grep b")}));

    const auto varPlan =
        DockAppLauncher::resolveLaunchPlan(QStringLiteral("echo $HOME"), QString(), QString(), QString());
    QCOMPARE(varPlan.program, QStringLiteral("sh"));
    QCOMPARE(varPlan.arguments, QStringList({QStringLiteral("-c"), QStringLiteral("echo $HOME")}));

    // 6. Comando vazio retorna plano inválido.
    const auto emptyPlan = DockAppLauncher::resolveLaunchPlan(QString(), QString(), QString(), QString());
    QVERIFY(!emptyPlan.isValid());
}

void TestTaskBackend::ipcServerSecurityAndFraming()
{
    struct EnvGuard {
        QByteArray name;
        bool hadValue = false;
        QByteArray oldValue;
        explicit EnvGuard(const char *varName)
            : name(varName), hadValue(qEnvironmentVariableIsSet(varName)), oldValue(qgetenv(varName))
        {
        }
        ~EnvGuard()
        {
            if (hadValue) {
                qputenv(name.constData(), oldValue);
            } else {
                qunsetenv(name.constData());
            }
        }
    };

    EnvGuard runtimeGuard("XDG_RUNTIME_DIR");
    EnvGuard waylandGuard("WAYLAND_DISPLAY");

    QTemporaryDir runtimeDir;
    QVERIFY(runtimeDir.isValid());
    qputenv("XDG_RUNTIME_DIR", runtimeDir.path().toUtf8());

    // 1. Sanitização de '/' e '\' em WAYLAND_DISPLAY.
    qputenv("WAYLAND_DISPLAY", "../../evil/disp\\name");
    const QString sanitizedPath = DockIpcServer::socketName();
    QVERIFY(sanitizedPath.startsWith(runtimeDir.path() + QLatin1Char('/')));
    const QString filePart = sanitizedPath.mid(runtimeDir.path().size() + 1);
    QVERIFY(!filePart.contains(QLatin1Char('/')));
    QVERIFY(!filePart.contains(QLatin1Char('\\')));

    // 2. Truncamento com hash se passar de 100 bytes (sun_path).
    qputenv("WAYLAND_DISPLAY", QByteArray(180, 'w'));
    const QString hashedPath = DockIpcServer::socketName();
    QVERIFY(hashedPath.toLocal8Bit().size() <= 100);

    // 3. Socket em XDG_RUNTIME_DIR com UserAccessOption, comandos válidos e desconexão em excesso.
    qputenv("WAYLAND_DISPLAY", "wayland-test-ipc");
    const QString sockPath = DockIpcServer::socketName();
    QVERIFY(sockPath.startsWith(runtimeDir.path() + QLatin1Char('/')));

    DockIpcServer server;
    QVERIFY(server.listen());

    const QFile::Permissions perms = QFileInfo(sockPath).permissions();
    QVERIFY(!(perms &
              (QFileDevice::ReadGroup | QFileDevice::WriteGroup | QFileDevice::ReadOther | QFileDevice::WriteOther)));

    QSignalSpy toggleSpy(&server, &DockIpcServer::toggleDockRequested);
    QSignalSpy settingsSpy(&server, &DockIpcServer::openSettingsRequested);

    QLocalSocket validClient;
    validClient.connectToServer(sockPath);
    QVERIFY(validClient.waitForConnected(1000));
    validClient.write("toggle-dock\nopen-settings\n");
    validClient.flush();
    QVERIFY(!toggleSpy.isEmpty() || toggleSpy.wait(1000));
    QVERIFY(!settingsSpy.isEmpty() || settingsSpy.wait(1000));
    QCOMPARE(toggleSpy.count(), 1);
    QCOMPARE(settingsSpy.count(), 1);
    validClient.disconnectFromServer();

    // Linha maior que 256 bytes (com '\n') deve desconectar o cliente na mesma thread via QSignalSpy::wait.
    QLocalSocket longLineClient;
    QSignalSpy longLineDiscSpy(&longLineClient, &QLocalSocket::disconnected);
    longLineClient.connectToServer(sockPath);
    QVERIFY(longLineClient.waitForConnected(1000));
    longLineClient.write(QByteArray(300, 'a') + '\n');
    longLineClient.flush();
    QVERIFY(longLineClient.state() == QLocalSocket::UnconnectedState || longLineDiscSpy.wait(1000));

    // Buffer > 1024 bytes sem '\n' também deve desconectar o cliente.
    QLocalSocket floodClient;
    QSignalSpy floodDiscSpy(&floodClient, &QLocalSocket::disconnected);
    floodClient.connectToServer(sockPath);
    QVERIFY(floodClient.waitForConnected(1000));
    floodClient.write(QByteArray(1500, 'b'));
    floodClient.flush();
    QVERIFY(floodClient.state() == QLocalSocket::UnconnectedState || floodDiscSpy.wait(1000));
}

void TestTaskBackend::ipcInstanceLockAndRecovery()
{
    struct EnvGuard {
        QByteArray name;
        bool hadValue = false;
        QByteArray oldValue;
        explicit EnvGuard(const char *varName)
            : name(varName), hadValue(qEnvironmentVariableIsSet(varName)), oldValue(qgetenv(varName))
        {
        }
        ~EnvGuard()
        {
            if (hadValue) {
                qputenv(name.constData(), oldValue);
            } else {
                qunsetenv(name.constData());
            }
        }
    };

    EnvGuard runtimeGuard("XDG_RUNTIME_DIR");
    EnvGuard waylandGuard("WAYLAND_DISPLAY");

    QTemporaryDir runtimeDir;
    QVERIFY(runtimeDir.isValid());
    qputenv("XDG_RUNTIME_DIR", runtimeDir.path().toUtf8());
    qputenv("WAYLAND_DISPLAY", "wayland-lock-race");

    // 1. Corrida simultânea entre múltiplas threads: exatamente 1 deve adquirir o lock.
    constexpr int kWorkers = 8;
    std::atomic<int> readyCount{0};
    std::atomic<bool> go{false};
    std::atomic<int> acquiredCount{0};
    std::atomic<int> alreadyRunningCount{0};
    std::vector<std::unique_ptr<QLockFile>> locks(kWorkers);
    std::vector<QThread *> threads;
    threads.reserve(kWorkers);

    for (int i = 0; i < kWorkers; ++i) {
        QThread *t = QThread::create([&, i]() {
            readyCount.fetch_add(1, std::memory_order_acq_rel);
            while (!go.load(std::memory_order_acquire)) {
                QThread::yieldCurrentThread();
            }
            const auto res = DockIpcServer::tryAcquireInstanceLock(locks[static_cast<size_t>(i)]);
            if (res == DockIpcServer::InstanceLockResult::Acquired) {
                acquiredCount.fetch_add(1, std::memory_order_relaxed);
            } else if (res == DockIpcServer::InstanceLockResult::AlreadyRunning) {
                alreadyRunningCount.fetch_add(1, std::memory_order_relaxed);
            }
        });
        threads.push_back(t);
        t->start();
    }

    while (readyCount.load(std::memory_order_acquire) < kWorkers) {
        QThread::yieldCurrentThread();
    }
    go.store(true, std::memory_order_release);

    for (QThread *t : threads) {
        QVERIFY(t->wait(5000));
        delete t;
    }

    QCOMPARE(acquiredCount.load(), 1);
    QCOMPARE(alreadyRunningCount.load(), kWorkers - 1);

    // Enquanto o vencedor mantém o lock, nova tentativa deve falhar com AlreadyRunning.
    std::unique_ptr<QLockFile> extraLock;
    QCOMPARE(DockIpcServer::tryAcquireInstanceLock(extraLock), DockIpcServer::InstanceLockResult::AlreadyRunning);
    QVERIFY(!extraLock);

    // Captura o conteúdo legítimo do arquivo de lock antes de liberá-lo (para simular crash).
    QByteArray realLockData;
    {
        QFile f(DockIpcServer::lockFilePath());
        QVERIFY(f.open(QIODevice::ReadOnly));
        realLockData = f.readAll();
    }
    locks.clear();

    // 2. Recuperação imediata de lock órfão deixado por processo morto (crash/SIGKILL).
    QProcess deadProc;
    deadProc.start(QStringLiteral("/bin/sh"), {QStringLiteral("-c"), QStringLiteral("exit 0")});
    QVERIFY(deadProc.waitForStarted(2000));
    const qint64 deadPid = deadProc.processId();
    QVERIFY(deadPid > 0);
    QVERIFY(deadProc.waitForFinished(2000));

    QList<QByteArray> lockLines = realLockData.split('\n');
    QVERIFY(lockLines.size() >= 3);
    lockLines[0] = QByteArray::number(deadPid);
    {
        QFile staleLock(DockIpcServer::lockFilePath());
        QVERIFY(staleLock.open(QIODevice::WriteOnly | QIODevice::Truncate));
        QCOMPARE(staleLock.write(lockLines.join('\n')), lockLines.join('\n').size());
    }

    std::unique_ptr<QLockFile> recoveredLock;
    QCOMPARE(DockIpcServer::tryAcquireInstanceLock(recoveredLock), DockIpcServer::InstanceLockResult::Acquired);
    QVERIFY(recoveredLock != nullptr);
    recoveredLock.reset();

    // 3. Recuperação de socket órfão SEM interferir em uma instância ativa.
    const QString sockPath = DockIpcServer::socketName();
    {
        QFile orphanSock(sockPath);
        QVERIFY(orphanSock.open(QIODevice::WriteOnly | QIODevice::Truncate));
        orphanSock.write("orphan");
    }

    DockIpcServer activeServer;
    QVERIFY(activeServer.listen());

    // Segunda instância tentando listen() deve falhar sem remover o socket da primeira.
    DockIpcServer competingServer;
    QVERIFY(!competingServer.listen());
    QVERIFY(QFileInfo::exists(sockPath));

    QSignalSpy toggleSpy(&activeServer, &DockIpcServer::toggleDockRequested);
    QLocalSocket verifyClient;
    verifyClient.connectToServer(sockPath);
    QVERIFY(verifyClient.waitForConnected(1000));
    verifyClient.write("toggle-dock\n");
    verifyClient.flush();
    QVERIFY(!toggleSpy.isEmpty() || toggleSpy.wait(1000));
    QCOMPARE(toggleSpy.count(), 1);
    verifyClient.disconnectFromServer();

    // 4. Retentativa de entrega durante janela de inicialização da instância vencedora.
    qputenv("WAYLAND_DISPLAY", "wayland-lock-retry");
    DockIpcServer delayedServer;
    QSignalSpy delayedSettingsSpy(&delayedServer, &DockIpcServer::openSettingsRequested);

    auto deliveryFuture = QtConcurrent::run(
        []() { return DockIpcServer::sendToRunningInstanceWithRetry(QStringLiteral("open-settings"), 2000, 100); });
    QTimer::singleShot(80, &delayedServer, [&delayedServer]() { QVERIFY(delayedServer.listen()); });

    QVERIFY(!delayedSettingsSpy.isEmpty() || delayedSettingsSpy.wait(2500));
    deliveryFuture.waitForFinished();
    QVERIFY(deliveryFuture.result());
    QCOMPARE(delayedSettingsSpy.count(), 1);
}

void TestTaskBackend::weatherDisabledByDefault()
{
    TaskBackend taskBackend;
    DockTopBarBackend topBar(&taskBackend);
    QCOMPARE(topBar.weatherEnabled(), false);
}

void TestTaskBackend::fullBackupRejectsCorruptEmbeddedJsonAtomically()
{
    QTemporaryDir tmpDir;
    QVERIFY(tmpDir.isValid());

    // 1. Estabelece estado válido inicial em QSettings e no disco.
    const QString sentinelProfile = QStringLiteral("{\"Original\":{\"themeMode\":1}}");
    QVERIFY(DockConfigManager::writeUserJsonFile(QStringLiteral("profiles.json"), sentinelProfile));
    {
        QSettings s(QStringLiteral("AgildoSoft"), QStringLiteral("AgildoDock"));
        s.setValue(QStringLiteral("General/atomicSentinel"), QStringLiteral("intact"));
        s.sync();
    }

    // 2. Backup com settings válidos + profiles.json válido + app_rules.json CORROMPIDO:
    //    deve falhar ANTES de gravar qualquer chave em QSettings ou sobrescrever profiles.json.
    const QString corruptRulesPath = tmpDir.filePath(QStringLiteral("corrupt_rules_backup.json"));
    {
        QFile f(corruptRulesPath);
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
        f.write(R"({
            "format": "agildodock-backup",
            "version": 1,
            "settings": { "General/atomicSentinel": "overwritten" },
            "files": {
                "profiles.json": "{\"Mutated\":{\"themeMode\":2}}",
                "app_rules.json": "{not-valid-json"
            }
        })");
    }
    const QVariantMap res1 = DockConfigManager::importFullBackup(corruptRulesPath);
    QVERIFY(!res1.value(QStringLiteral("ok")).toBool());
    {
        QSettings s(QStringLiteral("AgildoSoft"), QStringLiteral("AgildoDock"));
        s.sync();
        QCOMPARE(s.value(QStringLiteral("General/atomicSentinel")).toString(), QStringLiteral("intact"));
    }
    QCOMPARE(DockConfigManager::readUserJsonFile(QStringLiteral("profiles.json")), sentinelProfile);

    // 3. Backup com dock_apps_snapshot.json com array 'apps' vazio: também deve falhar atomicamente.
    const QString emptySnapPath = tmpDir.filePath(QStringLiteral("empty_snap_backup.json"));
    {
        QFile f(emptySnapPath);
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
        f.write(R"({
            "format": "agildodock-backup",
            "version": 1,
            "settings": { "General/atomicSentinel": "overwritten2" },
            "files": {
                "dock_apps_snapshot.json": "{\"apps\":[]}"
            }
        })");
    }
    const QVariantMap res2 = DockConfigManager::importFullBackup(emptySnapPath);
    QVERIFY(!res2.value(QStringLiteral("ok")).toBool());
    {
        QSettings s(QStringLiteral("AgildoSoft"), QStringLiteral("AgildoDock"));
        s.sync();
        QCOMPARE(s.value(QStringLiteral("General/atomicSentinel")).toString(), QStringLiteral("intact"));
    }

    // 4. Backup com comando personalizado malicioso (injeção shell) em custom_commands.json deve falhar atomicamente.
    const QString badCmdPath = tmpDir.filePath(QStringLiteral("bad_custom_cmd_backup.json"));
    {
        QFile f(badCmdPath);
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
        f.write(R"({
            "format": "agildodock-backup",
            "version": 1,
            "settings": { "General/atomicSentinel": "overwritten3" },
            "files": {
                "custom_commands.json": "{\"app\":[{\"label\":\"Bad\",\"cmd\":\"/bin/true; rm -rf /\"}]}"
            }
        })");
    }
    const QVariantMap res3 = DockConfigManager::importFullBackup(badCmdPath);
    QVERIFY(!res3.value(QStringLiteral("ok")).toBool());
    {
        QSettings s(QStringLiteral("AgildoSoft"), QStringLiteral("AgildoDock"));
        s.sync();
        QCOMPARE(s.value(QStringLiteral("General/atomicSentinel")).toString(), QStringLiteral("intact"));
    }

    // 5. Campo 'files' não-objeto também deve ser rejeitado atomicamente.
    const QString badFilesTypePath = tmpDir.filePath(QStringLiteral("bad_files_type.json"));
    {
        QFile f(badFilesTypePath);
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
        f.write(R"({
            "format": "agildodock-backup",
            "version": 1,
            "settings": { "General/atomicSentinel": "overwritten4" },
            "files": ["not-an-object"]
        })");
    }
    const QVariantMap res4 = DockConfigManager::importFullBackup(badFilesTypePath);
    QVERIFY(!res4.value(QStringLiteral("ok")).toBool());
    {
        QSettings s(QStringLiteral("AgildoSoft"), QStringLiteral("AgildoDock"));
        s.sync();
        QCOMPARE(s.value(QStringLiteral("General/atomicSentinel")).toString(), QStringLiteral("intact"));
    }
}

void TestTaskBackend::customCommandValidationAndUrlLaunch()
{
    // Sintaxe válida + rejeição de injeção/controle/vazio
    QVERIFY(DockAppLauncher::isValidCustomCommandSyntax(QStringLiteral("dolphin ~/Downloads")));
    QVERIFY(!DockAppLauncher::isValidCustomCommandSyntax(QString()));
    QVERIFY(!DockAppLauncher::isValidCustomCommandSyntax(QStringLiteral("   ")));
    QVERIFY(!DockAppLauncher::isValidCustomCommandSyntax(QStringLiteral("echo ok; rm -rf /")));
    QVERIFY(!DockAppLauncher::isValidCustomCommandSyntax(QStringLiteral("echo ok && id")));
    QVERIFY(!DockAppLauncher::isValidCustomCommandSyntax(QStringLiteral("echo $(whoami)")));
    QVERIFY(!DockAppLauncher::isValidCustomCommandSyntax(QStringLiteral("echo ok\nwhoami")));

    // Validação com resolução de executável
    QVERIFY(DockAppLauncher::isValidCustomCommand(QStringLiteral("/bin/sh --version")));
    QVERIFY(!DockAppLauncher::isValidCustomCommand(QStringLiteral("definitely_nonexistent_agildo_bin_987654")));

    // parseExecCommand (reaproveitado por launchAppWithUrls) remove todos os field codes e expande ~
    const DockAppLauncher::LaunchPlan plan =
        DockAppLauncher::parseExecCommand(QStringLiteral("kate %d %D %n %N %v %m %U ~/notas.txt"));
    QCOMPARE(plan.program, QStringLiteral("kate"));
    QCOMPARE(plan.arguments, QStringList{QDir::homePath() + QStringLiteral("/notas.txt")});

    // Persistência de custom_commands.json rejeita comandos com operadores de shell
    QVERIFY(!DockConfigManager::writeUserJsonFile(
        QStringLiteral("custom_commands.json"),
        QStringLiteral("{\"kate\":[{\"label\":\"Evil\",\"cmd\":\"kate && id\"}]}")));
    QVERIFY(DockConfigManager::writeUserJsonFile(
        QStringLiteral("custom_commands.json"),
        QStringLiteral("{\"kate\":[{\"label\":\"Nova\",\"cmd\":\"kate --new\"}]}")));

    TaskBackend backend;
    QVERIFY(!backend.launchCustomCommand(QStringLiteral("echo hi; id")));
    QVERIFY(!backend.launchCustomCommand(QStringLiteral("definitely_nonexistent_agildo_bin_987654")));
}

void TestTaskBackend::monochromeIconTintPreservesLuminanceDetails()
{
    QTemporaryDir tmpDir;
    QVERIFY(tmpDir.isValid());
    const QString iconPath = tmpDir.filePath(QStringLiteral("two_tone.png"));

    QImage twoTone(64, 64, QImage::Format_ARGB32);
    twoTone.fill(Qt::transparent);
    for (int y = 4; y < 60; ++y) {
        for (int x = 4; x < 60; ++x) {
            // Metade superior escura (desenho interno) e metade inferior branca (fundo do ícone)
            twoTone.setPixelColor(x, y, y < 32 ? QColor(20, 24, 30, 255) : QColor(245, 245, 245, 255));
        }
    }
    QVERIFY(twoTone.save(iconPath));

    DockIconProvider provider;
    QSize outSize;
    const QString queryId = QString::fromLatin1(QUrl::toPercentEncoding(iconPath)) + QStringLiteral("?mono=%23FFFFFF");
    const QImage tinted = provider.requestImage(queryId, &outSize, QSize(64, 64));
    QVERIFY(!tinted.isNull());
    QCOMPARE(tinted.size(), QSize(64, 64));

    const QRgb topPx = tinted.pixel(32, 16);
    const QRgb bottomPx = tinted.pixel(32, 48);
    QCOMPARE(qAlpha(tinted.pixel(0, 0)), 0);
    QCOMPARE(qAlpha(topPx), 255);
    QCOMPARE(qAlpha(bottomPx), 255);
    // Com tint preservando luminância, a área escura interna permanece claramente distinta da clara.
    QVERIFY(qGray(bottomPx) - qGray(topPx) >= 120);
}

void TestTaskBackend::resolveAppMetadataMatchesDesktopAndFallback()
{
    TaskBackend backend;

    const QVariantMap fm = backend.defaultFileManagerApp();
    const QString fmCmd = fm.value(QStringLiteral("cmd")).toString();
    if (!fmCmd.isEmpty()) {
        const QString baseExec = fmCmd.split(QLatin1Char(' ')).first().split(QLatin1Char('/')).last();
        const QVariantMap resolvedFm = backend.resolveAppMetadata(baseExec.toLower(), QString(), QString(), baseExec);
        QVERIFY(!resolvedFm.value(QStringLiteral("cmd")).toString().isEmpty());
        QVERIFY(!resolvedFm.value(QStringLiteral("name")).toString().isEmpty());
        QVERIFY(!resolvedFm.value(QStringLiteral("icon")).toString().isEmpty());
    }

    const QVariantMap fallback =
        backend.resolveAppMetadata(QStringLiteral("org.example.customapp"), QStringLiteral("Custom Window"), QString(),
                                   QStringLiteral("org.example.CustomApp"));
    QCOMPARE(fallback.value(QStringLiteral("cmd")).toString(), QStringLiteral("org.example.CustomApp"));
    QCOMPARE(fallback.value(QStringLiteral("name")).toString(), QStringLiteral("CustomApp"));
    QCOMPARE(fallback.value(QStringLiteral("icon")).toString(), QStringLiteral("org.example.customapp"));

    const QVariantMap classOnlyFallback =
        backend.resolveAppMetadata(QStringLiteral("myapp mainwin"), QStringLiteral("My App"), QString(), QString());
    QCOMPARE(classOnlyFallback.value(QStringLiteral("cmd")).toString(), QStringLiteral("myapp"));
    QCOMPARE(classOnlyFallback.value(QStringLiteral("name")).toString(), QStringLiteral("Myapp"));
    QCOMPARE(classOnlyFallback.value(QStringLiteral("icon")).toString(), QStringLiteral("myapp"));
}

void TestTaskBackend::parseDropInfoIgnoresDesktopActionSections()
{
    QTemporaryDir tmpDir;
    QVERIFY(tmpDir.isValid());
    const QString desktopPath = tmpDir.filePath(QStringLiteral("steam.desktop"));
    QFile f(desktopPath);
    QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Text));
    f.write("[Desktop Entry]\n"
            "Name=Steam\n"
            "Exec=/home/test/.local/bin/steam -forcedesktopscaling 1.5 %U\n"
            "Icon=steam\n"
            "Comment=Main comment\n"
            "\n"
            "[Desktop Action Store]\n"
            "Name=Store\n"
            "NoDisplay=true\n"
            "Comment=Action comment\n"
            "Exec=/home/test/.local/bin/steam steam://store\n");
    f.close();

    TaskBackend backend;
    const QVariantMap info = backend.parseDropInfo(QUrl::fromLocalFile(desktopPath).toString());
    QCOMPARE(info.value(QStringLiteral("name")).toString(), QStringLiteral("Steam"));
    QCOMPARE(info.value(QStringLiteral("icon")).toString(), QStringLiteral("steam"));
    QCOMPARE(info.value(QStringLiteral("cmd")).toString(),
             QStringLiteral("/home/test/.local/bin/steam -forcedesktopscaling 1.5"));
    QCOMPARE(info.value(QStringLiteral("comment")).toString(), QStringLiteral("Main comment"));
    QVERIFY(!info.contains(QStringLiteral("nodisplay")));
}

void TestTaskBackend::audioClientHelpersAndSinkIcons()
{
    QCOMPARE(DockAudioClient::paVolumeFromPercent(-20), 0u);
    QCOMPARE(DockAudioClient::volumeFromPa(DockAudioClient::paVolumeFromPercent(0)), 0);
    QCOMPARE(DockAudioClient::volumeFromPa(DockAudioClient::paVolumeFromPercent(50)), 50);
    QCOMPARE(DockAudioClient::volumeFromPa(DockAudioClient::paVolumeFromPercent(100)), 100);
    QCOMPARE(DockAudioClient::volumeFromPa(DockAudioClient::paVolumeFromPercent(150)), 150);
    QCOMPARE(DockAudioClient::volumeFromPa(DockAudioClient::paVolumeFromPercent(240)), 150);

    QCOMPARE(DockAudioClient::iconNameForSink(QStringLiteral("alsa_output.pci.hdmi-stereo"),
                                              QStringLiteral("HDMI Audio"), QString(), QString()),
             QStringLiteral("audio-speakers-symbolic"));
    QCOMPARE(DockAudioClient::iconNameForSink(QStringLiteral("bluez_output.AA_BB_CC"),
                                              QStringLiteral("Sony WH-1000XM5"), QStringLiteral("audio-headphones"),
                                              QStringLiteral("bluetooth")),
             QStringLiteral("audio-headphones-symbolic"));
}

void TestTaskBackend::parseDesktopLaunchInfoReadsMainSectionOnly()
{
    QTemporaryDir tmpDir;
    QVERIFY(tmpDir.isValid());
    const QString workDir = tmpDir.filePath(QStringLiteral("workdir"));
    QVERIFY(QDir().mkpath(workDir));

    const QString desktopPath = tmpDir.filePath(QStringLiteral("org.example.DemoApp.desktop"));
    QFile f(desktopPath);
    QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Text));
    f.write(QStringLiteral("[Desktop Entry]\n"
                           "Name=Demo App\n"
                           "Exec=/usr/bin/demo-app --flag %u\n"
                           "Path=%1\n"
                           "Terminal=false\n"
                           "DBusActivatable=true\n"
                           "\n"
                           "[Desktop Action Secondary]\n"
                           "Exec=/usr/bin/other-app\n"
                           "Terminal=true\n"
                           "DBusActivatable=false\n")
                .arg(workDir)
                .toUtf8());
    f.close();

    const DockAppLauncher::DesktopLaunchInfo info = DockAppLauncher::parseDesktopLaunchInfo(desktopPath);
    QVERIFY(info.isValid());
    QCOMPARE(info.appId, QStringLiteral("org.example.DemoApp"));
    QCOMPARE(info.exec, QStringLiteral("/usr/bin/demo-app --flag %u"));
    QCOMPARE(info.workingDir, workDir);
    QVERIFY(!info.terminal);
    QVERIFY(info.dbusActivatable);
}

void TestTaskBackend::deferredStartupLoadsKnownAppsAsync()
{
    QElapsedTimer syncTimer;
    syncTimer.start();
    TaskBackend syncBackend(nullptr, /*deferStartupWork=*/false);
    const qint64 syncMs = syncTimer.elapsed();

    QElapsedTimer deferredTimer;
    deferredTimer.start();
    TaskBackend deferredBackend(nullptr, /*deferStartupWork=*/true);
    const qint64 deferredMs = deferredTimer.elapsed();

    qInfo() << "TaskBackend startup constructor ms — sync:" << syncMs << "vs deferred:" << deferredMs;

    QSignalSpy appsSpy(&deferredBackend, &TaskBackend::installedAppsChanged);
    deferredBackend.startDeferredInitialization();
    QTRY_VERIFY_WITH_TIMEOUT(appsSpy.count() >= 1, 5000);

    const QVariantList defaults = deferredBackend.defaultFirstRunApps();
    QVERIFY(!defaults.isEmpty());
    QVERIFY(deferredBackend.trashCount() >= 0);

    // Garante que chamar ensureKnownAppsLoaded() durante o scan assíncrono em andamento reutiliza o QFuture.
    TaskBackend raceBackend(nullptr, /*deferStartupWork=*/true);
    raceBackend.startDeferredInitialization();
    const QVariantList raceDefaults = raceBackend.defaultFirstRunApps();
    QVERIFY(!raceDefaults.isEmpty());
    QTest::qWait(50);
}

void TestTaskBackend::startDetachedInAppScopeDoubleForkAndEnv()
{
    QTemporaryDir tmpDir;
    QVERIFY(tmpDir.isValid());

    const QString workDir = tmpDir.filePath(QStringLiteral("workdir"));
    QVERIFY(QDir().mkpath(workDir));

    const QString outFile = tmpDir.filePath(QStringLiteral("probe_out.txt"));
    const QString scriptPath = tmpDir.filePath(QStringLiteral("doublefork_probe.sh"));
    QFile scriptFile(scriptPath);
    QVERIFY(scriptFile.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text));
    const QByteArray body = QByteArrayLiteral("#!/bin/sh\n"
                                              "nohup sleep 10 >/dev/null 2>&1 &\n"
                                              "CHILD_PID=$!\n"
                                              "{\n"
                                              "  printf 'CHILD_PID=%s\\n' \"$CHILD_PID\"\n"
                                              "  printf 'WAYLAND_DISPLAY=%s\\n' \"${WAYLAND_DISPLAY:-}\"\n"
                                              "  printf 'XDG_ACTIVATION_TOKEN=%s\\n' \"${XDG_ACTIVATION_TOKEN:-}\"\n"
                                              "  printf 'PATH=%s\\n' \"${PATH:-}\"\n"
                                              "  printf 'LANG=%s\\n' \"${LANG:-}\"\n"
                                              "  printf 'LESSOPEN=%s\\n' \"${LESSOPEN:-}\"\n"
                                              "  printf 'PWD=%s\\n' \"$(pwd)\"\n"
                                              "} > '") +
                            outFile.toUtf8() + QByteArrayLiteral(".tmp'\nmv '") + outFile.toUtf8() +
                            QByteArrayLiteral(".tmp' '") + outFile.toUtf8() + QByteArrayLiteral("'\nexit 0\n");
    scriptFile.write(body);
    scriptFile.close();
    QVERIFY(scriptFile.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner));

    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.remove(QStringLiteral("QT_WAYLAND_SHELL_INTEGRATION"));
    env.insert(QStringLiteral("WAYLAND_DISPLAY"), QStringLiteral("wayland-probe-test"));
    env.insert(QStringLiteral("XDG_ACTIVATION_TOKEN"), QStringLiteral("agildo-test-token-123"));
    env.insert(QStringLiteral("LANG"), QStringLiteral("C.UTF-8"));
    env.insert(QStringLiteral("LESSOPEN"), QStringLiteral("| lesspipe %s"));

    QVERIFY(DockAppLauncher::startDetachedInAppScope(QStringLiteral("/bin/sh"), {scriptPath}, workDir, env,
                                                     QStringLiteral("doublefork-test")));

    QTRY_VERIFY_WITH_TIMEOUT(QFileInfo::exists(outFile), 5000);
    QFile readBack(outFile);
    QVERIFY(readBack.open(QIODevice::ReadOnly | QIODevice::Text));
    const QString text = QString::fromUtf8(readBack.readAll());

    QHash<QString, QString> kv;
    const QStringList lines = text.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const int eq = line.indexOf(QLatin1Char('='));
        if (eq > 0) {
            kv.insert(line.left(eq), line.mid(eq + 1));
        }
    }

    QCOMPARE(kv.value(QStringLiteral("WAYLAND_DISPLAY")), QStringLiteral("wayland-probe-test"));
    QCOMPARE(kv.value(QStringLiteral("XDG_ACTIVATION_TOKEN")), QStringLiteral("agildo-test-token-123"));
    QVERIFY(!kv.value(QStringLiteral("PATH")).isEmpty());
    QCOMPARE(kv.value(QStringLiteral("LANG")), QStringLiteral("C.UTF-8"));
    QCOMPARE(kv.value(QStringLiteral("LESSOPEN")), QStringLiteral("| lesspipe %s"));
    QCOMPARE(kv.value(QStringLiteral("PWD")), QDir(workDir).canonicalPath());

    bool okPid = false;
    const qint64 childPid = kv.value(QStringLiteral("CHILD_PID")).toLongLong(&okPid);
    QVERIFY(okPid && childPid > 1);

    // Aguarda para confirmar que o processo filho (após saída imediata do pai) não foi morto pelo systemd.
    QTest::qWait(400);
    QCOMPARE(::kill(static_cast<pid_t>(childPid), 0), 0);

    const QDBusConnection bus = QDBusConnection::sessionBus();
    const bool hasSystemdUser = bus.isConnected() && bus.interface() &&
                                bus.interface()->isServiceRegistered(QStringLiteral("org.freedesktop.systemd1"));
    if (hasSystemdUser) {
        QFile cgFile(QStringLiteral("/proc/%1/cgroup").arg(childPid));
        QVERIFY(cgFile.open(QIODevice::ReadOnly | QIODevice::Text));
        const QString cg = QString::fromUtf8(cgFile.readAll());
        qInfo() << "double-fork child cgroup:" << cg.trimmed();
        QVERIFY2(cg.contains(QLatin1String("app.slice")) &&
                     cg.contains(QLatin1String("app-agildodock-doublefork-test-")),
                 qPrintable(QStringLiteral("Esperava unit isolada em app.slice, obtido: ") + cg));
    }

    ::kill(static_cast<pid_t>(childPid), SIGTERM);
}

void TestTaskBackend::layerShellPopupAnchorsAndFullscreenOverlay()
{
    TaskBackend backend;
    QCOMPARE(backend.isHyprland(), DockHyprlandHelper::isHyprlandActive());

    QQuickWindow popup;
    backend.initLayerShellPopup(&popup, QStringLiteral("agildodock-appmenu"), true);
    auto *lw = LayerShellQt::Window::get(&popup);
    QVERIFY(lw != nullptr);
    QCOMPARE(lw->layer(), LayerShellQt::Window::LayerOverlay);
    QCOMPARE(lw->exclusionZone(), -1);
    if (DockHyprlandHelper::isHyprlandActive()) {
        QCOMPARE(lw->keyboardInteractivity(), LayerShellQt::Window::KeyboardInteractivityExclusive);
        QCOMPARE(lw->anchors(), LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) |
                                    LayerShellQt::Window::AnchorBottom | LayerShellQt::Window::AnchorLeft |
                                    LayerShellQt::Window::AnchorRight);
    } else {
        QCOMPARE(lw->keyboardInteractivity(), LayerShellQt::Window::KeyboardInteractivityOnDemand);
    }

    backend.repositionLayerShellPopup(&popup, 5, 12, 34);
    QCOMPARE(lw->anchors(), LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) |
                                LayerShellQt::Window::AnchorBottom | LayerShellQt::Window::AnchorLeft |
                                LayerShellQt::Window::AnchorRight);
    QCOMPARE(lw->margins(), QMargins(0, 0, 0, 0));

    backend.repositionLayerShellPopup(&popup, 4, 0, 120);
    QCOMPARE(lw->anchors(), LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop));
    QCOMPARE(lw->margins(), QMargins(0, 120, 0, 0));

    DockTopBarBackend topBar(&backend);
    QQuickWindow topBarPopup;
    topBar.initTopBarPopup(&topBarPopup, QStringLiteral("agildodock-topbar-popup"), false);
    auto *tlw = LayerShellQt::Window::get(&topBarPopup);
    QVERIFY(tlw != nullptr);
    if (DockHyprlandHelper::isHyprlandActive()) {
        QCOMPARE(tlw->keyboardInteractivity(), LayerShellQt::Window::KeyboardInteractivityExclusive);
    } else {
        QCOMPARE(tlw->keyboardInteractivity(), LayerShellQt::Window::KeyboardInteractivityOnDemand);
    }
    topBar.positionTopBarPopupOverlay(&topBarPopup, 26, 0);
    QCOMPARE(tlw->anchors(), LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) |
                                 LayerShellQt::Window::AnchorBottom | LayerShellQt::Window::AnchorLeft |
                                 LayerShellQt::Window::AnchorRight);
    QCOMPARE(tlw->margins(), QMargins(0, 26, 0, 0));
}

void TestTaskBackend::parseDropInfoFallsBackWhenCustomIconUnreadable()
{
    QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QString fakePng = dir.filePath(QStringLiteral("fake.png"));
    {
        QFile img(fakePng);
        QVERIFY(img.open(QIODevice::WriteOnly));
        img.write("RIFF\x00\x00\x00\x00WEBP", 12);
    }

    const QString customDesktop = dir.filePath(QStringLiteral("custom_test_app.desktop"));
    {
        QFile f(customDesktop);
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Text));
        f.write("[Desktop Entry]\nType=Application\nName=Custom Test\nExec=custom_test_app\nIcon=");
        f.write(fakePng.toUtf8());
        f.write("\n");
    }

    const QString validPng = dir.filePath(QStringLiteral("valid.png"));
    QImage validImg(16, 16, QImage::Format_ARGB32);
    validImg.fill(Qt::red);
    QVERIFY(validImg.save(validPng, "PNG"));

    const QString validDesktop = dir.filePath(QStringLiteral("valid_test_app.desktop"));
    {
        QFile f(validDesktop);
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Text));
        f.write("[Desktop Entry]\nType=Application\nName=Valid Test\nExec=valid_test_app\nIcon=");
        f.write(validPng.toUtf8());
        f.write("\n");
    }

    TaskBackend backend;
    const QVariantMap customRes = backend.parseDropInfo(QUrl::fromLocalFile(customDesktop).toString());
    const QString resolvedFallback = customRes.value(QStringLiteral("icon")).toString();
    QVERIFY(resolvedFallback != fakePng);
    QCOMPARE(resolvedFallback, QStringLiteral("custom_test_app"));

    const QVariantMap validRes = backend.parseDropInfo(QUrl::fromLocalFile(validDesktop).toString());
    QCOMPARE(validRes.value(QStringLiteral("icon")).toString(), validPng);

    if (QFileInfo::exists(QStringLiteral("/usr/share/applications/zen.desktop"))) {
        const QString overrideZenDesktop = dir.filePath(QStringLiteral("zen.desktop"));
        QFile f(overrideZenDesktop);
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Text));
        f.write("[Desktop Entry]\nType=Application\nName=Zen\nExec=zen\nIcon=");
        f.write(dir.filePath(QStringLiteral("missing.png")).toUtf8());
        f.write("\n");
        f.close();

        const QVariantMap zenRes = backend.parseDropInfo(QUrl::fromLocalFile(overrideZenDesktop).toString());
        QCOMPARE(zenRes.value(QStringLiteral("icon")).toString(), QStringLiteral("zen-browser"));
    }
}

void TestTaskBackend::canonicalAppTokenAndFlatpakDeduplication()
{
    QCOMPARE(TaskBackend::canonicalAppToken(
                 QStringLiteral("/usr/bin/flatpak run --branch=stable --arch=x86_64 org.mozilla.firefox @@u %U @@")),
             QStringLiteral("org.mozilla.firefox"));
    QCOMPARE(TaskBackend::canonicalAppToken(QStringLiteral("flatpak run com.spotify.Client @@u")),
             QStringLiteral("com.spotify.client"));
    QVERIFY(TaskBackend::canonicalAppToken(QStringLiteral("flatpak run org.mozilla.firefox")) !=
            TaskBackend::canonicalAppToken(QStringLiteral("flatpak run com.spotify.Client")));
    QCOMPARE(TaskBackend::canonicalAppToken(QStringLiteral("env MOZ_ENABLE_WAYLAND=1 /usr/bin/obsidian %U")),
             QStringLiteral("obsidian"));
    QCOMPARE(TaskBackend::canonicalAppToken(QStringLiteral("/opt/google/chrome/chrome --app-id=abc123def")),
             QStringLiteral("--app-id=abc123def"));

    // Verifica que parseDropInfo limpa @@u, @@ e marcadores %U de .desktop Flatpak.
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    const QString fpDesktop = dir.filePath(QStringLiteral("org.mozilla.firefox.desktop"));
    {
        QFile f(fpDesktop);
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Text));
        f.write("[Desktop Entry]\nType=Application\nName=Firefox Flatpak\n"
                "Exec=/usr/bin/flatpak run --branch=stable org.mozilla.firefox @@u %U @@\nIcon=firefox\n");
    }
    TaskBackend backend;
    const QVariantMap parsed = backend.parseDropInfo(QUrl::fromLocalFile(fpDesktop).toString());
    const QString cmd = parsed.value(QStringLiteral("cmd")).toString();
    QVERIFY(!cmd.contains(QStringLiteral("@@")));
    QVERIFY(!cmd.contains(QStringLiteral("%U")));
    QCOMPARE(TaskBackend::canonicalAppToken(cmd), QStringLiteral("org.mozilla.firefox"));
}

void TestTaskBackend::knownAppsIncludesDiscordTelegramObsidian()
{
    QVERIFY(s_testEnvDir && s_testEnvDir->isValid());
    const QString appsDir = s_testEnvDir->path() + QStringLiteral("/data/applications");
    QDir().mkpath(appsDir);

    auto writeDesktop = [&appsDir](const QString &fileName, const QByteArray &content) {
        QFile f(appsDir + QLatin1Char('/') + fileName);
        if (f.open(QIODevice::WriteOnly | QIODevice::Text)) {
            f.write(content);
        }
    };

    writeDesktop(QStringLiteral("discord.desktop"),
                 "[Desktop Entry]\nType=Application\nName=Discord Test\nExec=/usr/bin/discord\nIcon=discord\n");
    writeDesktop(QStringLiteral("org.telegram.desktop.desktop"),
                 "[Desktop Entry]\nType=Application\nName=Telegram Test\nExec=/usr/bin/telegram-desktop %u\n"
                 "Icon=telegram\n");
    writeDesktop(QStringLiteral("obsidian.desktop"),
                 "[Desktop Entry]\nType=Application\nName=Obsidian Test\nExec=env OZONE=wayland /usr/bin/obsidian %u\n"
                 "Icon=obsidian\n");
    writeDesktop(QStringLiteral("hidden-agent.desktop"),
                 "[Desktop Entry]\nType=Application\nName=Hidden Polkit Agent\nExec=/usr/lib/polkit-agent\n"
                 "NoDisplay=true\n");
    writeDesktop(QStringLiteral("kded6.desktop"),
                 "[Desktop Entry]\nType=Application\nName=KDED6\nExec=/usr/bin/kded6\n");

    TaskBackend backend;
    const QVariantList apps = backend.getAllInstalledApps();
    QSet<QString> tokens;
    for (const QVariant &v : apps) {
        const QString cmd = v.toMap().value(QStringLiteral("cmd")).toString();
        tokens.insert(TaskBackend::canonicalAppToken(cmd));
    }

    QVERIFY(tokens.contains(QStringLiteral("discord")));
    QVERIFY(tokens.contains(QStringLiteral("telegram-desktop")));
    QVERIFY(tokens.contains(QStringLiteral("obsidian")));
    QVERIFY(!tokens.contains(QStringLiteral("polkit-agent")));
    QVERIFY(!tokens.contains(QStringLiteral("kded6")));
}

void TestTaskBackend::unityLauncherCountBadgesEndToEnd()
{
    TaskBackend backend;
    auto *unity = backend.findChild<DockUnityLauncherService *>();
    QVERIFY(unity != nullptr);

    // rescanExistingLauncherEntries deve ser no-op seguro na GUI thread (sem QThreadPool/QDBusInterface).
    unity->rescanExistingLauncherEntries();

    QSignalSpy badgeSpy(&backend, &TaskBackend::notificationBadgesChanged);

    // 1. count + count-visible=true deve propagar o contador exato para o app.
    QMap<QString, QVariant> props;
    props.insert(QStringLiteral("count"), 7);
    props.insert(QStringLiteral("count-visible"), true);
    unity->onUnityLauncherUpdate(QStringLiteral("application://discord.desktop"), props);
    QVERIFY(badgeSpy.count() >= 1);
    const QVariantMap badgesAfterCount = backend.notificationBadges();
    bool foundCount7 = false;
    for (auto it = badgesAfterCount.constBegin(); it != badgesAfterCount.constEnd(); ++it) {
        if (TaskBackend::canonicalAppToken(it.key()) == QLatin1String("discord") && it.value().toInt() == 7) {
            foundCount7 = true;
            break;
        }
    }
    QVERIFY(foundCount7);

    // 2. count-visible=false + urgent=false deve limpar o badge.
    QMap<QString, QVariant> clearProps;
    clearProps.insert(QStringLiteral("count"), 0);
    clearProps.insert(QStringLiteral("count-visible"), false);
    clearProps.insert(QStringLiteral("urgent"), false);
    unity->onUnityLauncherUpdate(QStringLiteral("application://discord.desktop"), clearProps);
    const QVariantMap badgesAfterClear = backend.notificationBadges();
    for (auto it = badgesAfterClear.constBegin(); it != badgesAfterClear.constEnd(); ++it) {
        QVERIFY(TaskBackend::canonicalAppToken(it.key()) != QLatin1String("discord"));
    }

    // 3. urgent=true sem count deve exibir badge 1.
    QMap<QString, QVariant> urgentProps;
    urgentProps.insert(QStringLiteral("urgent"), true);
    unity->onUnityLauncherUpdate(QStringLiteral("application://discord.desktop"), urgentProps);
    const QVariantMap badgesAfterUrgent = backend.notificationBadges();
    bool foundUrgent1 = false;
    for (auto it = badgesAfterUrgent.constBegin(); it != badgesAfterUrgent.constEnd(); ++it) {
        if (TaskBackend::canonicalAppToken(it.key()) == QLatin1String("discord") && it.value().toInt() == 1) {
            foundUrgent1 = true;
            break;
        }
    }
    QVERIFY(foundUrgent1);
}

void TestTaskBackend::trayMenuRequestDoesNotPoisonActivePopupMenuId()
{
    TaskBackend taskBackend;
    DockTopBarBackend topBar(&taskBackend);
    QCOMPARE(topBar.activePopupMenuId(), -1);

    // Requisitar menu DBus de um item da bandeja nunca pode prender activePopupMenuId >= 0.
    topBar.openTrayContextMenu(QStringLiteral(":1.99999"), QStringLiteral("/StatusNotifierItem"), 120, 24);
    QCOMPARE(topBar.activePopupMenuId(), -1);

    topBar.activateTrayItem(QStringLiteral(":1.99999"), QStringLiteral("/StatusNotifierItem"), 120, 24);
    QCOMPARE(topBar.activePopupMenuId(), -1);
}

void TestTaskBackend::usableWaylandScreenGuard()
{
    QVERIFY(!TaskBackend::isUsableWaylandScreen(nullptr));
    QScreen *primary = QGuiApplication::primaryScreen();
    if (primary) {
        // No QPA offscreen (usado no ctest), a tela de teste tem nome e geometria válidos.
        QVERIFY(TaskBackend::isUsableWaylandScreen(primary));
    }
}

void TestTaskBackend::hyprlandFullscreenBrowserAllowlistAndFailSafe()
{
    const QSet<QString> allowed = DockHyprlandHelper::parseBrowserClassList(
        QStringLiteral("Zen, zen-browser; firefox  chromium, brave-browser"));
    QVERIFY(allowed.contains(QStringLiteral("zen")));
    QVERIFY(allowed.contains(QStringLiteral("zen-browser")));
    QVERIFY(allowed.contains(QStringLiteral("firefox")));
    QVERIFY(allowed.contains(QStringLiteral("chromium")));
    QVERIFY(allowed.contains(QStringLiteral("brave-browser")));
    QVERIFY(!allowed.contains(QStringLiteral("steam_app_730")));

    const QRect mon1(0, 0, 1920, 1080);
    const QRect mon2(1920, 0, 1920, 1080);
    const QSet<int> activeWs = {1, 2};

    HyprClient zenFs;
    zenFs.address = QStringLiteral("0x111");
    zenFs.cls = QStringLiteral("zen");
    zenFs.initialClass = QStringLiteral("zen-browser");
    zenFs.mapped = true;
    zenFs.visible = true;
    zenFs.workspaceId = 1;
    zenFs.geometry = mon1;
    zenFs.fullscreen = true;
    zenFs.fullscreenMode = 2;

    // 1. Navegador em tela cheia real no monitor 1 ativa o modo.
    QVERIFY(DockHyprlandHelper::evaluateFullscreenBrowserOnly({zenFs}, activeWs, zenFs.address, mon1, allowed, zenFs));
    QVERIFY(!DockHyprlandHelper::evaluateFullscreenBrowserOnly({zenFs}, activeWs, zenFs.address, mon2, allowed, zenFs));

    // 2. Correspondência via initialClass (ex.: Firefox com class="Navigator").
    HyprClient ffFs = zenFs;
    ffFs.address = QStringLiteral("0x222");
    ffFs.cls = QStringLiteral("Navigator");
    ffFs.initialClass = QStringLiteral("firefox");
    QVERIFY(DockHyprlandHelper::evaluateFullscreenBrowserOnly({ffFs}, activeWs, ffFs.address, mon1, allowed, ffFs));

    // 3. Jogo em tela cheia (fora da lista) nunca ativa.
    HyprClient gameFs;
    gameFs.address = QStringLiteral("0x333");
    gameFs.cls = QStringLiteral("steam_app_730");
    gameFs.initialClass = QStringLiteral("cs2");
    gameFs.mapped = true;
    gameFs.visible = true;
    gameFs.workspaceId = 1;
    gameFs.geometry = mon1;
    gameFs.fullscreen = true;
    gameFs.fullscreenMode = 2;
    QVERIFY(!DockHyprlandHelper::evaluateFullscreenBrowserOnly({gameFs}, activeWs, gameFs.address, mon1, allowed,
                                                               gameFs));

    // 4. Fail-safe: se houver navegador + jogo em tela cheia no mesmo monitor, jogo prevalece (false).
    QVERIFY(!DockHyprlandHelper::evaluateFullscreenBrowserOnly({zenFs, gameFs}, activeWs, gameFs.address, mon1, allowed,
                                                               gameFs));

    // 5. Multi-monitor: jogo em tela cheia no monitor 2 não bloqueia navegador no monitor 1.
    HyprClient gameMon2 = gameFs;
    gameMon2.workspaceId = 2;
    gameMon2.geometry = mon2;
    QVERIFY(DockHyprlandHelper::evaluateFullscreenBrowserOnly({zenFs, gameMon2}, activeWs, zenFs.address, mon1, allowed,
                                                              zenFs));
    QVERIFY(!DockHyprlandHelper::evaluateFullscreenBrowserOnly({zenFs, gameMon2}, activeWs, gameMon2.address, mon2,
                                                               allowed, gameMon2));

    // 6. Navegador em modo janela normal (sem fullscreen e menor que a tela) retorna false.
    HyprClient zenNormal = zenFs;
    zenNormal.fullscreen = false;
    zenNormal.fullscreenMode = 0;
    zenNormal.geometry = QRect(40, 40, 1280, 720);
    QVERIFY(!DockHyprlandHelper::evaluateFullscreenBrowserOnly({zenNormal}, activeWs, zenNormal.address, mon1, allowed,
                                                               zenNormal));

    // 7. Propriedade reativa em TaskBackend atualiza corretamente.
    TaskBackend backend;
    QSignalSpy classesSpy(&backend, &TaskBackend::fullscreenBrowserClassesChanged);
    backend.setFullscreenBrowserClasses(QStringLiteral("zen, firefox"));
    QCOMPARE(classesSpy.count(), 1);
    QCOMPARE(backend.fullscreenBrowserClasses(), QStringLiteral("zen, firefox"));
}

QTEST_MAIN(TestTaskBackend)
#include "test_taskbackend.moc"
