#include "dock_topbar_backend.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>

// ────────────────────────── MPRIS2 Media ──────────────────────────

void DockTopBarBackend::onDbusNameOwnerChanged(const QString &name, const QString &oldOwner, const QString &newOwner)
{
    if (!m_enabled) {
        return;
    }
    if (name.startsWith(QLatin1String("org.mpris.MediaPlayer2."))) {
        refreshMprisPlayers();
    } else if (name == QLatin1String("org.freedesktop.Notifications") && newOwner.isEmpty() &&
               !m_notificationServerOwned) {
        syncNotificationServerRegistration();
    } else if (name == QLatin1String("org.kde.StatusNotifierWatcher") && !m_sniWatcherOwned) {
        if (newOwner.isEmpty()) {
            syncSniWatcherRegistration();
        } else {
            registerExternalSniHost();
            refreshTrayItems();
        }
    } else if (m_sniWatcherOwned && !oldOwner.isEmpty()) {
        // Trata tanto encerramento (newOwner vazio) quanto troca atômica de dono.
        handleSniWatcherOwnerLost(name);
        if (oldOwner != name) {
            handleSniWatcherOwnerLost(oldOwner);
        }
    } else if (!newOwner.isEmpty()) {
        // Atualiza o dono único de itens SNI registrados sob nome well-known quando há reinício atômico.
        for (auto it = m_sniEntries.begin(), end = m_sniEntries.end(); it != end; ++it) {
            if (it.value().service == name) {
                it.value().uniqueOwner = newOwner;
                fetchSingleSniItem(it.key());
            }
        }
    }
}

void DockTopBarBackend::onMprisPropertiesChanged(const QString &iface, const QVariantMap &changed,
                                                 const QStringList &invalidated)
{
    Q_UNUSED(changed);
    Q_UNUSED(invalidated);
    if (!m_enabled || iface != QLatin1String("org.mpris.MediaPlayer2.Player")) {
        return;
    }
    if (!m_activeMprisService.isEmpty()) {
        queryMprisPlayer(m_activeMprisService);
    }
}

void DockTopBarBackend::refreshMprisPlayers()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || !bus.interface()) {
        return;
    }
    QDBusMessage msg =
        QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.DBus"), QStringLiteral("/org/freedesktop/DBus"),
                                       QStringLiteral("org.freedesktop.DBus"), QStringLiteral("ListNames"));
    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1000), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
        const QDBusPendingReply<QStringList> reply = *watcher;
        watcher->deleteLater();
        if (reply.isError()) {
            return;
        }
        QStringList players;
        for (const QString &svc : reply.value()) {
            if (svc.startsWith(QLatin1String("org.mpris.MediaPlayer2."))) {
                players.append(svc);
            }
        }
        m_mprisServices = players;

        if (players.isEmpty()) {
            if (m_mediaActive || m_mediaPlaying || !m_mediaTitle.isEmpty() || !m_mediaPlayers.isEmpty()) {
                m_activeMprisService.clear();
                m_mediaActive = false;
                m_mediaPlaying = false;
                m_mediaTitle.clear();
                m_mediaArtist.clear();
                m_mediaArtUrl.clear();
                m_mediaPlayerName.clear();
                m_mediaTrackId.clear();
                m_mediaLengthUs = 0;
                m_mediaPositionUs = 0;
                m_mediaCanSeek = false;
                m_mediaPlayers.clear();
                emit mediaChanged();
                emit mediaPositionChanged();
            }
            return;
        }

        const QString target = players.contains(m_activeMprisService) ? m_activeMprisService : players.first();
        QVariantList playersList;
        playersList.reserve(players.size());
        for (const QString &svc : players) {
            QString nice = svc.mid(23).section(QLatin1Char('.'), 0, 0);
            if (!nice.isEmpty()) {
                nice[0] = nice[0].toUpper();
            }
            QVariantMap p;
            p.insert(QStringLiteral("service"), svc);
            p.insert(QStringLiteral("label"), nice);
            p.insert(QStringLiteral("active"), svc == target);
            playersList.append(p);
        }
        const bool listChanged = (playersList != m_mediaPlayers);
        m_mediaPlayers = playersList;

        if (target != m_activeMprisService) {
            QDBusConnection sbus = QDBusConnection::sessionBus();
            if (!m_activeMprisService.isEmpty()) {
                sbus.disconnect(m_activeMprisService, QStringLiteral("/org/mpris/MediaPlayer2"),
                                QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("PropertiesChanged"),
                                this, SLOT(onMprisPropertiesChanged(QString, QVariantMap, QStringList)));
            }
            m_activeMprisService = target;
            sbus.connect(m_activeMprisService, QStringLiteral("/org/mpris/MediaPlayer2"),
                         QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("PropertiesChanged"), this,
                         SLOT(onMprisPropertiesChanged(QString, QVariantMap, QStringList)));
        }
        if (listChanged) {
            emit mediaChanged();
        }
        queryMprisPlayer(m_activeMprisService);
    });
}

void DockTopBarBackend::queryMprisPlayer(const QString &serviceName)
{
    if (serviceName.isEmpty()) {
        return;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg =
        QDBusMessage::createMethodCall(serviceName, QStringLiteral("/org/mpris/MediaPlayer2"),
                                       QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("GetAll"));
    msg << QStringLiteral("org.mpris.MediaPlayer2.Player");

    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1000), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, serviceName]() {
        const QDBusPendingReply<QVariantMap> reply = *watcher;
        watcher->deleteLater();
        if (reply.isError() || serviceName != m_activeMprisService) {
            return;
        }
        const QVariantMap props = reply.value();
        const QString status = props.value(QStringLiteral("PlaybackStatus")).toString();
        const bool playing = (status == QLatin1String("Playing"));

        QVariantMap meta;
        const QVariant metaVar = props.value(QStringLiteral("Metadata"));
        if (metaVar.canConvert<QDBusArgument>()) {
            metaVar.value<QDBusArgument>() >> meta;
        } else {
            meta = metaVar.toMap();
        }

        const QString title = meta.value(QStringLiteral("xesam:title")).toString().trimmed();
        const QStringList artists = meta.value(QStringLiteral("xesam:artist")).toStringList();
        const QString artist = artists.join(QStringLiteral(", ")).trimmed();
        const QString artUrl = meta.value(QStringLiteral("mpris:artUrl")).toString().trimmed();
        const qint64 lengthUs = meta.value(QStringLiteral("mpris:length")).toLongLong();
        const qint64 posUs = props.value(QStringLiteral("Position")).toLongLong();
        const bool canSeek = props.value(QStringLiteral("CanSeek")).toBool() && lengthUs > 0;

        QString trackId;
        const QVariant tidVar = meta.value(QStringLiteral("mpris:trackid"));
        if (tidVar.canConvert<QDBusObjectPath>()) {
            trackId = tidVar.value<QDBusObjectPath>().path();
        } else {
            trackId = tidVar.toString();
        }

        QString playerNice = serviceName.mid(23).section(QLatin1Char('.'), 0, 0);
        if (!playerNice.isEmpty()) {
            playerNice[0] = playerNice[0].toUpper();
        }

        const bool active = !title.isEmpty() || playing || status == QLatin1String("Paused");
        const bool posChanged = (posUs != m_mediaPositionUs);
        m_mediaTrackId = trackId;
        m_mediaPositionUs = qMax<qint64>(0, posUs);

        if (active != m_mediaActive || playing != m_mediaPlaying || title != m_mediaTitle || artist != m_mediaArtist ||
            artUrl != m_mediaArtUrl || playerNice != m_mediaPlayerName || lengthUs != m_mediaLengthUs ||
            canSeek != m_mediaCanSeek) {
            m_mediaActive = active;
            m_mediaPlaying = playing;
            m_mediaTitle = title;
            m_mediaArtist = artist;
            m_mediaArtUrl = artUrl;
            m_mediaPlayerName = playerNice;
            m_mediaLengthUs = qMax<qint64>(0, lengthUs);
            m_mediaCanSeek = canSeek;
            emit mediaChanged();
        }
        if (posChanged) {
            emit mediaPositionChanged();
        }
    });
}

void DockTopBarBackend::selectMediaPlayer(const QString &serviceName)
{
    if (serviceName.isEmpty() || !m_mprisServices.contains(serviceName) || serviceName == m_activeMprisService) {
        return;
    }
    QDBusConnection sbus = QDBusConnection::sessionBus();
    if (!m_activeMprisService.isEmpty()) {
        sbus.disconnect(m_activeMprisService, QStringLiteral("/org/mpris/MediaPlayer2"),
                        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("PropertiesChanged"), this,
                        SLOT(onMprisPropertiesChanged(QString, QVariantMap, QStringList)));
    }
    m_activeMprisService = serviceName;
    sbus.connect(m_activeMprisService, QStringLiteral("/org/mpris/MediaPlayer2"),
                 QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("PropertiesChanged"), this,
                 SLOT(onMprisPropertiesChanged(QString, QVariantMap, QStringList)));
    for (int i = 0; i < m_mediaPlayers.size(); ++i) {
        QVariantMap p = m_mediaPlayers.at(i).toMap();
        p.insert(QStringLiteral("active"), p.value(QStringLiteral("service")).toString() == serviceName);
        m_mediaPlayers[i] = p;
    }
    emit mediaChanged();
    queryMprisPlayer(m_activeMprisService);
}

void DockTopBarBackend::seekMediaToRatio(double ratio)
{
    if (m_activeMprisService.isEmpty() || !m_mediaCanSeek || m_mediaLengthUs <= 0 || m_mediaTrackId.isEmpty()) {
        return;
    }
    const double clamped = qBound(0.0, ratio, 1.0);
    const qint64 targetUs = static_cast<qint64>(clamped * static_cast<double>(m_mediaLengthUs));
    m_mediaPositionUs = targetUs;
    emit mediaPositionChanged();

    QDBusMessage msg =
        QDBusMessage::createMethodCall(m_activeMprisService, QStringLiteral("/org/mpris/MediaPlayer2"),
                                       QStringLiteral("org.mpris.MediaPlayer2.Player"), QStringLiteral("SetPosition"));
    msg << QVariant::fromValue(QDBusObjectPath(m_mediaTrackId)) << targetUs;
    QDBusConnection::sessionBus().asyncCall(msg);
}

void DockTopBarBackend::refreshMediaPosition()
{
    if (m_activeMprisService.isEmpty() || !m_mediaActive) {
        return;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg =
        QDBusMessage::createMethodCall(m_activeMprisService, QStringLiteral("/org/mpris/MediaPlayer2"),
                                       QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Get"));
    msg << QStringLiteral("org.mpris.MediaPlayer2.Player") << QStringLiteral("Position");
    const QString svc = m_activeMprisService;
    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(msg, 600), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, svc]() {
        const QDBusPendingReply<QDBusVariant> rep = *w;
        w->deleteLater();
        if (rep.isError() || svc != m_activeMprisService) {
            return;
        }
        const qint64 posUs = qMax<qint64>(0, rep.value().variant().toLongLong());
        if (posUs != m_mediaPositionUs) {
            m_mediaPositionUs = posUs;
            emit mediaPositionChanged();
        }
    });
}

void DockTopBarBackend::mediaPlayPause()
{
    if (m_activeMprisService.isEmpty()) {
        return;
    }
    QDBusMessage msg =
        QDBusMessage::createMethodCall(m_activeMprisService, QStringLiteral("/org/mpris/MediaPlayer2"),
                                       QStringLiteral("org.mpris.MediaPlayer2.Player"), QStringLiteral("PlayPause"));
    QDBusConnection::sessionBus().asyncCall(msg);
}

void DockTopBarBackend::mediaNext()
{
    if (m_activeMprisService.isEmpty()) {
        return;
    }
    QDBusMessage msg =
        QDBusMessage::createMethodCall(m_activeMprisService, QStringLiteral("/org/mpris/MediaPlayer2"),
                                       QStringLiteral("org.mpris.MediaPlayer2.Player"), QStringLiteral("Next"));
    QDBusConnection::sessionBus().asyncCall(msg);
}

void DockTopBarBackend::mediaPrevious()
{
    if (m_activeMprisService.isEmpty()) {
        return;
    }
    QDBusMessage msg =
        QDBusMessage::createMethodCall(m_activeMprisService, QStringLiteral("/org/mpris/MediaPlayer2"),
                                       QStringLiteral("org.mpris.MediaPlayer2.Player"), QStringLiteral("Previous"));
    QDBusConnection::sessionBus().asyncCall(msg);
}
