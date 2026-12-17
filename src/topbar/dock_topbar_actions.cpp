#include "dock_topbar_backend.h"
#include "dock_app_launcher.h"
#include "dock_hyprland_helper.h"
#include "plasma_wayland_manager.h"
#include "taskbackend.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QProcess>
#include <QProcessEnvironment>
#include <QStandardPaths>

namespace
{

static void startDetachedClean(const QString &program, const QStringList &args)
{
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.remove(QStringLiteral("QT_WAYLAND_SHELL_INTEGRATION"));
    DockAppLauncher::startDetachedInAppScope(program, args, QString(), env, program);
}

static QString findAppExecutable(const QString &name)
{
    const QString found = QStandardPaths::findExecutable(name);
    if (!found.isEmpty()) {
        return found;
    }
    const QFileInfo localBin(QDir::homePath() + QStringLiteral("/.local/bin/") + name);
    if (localBin.exists() && localBin.isExecutable()) {
        return localBin.absoluteFilePath();
    }
    return {};
}

static bool launchFirstAvailable(const QStringList &programs, const QStringList &args = {})
{
    for (const QString &prog : programs) {
        const QString exe = findAppExecutable(prog);
        if (!exe.isEmpty()) {
            startDetachedClean(exe, args);
            return true;
        }
    }
    return false;
}

} // namespace

// ────────────────────────── Ações do Menu da Distro ──────────────────────────

void DockTopBarBackend::lockScreen()
{
    auto lockViaLogin1 = []() {
        QDBusConnection sys = QDBusConnection::systemBus();
        if (!sys.isConnected()) {
            return;
        }
        const QString sid = qEnvironmentVariable("XDG_SESSION_ID").trimmed();
        if (!sid.isEmpty()) {
            QDBusMessage msg = QDBusMessage::createMethodCall(
                QStringLiteral("org.freedesktop.login1"), QStringLiteral("/org/freedesktop/login1"),
                QStringLiteral("org.freedesktop.login1.Manager"), QStringLiteral("LockSession"));
            msg << sid;
            sys.asyncCall(msg);
            return;
        }
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.login1"), QStringLiteral("/org/freedesktop/login1/session/auto"),
            QStringLiteral("org.freedesktop.login1.Session"), QStringLiteral("Lock"));
        sys.asyncCall(msg);
    };

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (bus.isConnected()) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("/ScreenSaver"),
            QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("Lock"));
        auto *w = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1500), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [w, lockViaLogin1]() {
            const bool err = w->isError();
            w->deleteLater();
            if (err) {
                lockViaLogin1();
            }
        });
        return;
    }
    lockViaLogin1();
}

void DockTopBarBackend::suspendSystem()
{
    QDBusConnection sys = QDBusConnection::systemBus();
    if (sys.isConnected()) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.login1"), QStringLiteral("/org/freedesktop/login1"),
            QStringLiteral("org.freedesktop.login1.Manager"), QStringLiteral("Suspend"));
        msg << true;
        sys.asyncCall(msg);
    }
}

namespace
{

bool isPlasmaSession()
{
    if (DockHyprlandHelper::isHyprlandActive()) {
        return false;
    }
    const QString desktop = QString::fromLocal8Bit(qgetenv("XDG_CURRENT_DESKTOP"));
    const QString session = QString::fromLocal8Bit(qgetenv("XDG_SESSION_DESKTOP"));
    if (desktop.contains(QLatin1String("KDE"), Qt::CaseInsensitive) ||
        session.contains(QLatin1String("KDE"), Qt::CaseInsensitive) ||
        session.contains(QLatin1String("plasma"), Qt::CaseInsensitive)) {
        return true;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    return bus.isConnected() && bus.interface() &&
           bus.interface()->isServiceRegistered(QStringLiteral("org.kde.plasmashell"));
}

void callLogin1PowerAction(QObject *ctx, const QString &method, const QString &systemctlArg)
{
    auto fallbackSystemctl = [systemctlArg]() {
        const QString bin = QStandardPaths::findExecutable(QStringLiteral("systemctl"));
        if (!bin.isEmpty()) {
            startDetachedClean(bin, {systemctlArg});
        }
    };

    QDBusConnection sys = QDBusConnection::systemBus();
    if (!sys.isConnected()) {
        fallbackSystemctl();
        return;
    }

    QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.login1"),
                                                      QStringLiteral("/org/freedesktop/login1"),
                                                      QStringLiteral("org.freedesktop.login1.Manager"), method);
    msg << true;
    auto *w = new QDBusPendingCallWatcher(sys.asyncCall(msg, 5000), ctx);
    QObject::connect(w, &QDBusPendingCallWatcher::finished, ctx, [w, method, fallbackSystemctl]() {
        const bool err = w->isError();
        const QString errMsg = err ? w->error().message() : QString();
        w->deleteLater();
        if (err) {
            qWarning().noquote() << "AgildoDock: login1" << method << "falhou:" << errMsg;
            fallbackSystemctl();
        }
    });
}

void callPlasmaPowerOrFallback(QObject *ctx, const QString &promptMethod, const QString &shutdownMethod,
                               const std::function<void()> &fallback)
{
    // Em sistemas com KDE Plasma instalado junto ao Hyprland (ou outro compositor),
    // org.kde.LogoutPrompt e org.kde.Shutdown continuam ativáveis via D-Bus, mas
    // falham silenciosamente fora de uma sessão Plasma e impedem o fallback de rodar.
    if (!isPlasmaSession()) {
        if (fallback) {
            fallback();
        }
        return;
    }

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        if (fallback) {
            fallback();
        }
        return;
    }

    // 1) org.kde.LogoutPrompt e org.kde.Shutdown são serviços D-Bus ATIVÁVEIS sob demanda no KDE Plasma 6.
    //    Chamar isServiceRegistered() antes sempre retornava false, caindo direto em `loginctl terminate-user`
    //    e travando a sessão/SDDM! Aqui invocamos assincronamente para o D-Bus ativar o plasma-logout-greeter nativo.
    QDBusMessage promptMsg =
        QDBusMessage::createMethodCall(QStringLiteral("org.kde.LogoutPrompt"), QStringLiteral("/LogoutPrompt"),
                                       QStringLiteral("org.kde.LogoutPrompt"), promptMethod);

    auto *pw = new QDBusPendingCallWatcher(bus.asyncCall(promptMsg, 3000), ctx);
    QObject::connect(pw, &QDBusPendingCallWatcher::finished, ctx, [ctx, pw, shutdownMethod, fallback]() {
        const bool promptErr = pw->isError();
        pw->deleteLater();
        if (!promptErr) {
            return;
        }

        // 2) Fallback KDE direto sem tela de confirmação: org.kde.Shutdown (também ativável via D-Bus).
        QDBusMessage shutMsg =
            QDBusMessage::createMethodCall(QStringLiteral("org.kde.Shutdown"), QStringLiteral("/Shutdown"),
                                           QStringLiteral("org.kde.Shutdown"), shutdownMethod);
        auto *sw = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(shutMsg, 3000), ctx);
        QObject::connect(sw, &QDBusPendingCallWatcher::finished, ctx, [sw, fallback]() {
            const bool shutErr = sw->isError();
            sw->deleteLater();
            if (shutErr && fallback) {
                fallback();
            }
        });
    });
}

} // namespace

void DockTopBarBackend::rebootSystem()
{
    callPlasmaPowerOrFallback(this, QStringLiteral("promptReboot"), QStringLiteral("logoutAndReboot"), [this]() {
        callLogin1PowerAction(this, QStringLiteral("Reboot"), QStringLiteral("reboot"));
    });
}

void DockTopBarBackend::shutdownSystem()
{
    callPlasmaPowerOrFallback(this, QStringLiteral("promptShutDown"), QStringLiteral("logoutAndShutdown"), [this]() {
        callLogin1PowerAction(this, QStringLiteral("PowerOff"), QStringLiteral("poweroff"));
    });
}

void DockTopBarBackend::logoutSession()
{
    callPlasmaPowerOrFallback(this, QStringLiteral("promptLogout"), QStringLiteral("logout"), []() {
        if (DockHyprlandHelper::isHyprlandActive()) {
            if (DockHyprlandHelper::usesLuaIpc()) {
                DockHyprlandHelper::runLua(QStringLiteral("hl.dispatch(hl.dsp.exit())"));
            } else {
                DockHyprlandHelper::dispatch(QStringLiteral("exit"));
            }
            return;
        }
        QDBusConnection sys = QDBusConnection::systemBus();
        if (!sys.isConnected()) {
            return;
        }
        const QString sid = qEnvironmentVariable("XDG_SESSION_ID").trimmed();
        if (!sid.isEmpty()) {
            QDBusMessage msg = QDBusMessage::createMethodCall(
                QStringLiteral("org.freedesktop.login1"), QStringLiteral("/org/freedesktop/login1"),
                QStringLiteral("org.freedesktop.login1.Manager"), QStringLiteral("TerminateSession"));
            msg << sid;
            sys.asyncCall(msg);
            return;
        }
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.login1"), QStringLiteral("/org/freedesktop/login1/session/auto"),
            QStringLiteral("org.freedesktop.login1.Session"), QStringLiteral("Terminate"));
        sys.asyncCall(msg);
    });
}

void DockTopBarBackend::openSystemSettings(const QString &module)
{
    const bool hypr = DockHyprlandHelper::isHyprlandActive();
    if (!hypr) {
        if (!module.isEmpty() && !QStandardPaths::findExecutable(QStringLiteral("kcmshell6")).isEmpty()) {
            startDetachedClean(QStringLiteral("kcmshell6"), {module});
            return;
        }
        if (!QStandardPaths::findExecutable(QStringLiteral("systemsettings")).isEmpty()) {
            startDetachedClean(QStringLiteral("systemsettings"),
                               module.isEmpty() ? QStringList{} : QStringList{module});
            return;
        }
    }

    if (module == QLatin1String("kcm_networkmanagement") &&
        launchFirstAvailable({QStringLiteral("nm-connection-editor")})) {
        return;
    }
    if (module == QLatin1String("kcm_bluetooth") && launchFirstAvailable({QStringLiteral("blueman-manager")})) {
        return;
    }
    if (module == QLatin1String("kcm_pulseaudio") &&
        launchFirstAvailable({QStringLiteral("pavucontrol"), QStringLiteral("pavucontrol-qt")})) {
        return;
    }
    if (module == QLatin1String("kcm_kscreen") &&
        launchFirstAvailable({QStringLiteral("nwg-displays"), QStringLiteral("wdisplays")})) {
        return;
    }

    (void)launchFirstAvailable({QStringLiteral("hyprmod"), QStringLiteral("nwg-look"), QStringLiteral("qt6ct"),
                                QStringLiteral("nwg-displays"), QStringLiteral("cachyos-hello")});
}

void DockTopBarBackend::openAboutSystem()
{
    if (!DockHyprlandHelper::isHyprlandActive() &&
        !QStandardPaths::findExecutable(QStringLiteral("kinfocenter")).isEmpty()) {
        startDetachedClean(QStringLiteral("kinfocenter"), {});
        return;
    }
    if (!findAppExecutable(QStringLiteral("agildospecs")).isEmpty()) {
        startDetachedClean(findAppExecutable(QStringLiteral("agildospecs")), {QStringLiteral("--mostrar")});
        return;
    }
    if (launchFirstAvailable(
            {QStringLiteral("cpu-x"), QStringLiteral("cachyos-hello"), QStringLiteral("kinfocenter")})) {
        return;
    }
    openSystemSettings(QStringLiteral("kcm_about-distro"));
}

void DockTopBarBackend::openSystemMonitor()
{
    if (launchFirstAvailable(
            {QStringLiteral("agildomonitor"), QStringLiteral("plasma-systemmonitor"), QStringLiteral("ksysguard")})) {
        return;
    }
    if (!findAppExecutable(QStringLiteral("btop")).isEmpty()) {
        const QString term = findAppExecutable(QStringLiteral("ghostty")).isEmpty()
                                 ? findAppExecutable(QStringLiteral("alacritty"))
                                 : findAppExecutable(QStringLiteral("ghostty"));
        if (!term.isEmpty()) {
            startDetachedClean(term, {QStringLiteral("-e"), QStringLiteral("btop")});
        }
    }
}

void DockTopBarBackend::openSearch()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (bus.isConnected()) {
        QDBusMessage msg =
            QDBusMessage::createMethodCall(QStringLiteral("org.kde.krunner"), QStringLiteral("/App"),
                                           QStringLiteral("org.kde.krunner.App"), QStringLiteral("toggleDisplay"));
        // Chama KRunner (ativa automaticamente via D-Bus no KDE Plasma)
        auto *w = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1200), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [w]() {
            const bool err = w->isError();
            w->deleteLater();
            if (err) {
                if (!QStandardPaths::findExecutable(QStringLiteral("rofi")).isEmpty()) {
                    startDetachedClean(QStringLiteral("rofi"), {QStringLiteral("-show"), QStringLiteral("drun")});
                } else if (!QStandardPaths::findExecutable(QStringLiteral("wofi")).isEmpty()) {
                    startDetachedClean(QStringLiteral("wofi"), {QStringLiteral("--show"), QStringLiteral("drun")});
                }
            }
        });
        return;
    }
    if (!QStandardPaths::findExecutable(QStringLiteral("rofi")).isEmpty()) {
        startDetachedClean(QStringLiteral("rofi"), {QStringLiteral("-show"), QStringLiteral("drun")});
    }
}

void DockTopBarBackend::triggerWindowOverview()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (bus.isConnected() && bus.interface() &&
        bus.interface()->isServiceRegistered(QStringLiteral("org.kde.kglobalaccel"))) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.kglobalaccel"), QStringLiteral("/component/kwin"),
            QStringLiteral("org.kde.kglobalaccel.Component"), QStringLiteral("invokeShortcut"));
        msg << QStringLiteral("Overview");
        bus.asyncCall(msg);
        return;
    }
    if (DockHyprlandHelper::isHyprlandActive()) {
        DockHyprlandHelper::dispatch(QStringLiteral("overview:toggle"));
    }
}

bool DockTopBarBackend::showDesktopSupported() const
{
    return true;
}

void DockTopBarBackend::toggleShowDesktop()
{
    if (DockHyprlandHelper::isHyprlandActive()) {
        const int wsId = DockHyprlandHelper::activeWorkspaceId();
        if (wsId <= 0) {
            return;
        }
        const QList<HyprClient> clients = DockHyprlandHelper::getClients();
        QStringList activeAddrs;
        for (const HyprClient &c : clients) {
            if (c.mapped && !c.hidden && c.workspaceId == wsId && !c.address.isEmpty()) {
                activeAddrs.append(c.address);
            }
        }
        if (!activeAddrs.isEmpty()) {
            m_hyprShowDesktopAddresses = activeAddrs;
            m_hyprShowDesktopWorkspace = wsId;
            if (DockHyprlandHelper::usesLuaIpc()) {
                QStringList stmts;
                stmts.reserve(activeAddrs.size());
                for (const QString &addr : activeAddrs) {
                    stmts.append(
                        QStringLiteral("hl.dispatch(hl.dsp.window.move({ workspace = 99, follow = false, window = ") +
                        DockHyprlandHelper::luaString(QStringLiteral("address:") + addr) + QStringLiteral(" }))"));
                }
                DockHyprlandHelper::runLua(stmts.join(QStringLiteral("; ")));
            } else {
                for (const QString &addr : activeAddrs) {
                    DockHyprlandHelper::minimizeWindow(addr);
                }
            }
            return;
        }
        if (!m_hyprShowDesktopAddresses.isEmpty()) {
            const int targetWs = m_hyprShowDesktopWorkspace > 0 ? m_hyprShowDesktopWorkspace : wsId;
            QSet<QString> aliveSet;
            for (const HyprClient &c : clients) {
                if (c.mapped && !c.address.isEmpty()) {
                    aliveSet.insert(c.address);
                }
            }
            QStringList restoreAddrs;
            for (const QString &addr : m_hyprShowDesktopAddresses) {
                if (aliveSet.contains(addr)) {
                    restoreAddrs.append(addr);
                }
            }
            m_hyprShowDesktopAddresses.clear();
            m_hyprShowDesktopWorkspace = -1;
            if (restoreAddrs.isEmpty()) {
                return;
            }
            if (DockHyprlandHelper::usesLuaIpc()) {
                QStringList stmts;
                stmts.reserve(restoreAddrs.size());
                for (const QString &addr : restoreAddrs) {
                    stmts.append(
                        QStringLiteral("hl.dispatch(hl.dsp.window.move({ workspace = %1, follow = false, window = ")
                            .arg(targetWs) +
                        DockHyprlandHelper::luaString(QStringLiteral("address:") + addr) + QStringLiteral(" }))"));
                }
                DockHyprlandHelper::runLua(stmts.join(QStringLiteral("; ")));
            } else {
                for (const QString &addr : restoreAddrs) {
                    DockHyprlandHelper::focusWindow(addr);
                }
            }
        }
        return;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (bus.isConnected() && bus.interface() &&
        bus.interface()->isServiceRegistered(QStringLiteral("org.kde.kglobalaccel"))) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.kglobalaccel"), QStringLiteral("/component/kwin"),
            QStringLiteral("org.kde.kglobalaccel.Component"), QStringLiteral("invokeShortcut"));
        msg << QStringLiteral("Show Desktop");
        bus.asyncCall(msg);
        return;
    }
    if (bus.isConnected() && bus.interface() && bus.interface()->isServiceRegistered(QStringLiteral("org.kde.KWin"))) {
        QDBusInterface kwin(QStringLiteral("org.kde.KWin"), QStringLiteral("/KWin"), QStringLiteral("org.kde.KWin"),
                            bus);
        if (kwin.isValid()) {
            const bool currentlyShowing = kwin.property("showingDesktop").toBool();
            kwin.asyncCall(QStringLiteral("showDesktop"), !currentlyShowing);
            return;
        }
    }
}

void DockTopBarBackend::switchVirtualDesktopDelta(int delta)
{
    if (delta == 0 || m_virtualDesktops.size() < 2) {
        return;
    }
    int curIdx = -1;
    for (int i = 0; i < m_virtualDesktops.size(); ++i) {
        if (m_virtualDesktops.at(i).toMap().value(QStringLiteral("active")).toBool()) {
            curIdx = i;
            break;
        }
    }
    if (curIdx < 0) {
        curIdx = 0;
    }
    const int nextIdx = qBound(0, curIdx + (delta > 0 ? 1 : -1), static_cast<int>(m_virtualDesktops.size()) - 1);
    if (nextIdx == curIdx) {
        return;
    }
    const QString nextId = m_virtualDesktops.at(nextIdx).toMap().value(QStringLiteral("id")).toString();
    if (!nextId.isEmpty()) {
        activateVirtualDesktop(nextId);
    }
}

void DockTopBarBackend::takeScreenshot(const QString &mode)
{
    const QString m = mode.trimmed().toLower();
    // Pequeno atraso para que popups/menus da barra fechem completamente antes de congelar a tela.
    QTimer::singleShot(180, this, [m]() {
        if (DockHyprlandHelper::isHyprlandActive() &&
            !QStandardPaths::findExecutable(QStringLiteral("grim")).isEmpty()) {
            const QString outFile = QDir::homePath() + QStringLiteral("/Pictures/Screenshots/Screenshot_") +
                                    QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd_HHmmss")) +
                                    QStringLiteral(".png");
            QDir().mkpath(QFileInfo(outFile).absolutePath());

            const bool isArea = (m == QLatin1String("area") || m == QLatin1String("region"));
            if (isArea && !QStandardPaths::findExecutable(QStringLiteral("slurp")).isEmpty()) {
                startDetachedClean(
                    QStringLiteral("sh"),
                    {QStringLiteral("-c"),
                     QStringLiteral(
                         "geom=$(slurp) || exit 0; grim -g \"$geom\" \"$1\" || exit 1; "
                         "command -v wl-copy >/dev/null 2>&1 && wl-copy < \"$1\"; "
                         "command -v notify-send >/dev/null 2>&1 && notify-send -i \"$1\" \"Captura salva\" \"$1\""),
                     QStringLiteral("agildodock-screenshot"), outFile});
                return;
            }
            if (m == QLatin1String("window")) {
                const HyprClient active = DockHyprlandHelper::getActiveWindow();
                if (active.geometry.isValid() && !active.geometry.isEmpty()) {
                    const QString geom = QStringLiteral("%1,%2 %3x%4")
                                             .arg(active.geometry.x())
                                             .arg(active.geometry.y())
                                             .arg(active.geometry.width())
                                             .arg(active.geometry.height());
                    startDetachedClean(QStringLiteral("sh"),
                                       {QStringLiteral("-c"),
                                        QStringLiteral("grim -g \"$2\" \"$1\" || exit 1; "
                                                       "command -v wl-copy >/dev/null 2>&1 && wl-copy < \"$1\"; "
                                                       "command -v notify-send >/dev/null 2>&1 && notify-send -i "
                                                       "\"$1\" \"Captura salva\" \"$1\""),
                                        QStringLiteral("agildodock-screenshot"), outFile, geom});
                    return;
                }
            }
            startDetachedClean(
                QStringLiteral("sh"),
                {QStringLiteral("-c"),
                 QStringLiteral(
                     "grim \"$1\" || exit 1; "
                     "command -v wl-copy >/dev/null 2>&1 && wl-copy < \"$1\"; "
                     "command -v notify-send >/dev/null 2>&1 && notify-send -i \"$1\" \"Captura salva\" \"$1\""),
                 QStringLiteral("agildodock-screenshot"), outFile});
            return;
        }
        if (!QStandardPaths::findExecutable(QStringLiteral("spectacle")).isEmpty()) {
            QStringList args;
            if (m == QLatin1String("fullscreen")) {
                args << QStringLiteral("-f");
            } else if (m == QLatin1String("window")) {
                args << QStringLiteral("-a");
            } else {
                args << QStringLiteral("-r");
            }
            startDetachedClean(QStringLiteral("spectacle"), args);
            return;
        }
        if (!QStandardPaths::findExecutable(QStringLiteral("grim")).isEmpty()) {
            const QString outFile = QDir::homePath() + QStringLiteral("/Pictures/Screenshots/Screenshot_") +
                                    QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd_HHmmss")) +
                                    QStringLiteral(".png");
            QDir().mkpath(QFileInfo(outFile).absolutePath());
            startDetachedClean(QStringLiteral("grim"), {outFile});
        }
    });
}

void DockTopBarBackend::setHyprSubmap(const QString &submap)
{
    const QString cleaned = submap.trimmed();
    const QString normalized =
        cleaned.compare(QLatin1String("default"), Qt::CaseInsensitive) == 0 ? QString() : cleaned;
    if (m_hyprSubmap == normalized) {
        return;
    }
    m_hyprSubmap = normalized;
    Q_EMIT hyprSubmapChanged();
}

void DockTopBarBackend::setHyprGameModeState(bool active)
{
    if (m_hyprGameMode == active) {
        return;
    }
    m_hyprGameMode = active;
    syncCapsLockTimerState();
    Q_EMIT hyprGameModeChanged();
}

void DockTopBarBackend::setHyprZenModeState(bool active)
{
    if (m_hyprZenMode == active) {
        return;
    }
    m_hyprZenMode = active;
    Q_EMIT hyprZenModeChanged();
}

void DockTopBarBackend::initAgildoWinWatcher()
{
    if (!DockHyprlandHelper::isHyprlandActive() || m_agildoWinWatcher) {
        return;
    }
    const QString runtimeDir = qEnvironmentVariable("XDG_RUNTIME_DIR", QStringLiteral("/tmp"));
    const QString stateDir = runtimeDir + QStringLiteral("/agildowin");
    QDir().mkpath(stateDir);

    m_agildoWinWatcher = new QFileSystemWatcher(this);
    m_agildoWinWatcher->addPath(stateDir);
    const QString stateFile = stateDir + QStringLiteral("/state");
    if (QFile::exists(stateFile)) {
        m_agildoWinWatcher->addPath(stateFile);
    }
    auto resync = [this, stateFile]() {
        if (m_agildoWinWatcher && QFile::exists(stateFile)) {
            if (m_agildoWinWatcher->files().contains(stateFile)) {
                m_agildoWinWatcher->removePath(stateFile);
            }
            m_agildoWinWatcher->addPath(stateFile);
        }
        syncAgildoWinState();
    };
    connect(m_agildoWinWatcher, &QFileSystemWatcher::directoryChanged, this, resync);
    connect(m_agildoWinWatcher, &QFileSystemWatcher::fileChanged, this, resync);
    syncAgildoWinState();
}

void DockTopBarBackend::syncAgildoWinState()
{
    const QString runtimeDir = qEnvironmentVariable("XDG_RUNTIME_DIR", QStringLiteral("/tmp"));
    QFile f(runtimeDir + QStringLiteral("/agildowin/state"));
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return;
    }
    bool gm = m_hyprGameMode;
    bool zen = m_hyprZenMode;
    while (!f.atEnd()) {
        const QByteArray line = f.readLine().trimmed();
        if (line.startsWith("gamemode=")) {
            gm = (line.mid(9) == "1" || line.mid(9) == "true");
        } else if (line.startsWith("zen=")) {
            zen = (line.mid(4) == "1" || line.mid(4) == "true");
        }
    }
    setHyprGameModeState(gm);
    setHyprZenModeState(zen);
}

void DockTopBarBackend::setHyprSpecialWorkspace(const QString &name)
{
    QString cleaned = name.trimmed();
    if (cleaned.startsWith(QLatin1String("special:"), Qt::CaseInsensitive)) {
        cleaned = cleaned.mid(8);
    }
    if (m_hyprSpecialWorkspace == cleaned) {
        return;
    }
    m_hyprSpecialWorkspace = cleaned;
    Q_EMIT hyprSpecialWorkspaceChanged();
}

void DockTopBarBackend::toggleHyprSpecialWorkspace(const QString &name)
{
    if (!DockHyprlandHelper::isHyprlandActive()) {
        return;
    }
    QString target = name.trimmed();
    if (target.isEmpty()) {
        target = m_hyprSpecialWorkspace.isEmpty() ? QStringLiteral("term") : m_hyprSpecialWorkspace;
    }
    if (DockHyprlandHelper::usesLuaIpc()) {
        DockHyprlandHelper::runLua(QStringLiteral("hl.dispatch(hl.dsp.workspace.toggle_special(") +
                                   DockHyprlandHelper::luaString(target) + QStringLiteral("))"));
    } else {
        DockHyprlandHelper::dispatch(QStringLiteral("togglespecialworkspace"), target);
    }
}

void DockTopBarBackend::resetHyprSubmap()
{
    if (!DockHyprlandHelper::isHyprlandActive()) {
        return;
    }
    if (DockHyprlandHelper::usesLuaIpc()) {
        DockHyprlandHelper::runLua(QStringLiteral("hl.dispatch(hl.dsp.submap('reset'))"));
    } else {
        DockHyprlandHelper::dispatch(QStringLiteral("submap"), QStringLiteral("reset"));
    }
    setHyprSubmap(QString());
}

void DockTopBarBackend::toggleHyprGameMode()
{
    if (!DockHyprlandHelper::isHyprlandActive()) {
        return;
    }
    const QString agildowinExe = QStandardPaths::findExecutable(QStringLiteral("agildowin"));
    if (!agildowinExe.isEmpty()) {
        QProcess::startDetached(agildowinExe, {QStringLiteral("gamemode"), QStringLiteral("toggle")});
        return;
    }
    if (!m_hyprGameMode) {
        if (DockHyprlandHelper::usesLuaIpc()) {
            DockHyprlandHelper::runLua(QStringLiteral(
                "hl.config({ animations = { enabled = false }, "
                "decoration = { rounding = 0, blur = { enabled = false }, shadow = { enabled = false } }, "
                "general = { gaps_in = 0, gaps_out = 0 } })"));
        } else {
            DockHyprlandHelper::applyKeyword({QStringLiteral("animations:enabled"), QStringLiteral("0")});
            DockHyprlandHelper::applyKeyword({QStringLiteral("decoration:shadow:enabled"), QStringLiteral("0")});
            DockHyprlandHelper::applyKeyword({QStringLiteral("decoration:blur:enabled"), QStringLiteral("0")});
            DockHyprlandHelper::applyKeyword({QStringLiteral("decoration:rounding"), QStringLiteral("0")});
            DockHyprlandHelper::applyKeyword({QStringLiteral("general:gaps_in"), QStringLiteral("0")});
            DockHyprlandHelper::applyKeyword({QStringLiteral("general:gaps_out"), QStringLiteral("0")});
        }
        setHyprGameModeState(true);
    } else {
        if (DockHyprlandHelper::usesLuaIpc()) {
            DockHyprlandHelper::runLua(QStringLiteral("hl.dispatch(hl.dsp.reload_config())"));
        } else {
            DockHyprlandHelper::dispatch(QStringLiteral("reload"));
        }
        setHyprGameModeState(false);
    }
}

void DockTopBarBackend::toggleHyprZenMode()
{
    if (!DockHyprlandHelper::isHyprlandActive()) {
        return;
    }
    const QString agildowinExe = QStandardPaths::findExecutable(QStringLiteral("agildowin"));
    if (!agildowinExe.isEmpty()) {
        QProcess::startDetached(agildowinExe, {QStringLiteral("zen"), QStringLiteral("toggle")});
    }
}

void DockTopBarBackend::toggleActiveWindowFloating()
{
    if (!DockHyprlandHelper::isHyprlandActive() || m_activeWindowUuid.isEmpty()) {
        return;
    }
    if (DockHyprlandHelper::usesLuaIpc()) {
        DockHyprlandHelper::runLua(QStringLiteral("hl.dispatch(hl.dsp.window.float({ action = 'toggle' }))"));
    } else {
        DockHyprlandHelper::dispatch(QStringLiteral("togglefloating"));
    }
}

void DockTopBarBackend::toggleActiveWindowPin()
{
    if (!DockHyprlandHelper::isHyprlandActive() || m_activeWindowUuid.isEmpty()) {
        return;
    }
    if (DockHyprlandHelper::usesLuaIpc()) {
        DockHyprlandHelper::runLua(QStringLiteral("local w = hl.get_active_window(); if w then if not w.floating then "
                                                  "hl.dispatch(hl.dsp.window.float({ action = 'toggle' })) end; "
                                                  "hl.dispatch(hl.dsp.window.pin()) end"));
    } else {
        DockHyprlandHelper::dispatch(QStringLiteral("pin"));
    }
}

void DockTopBarBackend::toggleActiveWindowFullscreen()
{
    if (!DockHyprlandHelper::isHyprlandActive() || m_activeWindowUuid.isEmpty()) {
        return;
    }
    if (DockHyprlandHelper::usesLuaIpc()) {
        DockHyprlandHelper::runLua(QStringLiteral("hl.dispatch(hl.dsp.window.fullscreen({ mode = 'fullscreen' }))"));
    } else {
        DockHyprlandHelper::dispatch(QStringLiteral("fullscreen"), QStringLiteral("0"));
    }
}

void DockTopBarBackend::moveActiveWindowToWorkspace(int workspaceId)
{
    if (!DockHyprlandHelper::isHyprlandActive() || m_activeWindowUuid.isEmpty()) {
        return;
    }
    if (workspaceId < 1 || workspaceId > 10) {
        return;
    }
    if (DockHyprlandHelper::usesLuaIpc()) {
        DockHyprlandHelper::runLua(
            QStringLiteral("hl.dispatch(hl.dsp.window.move({ workspace = %1 }))").arg(workspaceId));
    } else {
        DockHyprlandHelper::dispatch(QStringLiteral("movetoworkspace"), QString::number(workspaceId));
    }
}
