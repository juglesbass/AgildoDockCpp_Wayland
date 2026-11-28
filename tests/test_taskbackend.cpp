#include "taskbackend.h"

#include <QTest>
#include <QSignalSpy>
#include <QDir>
#include <QFile>
#include <QImage>
#include <QSet>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QUrl>

#include "dock_config_manager.h"
#include "dock_hardware_monitor.h"
#include "dock_hyprland_helper.h"
#include "dock_topbar_backend.h"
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
};

static int initAppDetails() {
    qputenv("XDG_CONFIG_HOME", QByteArray(QDir::currentPath().toUtf8() + "/test_env/config"));
    qputenv("XDG_DATA_HOME", QByteArray(QDir::currentPath().toUtf8() + "/test_env/data"));
    QCoreApplication::setOrganizationName(QStringLiteral("AgildoSoft"));
    QCoreApplication::setApplicationName(QStringLiteral("AgildoDock"));
    return 0;
}
static int s_dummyInit = initAppDetails();

void TestTaskBackend::initTestCase()
{
}

void TestTaskBackend::cleanupTestCase()
{
}

void TestTaskBackend::parseDropInfoFileUrl()
{
    TaskBackend backend;
    QVariantMap res = backend.parseDropInfo(QStringLiteral("file:///usr/share/applications/org.kde.dolphin.desktop"));
    QCOMPARE(res.value(QStringLiteral("desktopPath")).toString(), QStringLiteral("/usr/share/applications/org.kde.dolphin.desktop"));
}

void TestTaskBackend::parseDropInfoQuoted()
{
    TaskBackend backend;
    QVariantMap res = backend.parseDropInfo(QStringLiteral("\"/usr/share/applications/org.kde.konsole.desktop\""));
    QCOMPARE(res.value(QStringLiteral("desktopPath")).toString(), QStringLiteral("/usr/share/applications/org.kde.konsole.desktop"));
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

    QVERIFY(DockHyprlandHelper::clientMatchesCommand(downloadsClient, QStringLiteral("dolphin ~/Downloads"), knownApps));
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
    const QVariantList apps = backend.defaultFirstRunApps();
    QVERIFY(!apps.isEmpty());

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

    const QVariantList missingItems = backend.listRecentFolderItems(dirPath + QStringLiteral("/pasta-que-nao-existe"), 10);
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
    const QImage fetched = provider.requestImage(
        QStringLiteral("%7Babcdef12-3456-7890-abcd-ef1234567890%7D?v=1"),
        &outSize,
        QSize());
    QVERIFY(!fetched.isNull());
    QCOMPARE(fetched.size(), QSize(120, 80));
    QCOMPARE(outSize, QSize(120, 80));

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
    QCOMPARE(DockTopBarBackend::cleanMenuLabel(QStringLiteral("Buscar & Substituir")), QStringLiteral("Buscar & Substituir"));
    QCOMPARE(DockTopBarBackend::cleanMenuLabel(QStringLiteral("Salvar _Como…")), QStringLiteral("Salvar Como…"));
    QCOMPARE(DockTopBarBackend::cleanMenuLabel(QStringLiteral("Foo__Bar")), QStringLiteral("Foo_Bar"));

    QCOMPARE(DockTopBarBackend::stripNotificationMarkup(QStringLiteral("<b>Download</b> concluído<br/>Arquivo &amp; pasta")),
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
    const QVariantList sinks = DockTopBarBackend::parsePactlSinksJson(
        sampleSinks,
        QStringLiteral("alsa_output.pci-0000_03_00.1.hdmi-stereo"));
    QCOMPARE(sinks.size(), 2);
    QCOMPARE(sinks.at(0).toMap().value(QStringLiteral("label")).toString(), QStringLiteral("Beyond TV"));
    QCOMPARE(sinks.at(0).toMap().value(QStringLiteral("iconName")).toString(), QStringLiteral("audio-speakers-symbolic"));
    QCOMPARE(sinks.at(0).toMap().value(QStringLiteral("active")).toBool(), true);
    QCOMPARE(sinks.at(1).toMap().value(QStringLiteral("label")).toString(), QStringLiteral("Galaxy Buds Pro"));
    QCOMPARE(sinks.at(1).toMap().value(QStringLiteral("iconName")).toString(), QStringLiteral("audio-headphones-symbolic"));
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
    QVERIFY(DockWindowManagement::activeWindowProbablyCoversWorkArea(maximizedBetweenBars.size(), primaryScreen.size(), 0.94, 0.86));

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

    const QByteArray memSample =
        "MemTotal:        8000000 kB\n"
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

    const QByteArray netSample =
        "Inter-|   Receive |  Transmit\n"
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
    const QString wifiRaw = QStringLiteral(
        "yes:Casa\\:5G:88:WPA2\n"
        "no:Vizinho:42:WPA2\n"
        "no:Casa\\:5G:65:WPA2\n"
        "no::90:--\n");
    const QVariantList wifis = DockTopBarBackend::parseNmcliWifiOutput(wifiRaw);
    QCOMPARE(wifis.size(), 2);
    QCOMPARE(wifis.at(0).toMap().value(QStringLiteral("ssid")).toString(), QStringLiteral("Casa:5G"));
    QCOMPARE(wifis.at(0).toMap().value(QStringLiteral("active")).toBool(), true);
    QCOMPARE(wifis.at(0).toMap().value(QStringLiteral("signal")).toInt(), 88);
    QCOMPARE(wifis.at(1).toMap().value(QStringLiteral("ssid")).toString(), QStringLiteral("Vizinho"));

    const QString vpnRaw = QStringLiteral(
        "Ethernet 1:802-3-ethernet:yes\n"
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
    QCOMPARE(DockTopBarBackend::extractOtpCode(QStringLiteral("Código de verificação"), QStringLiteral("Seu código é 482910")), QStringLiteral("482910"));
    QCOMPARE(DockTopBarBackend::extractOtpCode(QStringLiteral("Login"), QStringLiteral("Use token 731-904 para confirmar")), QStringLiteral("731904"));
    QCOMPARE(DockTopBarBackend::extractOtpCode(QStringLiteral("Relatório 2026"), QStringLiteral("Saldo atualizado: 1500 reais")), QString());
}

void TestTaskBackend::fullBackupExportImportRoundtrip()
{
    QTemporaryDir tmpDir;
    QVERIFY(tmpDir.isValid());
    const QString backupFile = tmpDir.filePath(QStringLiteral("backup_test.json"));

    QVERIFY(DockConfigManager::writeUserJsonFile(QStringLiteral("profiles.json"), QStringLiteral("{\"Trabalho\":{\"themeMode\":2}}")));
    const QVariantMap expRes = DockConfigManager::exportFullBackup(backupFile);
    QVERIFY(expRes.value(QStringLiteral("ok")).toBool());
    QVERIFY(QFile::exists(backupFile));

    const QVariantMap impRes = DockConfigManager::importFullBackup(QUrl::fromLocalFile(backupFile).toString());
    QVERIFY(impRes.value(QStringLiteral("ok")).toBool());
    QVERIFY(impRes.value(QStringLiteral("filesCount")).toInt() >= 1);

    const QVariantMap badRes = DockConfigManager::importFullBackup(tmpDir.filePath(QStringLiteral("missing.json")));
    QVERIFY(!badRes.value(QStringLiteral("ok")).toBool());
}

QTEST_MAIN(TestTaskBackend)
#include "test_taskbackend.moc"
