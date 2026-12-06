#include "dock_app_launcher.h"
#include "dock_topbar_backend.h"
#include "plasma_wayland_manager.h"
#include "taskbackend.h"

#include <KWaylandExtras>
#include <LayerShellQt/Window>

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QGuiApplication>
#include <QQuickWindow>
#include <QScreen>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

class TestKWinIntegration : public QObject
{
    Q_OBJECT

  private:
    PlasmaWindowInfo findWindowByTitle(const QString &title) const
    {
        const QList<PlasmaWindowInfo> list = PlasmaWaylandManager::instance()->manageableWindows();
        for (const PlasmaWindowInfo &w : list) {
            if (w.title == title && !w.uuid.isEmpty()) {
                return w;
            }
        }
        return {};
    }

    QQuickWindow *m_dockWin = nullptr;
    TaskBackend *m_backend = nullptr;
    QTemporaryDir m_xdgTempDir;

  private slots:
    void initTestCase();
    void cleanupTestCase();
    void exclusiveZoneAndDodgeModes();
    void overlayPopupPreservesMaximizedAndTopBarDodge();
    void minimizeGeometryAndRestore();
    void xdgActivationTokenAndDesktopLaunch();
};

void TestKWinIntegration::initTestCase()
{
    if (!QGuiApplication::platformName().startsWith(QLatin1String("wayland"))) {
        QSKIP("Requer sessão Wayland real via tests/run-with-kwin.sh");
    }

    QVERIFY(m_xdgTempDir.isValid());
    qputenv("XDG_CONFIG_HOME", m_xdgTempDir.filePath(QStringLiteral("config")).toUtf8());
    qputenv("XDG_DATA_HOME", m_xdgTempDir.filePath(QStringLiteral("data")).toUtf8());
    QCoreApplication::setOrganizationName(QStringLiteral("AgildoSoft"));
    QCoreApplication::setApplicationName(QStringLiteral("AgildoTestClient"));
    QGuiApplication::setDesktopFileName(QStringLiteral("org.agildosoft.testclient"));

    QTRY_VERIFY_WITH_TIMEOUT(PlasmaWaylandManager::instance()->isAvailable(), 5000);

    m_backend = new TaskBackend(this);
    m_dockWin = new QQuickWindow();
    m_dockWin->setTitle(QStringLiteral("AgildoDock"));
    m_dockWin->setColor(Qt::transparent);
    m_dockWin->resize(1280, 100);

    LayerShellQt::Window *lw = LayerShellQt::Window::get(m_dockWin);
    QVERIFY(lw != nullptr);
    lw->setScope(QStringLiteral("dock"));
    lw->setLayer(LayerShellQt::Window::LayerTop);
    lw->setAnchors(LayerShellQt::Window::AnchorBottom);
    lw->setExclusiveEdge(LayerShellQt::Window::AnchorBottom);
    lw->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
    lw->setCloseOnDismissed(false);

    m_backend->setMainWindow(m_dockWin);
    m_dockWin->show();

    QTRY_VERIFY_WITH_TIMEOUT(m_dockWin->isExposed(), 5000);
}

void TestKWinIntegration::cleanupTestCase()
{
    if (m_backend) {
        m_backend->updateExclusiveZone(0);
        m_backend->setMainWindow(nullptr);
    }
    if (m_dockWin) {
        m_dockWin->close();
        delete m_dockWin;
        m_dockWin = nullptr;
    }
    delete m_backend;
    m_backend = nullptr;
}

void TestKWinIntegration::exclusiveZoneAndDodgeModes()
{
    m_backend->updateExclusiveZone(74);

    QQuickWindow clientWin;
    clientWin.setTitle(QStringLiteral("AgildoKWinExclusiveTest"));
    clientWin.setColor(Qt::darkBlue);
    clientWin.showMaximized();

    QTRY_VERIFY_WITH_TIMEOUT(!findWindowByTitle(QStringLiteral("AgildoKWinExclusiveTest")).uuid.isEmpty(), 5000);
    QTRY_VERIFY_WITH_TIMEOUT(findWindowByTitle(QStringLiteral("AgildoKWinExclusiveTest")).isMaximized() &&
                                 findWindowByTitle(QStringLiteral("AgildoKWinExclusiveTest")).geometry.height() <=
                                     (720 - 74 + 2),
                             5000);
    QTRY_VERIFY_WITH_TIMEOUT(m_backend->activeWindowMaximized(), 5000);

    // Simula modo "Desviar de Maximizadas / Desviar da Janela Ativa": zera exclusiveZone.
    m_backend->updateExclusiveZone(0);
    QTRY_VERIFY_WITH_TIMEOUT(findWindowByTitle(QStringLiteral("AgildoKWinExclusiveTest")).geometry.height() >= 716,
                             5000);

    // Simula folga extra da zona exclusiva (74 + 12 = 86 px).
    m_backend->updateExclusiveZone(86);
    QTRY_VERIFY_WITH_TIMEOUT(
        findWindowByTitle(QStringLiteral("AgildoKWinExclusiveTest")).geometry.height() <= (720 - 86 + 2), 5000);

    clientWin.close();
    m_backend->updateExclusiveZone(0);
}

void TestKWinIntegration::overlayPopupPreservesMaximizedAndTopBarDodge()
{
    m_backend->updateExclusiveZone(0);

    DockTopBarBackend topBarBackend(m_backend);
    topBarBackend.setEnabled(true);

    QQuickWindow clientWin;
    clientWin.setTitle(QStringLiteral("AgildoKWinOverlayTest"));
    clientWin.setColor(Qt::darkBlue);
    clientWin.showMaximized();

    QTRY_VERIFY_WITH_TIMEOUT(!findWindowByTitle(QStringLiteral("AgildoKWinOverlayTest")).uuid.isEmpty(), 5000);
    QTRY_VERIFY_WITH_TIMEOUT(findWindowByTitle(QStringLiteral("AgildoKWinOverlayTest")).isMaximized() &&
                                 findWindowByTitle(QStringLiteral("AgildoKWinOverlayTest")).geometry.height() >= 716,
                             5000);
    QTRY_VERIFY_WITH_TIMEOUT(m_backend->activeWindowMaximized() && m_backend->activeWindowCoversWorkArea() &&
                                 topBarBackend.activeWindowMaximized(),
                             5000);

    // Simula abertura do Menu de Aplicativos (LayerOverlay com foco sob demanda) sobre janela maximizada.
    QQuickWindow popupWin;
    popupWin.setTitle(QStringLiteral("AgildoDock App Menu"));
    popupWin.setObjectName(QStringLiteral("agildodock-appmenu"));
    popupWin.setFlags(Qt::Tool | Qt::FramelessWindowHint | Qt::NoDropShadowWindowHint);
    popupWin.setColor(Qt::transparent);
    popupWin.resize(480, 320);
    m_backend->initLayerShellPopup(&popupWin, QStringLiteral("agildodock-appmenu"), true);
    popupWin.show();
    popupWin.requestActivate();

    QTRY_VERIFY_WITH_TIMEOUT(QGuiApplication::focusWindow() == &popupWin &&
                                 !findWindowByTitle(QStringLiteral("AgildoKWinOverlayTest")).isActive(),
                             5000);

    // Mesmo após o overlay capturar o foco do KWin, o estado maximizado e a geometria em tela cheia permanecem intactos.
    QTest::qWait(150);
    QVERIFY(m_backend->activeWindowMaximized());
    QVERIFY(m_backend->activeWindowCoversWorkArea());
    QVERIFY(topBarBackend.activeWindowMaximized());
    QVERIFY(findWindowByTitle(QStringLiteral("AgildoKWinOverlayTest")).geometry.height() >= 716);

    popupWin.close();

    // Ao focar uma janela flutuante normal (não maximizada), a dock e a barra superior devem devolver o espaço.
    QQuickWindow floatingWin;
    floatingWin.setTitle(QStringLiteral("AgildoKWinFloatingTest"));
    floatingWin.setColor(Qt::darkRed);
    floatingWin.resize(360, 240);
    floatingWin.show();
    floatingWin.requestActivate();

    QTRY_VERIFY_WITH_TIMEOUT(findWindowByTitle(QStringLiteral("AgildoKWinFloatingTest")).isActive(), 5000);
    QTRY_VERIFY_WITH_TIMEOUT(!m_backend->activeWindowMaximized() && !topBarBackend.activeWindowMaximized(), 5000);
    floatingWin.close();

    // Reativa a janela maximizada e valida reserva vs. liberação imediata de exclusiveZone na Barra Superior.
    const QString maxUuid = findWindowByTitle(QStringLiteral("AgildoKWinOverlayTest")).uuid;
    QVERIFY(!maxUuid.isEmpty());
    QVERIFY(PlasmaWaylandManager::instance()->activateWindow(maxUuid));
    QTRY_VERIFY_WITH_TIMEOUT(findWindowByTitle(QStringLiteral("AgildoKWinOverlayTest")).isActive() &&
                                 m_backend->activeWindowMaximized(),
                             5000);

    QQuickWindow topBarWin;
    topBarWin.setTitle(QStringLiteral("AgildoDockTopBar"));
    topBarWin.setFlags(Qt::FramelessWindowHint | Qt::WindowDoesNotAcceptFocus);
    topBarWin.setColor(Qt::transparent);
    topBarWin.resize(1280, 26);

    topBarBackend.setTopBarMapped(&topBarWin, true, false, 26, 6, 12, QStringLiteral("__active__"), false, true, 0);
    QTRY_VERIFY_WITH_TIMEOUT(topBarWin.isExposed(), 5000);
    QTRY_VERIFY_WITH_TIMEOUT(findWindowByTitle(QStringLiteral("AgildoKWinOverlayTest")).geometry.y() >= 24 &&
                                 findWindowByTitle(QStringLiteral("AgildoKWinOverlayTest")).geometry.height() <=
                                     (720 - 26 + 2),
                             5000);

    // Simula modo "Ocultar também ao maximizar janelas": zera exclusiveZone com commit imediato.
    topBarBackend.configureTopBarWindow(&topBarWin, false, 26, 6, 12, QStringLiteral("__active__"), true, false, true,
                                        0);
    QTRY_VERIFY_WITH_TIMEOUT(findWindowByTitle(QStringLiteral("AgildoKWinOverlayTest")).geometry.y() <= 2 &&
                                 findWindowByTitle(QStringLiteral("AgildoKWinOverlayTest")).geometry.height() >= 716,
                             5000);

    topBarBackend.setTopBarMapped(&topBarWin, false, false, 26, 6, 12, QStringLiteral("__active__"), false, false, 0);
    topBarWin.close();
    clientWin.close();
    topBarBackend.setEnabled(false);
    m_backend->updateExclusiveZone(0);
}

void TestKWinIntegration::minimizeGeometryAndRestore()
{
    QQuickWindow clientWin;
    clientWin.setTitle(QStringLiteral("AgildoKWinMinimizeTest"));
    clientWin.setColor(Qt::darkGreen);
    clientWin.resize(420, 300);
    clientWin.show();

    QString uuid;
    QTRY_VERIFY_WITH_TIMEOUT(!(uuid = findWindowByTitle(QStringLiteral("AgildoKWinMinimizeTest")).uuid).isEmpty(),
                             5000);

    PlasmaWaylandManager::instance()->reportIconGeometry(uuid, 120, 20, 48, 48, m_dockWin);
    PlasmaWaylandManager::instance()->reportDefaultMinimizedGeometry(240, 20, 48, 48, m_dockWin);

    QSignalSpy minimizedSpy(PlasmaWaylandManager::instance(), &PlasmaWaylandManager::windowMinimized);
    QVERIFY(PlasmaWaylandManager::instance()->minimizeWindow(uuid));

    QTRY_VERIFY_WITH_TIMEOUT(
        minimizedSpy.count() >= 1 && findWindowByTitle(QStringLiteral("AgildoKWinMinimizeTest")).isMinimized(), 5000);

    const QVariantList minList = m_backend->minimizedWindows();
    bool foundInBackend = false;
    for (const QVariant &item : minList) {
        if (item.toMap().value(QStringLiteral("uuid")).toString() == uuid) {
            foundInBackend = true;
            break;
        }
    }
    QVERIFY(foundInBackend);

    QVERIFY(PlasmaWaylandManager::instance()->activateWindow(uuid));
    QTRY_VERIFY_WITH_TIMEOUT(!findWindowByTitle(QStringLiteral("AgildoKWinMinimizeTest")).isMinimized() &&
                                 findWindowByTitle(QStringLiteral("AgildoKWinMinimizeTest")).isActive(),
                             5000);

    PlasmaWaylandManager::instance()->clearDefaultMinimizedGeometry();
    clientWin.close();
}

void TestKWinIntegration::xdgActivationTokenAndDesktopLaunch()
{
    {
        QFutureWatcher<QString> watcher;
        watcher.setFuture(KWaylandExtras::xdgActivationToken(m_dockWin, QString()));
        QTRY_VERIFY_WITH_TIMEOUT(watcher.isFinished(), 5000);
        QVERIFY(!watcher.result().isEmpty());
    }

    QTemporaryDir appDir;
    QVERIFY(appDir.isValid());

    const QString outFile = appDir.filePath(QStringLiteral("launch_env.txt"));
    const QString scriptPath = appDir.filePath(QStringLiteral("probe_launch.sh"));
    const QString desktopPath = appDir.filePath(QStringLiteral("agildo-kwin-probe.desktop"));

    QFile scriptFile(scriptPath);
    QVERIFY(scriptFile.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text));
    const QByteArray scriptBody = QByteArrayLiteral("#!/bin/sh\n"
                                                    "printf 'TOKEN=%s\\nSTARTUP=%s\\n' "
                                                    "\"${XDG_ACTIVATION_TOKEN:-}\" \"${DESKTOP_STARTUP_ID:-}\" > '") +
                                  outFile.toUtf8() + QByteArrayLiteral(".tmp'\nmv '") + outFile.toUtf8() +
                                  QByteArrayLiteral(".tmp' '") + outFile.toUtf8() + QByteArrayLiteral("'\n");
    scriptFile.write(scriptBody);
    scriptFile.close();
    QVERIFY(scriptFile.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner));

    QFile desktopFile(desktopPath);
    QVERIFY(desktopFile.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text));
    const QByteArray desktopBody =
        QByteArrayLiteral("[Desktop Entry]\nType=Application\nName=Agildo KWin Probe\nDBusActivatable=false\n"
                          "Terminal=false\nExec=/bin/sh ") +
        scriptPath.toUtf8() + QByteArrayLiteral("\n");
    desktopFile.write(desktopBody);
    desktopFile.close();

    const DockAppLauncher::DesktopLaunchInfo info = DockAppLauncher::parseDesktopLaunchInfo(desktopPath);
    QVERIFY(info.isValid());
    QVERIFY(!info.exec.isEmpty());
    QVERIFY(!info.dbusActivatable);

    m_backend->forceLaunchApp(info.exec);

    QTRY_VERIFY_WITH_TIMEOUT(QFileInfo::exists(outFile), 5000);
    QFile readBack(outFile);
    QVERIFY(readBack.open(QIODevice::ReadOnly | QIODevice::Text));
    const QString envText = QString::fromUtf8(readBack.readAll());
    const QStringList lines = envText.split(QLatin1Char('\n'), Qt::SkipEmptyParts);

    QString tokenLine;
    QString startupLine;
    for (const QString &line : lines) {
        if (line.startsWith(QLatin1String("TOKEN="))) {
            tokenLine = line.mid(6);
        } else if (line.startsWith(QLatin1String("STARTUP="))) {
            startupLine = line.mid(8);
        }
    }

    QVERIFY(!tokenLine.trimmed().isEmpty());
    QVERIFY(startupLine.isEmpty());
}

QTEST_MAIN(TestKWinIntegration)
#include "test_kwin_integration.moc"
