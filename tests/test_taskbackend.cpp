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

QTEST_MAIN(TestTaskBackend)
#include "test_taskbackend.moc"
