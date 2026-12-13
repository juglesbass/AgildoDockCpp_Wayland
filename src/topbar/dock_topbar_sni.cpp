#include "dock_topbar_backend.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QFileInfo>
#include <QMutexLocker>
#include <QRegularExpression>

#include <algorithm>
#include <utility>

namespace
{

static QImage decodeSniIconPixmap(const QVariant &v)
{
    if (!v.isValid() || !v.canConvert<QDBusArgument>()) {
        return {};
    }
    const QDBusArgument arg = v.value<QDBusArgument>();
    QImage best;
    int bestScore = -1;

    arg.beginArray();
    while (!arg.atEnd()) {
        int w = 0;
        int h = 0;
        QByteArray bytes;
        arg.beginStructure();
        arg >> w >> h >> bytes;
        arg.endStructure();

        if (w > 0 && h > 0 && w <= 512 && h <= 512 && bytes.size() >= w * h * 4) {
            QImage img(w, h, QImage::Format_ARGB32);
            const auto *src = reinterpret_cast<const uchar *>(bytes.constData());
            for (int y = 0; y < h; ++y) {
                auto *dst = reinterpret_cast<QRgb *>(img.scanLine(y));
                for (int x = 0; x < w; ++x) {
                    const int offset = (y * w + x) * 4;
                    // Spec StatusNotifierItem: pixels em ARGB32 network byte order (big-endian)
                    dst[x] = qRgba(src[offset + 1], src[offset + 2], src[offset + 3], src[offset]);
                }
            }
            const int score = (w >= 20 && w <= 64) ? (1000 + w) : w;
            if (score > bestScore) {
                bestScore = score;
                best = std::move(img);
            }
        }
    }
    arg.endArray();
    return best;
}

static QImage loadIconFromThemePath(const QString &themePath, const QString &iconName)
{
    if (themePath.isEmpty() || iconName.isEmpty()) {
        return {};
    }
    const QStringList exts = {QStringLiteral(".png"), QStringLiteral(".svg"), QStringLiteral("")};
    for (const QString &ext : exts) {
        const QString direct = themePath + QLatin1Char('/') + iconName + ext;
        if (QFileInfo::exists(direct)) {
            QImage img(direct);
            if (!img.isNull()) {
                return img;
            }
        }
    }
    return {};
}

static QString cleanSniTitle(QString raw)
{
    static const QRegularExpression kStatusIconSuffixRe(QStringLiteral("[_-]status[_-]icon([_-]\\d+)?$"),
                                                        QRegularExpression::CaseInsensitiveOption);
    raw = raw.trimmed();
    raw.remove(kStatusIconSuffixRe);
    return raw.trimmed();
}

static QString extractSniToolTipTitle(const QVariant &v)
{
    if (!v.isValid() || !v.canConvert<QDBusArgument>()) {
        return {};
    }
    const QDBusArgument arg = v.value<QDBusArgument>();
    if (arg.currentType() != QDBusArgument::StructureType) {
        return {};
    }
    QString iconName;
    QString tipTitle;
    QString tipSubTitle;
    arg.beginStructure();
    arg >> iconName;
    arg.beginArray();
    while (!arg.atEnd()) {
        int w = 0;
        int h = 0;
        QByteArray pixBytes;
        arg.beginStructure();
        arg >> w >> h >> pixBytes;
        arg.endStructure();
    }
    arg.endArray();
    arg >> tipTitle >> tipSubTitle;
    arg.endStructure();
    return tipTitle.trimmed();
}

} // namespace

// ────────────────────────── Bandeja do Sistema (SNI) ──────────────────────────

void DockTopBarBackend::refreshTrayItems()
{
    if (m_sniWatcherOwned) {
        const QSet<QString> currentSet(m_ownedSniItems.cbegin(), m_ownedSniItems.cend());
        for (int i = m_sniOrder.size() - 1; i >= 0; --i) {
            const QString key = m_sniOrder.at(i);
            if (!currentSet.contains(key)) {
                m_sniOrder.removeAt(i);
                m_sniEntries.remove(key);
                QMutexLocker locker(&m_sniPixmapMutex);
                m_sniPixmaps.remove(key);
            }
        }
        for (const QString &item : std::as_const(m_ownedSniItems)) {
            if (!m_sniOrder.contains(item)) {
                m_sniOrder.append(item);
            }
            fetchSingleSniItem(item);
        }
        m_trayRebuildTimer->start();
        return;
    }

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }

    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.StatusNotifierWatcher"), QStringLiteral("/StatusNotifierWatcher"),
        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Get"));
    msg << QStringLiteral("org.kde.StatusNotifierWatcher") << QStringLiteral("RegisteredStatusNotifierItems");

    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1200), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
        const QDBusPendingReply<QDBusVariant> reply = *watcher;
        watcher->deleteLater();
        if (reply.isError()) {
            return;
        }
        const QStringList items = reply.value().variant().toStringList();
        const QSet<QString> currentSet(items.cbegin(), items.cend());

        // Remove itens que saíram
        for (int i = m_sniOrder.size() - 1; i >= 0; --i) {
            const QString key = m_sniOrder.at(i);
            if (!currentSet.contains(key)) {
                m_sniOrder.removeAt(i);
                m_sniEntries.remove(key);
                QMutexLocker locker(&m_sniPixmapMutex);
                m_sniPixmaps.remove(key);
            }
        }

        for (const QString &item : items) {
            if (!m_sniOrder.contains(item)) {
                m_sniOrder.append(item);
            }
            fetchSingleSniItem(item);
        }
        m_trayRebuildTimer->start();
    });
}

void DockTopBarBackend::onSniItemRegistered(const QString &serviceAndPath)
{
    if (!m_enabled || serviceAndPath.isEmpty()) {
        return;
    }
    if (!m_sniOrder.contains(serviceAndPath)) {
        m_sniOrder.append(serviceAndPath);
    }
    fetchSingleSniItem(serviceAndPath);
}

void DockTopBarBackend::onSniItemUnregistered(const QString &serviceAndPath)
{
    m_sniOrder.removeAll(serviceAndPath);
    m_sniEntries.remove(serviceAndPath);
    {
        QMutexLocker locker(&m_sniPixmapMutex);
        m_sniPixmaps.remove(serviceAndPath);
    }
    m_trayRebuildTimer->start();
}

void DockTopBarBackend::onSniItemUpdated(const QDBusMessage &msg)
{
    if (!m_enabled) {
        return;
    }
    const QString senderSvc = msg.service();
    const QString senderPath = msg.path();
    const QString directKey = senderSvc + senderPath;
    if (m_sniEntries.contains(directKey)) {
        fetchSingleSniItem(directKey);
        return;
    }
    for (auto it = m_sniEntries.cbegin(), end = m_sniEntries.cend(); it != end; ++it) {
        if (it.value().path == senderPath) {
            fetchSingleSniItem(it.key());
            return;
        }
    }
    refreshTrayItems();
}

void DockTopBarBackend::fetchSingleSniItem(const QString &serviceAndPath)
{
    const int slash = serviceAndPath.indexOf(QLatin1Char('/'));
    if (slash <= 0) {
        return;
    }
    const QString service = serviceAndPath.left(slash);
    const QString path = serviceAndPath.mid(slash);

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }

    QDBusMessage msg = QDBusMessage::createMethodCall(service, path, QStringLiteral("org.freedesktop.DBus.Properties"),
                                                      QStringLiteral("GetAll"));
    msg << QStringLiteral("org.kde.StatusNotifierItem");

    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1200), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, serviceAndPath, service, path]() {
        const QDBusPendingReply<QVariantMap> reply = *watcher;
        watcher->deleteLater();
        if (reply.isError()) {
            return;
        }
        const QVariantMap props = reply.value();
        const QString id = props.value(QStringLiteral("Id")).toString();
        if (id.contains(QLatin1String("agildodock"), Qt::CaseInsensitive)) {
            return;
        }

        SniEntry entry = m_sniEntries.value(serviceAndPath);
        const bool isNew = entry.key.isEmpty();
        entry.key = serviceAndPath;
        entry.service = service;
        entry.path = path;
        entry.id = id;
        QString resolvedTitle = cleanSniTitle(props.value(QStringLiteral("Title")).toString());
        if (resolvedTitle.isEmpty()) {
            resolvedTitle = cleanSniTitle(extractSniToolTipTitle(props.value(QStringLiteral("ToolTip"))));
        }
        if (resolvedTitle.isEmpty()) {
            resolvedTitle = cleanSniTitle(id);
        }
        if (resolvedTitle.isEmpty()) {
            resolvedTitle = service;
        }
        entry.title = resolvedTitle;
        entry.status = props.value(QStringLiteral("Status")).toString();
        entry.iconName = props.value(QStringLiteral("IconName")).toString();
        entry.itemIsMenu = props.value(QStringLiteral("ItemIsMenu")).toBool();

        const QVariant menuVar = props.value(QStringLiteral("Menu"));
        if (menuVar.canConvert<QDBusObjectPath>()) {
            entry.menuPath = menuVar.value<QDBusObjectPath>().path();
        } else {
            entry.menuPath = menuVar.toString();
        }

        QImage pixmap = decodeSniIconPixmap(props.value(QStringLiteral("IconPixmap")));
        if (pixmap.isNull()) {
            const QString themePath = props.value(QStringLiteral("IconThemePath")).toString();
            pixmap = loadIconFromThemePath(themePath, entry.iconName);
        }

        if (!pixmap.isNull()) {
            QMutexLocker locker(&m_sniPixmapMutex);
            m_sniPixmaps.insert(serviceAndPath, pixmap);
            entry.hasPixmap = true;
            entry.pixmapRev += 1;
        } else {
            entry.hasPixmap = false;
        }

        m_sniEntries.insert(serviceAndPath, entry);

        if (isNew) {
            QDBusConnection sbus = QDBusConnection::sessionBus();
            sbus.connect(service, path, QStringLiteral("org.kde.StatusNotifierItem"), QStringLiteral("NewIcon"), this,
                         SLOT(onSniItemUpdated(QDBusMessage)));
            sbus.connect(service, path, QStringLiteral("org.kde.StatusNotifierItem"), QStringLiteral("NewTitle"), this,
                         SLOT(onSniItemUpdated(QDBusMessage)));
            sbus.connect(service, path, QStringLiteral("org.kde.StatusNotifierItem"), QStringLiteral("NewStatus"), this,
                         SLOT(onSniItemUpdated(QDBusMessage)));
        }

        m_trayRebuildTimer->start();
    });
}

void DockTopBarBackend::rebuildTrayItemsList()
{
    QVariantList list;
    list.reserve(m_sniOrder.size());
    for (const QString &key : std::as_const(m_sniOrder)) {
        const auto it = m_sniEntries.constFind(key);
        if (it == m_sniEntries.cend()) {
            continue;
        }
        const SniEntry &e = it.value();
        if (e.status.compare(QLatin1String("Passive"), Qt::CaseInsensitive) == 0) {
            continue;
        }
        QVariantMap row;
        row.insert(QStringLiteral("key"), e.key);
        row.insert(QStringLiteral("service"), e.service);
        row.insert(QStringLiteral("path"), e.path);
        row.insert(QStringLiteral("id"), e.id);
        row.insert(QStringLiteral("title"), e.title);
        row.insert(QStringLiteral("iconName"),
                   e.iconName.isEmpty() ? QStringLiteral("application-x-executable") : e.iconName);
        row.insert(QStringLiteral("hasPixmap"), e.hasPixmap);
        row.insert(QStringLiteral("pixmapRev"), e.pixmapRev);
        row.insert(QStringLiteral("itemIsMenu"), e.itemIsMenu);
        row.insert(QStringLiteral("menuPath"), e.menuPath);
        row.insert(QStringLiteral("attention"),
                   e.status.compare(QLatin1String("NeedsAttention"), Qt::CaseInsensitive) == 0);
        list.append(row);
    }
    if (list != m_trayItems) {
        m_trayItems = std::move(list);
        emit trayItemsChanged();
    }
}

void DockTopBarBackend::activateTrayItem(const QString &service, const QString &path, int x, int y)
{
    const QString key = service + path;
    const SniEntry entry = m_sniEntries.value(key);
    if (entry.itemIsMenu && !entry.menuPath.isEmpty()) {
        requestDbusMenuPopup(service, entry.menuPath, 0);
        return;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(service, path, QStringLiteral("org.kde.StatusNotifierItem"),
                                                      QStringLiteral("Activate"));
    msg << x << y;
    bus.asyncCall(msg);
}

void DockTopBarBackend::secondaryActivateTrayItem(const QString &service, const QString &path, int x, int y)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(service, path, QStringLiteral("org.kde.StatusNotifierItem"),
                                                      QStringLiteral("SecondaryActivate"));
    msg << x << y;
    bus.asyncCall(msg);
}

void DockTopBarBackend::openTrayContextMenu(const QString &service, const QString &path, int x, int y)
{
    const QString key = service + path;
    const SniEntry entry = m_sniEntries.value(key);
    if (!entry.menuPath.isEmpty() && entry.menuPath != QLatin1String("/NO_DBUSMENU")) {
        requestDbusMenuPopup(service, entry.menuPath, 0);
        return;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(service, path, QStringLiteral("org.kde.StatusNotifierItem"),
                                                      QStringLiteral("ContextMenu"));
    msg << x << y;
    bus.asyncCall(msg);
}

QImage DockTopBarBackend::sniPixmapForKey(const QString &key) const
{
    QMutexLocker locker(&m_sniPixmapMutex);
    return m_sniPixmaps.value(key);
}

// ────────────────────────── StatusNotifierWatcher embutido (sessões sem kded) ──────────────────────────

void DockTopBarBackend::syncSniWatcherRegistration()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || !bus.interface()) {
        return;
    }

    if (m_enabled && !m_sniWatcherOwned) {
        // Só registra org.kde.StatusNotifierWatcher se nenhum outro daemon (ex.: kded6 no Plasma) já for dono.
        if (bus.interface()->isServiceRegistered(QStringLiteral("org.kde.StatusNotifierWatcher"))) {
            return;
        }
        if (!m_sniWatcherObject) {
            m_sniWatcherObject = new QObject(this);
            m_sniWatcherAdaptor = new DockStatusNotifierWatcherAdaptor(m_sniWatcherObject, this);
        }
        const auto reply = bus.interface()->registerService(QStringLiteral("org.kde.StatusNotifierWatcher"),
                                                            QDBusConnectionInterface::DontQueueService,
                                                            QDBusConnectionInterface::DontAllowReplacement);
        if (reply.isValid() && reply.value() == QDBusConnectionInterface::ServiceRegistered) {
            bus.registerObject(QStringLiteral("/StatusNotifierWatcher"), m_sniWatcherObject,
                               QDBusConnection::ExportAdaptors);
            m_sniWatcherOwned = true;
            if (m_sniWatcherAdaptor) {
                emit m_sniWatcherAdaptor->StatusNotifierHostRegistered();
            }
        }
    } else if (!m_enabled && m_sniWatcherOwned) {
        bus.unregisterObject(QStringLiteral("/StatusNotifierWatcher"));
        bus.interface()->unregisterService(QStringLiteral("org.kde.StatusNotifierWatcher"));
        m_sniWatcherOwned = false;
        m_ownedSniItems.clear();
    }
}

void DockTopBarBackend::handleSniWatcherRegisterItem(const QString &serviceOrPath, const QString &callerService)
{
    const QString trimmed = serviceOrPath.trimmed();
    if (trimmed.isEmpty()) {
        return;
    }
    QString service;
    QString path;
    if (trimmed.startsWith(QLatin1Char('/'))) {
        service = callerService;
        path = trimmed;
    } else {
        const int slash = trimmed.indexOf(QLatin1Char('/'));
        if (slash > 0) {
            service = trimmed.left(slash);
            path = trimmed.mid(slash);
        } else {
            service = trimmed;
            path = QStringLiteral("/StatusNotifierItem");
        }
    }
    if (service.isEmpty()) {
        return;
    }
    const QString fullId = service + path;
    if (!m_ownedSniItems.contains(fullId)) {
        m_ownedSniItems.append(fullId);
        if (m_sniWatcherAdaptor) {
            emit m_sniWatcherAdaptor->StatusNotifierItemRegistered(fullId);
        }
        onSniItemRegistered(fullId);
    }
}

void DockTopBarBackend::handleSniWatcherOwnerLost(const QString &dbusName)
{
    if (!m_sniWatcherOwned || dbusName.isEmpty()) {
        return;
    }
    const QString prefix = dbusName + QLatin1Char('/');
    for (int i = m_ownedSniItems.size() - 1; i >= 0; --i) {
        if (m_ownedSniItems.at(i).startsWith(prefix)) {
            const QString removed = m_ownedSniItems.takeAt(i);
            if (m_sniWatcherAdaptor) {
                emit m_sniWatcherAdaptor->StatusNotifierItemUnregistered(removed);
            }
            onSniItemUnregistered(removed);
        }
    }
}

DockStatusNotifierWatcherAdaptor::DockStatusNotifierWatcherAdaptor(QObject *dbusObject, DockTopBarBackend *backend)
    : QDBusAbstractAdaptor(dbusObject), m_backend(backend)
{
}

QStringList DockStatusNotifierWatcherAdaptor::registeredStatusNotifierItems() const
{
    return m_backend ? m_backend->m_ownedSniItems : QStringList{};
}

bool DockStatusNotifierWatcherAdaptor::isStatusNotifierHostRegistered() const
{
    return true;
}

int DockStatusNotifierWatcherAdaptor::protocolVersion() const
{
    return 0;
}

void DockStatusNotifierWatcherAdaptor::RegisterStatusNotifierItem(const QString &service, const QDBusMessage &message)
{
    if (m_backend) {
        m_backend->handleSniWatcherRegisterItem(service, message.service());
    }
}

void DockStatusNotifierWatcherAdaptor::RegisterStatusNotifierHost(const QString &service)
{
    Q_UNUSED(service);
    emit StatusNotifierHostRegistered();
}

// ────────────────────────── DockSniIconProvider ──────────────────────────

DockSniIconProvider::DockSniIconProvider(DockTopBarBackend *backend)
    : QQuickImageProvider(QQuickImageProvider::Image), m_backend(backend)
{
}

QImage DockSniIconProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    QString key = id;
    const int qPos = key.indexOf(QLatin1Char('?'));
    if (qPos >= 0) {
        key = key.left(qPos);
    }
    key = QUrl::fromPercentEncoding(key.toUtf8());

    QImage img = m_backend ? m_backend->sniPixmapForKey(key) : QImage();
    if (img.isNull()) {
        if (size) {
            *size = QSize();
        }
        return {};
    }
    if (requestedSize.isValid() && requestedSize.width() > 0 && requestedSize.height() > 0 &&
        (img.width() > requestedSize.width() || img.height() > requestedSize.height())) {
        img = img.scaled(requestedSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    }
    if (size) {
        *size = img.size();
    }
    return img;
}
