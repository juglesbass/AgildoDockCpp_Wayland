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

    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.login1"), QStringLiteral("/org/freedesktop/login1"),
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
    if (!module.isEmpty() && !QStandardPaths::findExecutable(QStringLiteral("kcmshell6")).isEmpty()) {
        startDetachedClean(QStringLiteral("kcmshell6"), {module});
        return;
    }
    if (!QStandardPaths::findExecutable(QStringLiteral("systemsettings")).isEmpty()) {
        startDetachedClean(QStringLiteral("systemsettings"), module.isEmpty() ? QStringList{} : QStringList{module});
    }
}

void DockTopBarBackend::openAboutSystem()
{
    if (!QStandardPaths::findExecutable(QStringLiteral("kinfocenter")).isEmpty()) {
        startDetachedClean(QStringLiteral("kinfocenter"), {});
        return;
    }
    openSystemSettings(QStringLiteral("kcm_about-distro"));
}

void DockTopBarBackend::openSystemMonitor()
{
    if (!QStandardPaths::findExecutable(QStringLiteral("plasma-systemmonitor")).isEmpty()) {
        startDetachedClean(QStringLiteral("plasma-systemmonitor"), {});
        return;
    }
    if (!QStandardPaths::findExecutable(QStringLiteral("ksysguard")).isEmpty()) {
        startDetachedClean(QStringLiteral("ksysguard"), {});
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
    return !DockHyprlandHelper::isHyprlandActive();
}

void DockTopBarBackend::toggleShowDesktop()
{
    if (DockHyprlandHelper::isHyprlandActive()) {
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
            const QString outFile = QDir::homePath() + QStringLiteral("/Pictures/Screenshot_") +
                                    QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd_HHmmss")) +
                                    QStringLiteral(".png");
            QDir().mkpath(QFileInfo(outFile).absolutePath());
            startDetachedClean(QStringLiteral("grim"), {outFile});
        }
    });
}
