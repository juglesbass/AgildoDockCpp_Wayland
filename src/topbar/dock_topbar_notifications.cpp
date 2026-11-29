#include "dock_topbar_backend.h"
#include "taskbackend.h"

#include <QDBusConnection>
#include <QDateTime>
#include <QSettings>

// ────────────────────────── Central de Notificações (org.freedesktop.Notifications) ──────────────────────────

void DockTopBarBackend::setDoNotDisturb(bool on)
{
    if (m_doNotDisturb == on) {
        return;
    }
    m_doNotDisturb = on;
    if (m_doNotDisturb && !m_activeToast.isEmpty()) {
        if (m_toastHideTimer) {
            m_toastHideTimer->stop();
        }
        m_activeToast.clear();
        emit activeToastChanged();
    }
    emit notificationsChanged();
}

void DockTopBarBackend::toggleDoNotDisturb()
{
    setDoNotDisturb(!m_doNotDisturb);
}

void DockTopBarBackend::markNotificationsRead()
{
    if (m_unreadNotificationCount != 0) {
        m_unreadNotificationCount = 0;
        emit notificationsChanged();
    }
}

void DockTopBarBackend::dismissNotification(uint id)
{
    handleCloseNotification(id, 2u /* dismissed by user */);
}

void DockTopBarBackend::dismissActiveToast()
{
    if (m_toastHideTimer) {
        m_toastHideTimer->stop();
    }
    m_toastHoverPaused = false;
    if (!m_activeToast.isEmpty()) {
        m_activeToast.clear();
        emit activeToastChanged();
    }
}

void DockTopBarBackend::setToastHoverPaused(bool paused)
{
    m_toastHoverPaused = paused;
    if (!m_toastHideTimer || m_activeToast.isEmpty()) {
        return;
    }
    if (paused) {
        m_toastHideTimer->stop();
    } else {
        m_toastHideTimer->start(2600);
    }
}

void DockTopBarBackend::clearAllNotifications()
{
    const QVariantList prev = m_notifications;
    m_notifications.clear();
    m_unreadNotificationCount = 0;
    if (!m_activeToast.isEmpty()) {
        if (m_toastHideTimer) {
            m_toastHideTimer->stop();
        }
        m_activeToast.clear();
        emit activeToastChanged();
    }
    if (m_notificationAdaptor) {
        for (const QVariant &v : prev) {
            const uint nid = v.toMap().value(QStringLiteral("id")).toUInt();
            if (nid > 0) {
                emit m_notificationAdaptor->NotificationClosed(nid, 2u);
            }
        }
    }
    if (m_taskBackend) {
        m_taskBackend->clearAllDesktopNotificationBadges();
    }
    emit notificationsChanged();
}

void DockTopBarBackend::invokeNotificationAction(uint id, const QString &actionKey)
{
    if (id == 0) {
        return;
    }
    if (m_notificationAdaptor) {
        emit m_notificationAdaptor->ActionInvoked(id, actionKey);
    }
    if (m_activeToast.value(QStringLiteral("id")).toUInt() == id) {
        dismissActiveToast();
    }
}

uint DockTopBarBackend::handleIncomingNotification(const QString &appName, uint replacesId, const QString &appIcon,
                                                   const QString &summary, const QString &body,
                                                   const QStringList &actions, const QVariantMap &hints,
                                                   int expireTimeout)
{
    const uint id = (replacesId > 0) ? replacesId : m_nextNotificationId++;
    if (m_nextNotificationId == 0) {
        m_nextNotificationId = 1;
    }

    const QString cleanBody = stripNotificationMarkup(body);
    const QString cleanSummary = summary.trimmed().isEmpty() ? appName.trimmed() : summary.trimmed();
    QString resolvedIcon = appIcon.trimmed();
    if (resolvedIcon.isEmpty()) {
        resolvedIcon = hints.value(QStringLiteral("desktop-entry")).toString().trimmed();
    }
    if (resolvedIcon.isEmpty()) {
        resolvedIcon = QStringLiteral("notifications-symbolic");
    }
    const int urgency = hints.value(QStringLiteral("urgency"), 1).toInt();
    const bool transient = hints.value(QStringLiteral("transient"), false).toBool();

    QVariantList parsedActions;
    for (int i = 0; i + 1 < actions.size(); i += 2) {
        QVariantMap act;
        act.insert(QStringLiteral("key"), actions.at(i));
        act.insert(QStringLiteral("label"), actions.at(i + 1));
        parsedActions.append(act);
    }

    QVariantMap item;
    item.insert(QStringLiteral("id"), id);
    item.insert(QStringLiteral("appName"), appName.trimmed().isEmpty() ? QStringLiteral("Sistema") : appName.trimmed());
    item.insert(QStringLiteral("iconName"), resolvedIcon);
    item.insert(QStringLiteral("summary"), cleanSummary);
    item.insert(QStringLiteral("body"), cleanBody);
    item.insert(QStringLiteral("otpCode"), extractOtpCode(cleanSummary, cleanBody));
    item.insert(QStringLiteral("urgency"), urgency);
    item.insert(QStringLiteral("actions"), parsedActions);
    item.insert(QStringLiteral("timestampSec"), QDateTime::currentSecsSinceEpoch());
    item.insert(QStringLiteral("timeText"), QDateTime::currentDateTime().toString(QStringLiteral("HH:mm")));

    if (!transient) {
        bool replaced = false;
        for (int i = 0; i < m_notifications.size(); ++i) {
            if (m_notifications.at(i).toMap().value(QStringLiteral("id")).toUInt() == id) {
                m_notifications[i] = item;
                replaced = true;
                break;
            }
        }
        if (!replaced) {
            m_notifications.prepend(item);
            while (m_notifications.size() > 40) {
                m_notifications.removeLast();
            }
            m_unreadNotificationCount = qMin(99, m_unreadNotificationCount + 1);
            if (m_taskBackend) {
                const QString desktopEntry = hints.value(QStringLiteral("desktop-entry")).toString().trimmed();
                const QString appLow = appName.trimmed().toLower();
                const QString activeNameLow = m_activeAppName.trimmed().toLower();
                const QString activeCmdLow = m_activeAppCmd.trimmed().toLower();
                const bool appCurrentlyFocused =
                    (!appLow.isEmpty() && !activeNameLow.isEmpty() && activeNameLow == appLow) ||
                    (!desktopEntry.isEmpty() && !activeCmdLow.isEmpty() &&
                     activeCmdLow.contains(desktopEntry.toLower()));
                if (!appCurrentlyFocused) {
                    m_taskBackend->recordDesktopNotification(appName, desktopEntry);
                }
            }
        }
        emit notificationsChanged();
    }

    // Exibe toast flutuante se Não Perturbe estiver desligado (ou se for notificação crítica urgency=2)
    if (!m_doNotDisturb || urgency >= 2) {
        m_activeToast = item;
        m_toastHoverPaused = false;
        emit activeToastChanged();
        if (m_toastHideTimer) {
            const int durMs = (expireTimeout > 0) ? qBound(2500, expireTimeout, 12000) : (urgency >= 2 ? 9000 : 5200);
            m_toastHideTimer->start(durMs);
        }
    }

    return id;
}

void DockTopBarBackend::handleCloseNotification(uint id, uint reason)
{
    if (id == 0) {
        return;
    }
    bool changed = false;
    for (int i = m_notifications.size() - 1; i >= 0; --i) {
        if (m_notifications.at(i).toMap().value(QStringLiteral("id")).toUInt() == id) {
            m_notifications.removeAt(i);
            changed = true;
        }
    }
    if (m_activeToast.value(QStringLiteral("id")).toUInt() == id) {
        dismissActiveToast();
    }
    if (changed) {
        m_unreadNotificationCount = qMin(m_unreadNotificationCount, static_cast<int>(m_notifications.size()));
        emit notificationsChanged();
    }
    if (m_notificationAdaptor) {
        emit m_notificationAdaptor->NotificationClosed(id, reason);
    }
}

// ────────────────────────── DockNotificationAdaptor ──────────────────────────

DockNotificationAdaptor::DockNotificationAdaptor(DockTopBarBackend *parent)
    : QDBusAbstractAdaptor(parent), m_backend(parent)
{
}

QStringList DockNotificationAdaptor::GetCapabilities()
{
    return {
        QStringLiteral("body"),        QStringLiteral("body-markup"), QStringLiteral("actions"),
        QStringLiteral("icon-static"), QStringLiteral("persistence"),
    };
}

QString DockNotificationAdaptor::GetServerInformation(QString &vendor, QString &version, QString &spec_version)
{
    vendor = QStringLiteral("AgildoSoft");
    version = QStringLiteral(AGILDO_DOCK_VERSION);
    spec_version = QStringLiteral("1.2");
    return QStringLiteral("AgildoDock");
}

uint DockNotificationAdaptor::Notify(const QString &app_name, uint replaces_id, const QString &app_icon,
                                     const QString &summary, const QString &body, const QStringList &actions,
                                     const QVariantMap &hints, int expire_timeout)
{
    if (!m_backend) {
        return 0;
    }
    return m_backend->handleIncomingNotification(app_name, replaces_id, app_icon, summary, body, actions, hints,
                                                 expire_timeout);
}

void DockNotificationAdaptor::CloseNotification(uint id)
{
    if (m_backend) {
        m_backend->handleCloseNotification(id, 3u /* closed by CloseNotification call */);
    }
}
