#include "taskbackend.h"
#include "dock_hyprland_capture.h"
#include "dock_hyprland_helper.h"
#include "plasma_wayland_manager.h"

#include <QDateTime>
#include <QMetaObject>
#include <QMutexLocker>
#include <QPointer>
#include <QThread>
#include <QTimer>
#include <QUrl>
#include <QtConcurrent/QtConcurrentRun>
#include <atomic>
#include <memory>
#include <utility>

#include <KPipeWire/PipeWireSourceStream>

void TaskBackend::acquireWindowStream(const QString &uuid)
{
    if (isPlasmaWaylandNativeActive()) {
        m_waylandManager->acquireWindowStream(uuid);
    }
}

void TaskBackend::releaseWindowStream(const QString &uuid)
{
    if (isPlasmaWaylandNativeActive()) {
        m_waylandManager->releaseWindowStream(uuid);
    }
}

void TaskBackend::releaseAllWindowStreams()
{
    if (isPlasmaWaylandNativeActive()) {
        m_waylandManager->releaseAllWindowStreams();
    }
}

QVariantMap TaskBackend::windowStreamInfo(const QString &uuid) const
{
    if (isPlasmaWaylandNativeActive()) {
        return m_waylandManager->windowStreamInfo(uuid);
    }
    return {};
}

static QImage prepareWindowThumbnailImage(const QImage &raw);

void TaskBackend::captureWindowSnapshot(const QString &uuid, bool forceRefresh)
{
    if (!windowThumbnailsAvailable() || uuid.isEmpty()) {
        return;
    }
    if (!forceRefresh) {
        QMutexLocker locker(&m_thumbCacheMutex);
        const qint64 lastMs = m_windowThumbTimestampMs.value(uuid, 0);
        if (lastMs > 0 && (QDateTime::currentMSecsSinceEpoch() - lastMs) < 900) {
            return;
        }
    }
    if (m_pendingSnapshotUuids.contains(uuid) || m_activeSnapshotUuids.contains(uuid)) {
        return;
    }

    constexpr int kMaxConcurrentSnapshots = 4;
    if (DockHyprlandHelper::isHyprlandActive() && DockHyprlandCapture::isSupported()) {
        if (m_activeSnapshotUuids.size() >= kMaxConcurrentSnapshots) {
            if (!m_hyprSnapshotQueue.contains(uuid)) {
                m_hyprSnapshotQueue.append(uuid);
            }
            return;
        }
        m_hyprSnapshotQueue.removeAll(uuid);
        const quint64 seq = m_snapshotRequestSeq.value(uuid, 0) + 1;
        m_snapshotRequestSeq.insert(uuid, seq);
        m_activeSnapshotUuids.insert(uuid);
        QPointer<TaskBackend> guard(this);
        (void)QtConcurrent::run([guard, uuid]() {
            const QImage raw = DockHyprlandCapture::captureWindow(uuid, 1200);
            const QImage prepared = prepareWindowThumbnailImage(raw);
            if (!guard) {
                return;
            }
            QMetaObject::invokeMethod(
                guard.data(),
                [guard, uuid, prepared]() {
                    if (!guard) {
                        return;
                    }
                    if (!prepared.isNull()) {
                        guard->onWorkerSnapshotCaptured(uuid, prepared);
                    } else {
                        guard->onWorkerSnapshotFailed(uuid);
                    }
                },
                Qt::QueuedConnection);
        });
        return;
    }

    if (m_pendingSnapshotUuids.size() + m_activeSnapshotUuids.size() >= kMaxConcurrentSnapshots) {
        return;
    }

    if (!screencastAvailable()) {
        return;
    }
    const quint64 seq = m_snapshotRequestSeq.value(uuid, 0) + 1;
    m_snapshotRequestSeq.insert(uuid, seq);
    m_pendingSnapshotUuids.insert(uuid);
    m_waylandManager->acquireWindowStream(uuid);

    QPointer<TaskBackend> guard(this);
    QTimer::singleShot(1800, this, [guard, uuid, seq]() {
        if (guard && guard->m_snapshotRequestSeq.value(uuid, 0) == seq) {
            guard->cancelPendingSnapshot(uuid);
        }
    });
}

static QImage prepareWindowThumbnailImage(const QImage &raw)
{
    if (raw.isNull() || raw.width() <= 0 || raw.height() <= 0) {
        return {};
    }
    QImage img = raw;
    // Reduz para snapshot leve (~360x240 máx.) mantendo nitidez em telas 4K @ 2x.
    if (img.width() > 360 || img.height() > 240) {
        img = img.scaled(360, 240, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    }
    if (img.format() != QImage::Format_ARGB32_Premultiplied) {
        img = img.convertToFormat(QImage::Format_ARGB32_Premultiplied);
    }

    // Rejeita frames completamente vazios/transparentes ou 100% pretos (ex.: buffer ainda não pintado).
    bool hasContent = false;
    const int stepX = qMax(1, img.width() / 8);
    const int stepY = qMax(1, img.height() / 8);
    for (int y = stepY / 2; y < img.height() && !hasContent; y += stepY) {
        const QRgb *line = reinterpret_cast<const QRgb *>(img.constScanLine(y));
        for (int x = stepX / 2; x < img.width(); x += stepX) {
            const QRgb px = line[x];
            if (qAlpha(px) > 20 && (qRed(px) + qGreen(px) + qBlue(px)) > 9) {
                hasContent = true;
                break;
            }
        }
    }
    return hasContent ? img : QImage{};
}

class DockSnapshotWorker : public QObject
{
  public:
    explicit DockSnapshotWorker(TaskBackend *backend) : m_backend(backend) {}

    void startStream(const QString &uuid, quint64 objectSerial)
    {
        stopStream(uuid);
        auto *stream = new PipeWireSourceStream(this);
        m_streams.insert(uuid, stream);
        stream->setAllowDmaBuf(false);
        stream->setMaxFramerate(Fraction{15, 1});
        stream->setUsageHint(PipeWireSourceStream::UsageHint::Render);

        QPointer<DockSnapshotWorker> selfGuard(this);
        auto done = std::make_shared<std::atomic_bool>(false);
        connect(stream, &PipeWireSourceStream::frameReceived, this,
                [selfGuard, uuid, done](const PipeWireFrame &frame) {
                    if (!selfGuard || !frame.dataFrame || done->load()) {
                        return;
                    }
                    const QImage raw = frame.dataFrame->toImage();
                    if (raw.isNull() || raw.width() <= 4 || raw.height() <= 4) {
                        return;
                    }
                    QImage prepared = prepareWindowThumbnailImage(raw);
                    if (prepared.isNull()) {
                        return;
                    }
                    done->store(true);
                    selfGuard->stopStream(uuid);
                    if (selfGuard->m_backend) {
                        QPointer<TaskBackend> backendGuard = selfGuard->m_backend;
                        QMetaObject::invokeMethod(
                            backendGuard.data(),
                            [backendGuard, uuid, prepared = std::move(prepared)]() {
                                if (backendGuard) {
                                    backendGuard->onWorkerSnapshotCaptured(uuid, prepared);
                                }
                            },
                            Qt::QueuedConnection);
                    }
                });

        if (!stream->createStream(objectSerial, 0)) {
            stopStream(uuid);
            if (m_backend) {
                QPointer<TaskBackend> backendGuard = m_backend;
                QMetaObject::invokeMethod(
                    backendGuard.data(),
                    [backendGuard, uuid]() {
                        if (backendGuard) {
                            backendGuard->onWorkerSnapshotFailed(uuid);
                        }
                    },
                    Qt::QueuedConnection);
            }
        } else {
            stream->setActive(true);
        }
    }

    void stopStream(const QString &uuid)
    {
        auto it = m_streams.find(uuid);
        if (it == m_streams.end()) {
            return;
        }
        QPointer<PipeWireSourceStream> stream = it.value();
        m_streams.erase(it);
        if (stream) {
            stream->setActive(false);
            stream->deleteLater();
        }
    }

    void stopAll()
    {
        const QList<QPointer<PipeWireSourceStream>> list = m_streams.values();
        m_streams.clear();
        for (const QPointer<PipeWireSourceStream> &stream : list) {
            if (stream) {
                stream->setActive(false);
                delete stream.data();
            }
        }
    }

  private:
    QPointer<TaskBackend> m_backend;
    QHash<QString, QPointer<PipeWireSourceStream>> m_streams;
};

void TaskBackend::ensureSnapshotWorker()
{
    if (m_snapshotThread && m_snapshotWorker) {
        return;
    }
    m_snapshotThread = new QThread(this);
    m_snapshotThread->setObjectName(QStringLiteral("AgildoDock-ThumbWorker"));
    m_snapshotWorker = new DockSnapshotWorker(this);
    m_snapshotWorker->moveToThread(m_snapshotThread);
    connect(m_snapshotThread, &QThread::finished, m_snapshotWorker, &QObject::deleteLater);
    m_snapshotThread->start();
}

void TaskBackend::shutdownSnapshotWorker()
{
    const QSet<QString> remaining = m_pendingSnapshotUuids + m_activeSnapshotUuids;
    m_pendingSnapshotUuids.clear();
    m_activeSnapshotUuids.clear();
    if (isPlasmaWaylandNativeActive()) {
        for (const QString &uuid : remaining) {
            m_waylandManager->releaseWindowStream(uuid);
        }
    }
    if (m_snapshotThread) {
        if (m_snapshotWorker && m_snapshotThread->isRunning()) {
            DockSnapshotWorker *worker = m_snapshotWorker;
            QMetaObject::invokeMethod(worker, [worker]() { worker->stopAll(); }, Qt::BlockingQueuedConnection);
        }
        m_snapshotThread->quit();
        m_snapshotThread->wait(1500);
        m_snapshotWorker = nullptr;
        m_snapshotThread = nullptr;
    }
}

void TaskBackend::startPendingSnapshotStream(const QString &uuid, quint32 nodeId, quint64 objectSerial)
{
    Q_UNUSED(nodeId);
    if (!m_pendingSnapshotUuids.remove(uuid)) {
        return;
    }
    if (m_activeSnapshotUuids.contains(uuid) || objectSerial == 0) {
        if (isPlasmaWaylandNativeActive()) {
            m_waylandManager->releaseWindowStream(uuid);
        }
        return;
    }

    ensureSnapshotWorker();
    m_activeSnapshotUuids.insert(uuid);
    DockSnapshotWorker *worker = m_snapshotWorker;
    QMetaObject::invokeMethod(
        worker, [worker, uuid, objectSerial]() { worker->startStream(uuid, objectSerial); }, Qt::QueuedConnection);
}

void TaskBackend::onWorkerSnapshotCaptured(const QString &uuid, const QImage &preparedImg)
{
    storePreparedWindowThumbnail(uuid, preparedImg);
    cancelPendingSnapshot(uuid);
    if (!m_hyprSnapshotQueue.isEmpty()) {
        const QString next = m_hyprSnapshotQueue.takeFirst();
        captureWindowSnapshot(next, true);
    }
}

void TaskBackend::onWorkerSnapshotFailed(const QString &uuid)
{
    cancelPendingSnapshot(uuid);
    if (!m_hyprSnapshotQueue.isEmpty()) {
        const QString next = m_hyprSnapshotQueue.takeFirst();
        captureWindowSnapshot(next, true);
    }
}

void TaskBackend::cancelPendingSnapshot(const QString &uuid)
{
    bool heldRef = m_pendingSnapshotUuids.remove(uuid);
    if (m_activeSnapshotUuids.remove(uuid)) {
        heldRef = true;
        if (m_snapshotWorker && m_snapshotThread && m_snapshotThread->isRunning()) {
            DockSnapshotWorker *worker = m_snapshotWorker;
            QMetaObject::invokeMethod(worker, [worker, uuid]() { worker->stopStream(uuid); }, Qt::QueuedConnection);
        }
    }
    if (heldRef && isPlasmaWaylandNativeActive()) {
        m_waylandManager->releaseWindowStream(uuid);
    }
}

void TaskBackend::storePreparedWindowThumbnail(const QString &uuid, const QImage &preparedImg)
{
    if (uuid.isEmpty() || preparedImg.isNull()) {
        return;
    }
    int rev = 0;
    QStringList evicted;
    {
        QMutexLocker locker(&m_thumbCacheMutex);
        m_windowThumbCache.insert(uuid, preparedImg);
        rev = m_windowThumbRev.value(uuid, 0) + 1;
        m_windowThumbRev.insert(uuid, rev);
        m_windowThumbTimestampMs.insert(uuid, QDateTime::currentMSecsSinceEpoch());
        m_windowThumbLru.removeAll(uuid);
        m_windowThumbLru.append(uuid);
        constexpr int kMaxCachedThumbs = 12;
        while (m_windowThumbLru.size() > kMaxCachedThumbs) {
            const QString oldest = m_windowThumbLru.takeFirst();
            m_windowThumbCache.remove(oldest);
            m_windowThumbRev.remove(oldest);
            m_windowThumbTimestampMs.remove(oldest);
            evicted.append(oldest);
        }
    }
    for (const QString &evictedId : std::as_const(evicted)) {
        if (!m_pendingSnapshotUuids.contains(evictedId)) {
            m_snapshotRequestSeq.remove(evictedId);
        }
    }
    emit windowThumbnailCached(uuid, rev);
}

void TaskBackend::cacheWindowThumbnail(const QString &uuid, const QVariant &imageVar)
{
    if (uuid.isEmpty()) {
        return;
    }
    const QImage prepared = prepareWindowThumbnailImage(imageVar.value<QImage>());
    if (prepared.isNull()) {
        return;
    }
    storePreparedWindowThumbnail(uuid, prepared);
}

bool TaskBackend::hasCachedThumbnail(const QString &uuid) const
{
    if (uuid.isEmpty()) {
        return false;
    }
    QMutexLocker locker(&m_thumbCacheMutex);
    return m_windowThumbCache.contains(uuid);
}

int TaskBackend::thumbnailRevision(const QString &uuid) const
{
    if (uuid.isEmpty()) {
        return 0;
    }
    QMutexLocker locker(&m_thumbCacheMutex);
    return m_windowThumbRev.value(uuid, 0);
}

QImage TaskBackend::cachedWindowThumbnail(const QString &uuid) const
{
    if (uuid.isEmpty()) {
        return {};
    }
    QMutexLocker locker(&m_thumbCacheMutex);
    return m_windowThumbCache.value(uuid);
}

void TaskBackend::evictWindowThumbnail(const QString &uuid)
{
    if (uuid.isEmpty()) {
        return;
    }
    {
        QMutexLocker locker(&m_thumbCacheMutex);
        m_windowThumbCache.remove(uuid);
        m_windowThumbRev.remove(uuid);
        m_windowThumbTimestampMs.remove(uuid);
        m_windowThumbLru.removeAll(uuid);
    }
    if (!m_pendingSnapshotUuids.contains(uuid)) {
        m_snapshotRequestSeq.remove(uuid);
    }
}

DockWindowThumbProvider::DockWindowThumbProvider(TaskBackend *backend)
    : QQuickImageProvider(QQuickImageProvider::Image), m_backend(backend)
{
}

QImage DockWindowThumbProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    QString uuid = id;
    const int qPos = uuid.indexOf(QLatin1Char('?'));
    if (qPos >= 0) {
        uuid = uuid.left(qPos);
    }
    uuid = QUrl::fromPercentEncoding(uuid.toUtf8());

    QImage img = m_backend ? m_backend->cachedWindowThumbnail(uuid) : QImage();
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
