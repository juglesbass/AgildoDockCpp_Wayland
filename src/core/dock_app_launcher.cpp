#include "dock_app_launcher.h"
#include "taskbackend.h"
#include "dock_browser_utils.h"
#include "dock_window_management.h"
#include "dock_hyprland_helper.h"
#include "plasma_wayland_manager.h"

#include <KWaylandExtras>
#include <KWindowSystem>
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QMetaObject>
#include <QPointer>
#include <QProcess>
#include <QStandardPaths>
#include <QTextStream>
#include <QTimer>
#include <QtConcurrent/QtConcurrentRun>
#include <algorithm>
#include <memory>

namespace
{

bool isDesktopFieldCode(const QString &token)
{
    return token == QLatin1String("%f") || token == QLatin1String("%F") || token == QLatin1String("%u") ||
           token == QLatin1String("%U") || token == QLatin1String("%d") || token == QLatin1String("%D") ||
           token == QLatin1String("%n") || token == QLatin1String("%N") || token == QLatin1String("%i") ||
           token == QLatin1String("%c") || token == QLatin1String("%k") || token == QLatin1String("%v") ||
           token == QLatin1String("%m");
}

QString expandLeadingTilde(const QString &token, const QString &homePath)
{
    if (homePath.isEmpty()) {
        return token;
    }
    if (token == QLatin1String("~")) {
        return homePath;
    }
    if (token.startsWith(QLatin1String("~/"))) {
        return homePath + token.mid(1);
    }
    return token;
}

bool commandHasShellOperators(const QString &command)
{
    return command.contains(QLatin1String("&&")) || command.contains(QLatin1String("||")) ||
           command.contains(QLatin1Char(';')) || command.contains(QLatin1Char('|')) ||
           command.contains(QLatin1Char('>')) || command.contains(QLatin1Char('<')) ||
           command.contains(QLatin1Char('$')) || command.contains(QLatin1Char('`'));
}

} // namespace

DockAppLauncher::DockAppLauncher(TaskBackend *backend) : m_backend(backend) {}

DockAppLauncher::LaunchPlan DockAppLauncher::parseExecCommand(const QString &command)
{
    const QString trimmed = command.trimmed();
    if (trimmed.isEmpty()) {
        return {};
    }

    const QStringList rawTokens = QProcess::splitCommand(trimmed);
    const QString homePath = QDir::homePath();
    QStringList tokens;
    tokens.reserve(rawTokens.size());
    for (const QString &tok : rawTokens) {
        if (tok.isEmpty() || isDesktopFieldCode(tok)) {
            continue;
        }
        QString expanded = expandLeadingTilde(tok, homePath);
        expanded.replace(QLatin1String("%%"), QLatin1String("%"));
        tokens.append(expanded);
    }

    if (tokens.isEmpty()) {
        return {};
    }

    LaunchPlan plan;
    plan.program = tokens.first();
    plan.arguments = tokens.mid(1);
    return plan;
}

bool DockAppLauncher::isValidCustomCommandSyntax(const QString &command, QString *reasonOut)
{
    const QString trimmed = command.trimmed();
    if (trimmed.isEmpty()) {
        if (reasonOut) {
            *reasonOut = QCoreApplication::translate("DockAppLauncher", "Comando personalizado vazio.");
        }
        return false;
    }
    if (trimmed.size() > 4096) {
        if (reasonOut) {
            *reasonOut =
                QCoreApplication::translate("DockAppLauncher", "Comando personalizado excede o limite de tamanho.");
        }
        return false;
    }
    for (const QChar ch : trimmed) {
        const ushort code = ch.unicode();
        if ((code < 0x20 && code != '\t') || code == 0x7F) {
            if (reasonOut) {
                *reasonOut = QCoreApplication::translate(
                    "DockAppLauncher", "Comando personalizado contém caracteres de controle inválidos.");
            }
            return false;
        }
    }
    if (commandHasShellOperators(trimmed)) {
        if (reasonOut) {
            *reasonOut = QCoreApplication::translate(
                "DockAppLauncher", "Operadores de shell não são permitidos em comandos personalizados.");
        }
        return false;
    }
    const LaunchPlan plan = parseExecCommand(trimmed);
    if (!plan.isValid()) {
        if (reasonOut) {
            *reasonOut = QCoreApplication::translate(
                "DockAppLauncher", "Não foi possível interpretar o executável do comando personalizado.");
        }
        return false;
    }
    return true;
}

bool DockAppLauncher::isValidCustomCommand(const QString &command, QString *reasonOut)
{
    if (!isValidCustomCommandSyntax(command, reasonOut)) {
        return false;
    }
    const LaunchPlan plan = parseExecCommand(command);
    const QFileInfo fi(plan.program);
    const bool directExec =
        (plan.program.contains(QLatin1Char('/')) && fi.exists() && fi.isFile() && fi.isExecutable());
    if (!directExec && QStandardPaths::findExecutable(plan.program).isEmpty()) {
        if (reasonOut) {
            *reasonOut = QCoreApplication::translate("DockAppLauncher", "Executável não encontrado: ") + plan.program;
        }
        return false;
    }
    return true;
}

DockAppLauncher::LaunchPlan DockAppLauncher::resolveLaunchPlan(const QString &command, const QString &desktopPath,
                                                               const QString &kioclientExecutable,
                                                               const QString &gioExecutable)
{
    const QString trimmedDesktop = desktopPath.trimmed();
    if (!trimmedDesktop.isEmpty()) {
        if (!kioclientExecutable.isEmpty()) {
            return LaunchPlan{kioclientExecutable, {QStringLiteral("exec"), trimmedDesktop}};
        }
        if (!gioExecutable.isEmpty()) {
            return LaunchPlan{gioExecutable, {QStringLiteral("launch"), trimmedDesktop}};
        }
    }

    const QString trimmedCommand = command.trimmed();
    if (trimmedCommand.isEmpty()) {
        return {};
    }

    if (commandHasShellOperators(trimmedCommand)) {
        return LaunchPlan{QStringLiteral("sh"), {QStringLiteral("-c"), trimmedCommand}};
    }

    const LaunchPlan direct = parseExecCommand(trimmedCommand);
    if (direct.isValid()) {
        return direct;
    }

    return LaunchPlan{QStringLiteral("sh"), {QStringLiteral("-c"), trimmedCommand}};
}

DockAppLauncher::LaunchPlan DockAppLauncher::resolveLaunchPlan(const QString &command, const QString &desktopPath)
{
    return resolveLaunchPlan(command, desktopPath, QStandardPaths::findExecutable(QStringLiteral("kioclient")),
                             QStandardPaths::findExecutable(QStringLiteral("gio")));
}

DockAppLauncher::DesktopLaunchInfo DockAppLauncher::parseDesktopLaunchInfo(const QString &desktopPath)
{
    DesktopLaunchInfo info;
    const QString trimmedPath = desktopPath.trimmed();
    if (trimmedPath.isEmpty()) {
        return info;
    }

    const QFileInfo fi(trimmedPath);
    if (!fi.exists() || !fi.isFile()) {
        return info;
    }
    info.appId = fi.completeBaseName();

    QFile file(trimmedPath);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return info;
    }

    QTextStream in(&file);
    bool inDesktopEntry = false;
    while (!in.atEnd()) {
        const QString line = in.readLine().trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1Char('#'))) {
            continue;
        }
        if (line.startsWith(QLatin1Char('['))) {
            if (line == QLatin1String("[Desktop Entry]")) {
                inDesktopEntry = true;
            } else if (inDesktopEntry) {
                break;
            } else {
                inDesktopEntry = false;
            }
            continue;
        }
        if (!inDesktopEntry) {
            continue;
        }
        const int eq = line.indexOf(QLatin1Char('='));
        if (eq <= 0) {
            continue;
        }
        const QString key = line.left(eq).trimmed();
        const QString val = line.mid(eq + 1).trimmed();
        if (key == QLatin1String("Exec") && info.exec.isEmpty()) {
            info.exec = val;
        } else if (key == QLatin1String("Path") && info.workingDir.isEmpty()) {
            info.workingDir = expandLeadingTilde(val, QDir::homePath());
        } else if (key == QLatin1String("Terminal")) {
            info.terminal = (val.compare(QLatin1String("true"), Qt::CaseInsensitive) == 0);
        } else if (key == QLatin1String("DBusActivatable")) {
            info.dbusActivatable = (val.compare(QLatin1String("true"), Qt::CaseInsensitive) == 0);
        }
    }
    return info;
}

void DockAppLauncher::forceLaunchApp(const QString &command)
{
    if (command.trimmed().isEmpty()) {
        return;
    }

    QString desktopPath;
    if (m_backend && m_backend->knownApps.contains(command) &&
        m_backend->knownApps[command].contains(QStringLiteral("desktopPath"))) {
        desktopPath = m_backend->knownApps[command][QStringLiteral("desktopPath")].toString().trimmed();
        if (!desktopPath.isEmpty() && !QFileInfo::exists(desktopPath)) {
            desktopPath.clear();
        }
    }

    const DesktopLaunchInfo info = parseDesktopLaunchInfo(desktopPath);

    QPointer<TaskBackend> backendGuard(m_backend);
    auto launchProcess = [command, desktopPath, info](const QString &activationToken) {
        const QString kioclientExe = QStandardPaths::findExecutable(QStringLiteral("kioclient"));
        const QString gioExe = QStandardPaths::findExecutable(QStringLiteral("gio"));

        QList<LaunchPlan> attempts;
        auto appendCommandPlan = [&attempts](const QString &cmdStr) {
            const LaunchPlan plan = resolveLaunchPlan(cmdStr, QString(), QString(), QString());
            if (!plan.isValid()) {
                return;
            }
            attempts.append(plan);
            // Atribuição inline de ambiente sem prefixo `env` (ex.: "FOO=1 app") precisa de `sh -c`.
            if (plan.program != QLatin1String("sh") && plan.program.contains(QLatin1Char('='))) {
                attempts.append(LaunchPlan{QStringLiteral("sh"), {QStringLiteral("-c"), cmdStr.trimmed()}});
            }
        };

        if (info.terminal && !desktopPath.isEmpty()) {
            // Aplicações Terminal=true dependem do terminal padrão configurado na sessão.
            if (!kioclientExe.isEmpty()) {
                attempts.append(LaunchPlan{kioclientExe, {QStringLiteral("exec"), desktopPath}});
            }
            if (!gioExe.isEmpty()) {
                attempts.append(LaunchPlan{gioExe, {QStringLiteral("launch"), desktopPath}});
            }
        }

        if (!info.exec.isEmpty() && !info.terminal) {
            appendCommandPlan(info.exec);
        }
        appendCommandPlan(command);

        if (!info.terminal && !desktopPath.isEmpty()) {
            if (!kioclientExe.isEmpty()) {
                attempts.append(LaunchPlan{kioclientExe, {QStringLiteral("exec"), desktopPath}});
            }
            if (!gioExe.isEmpty()) {
                attempts.append(LaunchPlan{gioExe, {QStringLiteral("launch"), desktopPath}});
            }
        }

        if (attempts.isEmpty()) {
            qWarning() << "AgildoDock: nenhum plano de lançamento válido para o comando:" << command;
            return;
        }

        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.remove(QStringLiteral("QT_WAYLAND_SHELL_INTEGRATION"));
        if (!activationToken.isEmpty()) {
            env.insert(QStringLiteral("XDG_ACTIVATION_TOKEN"), activationToken);
        }

        const bool hasWorkDir = !info.workingDir.isEmpty() && QDir(info.workingDir).exists();
        for (const LaunchPlan &plan : std::as_const(attempts)) {
            QProcess process;
            process.setProcessEnvironment(env);
            if (hasWorkDir) {
                process.setWorkingDirectory(info.workingDir);
            }
            process.setProgram(plan.program);
            process.setArguments(plan.arguments);
            if (process.startDetached()) {
                return;
            }
            qWarning() << "AgildoDock: falha ao iniciar" << plan.program << plan.arguments
                       << "para comando:" << command;
        }
    };

    auto launchWithToken = [backendGuard, info, launchProcess](const QString &token) {
        if (info.dbusActivatable && !info.appId.isEmpty() && QDBusConnection::sessionBus().isConnected()) {
            QString objPath = info.appId;
            objPath.replace(QLatin1Char('.'), QLatin1Char('/'));
            if (!objPath.startsWith(QLatin1Char('/'))) {
                objPath.prepend(QLatin1Char('/'));
            }
            QVariantMap platformData;
            if (!token.isEmpty()) {
                platformData.insert(QStringLiteral("activation-token"), token);
            }
            QDBusMessage msg = QDBusMessage::createMethodCall(
                info.appId, objPath, QStringLiteral("org.freedesktop.Application"), QStringLiteral("Activate"));
            msg << platformData;

            auto *w =
                new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg, 1200), backendGuard.data());
            QObject::connect(w, &QDBusPendingCallWatcher::finished, w, [w, launchProcess, token]() {
                const QDBusPendingReply<> rep = *w;
                w->deleteLater();
                if (rep.isError()) {
                    launchProcess(token);
                }
            });
            return;
        }
        launchProcess(token);
    };

    QWindow *win = m_backend ? m_backend->mainWindow() : nullptr;
    if (m_backend && win && win->isVisible() && KWindowSystem::isPlatformWayland()) {
        auto launched = std::make_shared<bool>(false);
        // Passa appId vazio propositalmente: preserva o token xdg_activation_v1 para foco nativo
        // no Wayland sem disparar o efeito StartupFeedback do KWin (ícone pulando ao lado do cursor).
        QFuture<QString> tokFuture = KWaylandExtras::xdgActivationToken(win, QString());
        tokFuture.then(m_backend, [launchWithToken, launched](const QString &token) {
            if (*launched) {
                return;
            }
            *launched = true;
            launchWithToken(token);
        });
        QTimer::singleShot(120, m_backend, [launchWithToken, launched]() {
            if (*launched) {
                return;
            }
            *launched = true;
            launchWithToken(QString());
        });
        return;
    }

    launchWithToken(QString());
}

bool DockAppLauncher::tryShowAppWindowOverview(const QString &command)
{
    if (command.isEmpty() || !m_backend->m_windowOverviewOnRefocus) {
        return false;
    }

    // O Hyprland não tem o efeito Window View do KWin. Devolver false aqui
    // impede que activateKWinWindowView seja chamado a partir dos caminhos que
    // não passam pelo ramo Hyprland de completeLaunchApp (o do Dolphin, por
    // exemplo) — lá o equivalente é alternar entre as janelas do app.
    if (DockHyprlandHelper::isHyprlandActive()) {
        return false;
    }

    QStringList handles = m_backend->windowHandlesForCommand(command, m_backend->knownApps);

    if (handles.isEmpty() || handles.size() < 2) {
        return false;
    }
    return DockWindowManagement::activateKWinWindowView(handles);
}

void DockAppLauncher::completeLaunchApp(const QString &command, const QString &winToken)
{
    if (command.isEmpty()) {
        return;
    }

    if (!winToken.isEmpty()) {
        const bool dockItemMatchesForeground = m_backend->isAppFocused(command);

        if (DockHyprlandHelper::isHyprlandActive()) {
            if (!dockItemMatchesForeground) {
                DockHyprlandHelper::focusWindow(winToken);
            } else if (m_backend->m_windowOverviewOnRefocus &&
                       DockHyprlandHelper::appWindowCount(command, m_backend->knownApps) >= 2) {
                // Equivalente ao "Exposé por app" do KWin, que não existe no
                // Hyprland: reclicar no ícone de uma app já em foco passa para a
                // janela seguinte da mesma app, em vez de minimizar. Reutiliza o
                // cycleAppWindows, que já sabe lidar com o Hyprland.
                cycleAppWindows(command, 1);
            } else {
                // Estilo macOS: clicar em app já em foco mantém/foca a janela sem minimizar.
                DockHyprlandHelper::focusWindow(winToken);
            }
            m_backend->m_activeAppClass = DockBrowserUtils::execBasenameFromCommand(command);
            m_backend->emitWindowsUpdatedCoalesced();
            return;
        }

        if (m_backend->isPlasmaWaylandNativeActive()) {
            if (dockItemMatchesForeground && tryShowAppWindowOverview(command)) {
                return;
            }
            // Estilo macOS: sempre foca/traz para frente sem minimizar ao clicar no ícone em foco.
            m_backend->m_waylandManager->activateWindow(winToken);
            return;
        }

        if (winToken.startsWith(QLatin1String("x11:"))) {
            QString wmGuess;
            if (dockItemMatchesForeground) {
                if (tryShowAppWindowOverview(command)) {
                    m_backend->emitWindowsUpdatedCoalesced();
                    return;
                }
            }
            if (DockWindowManagement::activatePackedOrMinimize(winToken, false, command, wmGuess)) {
                if (!wmGuess.isEmpty()) {
                    m_backend->m_activeAppClass = wmGuess;
                }
                m_backend->emitWindowsUpdatedCoalesced();
            }
            return;
        }
    } else {
        forceLaunchApp(command);
    }
}

void DockAppLauncher::launchApp(const QString &command)
{
    if (command.isEmpty()) {
        return;
    }

    if (m_backend->isPlasmaWaylandNativeActive()) {
        const QStringList handles = m_backend->m_waylandManager->windowUuidsForCommand(command, m_backend->knownApps);
        if (!handles.isEmpty()) {
            const QString target =
                (!m_backend->m_lastActiveWindowUuid.isEmpty() && handles.contains(m_backend->m_lastActiveWindowUuid))
                    ? m_backend->m_lastActiveWindowUuid
                    : handles.first();
            completeLaunchApp(command, target);
            return;
        }
        forceLaunchApp(command);
        return;
    }

    if (TaskBackend::isDolphinScopedCommand(command.toLower())) {
        const QString scopedLower = command.toLower();
        if (DockHyprlandHelper::isHyprlandActive()) {
            const QString existingWin = DockHyprlandHelper::firstScopedDolphinWindowId(scopedLower);
            if (!existingWin.isEmpty()) {
                DockHyprlandHelper::focusWindow(existingWin);
                return;
            }
        }
        forceLaunchApp(command);
        return;
    }

    if (DockHyprlandHelper::isHyprlandActive()) {
        const QString handle = DockHyprlandHelper::preferredWindowForCommand(command, m_backend->knownApps);
        if (!handle.isEmpty()) {
            completeLaunchApp(command, handle);
            return;
        }
        forceLaunchApp(command);
        return;
    }

    const QString cmdCopy = command;
    const quint64 seq = ++m_backend->m_launchSeq[cmdCopy];
    const QHash<QString, QVariantMap> currentKnownApps = m_backend->knownApps;
    TaskBackend *backend = m_backend;
    (void)QtConcurrent::run([backend, cmdCopy, seq, currentKnownApps]() {
        const QString winId = DockWindowManagement::resolveWindowHandleForLaunch(cmdCopy, currentKnownApps);
        QMetaObject::invokeMethod(
            backend,
            [backend, cmdCopy, winId, seq]() {
                if (backend->m_launchSeq.value(cmdCopy) != seq) {
                    return;
                }
                DockAppLauncher(backend).completeLaunchApp(cmdCopy, winId);
            },
            Qt::QueuedConnection);
    });
}

void DockAppLauncher::completeCloseApp(const QString &command, const QString &winToken)
{
    Q_UNUSED(command);
    if (!winToken.isEmpty()) {
        if (DockHyprlandHelper::isHyprlandActive()) {
            DockHyprlandHelper::closeWindow(winToken);
            return;
        }
        if (m_backend->isPlasmaWaylandNativeActive()) {
            m_backend->m_waylandManager->closeWindow(winToken);
            return;
        }
        if (winToken.startsWith(QLatin1String("x11:"))) {
            DockWindowManagement::closePackedWindow(winToken);
            return;
        }
    }
}

void DockAppLauncher::closeApp(const QString &command)
{
    if (command.isEmpty()) {
        return;
    }

    if (DockHyprlandHelper::isHyprlandActive()) {
        const QStringList handles = DockHyprlandHelper::windowAddressesForCommand(command, m_backend->knownApps);
        if (!handles.isEmpty()) {
            completeCloseApp(command, handles.first());
            return;
        }
    }

    if (m_backend->isPlasmaWaylandNativeActive()) {
        const QStringList handles = m_backend->m_waylandManager->windowUuidsForCommand(command, m_backend->knownApps);
        if (!handles.isEmpty()) {
            m_backend->m_waylandManager->closeWindow(handles.first());
        }
        return;
    }

    const QString cmdCopy = command;
    const quint64 seq = ++m_backend->m_closeSeq[cmdCopy];
    const QHash<QString, QVariantMap> currentKnownApps = m_backend->knownApps;
    TaskBackend *backend = m_backend;
    (void)QtConcurrent::run([backend, cmdCopy, seq, currentKnownApps]() {
        const QString winId = DockWindowManagement::resolveWindowHandleForLaunch(cmdCopy, currentKnownApps);
        QMetaObject::invokeMethod(
            backend,
            [backend, cmdCopy, winId, seq]() {
                if (backend->m_closeSeq.value(cmdCopy) != seq) {
                    return;
                }
                DockAppLauncher(backend).completeCloseApp(cmdCopy, winId);
            },
            Qt::QueuedConnection);
    });
}

void DockAppLauncher::minimizeApp(const QString &command)
{
    if (command.isEmpty()) {
        return;
    }

    if (DockHyprlandHelper::isHyprlandActive()) {
        const QStringList handles = DockHyprlandHelper::windowAddressesForCommand(command, m_backend->knownApps);
        if (!handles.isEmpty()) {
            DockHyprlandHelper::minimizeWindow(handles.first());
        }
        return;
    }

    if (m_backend->isPlasmaWaylandNativeActive()) {
        const QStringList handles = m_backend->m_waylandManager->windowUuidsForCommand(command, m_backend->knownApps);
        if (!handles.isEmpty()) {
            const QString target =
                (!m_backend->m_lastActiveWindowUuid.isEmpty() && handles.contains(m_backend->m_lastActiveWindowUuid))
                    ? m_backend->m_lastActiveWindowUuid
                    : handles.first();
            m_backend->m_lastActiveWindowUuid.clear();
            m_backend->m_waylandManager->minimizeWindow(target);
        }
        return;
    }

    const QString cmdCopy = command;
    const QHash<QString, QVariantMap> currentKnownApps = m_backend->knownApps;
    TaskBackend *backend = m_backend;
    (void)QtConcurrent::run([backend, cmdCopy, currentKnownApps]() {
        const QString winId = DockWindowManagement::resolveWindowHandleForLaunch(cmdCopy, currentKnownApps);
        QMetaObject::invokeMethod(
            backend,
            [backend, cmdCopy, winId]() {
                if (winId.startsWith(QLatin1String("x11:"))) {
                    QString wmGuess;
                    DockWindowManagement::activatePackedOrMinimize(winId, true, cmdCopy, wmGuess);
                    backend->emitWindowsUpdatedCoalesced();
                }
            },
            Qt::QueuedConnection);
    });
}

void DockAppLauncher::cycleAppWindows(const QString &command, int direction)
{
    if (command.isEmpty() || direction == 0) {
        return;
    }
    if (m_backend->isPlasmaWaylandNativeActive()) {
        QStringList handles = m_backend->m_waylandManager->windowUuidsForCommand(command, m_backend->knownApps);
        if (handles.isEmpty()) {
            return;
        }
        if (handles.size() == 1) {
            m_backend->m_waylandManager->activateWindow(handles.first());
            return;
        }
        // Ordem estável por UUID para ciclar por todas as 3+ janelas sem oscilar entre as 2 do topo.
        std::sort(handles.begin(), handles.end());
        const QString activeHandle = m_backend->m_waylandManager->activeWindow().uuid;
        int idx = handles.indexOf(activeHandle);
        if (idx < 0) {
            idx = 0;
        } else {
            idx = (idx + direction + handles.size()) % handles.size();
        }
        m_backend->m_waylandManager->activateWindow(handles.at(idx));
        return;
    }
    if (!DockHyprlandHelper::isHyprlandActive()) {
        return;
    }

    const QHash<QString, QVariantMap> currentKnownApps = m_backend->knownApps;
    TaskBackend *backend = m_backend;
    (void)QtConcurrent::run([backend, command, direction, currentKnownApps]() {
        const QStringList handles = backend->windowHandlesForCommand(command, currentKnownApps);
        if (handles.isEmpty()) {
            return;
        }
        if (handles.size() == 1) {
            DockHyprlandHelper::focusWindow(handles.first());
            return;
        }

        const QString activeHandle = DockHyprlandHelper::getActiveWindow().address;
        int idx = handles.indexOf(activeHandle);
        if (idx < 0) {
            idx = 0;
        } else {
            idx = (idx + direction + handles.size()) % handles.size();
        }
        DockHyprlandHelper::focusWindow(handles.at(idx));
    });
}
