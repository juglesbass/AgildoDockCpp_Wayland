#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QFileInfo>
#include <QFont>
#include <QGuiApplication>
#include <QIcon>
#include <QLocale>
#include <QLockFile>
#include <QLoggingCategory>
#include <QPalette>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QMetaObject>
#include <QObject>
#include <QPointer>
#include <QSettings>
#include <QStandardPaths>
#include <QStyleHints>
#include <QTextStream>
#include <QThread>
#include <QThreadPool>
#include <QTimer>
#include <QTranslator>
#include <QUrl>
#include <QWindow>
#include <QtGlobal>
#include <LayerShellQt/Window>
#include <memory>
#if defined(__GLIBC__)
#include <malloc.h>
#endif
#include "taskbackend.h"
#include "dock_global_shortcuts.h"
#include "dock_hyprland_helper.h"
#include "dock_icon_provider.h"
#include "dock_ipc_server.h"
#include "dock_topbar_backend.h"
#include "dock_wallpaper_source.h"

namespace
{

void applyFallbackAppearanceIfNoPlatformTheme(QGuiApplication &app)
{
    // Quando nenhum plugin de tema Qt (plasma-integration / qt6ct) está carregado,
    // o Qt cai numa paleta clara genérica (#000000 sobre #efefef) e fonte "Sans Serif 9",
    // deixando ícones simbólicos Kirigami e textos da barra superior ilegíveis no modo escuro.
    QStyleHints *hints = app.styleHints();
    if (!hints || hints->colorScheme() != Qt::ColorScheme::Unknown) {
        return;
    }

    // 1) Fonte configurada em qt6ct.conf (ou fallback SF Pro Text 10)
    QFont uiFont;
    bool fontLoaded = false;
    const QString configRoot = QStandardPaths::writableLocation(QStandardPaths::ConfigLocation);
    if (!configRoot.isEmpty()) {
        const QString qt6ctPath = QDir(configRoot).filePath(QStringLiteral("qt6ct/qt6ct.conf"));
        if (QFileInfo::exists(qt6ctPath)) {
            QSettings qt6ct(qt6ctPath, QSettings::IniFormat);
            const QString fontStr = qt6ct.value(QStringLiteral("Fonts/general")).toString().trimmed();
            if (!fontStr.isEmpty() && uiFont.fromString(fontStr)) {
                fontLoaded = true;
            }
        }
    }
    if (!fontLoaded) {
        uiFont = QFont(QStringLiteral("SF Pro Text"), 10);
    }
    app.setFont(uiFont);

    // 2) Paleta escura nítida para Kirigami.Icon e textos da barra superior/popups
#if QT_VERSION >= QT_VERSION_CHECK(6, 8, 0)
    hints->setColorScheme(Qt::ColorScheme::Dark);
#endif
    QPalette darkPal;
    darkPal.setColor(QPalette::Window, QColor(0x24, 0x24, 0x24));
    darkPal.setColor(QPalette::WindowText, QColor(0xf2, 0xf2, 0xf7));
    darkPal.setColor(QPalette::Base, QColor(0x1c, 0x1c, 0x1e));
    darkPal.setColor(QPalette::AlternateBase, QColor(0x2c, 0x2c, 0x2e));
    darkPal.setColor(QPalette::ToolTipBase, QColor(0x24, 0x24, 0x24));
    darkPal.setColor(QPalette::ToolTipText, QColor(0xf2, 0xf2, 0xf7));
    darkPal.setColor(QPalette::Text, QColor(0xf2, 0xf2, 0xf7));
    darkPal.setColor(QPalette::Button, QColor(0x33, 0x33, 0x33));
    darkPal.setColor(QPalette::ButtonText, QColor(0xf2, 0xf2, 0xf7));
    darkPal.setColor(QPalette::BrightText, Qt::white);
    darkPal.setColor(QPalette::Link, QColor(0x4d, 0xa3, 0xff));
    darkPal.setColor(QPalette::Highlight, QColor(0x31, 0x5b, 0xef));
    darkPal.setColor(QPalette::HighlightedText, Qt::white);
    darkPal.setColor(QPalette::PlaceholderText, QColor(0x98, 0x98, 0x9d));
    app.setPalette(darkPal);
}

void installAgildoTranslators(QGuiApplication &app)
{
    QStringList qmCandidates;

    const QByteArray forced = qgetenv("AGILDO_DOCK_LOCALE");
    if (!forced.isEmpty()) {
        qmCandidates << QStringLiteral(":/i18n/agildodock_") + QString::fromUtf8(forced).trimmed() +
                            QStringLiteral(".qm");
    }

    const QLocale systemLocale;
    qmCandidates << QStringLiteral(":/i18n/agildodock_") + systemLocale.name() + QStringLiteral(".qm");
    QString underscoredBcp = systemLocale.bcp47Name();
    underscoredBcp.replace(QLatin1Char('-'), QLatin1Char('_'));
    if (underscoredBcp != systemLocale.name()) {
        qmCandidates << QStringLiteral(":/i18n/agildodock_") + underscoredBcp + QStringLiteral(".qm");
    }
    if (systemLocale.language() == QLocale::Portuguese) {
        const QString locName = systemLocale.name();
        if (locName.startsWith(QLatin1String("pt_PT"))) {
            qmCandidates << QStringLiteral(":/i18n/agildodock_pt_PT.qm");
        } else if (locName.startsWith(QLatin1String("pt_BR"))) {
            // Coberto por systemLocale.name(); fallback explícito se o ficheiro tiver outro nome.
            qmCandidates << QStringLiteral(":/i18n/agildodock_pt_BR.qm");
        } else {
            // «pt», pt_AO, etc.: tentar Brasil antes de Portugal.
            qmCandidates << QStringLiteral(":/i18n/agildodock_pt_BR.qm");
            qmCandidates << QStringLiteral(":/i18n/agildodock_pt_PT.qm");
        }
    }
    if (systemLocale.language() == QLocale::English) {
        qmCandidates << QStringLiteral(":/i18n/agildodock_en_US.qm");
    } else if (systemLocale.language() != QLocale::Portuguese) {
        // Fallback padrão em inglês para qualquer locale não-português (ex.: de_DE, es_ES, fr_FR, C).
        qmCandidates << QStringLiteral(":/i18n/agildodock_en_US.qm");
    }

    QStringList unique;
    for (const QString &path : qmCandidates) {
        if (!path.isEmpty() && !unique.contains(path)) {
            unique.append(path);
        }
    }

    auto *translator = new QTranslator(&app);
    for (const QString &path : unique) {
        if (translator->load(path)) {
            app.installTranslator(translator);
            return;
        }
    }
    delete translator;
}

QIcon carregarIconeAgildoDock()
{
    QIcon icone = QIcon::fromTheme(QStringLiteral("org.agildosoft.agildodock"));
    if (icone.isNull()) {
        icone = QIcon(QStringLiteral(":/icons/org.agildosoft.agildodock.svg"));
    }
    return icone;
}

} // namespace

int main(int argc, char *argv[])
{
#if defined(__GLIBC__)
    // Limita arenas malloc por thread (evita múltiplos blocos anônimos de 64 MB retidos pelo Mesa/Qt)
    // e força mmap direto para blocos grandes para que free() devolva páginas imediatamente ao kernel.
    ::mallopt(M_ARENA_MAX, 2);
    ::mallopt(M_MMAP_THRESHOLD, 128 * 1024);
    ::mallopt(M_TRIM_THRESHOLD, 128 * 1024);
#endif

    // Loop de renderização básico compartilha 1 único contexto OpenGL/Mesa entre a dock, barra superior
    // e todos os popups (economiza dezenas de MB de RAM e dezenas de threads duplicadas do driver GPU).
    if (!qEnvironmentVariableIsSet("QSG_RENDER_LOOP")) {
        qputenv("QSG_RENDER_LOOP", "basic");
    }

    // Sem a variável global qputenv aqui para manter as configurações flutuando pequenas.

    QCoreApplication::setOrganizationName("AgildoSoft");
    QCoreApplication::setOrganizationDomain("agildosoft.com");
    QCoreApplication::setApplicationName("AgildoDock");
    QCoreApplication::setApplicationVersion(QStringLiteral(AGILDO_DOCK_VERSION));

    // Comando pedido na linha de comandos (--toggle-dock / --open-settings / --toggle-app-menu).
    // Vazio quando a doca foi arrancada normalmente.
    QString pendingCommand;
    bool ipcOnly = false;

    for (int i = 1; i < argc; ++i) {
        if (qstrcmp(argv[i], "--version") == 0 || qstrcmp(argv[i], "-v") == 0) {
            QCoreApplication core(argc, argv);
            QTextStream out(stdout);
            out << QCoreApplication::applicationName() << QLatin1Char(' ') << QCoreApplication::applicationVersion()
                << Qt::endl;
            return 0;
        }
        if (qstrcmp(argv[i], "--open-settings") == 0) {
            pendingCommand = QStringLiteral("open-settings");
        } else if (qstrcmp(argv[i], "--toggle-dock") == 0) {
            pendingCommand = QStringLiteral("toggle-dock");
        } else if (qstrcmp(argv[i], "--toggle-app-menu") == 0) {
            pendingCommand = QStringLiteral("toggle-app-menu");
        } else if (qstrcmp(argv[i], "--ipc-only") == 0) {
            ipcOnly = true;
        }
    }

    // Protecao atomica de instancia unica via QLockFile (fecha a janela de
    // corrida entre verificar o socket no arranque e chamar listen() depois de
    // carregar o QML). O lock permanece ativo durante toda a vida da doca e
    // e' libertado automaticamente ao sair do main().
    std::unique_ptr<QLockFile> instanceLock;
    {
        QCoreApplication probe(argc, argv);
        const auto lockResult = DockIpcServer::tryAcquireInstanceLock(instanceLock);
        if (lockResult == DockIpcServer::InstanceLockResult::AlreadyRunning) {
            if (!pendingCommand.isEmpty()) {
                const bool delivered = DockIpcServer::sendToRunningInstanceWithRetry(pendingCommand);
                if (!delivered) {
                    qWarning() << "AgildoDock: outra instancia detem o lock da sessao, mas nao respondeu ao comando:"
                               << pendingCommand;
                }
                return ipcOnly ? (delivered ? 0 : 1) : 0;
            }
            QTextStream(stderr) << QCoreApplication::applicationName()
                                << ": ja' existe uma doca em execucao nesta sessao." << Qt::endl;
            return ipcOnly ? 1 : 0;
        }
        if (lockResult == DockIpcServer::InstanceLockResult::Error) {
            if (!pendingCommand.isEmpty()) {
                if (DockIpcServer::sendToRunningInstance(pendingCommand)) {
                    return 0;
                }
            } else if (DockIpcServer::isAnotherInstanceRunning()) {
                QTextStream(stderr) << QCoreApplication::applicationName()
                                    << ": ja' existe uma doca em execucao nesta sessao." << Qt::endl;
                return ipcOnly ? 1 : 0;
            }
        }
        if (ipcOnly) {
            instanceLock.reset();
            return 1;
        }
    }

    QGuiApplication::setDesktopFileName(QStringLiteral("org.agildosoft.agildodock"));
    if (!qEnvironmentVariableIsSet("QT_LOGGING_RULES")) {
        // Silencia avisos inofensivos do Qt6Svg para filtros objectBoundingBox gigantes em SVGs de temas (ex.: oxylite).
        QLoggingCategory::setFilterRules(QStringLiteral("qt.svg.warning=false\nqt.svg.draw.warning=false"));
    }
    QGuiApplication app(argc, argv);
    // Usa renderização nativa FreeType/fontconfig (como o plasma-integration fazia):
    // evita texto fino/lavado do Qt SDF em fontes pequenas (8-12px) da barra superior.
    QQuickWindow::setTextRenderType(QQuickWindow::NativeTextRendering);
    applyFallbackAppearanceIfNoPlatformTheme(app);

    const QString compiledQtVersion = QStringLiteral(QT_VERSION_STR);
    const QString runtimeQtVersion = QString::fromLatin1(qVersion());
    if (compiledQtVersion.section(QLatin1Char('.'), 0, 1) != runtimeQtVersion.section(QLatin1Char('.'), 0, 1)) {
        qWarning().noquote() << QStringLiteral(
                                    "AgildoDock: compilado com Qt %1, executando com Qt %2 — recomenda-se recompilar o "
                                    "pacote para evitar incompatibilidades de módulos privados.")
                                    .arg(compiledQtVersion, runtimeQtVersion);
    }
    // Essencial para ocultar a doca e a barra superior simultaneamente em tela cheia
    // (ou via atalho --toggle-dock) sem encerrar o processo da sessão.
    app.setQuitOnLastWindowClosed(false);

    // Canal de instância única: sobe imediatamente após o lock e antes do
    // carregamento pesado de QML/backends para atender comandos IPC sem atraso
    // e detectar eventual instância anterior (pré-lock) ainda ativa no socket.
    auto *ipcServer = new DockIpcServer(&app);
    if (!ipcServer->listen()) {
        if (DockIpcServer::isAnotherInstanceRunning(200)) {
            if (!pendingCommand.isEmpty()) {
                DockIpcServer::sendToRunningInstance(pendingCommand);
            } else {
                QTextStream(stderr) << QCoreApplication::applicationName()
                                    << ": ja' existe uma doca em execucao nesta sessao." << Qt::endl;
            }
            return 0;
        }
        qWarning() << "AgildoDock: canal IPC indisponivel (" << DockIpcServer::socketName()
                   << "); atalhos globais via CLI (--toggle-dock / --open-settings / --toggle-app-menu) nao "
                      "funcionarao nesta sessao.";
    }

    auto rootObjectRef = std::make_shared<QPointer<QObject>>();
    QObject::connect(ipcServer, &DockIpcServer::openSettingsRequested, ipcServer, [rootObjectRef, &pendingCommand]() {
        if (rootObjectRef && *rootObjectRef) {
            QMetaObject::invokeMethod(rootObjectRef->data(), "openSettingsGlobal");
        } else {
            pendingCommand = QStringLiteral("open-settings");
        }
    });
    QObject::connect(ipcServer, &DockIpcServer::toggleDockRequested, ipcServer, [rootObjectRef, &pendingCommand]() {
        if (rootObjectRef && *rootObjectRef) {
            QMetaObject::invokeMethod(rootObjectRef->data(), "toggleDockGlobal");
        } else {
            pendingCommand = QStringLiteral("toggle-dock");
        }
    });
    QObject::connect(ipcServer, &DockIpcServer::toggleAppMenuRequested, ipcServer, [rootObjectRef, &pendingCommand]() {
        if (rootObjectRef && *rootObjectRef) {
            QMetaObject::invokeMethod(rootObjectRef->data(), "toggleAppMenuGlobal");
        } else {
            pendingCommand = QStringLiteral("toggle-app-menu");
        }
    });

    // Limita o pool global de threads para evitar criar 16+ threads ociosas em CPUs multi-core.
    if (QThreadPool *pool = QThreadPool::globalInstance()) {
        pool->setMaxThreadCount(qBound(2, QThread::idealThreadCount(), 4));
        pool->setExpiryTimeout(15000);
    }

    const QIcon iconeApp = carregarIconeAgildoDock();
    if (!iconeApp.isNull()) {
        QGuiApplication::setWindowIcon(iconeApp);
    }

    installAgildoTranslators(app);

    QQmlApplicationEngine engine;

    TaskBackend *taskBackend = new TaskBackend(&app, /*deferStartupWork=*/true);
    engine.rootContext()->setContextProperty("taskBackend", taskBackend);
    engine.addImageProvider(QStringLiteral("windowthumb"), new DockWindowThumbProvider(taskBackend));
    engine.addImageProvider(QStringLiteral("dockicon"), new DockIconProvider());

    // Backend da Barra Superior (Menu Global, Bandeja SNI, Centro de Controle, MPRIS2).
    DockTopBarBackend *topBarBackend = new DockTopBarBackend(taskBackend, &app);
    engine.rootContext()->setContextProperty("topBarBackend", topBarBackend);
    engine.addImageProvider(QStringLiteral("sniicon"), new DockSniIconProvider(topBarBackend));

    // Fonte do wallpaper para a lente de vidro e cor de destaque dinâmica.
    DockWallpaperSource *wallpaperSource = new DockWallpaperSource(&app);
    engine.rootContext()->setContextProperty("wallpaperSource", wallpaperSource);
    engine.addImageProvider(QStringLiteral("dockwallpaper"), new DockWallpaperProvider(wallpaperSource));

    // Atalhos globais (KGlobalAccel) — independentes do foco na doca.

    // Com QTP0001 o QML fica em :/qt/qml/<URI>/ (não :/AgildoDock/). main.qml não é tipo no qmldir — carregar por URL.
    const QUrl url(QStringLiteral("qrc:/qt/qml/AgildoDock/main.qml"));
    engine.load(url);

    if (engine.rootObjects().isEmpty()) {
        qWarning("AgildoDock: falha ao carregar QML em %s", qPrintable(url.toString()));
        return 1;
    }

    QWindow *window = qobject_cast<QWindow *>(engine.rootObjects().first());
    if (!window) {
        qWarning("AgildoDock: raiz QML não é uma QWindow.");
        return 1;
    }

    taskBackend->setMainWindow(window);

    if (!iconeApp.isNull()) {
        window->setIcon(iconeApp);
    }

    // main.qml inicia com visible: false; configuramos toda a superfície LayerShellQt
    // antes do primeiro window->show() para mapear com blur e escopo nativo desde o 1º frame.
    auto layerWindow = LayerShellQt::Window::get(window);
    if (layerWindow) {
        // No KWin Wayland, LayerShellV1Window::scopeToType() só classifica a superfície como
        // WindowType::Dock quando o scope é exatamente "dock"; qualquer outro nome vira
        // WindowType::Normal e cai no WindowHeap do Overview/WindowView (encolhendo para (0,0)).
        // No Hyprland preservamos "agildodock" para casar com as layerrules de blur.
        layerWindow->setScope(DockHyprlandHelper::isHyprlandActive() ? QStringLiteral("agildodock")
                                                                     : QStringLiteral("dock"));
        layerWindow->setLayer(DockHyprlandHelper::isHyprlandActive() ? LayerShellQt::Window::LayerOverlay
                                                                     : LayerShellQt::Window::LayerTop);
        layerWindow->setCloseOnDismissed(false);
        // Âncora default segura: o protocolo Layer Shell exige âncora antes de mapear a superfície.
        // applyLayerShellFromSettings (abaixo) sobrescreve com a borda correta salva pelo utilizador.
        layerWindow->setAnchors(LayerShellQt::Window::AnchorBottom);
        layerWindow->setExclusiveEdge(LayerShellQt::Window::AnchorBottom);
    }

    // Blur sob Hyprland. Ao contrário do KWin, que aplica blur às superfícies
    // Layer Shell por omissão, o Hyprland exige uma `layerrule` explícita por
    // escopo — sem isto a doca fica sem blur nenhum. Aplicado em runtime com
    // `hyprctl keyword`: não escreve no ~/.config/hypr/hyprland.conf.
    // No-op fora do Hyprland.
    DockHyprlandHelper::applyDockLayerRules();

    QObject *rootObject = engine.rootObjects().first();
    *rootObjectRef = rootObject;
    auto *globalShortcuts = new DockGlobalShortcuts(rootObject, &app);
    engine.rootContext()->setContextProperty("globalShortcuts", globalShortcuts);

    // `hyprctl keyword` aplica na hora mas não persiste: um `hyprctl reload`
    // limpa as layerrule e os binds acima. Este listener ouve só o evento
    // `configreloaded` e volta a aplicá-los.
    auto *hyprEvents = new DockHyprlandEventListener(&app);
    QObject::connect(hyprEvents, &DockHyprlandEventListener::configReloaded, globalShortcuts,
                     [globalShortcuts, topBarBackend]() {
                         DockHyprlandHelper::applyDockLayerRules();
                         globalShortcuts->reapplyHyprlandBinds();
                         topBarBackend->setHyprGameModeState(false);
                         topBarBackend->setHyprZenModeState(false);
                         topBarBackend->setHyprSubmap(QString());
                         topBarBackend->setHyprSpecialWorkspace(QString());
                         DockHyprlandHelper::invalidateWorkspaceCaches();
                         topBarBackend->refreshHyprlandWorkspaces();
                     });
    QObject::connect(hyprEvents, &DockHyprlandEventListener::submapChanged, topBarBackend,
                     [topBarBackend](const QString &submap) { topBarBackend->setHyprSubmap(submap); });
    QObject::connect(hyprEvents, &DockHyprlandEventListener::specialWorkspaceChanged, topBarBackend,
                     [topBarBackend](const QString &name) { topBarBackend->setHyprSpecialWorkspace(name); });
    QObject::connect(hyprEvents, &DockHyprlandEventListener::workspacesChanged, topBarBackend,
                     [taskBackend, topBarBackend]() {
                         DockHyprlandHelper::invalidateWorkspaceCaches();
                         taskBackend->notifyExternalWindowsChanged();
                         topBarBackend->refreshHyprlandWorkspaces();
                     });
    QObject::connect(hyprEvents, &DockHyprlandEventListener::urgentWindowChanged, taskBackend,
                     [taskBackend](const QString &addr) {
                         DockHyprlandHelper::markWindowUrgent(addr);
                         taskBackend->notifyExternalWindowsChanged();
                     });

    // Abrir, fechar ou focar uma janela chega aqui pelo socket de eventos do
    // Hyprland. Antes a doca so' notava na varredura seguinte; agora reage ao
    // evento, e a releitura pesada acontece fora da thread da GUI.
    QObject::connect(hyprEvents, &DockHyprlandEventListener::windowsChanged, taskBackend,
                     [taskBackend]() { taskBackend->notifyExternalWindowsChanged(); });
    hyprEvents->start();

    QMetaObject::invokeMethod(rootObject, "applyLayerShellFromSettings", Qt::DirectConnection);
    QMetaObject::invokeMethod(rootObject, "applyDockRetractedState", Qt::DirectConnection);
    QMetaObject::invokeMethod(rootObject, "applyExclusiveZoneNow", Qt::DirectConnection);

    // MOSTRAMOS NOVAMENTE: Aplica o blur e a animação nativa (exceto se uma janela já estiver em tela cheia).
    if (!taskBackend->isDockFullscreenHidden()) {
        window->show();
        QMetaObject::invokeMethod(rootObject, "applyExclusiveZoneNow", Qt::QueuedConnection);
        QMetaObject::invokeMethod(rootObject, "refreshPointerInputMask", Qt::QueuedConnection);
        QMetaObject::invokeMethod(rootObject, "refreshDockBlur", Qt::QueuedConnection);
    }

    QTimer::singleShot(0, taskBackend, &TaskBackend::startDeferredInitialization);

    // Arrancámos por causa de um atalho e não havia doca a correr: honrar o
    // pedido agora que o QML existe.
    if (!pendingCommand.isEmpty()) {
        const char *slot = "toggleDockGlobal";
        if (pendingCommand == QLatin1String("open-settings")) {
            slot = "openSettingsGlobal";
        } else if (pendingCommand == QLatin1String("toggle-app-menu")) {
            slot = "toggleAppMenuGlobal";
        }
        QMetaObject::invokeMethod(rootObject, slot, Qt::QueuedConnection);
    }

    return app.exec();
}
