#include "taskbackend.h"
#include "dock_audio_client.h"
#include "dock_browser_utils.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QMetaObject>
#include <QPointer>
#include <QRegularExpression>
#include <QSharedPointer>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QTimer>
#include <QUrl>
#include <QtConcurrent/QtConcurrentRun>
#include <unistd.h>
#include <utility>

void TaskBackend::adjustVolume(int deltaSteps)
{
    if (deltaSteps == 0 || !m_audioClient) {
        return;
    }
    m_audioClient->ensureConnected();
    m_audioClient->adjustVolumeDelta(deltaSteps * 5);
    emit dockVolumeAdjusted(deltaSteps);
}

void TaskBackend::adjustBrightness(int deltaSteps)
{
    if (deltaSteps == 0) {
        return;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    // API moderna do KDE Plasma 6 (org.kde.ScreenBrightness) 100% assíncrona — suporta monitores HDMI/DP e laptops.
    QDBusMessage listMsg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.ScreenBrightness"), QStringLiteral("/org/kde/ScreenBrightness"),
        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Get"));
    listMsg << QStringLiteral("org.kde.ScreenBrightness") << QStringLiteral("DisplaysDBusNames");

    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(listMsg, 800), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, deltaSteps]() {
        const QDBusPendingReply<QDBusVariant> rep = *w;
        w->deleteLater();
        if (rep.isError()) {
            return;
        }
        const QStringList displays = rep.value().variant().toStringList();
        if (displays.isEmpty()) {
            return;
        }
        const QString disp = displays.first();
        QDBusMessage propMsg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.ScreenBrightness"), QStringLiteral("/org/kde/ScreenBrightness/") + disp,
            QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("GetAll"));
        propMsg << QStringLiteral("org.kde.ScreenBrightness.Display");

        auto *dw = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(propMsg, 800), this);
        connect(dw, &QDBusPendingCallWatcher::finished, this, [dw, disp, deltaSteps]() {
            const QDBusPendingReply<QVariantMap> drep = *dw;
            dw->deleteLater();
            if (drep.isError()) {
                return;
            }
            const QVariantMap props = drep.value();
            const int maxVal = props.value(QStringLiteral("MaxBrightness")).toInt();
            const int curVal = props.value(QStringLiteral("Brightness")).toInt();
            if (maxVal <= 0) {
                return;
            }
            const int step = qMax(1, qRound(maxVal * 0.05));
            const int next = qBound(qMax(1, qRound(maxVal * 0.05)), curVal + deltaSteps * step, maxVal);
            QDBusMessage setMsg = QDBusMessage::createMethodCall(
                QStringLiteral("org.kde.ScreenBrightness"), QStringLiteral("/org/kde/ScreenBrightness/") + disp,
                QStringLiteral("org.kde.ScreenBrightness.Display"), QStringLiteral("SetBrightness"));
            setMsg << next << static_cast<uint>(0u);
            QDBusConnection::sessionBus().asyncCall(setMsg);
        });
    });
}

void TaskBackend::setupNotificationBadgeWatcher()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (bus.isConnected()) {
        // 100% orientado a sinais D-Bus (zero timer de polling): reage a registro/remoção de itens
        // SNI e a mudanças de estado (NeedsAttention) de qualquer StatusNotifierItem.
        bus.connect(QStringLiteral("org.kde.StatusNotifierWatcher"), QStringLiteral("/StatusNotifierWatcher"),
                    QStringLiteral("org.kde.StatusNotifierWatcher"), QStringLiteral("StatusNotifierItemRegistered"),
                    this, SLOT(onSniWatcherChanged(QString)));
        bus.connect(QStringLiteral("org.kde.StatusNotifierWatcher"), QStringLiteral("/StatusNotifierWatcher"),
                    QStringLiteral("org.kde.StatusNotifierWatcher"), QStringLiteral("StatusNotifierItemUnregistered"),
                    this, SLOT(onSniWatcherChanged(QString)));
        bus.connect(QString(), QString(), QStringLiteral("org.kde.StatusNotifierItem"), QStringLiteral("NewStatus"),
                    this, SLOT(onSniStatusSignal(QString)));
    }

    m_sniBadgeDebounceTimer = new QTimer(this);
    m_sniBadgeDebounceTimer->setSingleShot(true);
    m_sniBadgeDebounceTimer->setInterval(300);
    connect(m_sniBadgeDebounceTimer, &QTimer::timeout, this, &TaskBackend::refreshNotificationBadgesFromSni);

    refreshNotificationBadgesFromSni();
}

void TaskBackend::onSniStatusSignal(const QString &status)
{
    Q_UNUSED(status);
    scheduleSniBadgeRefresh();
}

void TaskBackend::onSniWatcherChanged(const QString &serviceAndPath)
{
    Q_UNUSED(serviceAndPath);
    scheduleSniBadgeRefresh();
}

void TaskBackend::scheduleSniBadgeRefresh()
{
    if (m_sniBadgeDebounceTimer) {
        m_sniBadgeDebounceTimer->start();
    }
}

void TaskBackend::refreshNotificationBadgesFromSni()
{
    if (m_sniBadgeRefreshRunning) {
        return;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    m_sniBadgeRefreshRunning = true;

    auto inspectTargets = [this](const QStringList &serviceAndPaths) {
        if (serviceAndPaths.isEmpty()) {
            m_sniBadgeRefreshRunning = false;
            if (!m_sniBadges.isEmpty()) {
                m_sniBadges.clear();
                rebuildMergedNotificationBadges();
            }
            return;
        }

        struct SniScanState {
            int remaining = 0;
            QVariantMap badges;
        };
        auto state = QSharedPointer<SniScanState>::create();
        state->remaining = serviceAndPaths.size();

        QDBusConnection sbus = QDBusConnection::sessionBus();
        for (const QString &entry : serviceAndPaths) {
            const int slash = entry.indexOf(QLatin1Char('/'));
            const QString service = slash > 0 ? entry.left(slash) : entry;
            const QString objPath = slash > 0 ? entry.mid(slash) : QStringLiteral("/StatusNotifierItem");

            QDBusMessage propMsg = QDBusMessage::createMethodCall(
                service, objPath, QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("GetAll"));
            propMsg << QStringLiteral("org.kde.StatusNotifierItem");

            auto *pw = new QDBusPendingCallWatcher(sbus.asyncCall(propMsg, 800), this);
            connect(pw, &QDBusPendingCallWatcher::finished, this, [this, pw, state]() {
                const QDBusPendingReply<QVariantMap> propRep = *pw;
                pw->deleteLater();

                if (!propRep.isError()) {
                    const QVariantMap props = propRep.value();
                    const QString category = props.value(QStringLiteral("Category")).toString();
                    if (category != QLatin1String("SystemServices")) {
                        const QString desktopId = props.value(QStringLiteral("Id")).toString().toLower();
                        const QString status = props.value(QStringLiteral("Status")).toString();
                        const QString overlay = props.value(QStringLiteral("OverlayIconName")).toString();
                        const bool needsAttention =
                            props.value(QStringLiteral("NeedsAttention")).toBool() ||
                            status.compare(QLatin1String("NeedsAttention"), Qt::CaseInsensitive) == 0 ||
                            (!overlay.isEmpty() && overlay.contains(QLatin1String("attention"), Qt::CaseInsensitive));
                        int badge = needsAttention ? 1 : 0;
                        // Extrai contagem apenas quando o item sinaliza NeedsAttention e usa padrão entre parênteses
                        // (evita falsos badges em títulos com versão/percentual como "OBS 31.0.2" ou "70%").
                        const QString title = props.value(QStringLiteral("Title")).toString();
                        if (needsAttention && !title.isEmpty()) {
                            static const QRegularExpression parenCountRe(QStringLiteral(R"(\((\d+)\))"));
                            const QRegularExpressionMatch m = parenCountRe.match(title);
                            if (m.hasMatch()) {
                                badge = qMax(badge, m.captured(1).toInt());
                            }
                        }
                        if (badge > 0) {
                            for (auto it = knownApps.constBegin(); it != knownApps.constEnd(); ++it) {
                                const QString cmd = it.key();
                                const QVariantMap app = it.value();
                                const QString wm = app.value(QStringLiteral("wmclass")).toString().toLower();
                                const QString name = app.value(QStringLiteral("name")).toString().toLower();
                                if ((!desktopId.isEmpty() &&
                                     (cmd.toLower().contains(desktopId) || wm.contains(desktopId) ||
                                      desktopId.contains(DockBrowserUtils::execBasenameFromCommand(cmd)))) ||
                                    (!name.isEmpty() && title.toLower().contains(name))) {
                                    state->badges.insert(cmd, badge);
                                    break;
                                }
                            }
                        }
                    }
                }

                if (--state->remaining == 0) {
                    m_sniBadgeRefreshRunning = false;
                    if (state->badges != m_sniBadges) {
                        m_sniBadges = state->badges;
                        rebuildMergedNotificationBadges();
                    }
                }
            });
        }
    };

    // Consulta o StatusNotifierWatcher primeiro para suportar caminhos reais (/org/ayatana/NotificationItem/...).
    QDBusMessage watcherMsg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.StatusNotifierWatcher"), QStringLiteral("/StatusNotifierWatcher"),
        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Get"));
    watcherMsg << QStringLiteral("org.kde.StatusNotifierWatcher") << QStringLiteral("RegisteredStatusNotifierItems");

    auto *watcherCall = new QDBusPendingCallWatcher(bus.asyncCall(watcherMsg, 900), this);
    connect(watcherCall, &QDBusPendingCallWatcher::finished, this, [this, watcherCall, inspectTargets]() {
        const QDBusPendingReply<QDBusVariant> rep = *watcherCall;
        watcherCall->deleteLater();
        if (!rep.isError()) {
            inspectTargets(rep.value().variant().toStringList());
            return;
        }

        // Fallback quando não há StatusNotifierWatcher ativo na sessão.
        QDBusConnection fbus = QDBusConnection::sessionBus();
        QDBusMessage listMsg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.DBus"), QStringLiteral("/org/freedesktop/DBus"),
            QStringLiteral("org.freedesktop.DBus"), QStringLiteral("ListNames"));
        auto *listWatcher = new QDBusPendingCallWatcher(fbus.asyncCall(listMsg, 1000), this);
        connect(listWatcher, &QDBusPendingCallWatcher::finished, this, [this, listWatcher, inspectTargets]() {
            const QDBusPendingReply<QStringList> lrep = *listWatcher;
            listWatcher->deleteLater();
            if (lrep.isError()) {
                m_sniBadgeRefreshRunning = false;
                return;
            }
            QStringList sniTargets;
            for (const QString &svc : lrep.value()) {
                if (svc.startsWith(QLatin1String("org.kde.StatusNotifierItem-"))) {
                    sniTargets.append(svc + QStringLiteral("/StatusNotifierItem"));
                }
            }
            inspectTargets(sniTargets);
        });
    });
}

void TaskBackend::rebuildMergedNotificationBadges()
{
    QVariantMap merged = m_sniBadges;
    for (auto it = m_desktopNotificationBadges.constBegin(); it != m_desktopNotificationBadges.constEnd(); ++it) {
        if (it.value() <= 0) {
            continue;
        }
        const int prev = merged.value(it.key(), 0).toInt();
        merged.insert(it.key(), qMax(prev, it.value()));
    }
    for (auto it = m_unityLauncherBadges.constBegin(); it != m_unityLauncherBadges.constEnd(); ++it) {
        if (it.value() <= 0) {
            continue;
        }
        const int prev = merged.value(it.key(), 0).toInt();
        merged.insert(it.key(), qMax(prev, it.value()));
    }
    if (merged != m_notificationBadges) {
        m_notificationBadges = std::move(merged);
        emit notificationBadgesChanged();
    }
}

QString TaskBackend::matchNotificationAppToCommand(const QString &appName, const QString &desktopEntry) const
{
    const QString entryNorm = desktopEntry.trimmed().toLower();
    if (!entryNorm.isEmpty()) {
        QString entryNoExt = entryNorm;
        if (entryNoExt.endsWith(QLatin1String(".desktop"))) {
            entryNoExt.chop(8);
        }
        if (m_desktopEntryToCmd.contains(entryNoExt)) {
            return m_desktopEntryToCmd.value(entryNoExt);
        }
        if (m_desktopBasenameToCmd.contains(entryNoExt)) {
            return m_desktopBasenameToCmd.value(entryNoExt);
        }
        if (m_execBasenameToCmd.contains(entryNoExt)) {
            return m_execBasenameToCmd.value(entryNoExt);
        }
        const int dotIdx = entryNoExt.lastIndexOf(QLatin1Char('.'));
        if (dotIdx >= 0) {
            const QString tail = entryNoExt.mid(dotIdx + 1);
            if (m_execBasenameToCmd.contains(tail)) {
                return m_execBasenameToCmd.value(tail);
            }
            if (m_desktopBasenameToCmd.contains(tail)) {
                return m_desktopBasenameToCmd.value(tail);
            }
        }
    }

    const QString nameNorm = appName.trimmed().toLower();
    if (nameNorm.isEmpty()) {
        return {};
    }
    if (m_execBasenameToCmd.contains(nameNorm)) {
        return m_execBasenameToCmd.value(nameNorm);
    }
    if (m_desktopBasenameToCmd.contains(nameNorm)) {
        return m_desktopBasenameToCmd.value(nameNorm);
    }

    for (auto it = knownApps.constBegin(); it != knownApps.constEnd(); ++it) {
        const QVariantMap &app = it.value();
        const QString knownName = app.value(QStringLiteral("name")).toString().trimmed().toLower();
        const QString wm = app.value(QStringLiteral("wmclass")).toString().trimmed().toLower();
        const QString base = DockBrowserUtils::execBasenameFromCommand(it.key()).toLower();
        if ((!knownName.isEmpty() &&
             (knownName == nameNorm || (nameNorm.size() >= 4 && knownName.contains(nameNorm)))) ||
            (!wm.isEmpty() && (wm == nameNorm || (!entryNorm.isEmpty() && wm == entryNorm))) ||
            (!base.isEmpty() && (base == nameNorm || (!entryNorm.isEmpty() && entryNorm.contains(base))))) {
            return it.key();
        }
    }
    return {};
}

void TaskBackend::recordDesktopNotification(const QString &appName, const QString &desktopEntry)
{
    const QString cmd = matchNotificationAppToCommand(appName, desktopEntry);
    if (cmd.isEmpty() || isAppFocused(cmd)) {
        return;
    }
    const int next = qMin(99, m_desktopNotificationBadges.value(cmd, 0) + 1);
    m_desktopNotificationBadges.insert(cmd, next);
    rebuildMergedNotificationBadges();
}

void TaskBackend::clearAppNotificationBadge(const QString &command)
{
    if (command.isEmpty()) {
        return;
    }
    bool removed = m_desktopNotificationBadges.remove(command) > 0;
    if (!removed) {
        const QString targetBase = DockBrowserUtils::execBasenameFromCommand(command).toLower();
        if (!targetBase.isEmpty()) {
            QStringList keysToDrop;
            for (auto it = m_desktopNotificationBadges.constBegin(); it != m_desktopNotificationBadges.constEnd();
                 ++it) {
                if (DockBrowserUtils::execBasenameFromCommand(it.key()).toLower() == targetBase) {
                    keysToDrop.append(it.key());
                }
            }
            for (const QString &k : keysToDrop) {
                m_desktopNotificationBadges.remove(k);
                removed = true;
            }
        }
    }
    if (removed) {
        rebuildMergedNotificationBadges();
    }
}

void TaskBackend::clearAllDesktopNotificationBadges()
{
    if (m_desktopNotificationBadges.isEmpty()) {
        return;
    }
    m_desktopNotificationBadges.clear();
    rebuildMergedNotificationBadges();
}

void TaskBackend::setupTrashWatcher()
{
    m_trashWatcher = new QFileSystemWatcher(this);
    const QString trashPath = QDir::homePath() + QStringLiteral("/.local/share/Trash/files");
    QDir trashDir(trashPath);
    if (!trashDir.exists()) {
        trashDir.mkpath(QStringLiteral("."));
    }

    if (trashDir.exists()) {
        m_trashWatcher->addPath(trashPath);
    }

    const QString infoPath = QDir::homePath() + QStringLiteral("/.local/share/Trash/info");
    QDir infoDir(infoPath);
    if (infoDir.exists()) {
        m_trashWatcher->addPath(infoPath);
    }

    connect(m_trashWatcher, &QFileSystemWatcher::directoryChanged, this, &TaskBackend::updateTrashStatus);
    connect(m_trashWatcher, &QFileSystemWatcher::fileChanged, this, &TaskBackend::updateTrashStatus);

    updateTrashStatus();
}

void TaskBackend::updateTrashStatus()
{
    const QString trashPath = QDir::homePath() + QStringLiteral("/.local/share/Trash/files");
    QDir trashDir(trashPath);
    int count = 0;
    if (trashDir.exists()) {
        count = trashDir.entryList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden).count();
    }
    const bool isEmpty = (count == 0);
    if (count != m_trashCount || isEmpty != m_trashIsEmpty) {
        m_trashCount = count;
        m_trashIsEmpty = isEmpty;
        emit trashStateChanged();
    }
}

void TaskBackend::emptyTrash()
{
    QPointer<TaskBackend> guard = this;
    (void)QtConcurrent::run([guard]() {
        // Limpeza 100% nativa conforme especificação FreeDesktop Trash (home + volumes montados),
        // sempre fora da thread da GUI e sem invocar kioclient6/gio/trash-empty.
        auto clearDir = [](const QString &dirPath) {
            QDir dir(dirPath);
            if (!dir.exists()) {
                return;
            }
            const QFileInfoList entries =
                dir.entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System);
            for (const QFileInfo &fi : entries) {
                if (fi.isDir() && !fi.isSymLink()) {
                    QDir(fi.absoluteFilePath()).removeRecursively();
                } else {
                    QFile::remove(fi.absoluteFilePath());
                }
            }
        };

        auto clearTrashRoot = [&clearDir](const QString &trashRoot) {
            const QFileInfo rootInfo(trashRoot);
            if (!rootInfo.exists() || !rootInfo.isDir() || rootInfo.isSymLink()) {
                return;
            }
            clearDir(trashRoot + QStringLiteral("/files"));
            clearDir(trashRoot + QStringLiteral("/info"));
            QFile::remove(trashRoot + QStringLiteral("/directorysizes"));
        };

        QSet<QString> trashRoots;
        const QString xdgData = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
        if (!xdgData.isEmpty()) {
            trashRoots.insert(QDir::cleanPath(xdgData + QStringLiteral("/Trash")));
        }
        trashRoots.insert(QDir::cleanPath(QDir::homePath() + QStringLiteral("/.local/share/Trash")));

        const uint uid = static_cast<uint>(::getuid());
        const QString uidStr = QString::number(uid);
        for (const QStorageInfo &vol : QStorageInfo::mountedVolumes()) {
            if (!vol.isValid() || !vol.isReady() || vol.isReadOnly()) {
                continue;
            }
            const QString mountRoot = vol.rootPath();
            if (mountRoot.isEmpty()) {
                continue;
            }
            const QString candidates[2] = {
                QDir::cleanPath(mountRoot + QStringLiteral("/.Trash-") + uidStr),
                QDir::cleanPath(mountRoot + QStringLiteral("/.Trash/") + uidStr),
            };
            for (const QString &cand : candidates) {
                const QFileInfo fi(cand);
                if (fi.exists() && fi.isDir() && !fi.isSymLink() && fi.ownerId() == uid) {
                    trashRoots.insert(cand);
                }
            }
        }

        for (const QString &root : std::as_const(trashRoots)) {
            clearTrashRoot(root);
        }

        if (guard) {
            QMetaObject::invokeMethod(guard, &TaskBackend::updateTrashStatus, Qt::QueuedConnection);
        }
    });
}

void TaskBackend::moveToTrash(const QVariantList &urlsOrPaths)
{
    if (urlsOrPaths.isEmpty()) {
        return;
    }
    QStringList paths;
    paths.reserve(urlsOrPaths.size());
    for (const QVariant &item : urlsOrPaths) {
        QString s = item.toString().trimmed();
        if (s.startsWith(QStringLiteral("file://"))) {
            const QUrl url(s);
            s = url.toLocalFile();
        }
        if (!s.isEmpty()) {
            paths << s;
        }
    }
    if (paths.isEmpty()) {
        return;
    }

    QPointer<TaskBackend> guard = this;
    (void)QtConcurrent::run([guard, paths]() {
        for (const QString &path : paths) {
            if (!QFileInfo::exists(path) && !QFileInfo(path).isSymLink()) {
                continue;
            }
            if (!QFile::moveToTrash(path)) {
                qWarning() << "AgildoDock: falha ao mover para a lixeira:" << path;
            }
        }
        if (guard) {
            QMetaObject::invokeMethod(guard, &TaskBackend::updateTrashStatus, Qt::QueuedConnection);
        }
    });
}
