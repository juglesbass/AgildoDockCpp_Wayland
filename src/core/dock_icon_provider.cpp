#include "dock_icon_provider.h"

#include <QCache>
#include <QColor>
#include <QFile>
#include <QGuiApplication>
#include <QIcon>
#include <QImageReader>
#include <QMutex>
#include <QMutexLocker>
#include <QPainter>
#include <QPixmap>
#include <QUrl>
#include <QUrlQuery>
#include <QtGlobal>

namespace
{

// Cache em memória de ícones já rasterizados na resolução física exata (~24 MiB ≈ 350 ícones 128×128),
// eliminando redecodificação síncrona de SVG/PNG e reescala SmoothTransformation durante a rolagem
// do Menu de Aplicativos e reaberturas. Invalidado por DockIconProvider::clearCache() ao trocar tema.
QMutex s_iconCacheMutex;
QCache<QString, QImage> s_iconCache(24 * 1024);

QImage fitCenteredSquare(const QImage &src, int targetPx)
{
    if (src.isNull() || targetPx <= 0) {
        return {};
    }

    QImage img = (src.format() == QImage::Format_ARGB32_Premultiplied)
                     ? src
                     : src.convertToFormat(QImage::Format_ARGB32_Premultiplied);
    img.setDevicePixelRatio(1.0);

    if (img.width() == targetPx && img.height() == targetPx) {
        return img;
    }

    if (img.width() != targetPx || img.height() != targetPx) {
        const QSize fitted = img.size().scaled(targetPx, targetPx, Qt::KeepAspectRatio);
        if (fitted != img.size() && fitted.width() > 0 && fitted.height() > 0) {
            img = img.scaled(fitted, Qt::KeepAspectRatio, Qt::SmoothTransformation);
        }
    }

    QImage canvas(targetPx, targetPx, QImage::Format_ARGB32_Premultiplied);
    canvas.fill(Qt::transparent);
    QPainter p(&canvas);
    p.setRenderHint(QPainter::SmoothPixmapTransform, true);
    const int dx = (targetPx - img.width()) / 2;
    const int dy = (targetPx - img.height()) / 2;
    p.drawImage(dx, dy, img);
    return canvas;
}

QImage loadLocalOrResourceImage(const QString &path, int targetPx)
{
    if (path.isEmpty() || !QFile::exists(path)) {
        return {};
    }

    QImageReader reader(path);
    reader.setAutoTransform(true);
    const QSize native = reader.size();
    if (native.isValid() && native.width() > 0 && native.height() > 0) {
        const QSize scaled = native.scaled(targetPx, targetPx, Qt::KeepAspectRatio);
        if (scaled.width() > 0 && scaled.height() > 0) {
            reader.setScaledSize(scaled);
        }
    }

    QImage img = reader.read();
    if (!img.isNull()) {
        return fitCenteredSquare(img, targetPx);
    }

    const QIcon directIcon(path);
    if (!directIcon.isNull()) {
        return fitCenteredSquare(directIcon.pixmap(QSize(targetPx, targetPx), 1.0).toImage(), targetPx);
    }
    return {};
}

} // namespace

DockIconProvider::DockIconProvider() : QQuickImageProvider(QQuickImageProvider::Image) {}

void DockIconProvider::clearCache()
{
    QMutexLocker locker(&s_iconCacheMutex);
    s_iconCache.clear();
}

QImage DockIconProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    const int reqMax = qMax(requestedSize.width(), requestedSize.height());
    const int targetPx = qBound(32, reqMax > 0 ? reqMax : 128, 512);
    const QString cacheKey = id + QLatin1Char('#') + QString::number(targetPx);
    {
        QMutexLocker locker(&s_iconCacheMutex);
        if (const QImage *cached = s_iconCache.object(cacheKey)) {
            if (size) {
                *size = cached->size();
            }
            return *cached;
        }
    }

    QString rawSource = id;
    QString monoColor;
    qreal effectiveDpr = qGuiApp ? qGuiApp->devicePixelRatio() : 1.0;
    const qsizetype qIdx = id.indexOf(QLatin1Char('?'));
    if (qIdx >= 0) {
        rawSource = id.left(qIdx);
        const QUrlQuery query(id.mid(qIdx + 1));
        monoColor = QUrl::fromPercentEncoding(query.queryItemValue(QStringLiteral("mono"), QUrl::FullyEncoded).toUtf8())
                        .trimmed();
        bool dprOk = false;
        const qreal parsedDpr = query.queryItemValue(QStringLiteral("dpr")).toDouble(&dprOk);
        if (dprOk && parsedDpr > 0.0) {
            effectiveDpr = parsedDpr;
        }
    }
    effectiveDpr = qBound<qreal>(1.0, effectiveDpr, 4.0);

    QString source = QUrl::fromPercentEncoding(rawSource.toUtf8()).trimmed();
    QImage result;

    if (source.startsWith(QLatin1String("file://"))) {
        const QString localPath = QUrl(source).toLocalFile();
        result = loadLocalOrResourceImage(localPath, targetPx);
    } else if (source.startsWith(QLatin1String("qrc:/"))) {
        result = loadLocalOrResourceImage(source.mid(3), targetPx);
    } else if (source.startsWith(QLatin1String(":/")) || source.startsWith(QLatin1Char('/'))) {
        result = loadLocalOrResourceImage(source, targetPx);
    }

    if (result.isNull() && !source.isEmpty()) {
        QIcon themeIcon = QIcon::fromTheme(source);
        if (themeIcon.isNull() && (source.endsWith(QLatin1String(".png"), Qt::CaseInsensitive) ||
                                   source.endsWith(QLatin1String(".svg"), Qt::CaseInsensitive) ||
                                   source.endsWith(QLatin1String(".xpm"), Qt::CaseInsensitive))) {
            result = loadLocalOrResourceImage(QStringLiteral("/usr/share/pixmaps/") + source, targetPx);
            if (result.isNull()) {
                themeIcon = QIcon::fromTheme(source.left(source.lastIndexOf(QLatin1Char('.'))));
            }
        }
        if (result.isNull() && themeIcon.isNull() && source == QLatin1String("org.agildosoft.agildodock")) {
            result = loadLocalOrResourceImage(QStringLiteral(":/icons/org.agildosoft.agildodock.svg"), targetPx);
        }
        if (result.isNull() && themeIcon.isNull()) {
            themeIcon = QIcon::fromTheme(QStringLiteral("application-x-executable"));
        }
        if (result.isNull() && !themeIcon.isNull()) {
            const int logicalPx = qMax(16, qRound(targetPx / effectiveDpr));
            QPixmap pm = themeIcon.pixmap(QSize(logicalPx, logicalPx), effectiveDpr);
            if (pm.isNull() || (pm.width() < targetPx && pm.height() < targetPx)) {
                const QPixmap hiPm = themeIcon.pixmap(QSize(targetPx, targetPx), 1.0);
                if (!hiPm.isNull() && (pm.isNull() || hiPm.width() > pm.width() || hiPm.height() > pm.height())) {
                    pm = hiPm;
                }
            }
            if (!pm.isNull()) {
                QImage themeImg = pm.toImage();
                themeImg.setDevicePixelRatio(1.0);
                result = fitCenteredSquare(themeImg, targetPx);
            }
        }
    }

    if (result.isNull()) {
        result = QImage(targetPx, targetPx, QImage::Format_ARGB32_Premultiplied);
        result.fill(Qt::transparent);
    }

    if (!monoColor.isEmpty() && QColor::isValidColorName(monoColor)) {
        // Tinting monocromático preservando luminância e detalhes internos (estilo macOS Tinted Icons),
        // em vez de CompositionMode_SourceIn que transformava ícones coloridos em blocos sólidos.
        const QColor tint(monoColor);
        const double tr = tint.redF();
        const double tg = tint.greenF();
        const double tb = tint.blueF();
        QImage argb =
            (result.format() == QImage::Format_ARGB32) ? result : result.convertToFormat(QImage::Format_ARGB32);
        for (int y = 0; y < argb.height(); ++y) {
            auto *row = reinterpret_cast<QRgb *>(argb.scanLine(y));
            for (int x = 0; x < argb.width(); ++x) {
                const QRgb px = row[x];
                const int a = qAlpha(px);
                if (a == 0) {
                    continue;
                }
                const double luma = (0.299 * qRed(px) + 0.587 * qGreen(px) + 0.114 * qBlue(px)) / 255.0;
                // Curva suave de contraste para destacar glifos/bordas internos do ícone
                const double tone = qBound(0.0, 0.18 + 0.82 * luma, 1.0);
                const double hi = qBound(0.0, (luma - 0.68) * 1.4, 0.45);
                const int outR = qBound(0, qRound((tr * tone * (1.0 - hi) + hi) * 255.0), 255);
                const int outG = qBound(0, qRound((tg * tone * (1.0 - hi) + hi) * 255.0), 255);
                const int outB = qBound(0, qRound((tb * tone * (1.0 - hi) + hi) * 255.0), 255);
                row[x] = qRgba(outR, outG, outB, a);
            }
        }
        result = argb.convertToFormat(QImage::Format_ARGB32_Premultiplied);
    }

    result.setDevicePixelRatio(1.0);
    {
        const int costKiB = qMax(1, static_cast<int>((result.sizeInBytes() + 1023) / 1024));
        QMutexLocker locker(&s_iconCacheMutex);
        s_iconCache.insert(cacheKey, new QImage(result), costKiB);
    }
    if (size) {
        *size = result.size();
    }
    return result;
}
