#include "dock_wallpaper_analyzer_p.h"
#include "dock_wallpaper_source.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>

#include <array>
#include <cmath>

#if defined(__GLIBC__)
#include <malloc.h>
#endif

namespace DockWallpaperAnalyzer
{

void trimHeapIfSupported()
{
#if defined(__GLIBC__)
    ::malloc_trim(0);
#endif
}

QString wallpaperCacheDir()
{
    QString base = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    if (base.isEmpty()) {
        base = QDir::homePath() + QStringLiteral("/.cache/agildodock");
    }
    return base + QStringLiteral("/wallpaper_lens");
}

CachedWallpaperMeta loadCachedWallpaperMeta(const QString &path, qint64 fileSize, qint64 mtimeMs)
{
    CachedWallpaperMeta out;
    QFile f(wallpaperCacheDir() + QStringLiteral("/meta.json"));
    if (!f.open(QIODevice::ReadOnly)) {
        return out;
    }
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    if (!doc.isObject()) {
        return out;
    }
    const QJsonObject obj = doc.object();
    if (obj.value(QStringLiteral("metaVersion")).toInt(0) != 2 ||
        obj.value(QStringLiteral("path")).toString() != path ||
        obj.value(QStringLiteral("fileSize")).toInteger(-1) != fileSize ||
        obj.value(QStringLiteral("mtimeMs")).toInteger(-1) != mtimeMs) {
        return out;
    }
    const int natW = obj.value(QStringLiteral("natW")).toInt(0);
    const int natH = obj.value(QStringLiteral("natH")).toInt(0);
    if (natW <= 0 || natH <= 0) {
        return out;
    }
    out.path = path;
    out.fileSize = fileSize;
    out.mtimeMs = mtimeMs;
    out.natW = natW;
    out.natH = natH;
    out.bottomLuminance = qBound(0.0, obj.value(QStringLiteral("bottomLum")).toDouble(0.35), 1.0);
    out.topLuminance = qBound(0.0, obj.value(QStringLiteral("topLum")).toDouble(0.35), 1.0);
    const QColor idle(obj.value(QStringLiteral("accentIdle")).toString());
    const QColor focus(obj.value(QStringLiteral("accentFocus")).toString());
    if (idle.isValid()) {
        out.accentIdle = idle;
    }
    if (focus.isValid()) {
        out.accentFocus = focus;
    }
    out.valid = true;
    return out;
}

void saveCachedWallpaperMeta(const CachedWallpaperMeta &meta)
{
    if (!meta.valid || meta.path.isEmpty() || meta.natW <= 0 || meta.natH <= 0) {
        return;
    }
    const QString dirPath = wallpaperCacheDir();
    QDir().mkpath(dirPath);

    QJsonObject obj;
    obj.insert(QStringLiteral("metaVersion"), 2);
    obj.insert(QStringLiteral("path"), meta.path);
    obj.insert(QStringLiteral("fileSize"), meta.fileSize);
    obj.insert(QStringLiteral("mtimeMs"), meta.mtimeMs);
    obj.insert(QStringLiteral("natW"), meta.natW);
    obj.insert(QStringLiteral("natH"), meta.natH);
    obj.insert(QStringLiteral("bottomLum"), meta.bottomLuminance);
    obj.insert(QStringLiteral("topLum"), meta.topLuminance);
    obj.insert(QStringLiteral("accentIdle"), meta.accentIdle.name(QColor::HexRgb));
    obj.insert(QStringLiteral("accentFocus"), meta.accentFocus.name(QColor::HexRgb));

    QSaveFile sf(dirPath + QStringLiteral("/meta.json"));
    if (!sf.open(QIODevice::WriteOnly)) {
        return;
    }
    sf.write(QJsonDocument(obj).toJson(QJsonDocument::Compact));
    sf.commit();
}

constexpr quint32 kStripCacheMagic = 0x41474C53u; // "AGLS"
constexpr quint32 kStripCacheVersion = 1u;

struct StripCacheHeader {
    quint32 magic = 0;
    quint32 version = 0;
    quint32 width = 0;
    quint32 height = 0;
    quint32 format = 0;
    quint32 byteCount = 0;
};

QString stripCacheFilePath(const QString &path, qint64 fileSize, qint64 mtimeMs, int rx, int ry, int rw, int rh,
                           int maxW, int maxH)
{
    const QString key = QStringLiteral("%1|%2|%3|%4,%5,%6,%7,%8,%9")
                            .arg(path)
                            .arg(fileSize)
                            .arg(mtimeMs)
                            .arg(rx)
                            .arg(ry)
                            .arg(rw)
                            .arg(rh)
                            .arg(maxW)
                            .arg(maxH);
    const QByteArray hash = QCryptographicHash::hash(key.toUtf8(), QCryptographicHash::Sha1).toHex().left(16);
    return wallpaperCacheDir() + QStringLiteral("/strip_") + QString::fromLatin1(hash) + QStringLiteral(".dat");
}

QImage loadCachedStrip(const QString &cachePath)
{
    QFile f(cachePath);
    if (!f.open(QIODevice::ReadOnly)) {
        return {};
    }
    StripCacheHeader hdr;
    if (f.read(reinterpret_cast<char *>(&hdr), sizeof(hdr)) != static_cast<qint64>(sizeof(hdr))) {
        return {};
    }
    if (hdr.magic != kStripCacheMagic || hdr.version != kStripCacheVersion || hdr.width == 0 || hdr.width > 4096 ||
        hdr.height == 0 || hdr.height > 4096 || hdr.format != static_cast<quint32>(QImage::Format_RGB32)) {
        return {};
    }
    const quint64 expectedBytes = static_cast<quint64>(hdr.width) * static_cast<quint64>(hdr.height) * 4ull;
    if (hdr.byteCount != expectedBytes || f.size() != static_cast<qint64>(sizeof(hdr) + expectedBytes)) {
        return {};
    }

    QImage img(static_cast<int>(hdr.width), static_cast<int>(hdr.height), QImage::Format_RGB32);
    if (img.isNull()) {
        return {};
    }
    const qint64 rowBytes = static_cast<qint64>(hdr.width) * 4;
    if (img.bytesPerLine() == rowBytes) {
        if (f.read(reinterpret_cast<char *>(img.bits()), static_cast<qint64>(expectedBytes)) !=
            static_cast<qint64>(expectedBytes)) {
            return {};
        }
    } else {
        for (int y = 0; y < img.height(); ++y) {
            if (f.read(reinterpret_cast<char *>(img.scanLine(y)), rowBytes) != rowBytes) {
                return {};
            }
        }
    }
    return img;
}

void saveCachedStrip(const QString &cachePath, const QImage &src)
{
    if (src.isNull() || src.width() <= 0 || src.height() <= 0 || src.width() > 4096 || src.height() > 4096) {
        return;
    }
    const QImage rgb = (src.format() == QImage::Format_RGB32) ? src : src.convertToFormat(QImage::Format_RGB32);
    if (rgb.isNull()) {
        return;
    }

    const QString dirPath = wallpaperCacheDir();
    QDir().mkpath(dirPath);

    const quint32 rowBytes = static_cast<quint32>(rgb.width()) * 4u;
    const quint32 totalBytes = rowBytes * static_cast<quint32>(rgb.height());

    StripCacheHeader hdr;
    hdr.magic = kStripCacheMagic;
    hdr.version = kStripCacheVersion;
    hdr.width = static_cast<quint32>(rgb.width());
    hdr.height = static_cast<quint32>(rgb.height());
    hdr.format = static_cast<quint32>(QImage::Format_RGB32);
    hdr.byteCount = totalBytes;

    QSaveFile sf(cachePath);
    if (!sf.open(QIODevice::WriteOnly)) {
        return;
    }
    sf.write(reinterpret_cast<const char *>(&hdr), sizeof(hdr));
    if (rgb.bytesPerLine() == static_cast<int>(rowBytes)) {
        sf.write(reinterpret_cast<const char *>(rgb.constBits()), static_cast<qint64>(totalBytes));
    } else {
        for (int y = 0; y < rgb.height(); ++y) {
            sf.write(reinterpret_cast<const char *>(rgb.constScanLine(y)), static_cast<qint64>(rowBytes));
        }
    }
    sf.commit();

    // Mantém no máximo 4 faixas em cache (1 por borda da doca), removendo as mais antigas.
    QDir dir(dirPath);
    const QFileInfoList strips = dir.entryInfoList({QStringLiteral("strip_*.dat")}, QDir::Files, QDir::Time);
    for (int i = 4; i < strips.size(); ++i) {
        QFile::remove(strips.at(i).absoluteFilePath());
    }
}

WallpaperAnalysisResult computeWallpaperAnalysis(const QString &path)
{
    WallpaperAnalysisResult out;
    if (path.isEmpty()) {
        return out;
    }

    if (QImageReader::allocationLimit() > 0 && QImageReader::allocationLimit() < 1024) {
        QImageReader::setAllocationLimit(1024);
    }
    QImageReader reader(path);
    reader.setAutoTransform(true);
    const QSize nat = reader.size();
    if (!nat.isValid() || nat.width() <= 0 || nat.height() <= 0) {
        return out;
    }

    // Amostra minima 64x64 (~16 KB RAM): libjpeg escala por IDCT sem alocar imagem 4K/6K.
    reader.setScaledSize(QSize(64, 64));
    const QImage thumb = reader.read();
    trimHeapIfSupported();
    if (thumb.isNull()) {
        return out;
    }

    const QImage rgb = thumb.format() == QImage::Format_ARGB32 ? thumb : thumb.convertToFormat(QImage::Format_ARGB32);

    const int w = rgb.width();
    const int h = rgb.height();
    const int stripY0 = qMax(0, static_cast<int>(std::floor(h * 0.80)));
    const int topY1 = qMax(1, static_cast<int>(std::ceil(h * 0.12)));

    double lumSum = 0.0;
    int lumCount = 0;
    double topLumSum = 0.0;
    int topLumCount = 0;

    constexpr int kHueBins = 24;
    std::array<double, kHueBins> binWeight{};
    std::array<double, kHueBins> binHueX{};
    std::array<double, kHueBins> binHueY{};
    std::array<double, kHueBins> binSatSum{};

    for (int y = 0; y < h; ++y) {
        const auto *line = reinterpret_cast<const QRgb *>(rgb.constScanLine(y));
        for (int x = 0; x < w; ++x) {
            const QColor c = QColor::fromRgb(line[x]);
            const double r = c.redF();
            const double g = c.greenF();
            const double b = c.blueF();

            const double pixelLum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
            if (y >= stripY0) {
                lumSum += pixelLum;
                ++lumCount;
            }
            if (y < topY1) {
                topLumSum += pixelLum;
                ++topLumCount;
            }

            float hf = 0.0f, sf = 0.0f, lf = 0.0f;
            c.getHslF(&hf, &sf, &lf);
            if (hf < 0.0f || sf < 0.18f || lf < 0.10f || lf > 0.90f) {
                continue;
            }
            const double satW = std::pow(static_cast<double>(sf), 1.6);
            const double lightW = 1.0 - std::abs(static_cast<double>(lf) - 0.52) * 1.4;
            const double weight = satW * qMax(0.15, lightW);
            const int bin = qBound(0, static_cast<int>(hf * kHueBins) % kHueBins, kHueBins - 1);
            const double rad = static_cast<double>(hf) * 2.0 * M_PI;
            binWeight[bin] += weight;
            binHueX[bin] += std::cos(rad) * weight;
            binHueY[bin] += std::sin(rad) * weight;
            binSatSum[bin] += static_cast<double>(sf) * weight;
        }
    }

    if (lumCount > 0) {
        out.bottomLuminance = qBound(0.0, lumSum / static_cast<double>(lumCount), 1.0);
    }
    if (topLumCount > 0) {
        out.topLuminance = qBound(0.0, topLumSum / static_cast<double>(topLumCount), 1.0);
    }

    int bestBin = -1;
    double bestWeight = 0.0;
    for (int i = 0; i < kHueBins; ++i) {
        if (binWeight[i] > bestWeight) {
            bestWeight = binWeight[i];
            bestBin = i;
        }
    }

    if (bestBin >= 0 && bestWeight > 1.5) {
        double avgAngle = std::atan2(binHueY[bestBin], binHueX[bestBin]);
        if (avgAngle < 0.0) {
            avgAngle += 2.0 * M_PI;
        }
        const qreal hue = qBound(0.0, avgAngle / (2.0 * M_PI), 1.0);
        const qreal sat = qBound(0.60, binSatSum[bestBin] / bestWeight, 0.90);
        // Luminosidade vibrante e consistente para indicadores e botões com texto escuro (#14161B).
        const QColor idle = QColor::fromHslF(static_cast<float>(hue), static_cast<float>(sat), 0.64f);
        const QColor focus =
            QColor::fromHslF(static_cast<float>(hue), static_cast<float>(qMin(0.95, sat + 0.06)), 0.76f);
        if (idle.isValid() && focus.isValid()) {
            out.accentIdle = idle;
            out.accentFocus = focus;
        }
    } else {
        // Wallpaper monocromático/acinzentado: usa prata/grafite neutro em vez de cair no ciano padrão.
        out.accentIdle = QColor(QStringLiteral("#B4BCC8"));
        out.accentFocus = QColor(QStringLiteral("#E2E7EE"));
    }

    out.valid = true;
    return out;
}

} // namespace DockWallpaperAnalyzer

// -----------------------------------------------------------------------------
// DockWallpaperProvider — recorte + escala direta em C++ (~0.6 MB vs ~144 MB)
// -----------------------------------------------------------------------------

DockWallpaperProvider::DockWallpaperProvider(DockWallpaperSource *source)
    : QQuickImageProvider(QQuickImageProvider::Image, QQmlImageProviderBase::ForceAsynchronousImageLoading),
      m_source(source)
{
}

QImage DockWallpaperProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    Q_UNUSED(requestedSize);
    if (!m_source) {
        return {};
    }

    // Formato: rx,ry,rw,rh,maxW,maxH,rev
    const QStringList parts = id.split(QLatin1Char(','));
    if (parts.size() < 6) {
        return {};
    }

    const int rx = parts[0].toInt();
    const int ry = parts[1].toInt();
    const int rw = parts[2].toInt();
    const int rh = parts[3].toInt();
    const int maxW = qBound(640, parts[4].toInt(), 2560);
    const int maxH = qBound(360, parts[5].toInt(), 1440);
    if (rw <= 0 || rh <= 0) {
        return {};
    }

    const QString path = m_source->currentImagePathThreadSafe();
    const QFileInfo fi(path);
    if (path.isEmpty() || !fi.exists()) {
        return {};
    }

    // Cache em disco da faixa já recortada (~1 ms vs ~520-1000 ms decodificando PNG 8K).
    const QString cachePath = DockWallpaperAnalyzer::stripCacheFilePath(
        path, fi.size(), fi.lastModified().toMSecsSinceEpoch(), rx, ry, rw, rh, maxW, maxH);
    const QImage cached = DockWallpaperAnalyzer::loadCachedStrip(cachePath);
    if (!cached.isNull()) {
        if (size) {
            *size = cached.size();
        }
        return cached;
    }

    if (QImageReader::allocationLimit() > 0 && QImageReader::allocationLimit() < 1024) {
        QImageReader::setAllocationLimit(1024);
    }
    QImageReader reader(path);
    reader.setAutoTransform(true);
    const QSize nat = reader.size();
    if (!nat.isValid() || nat.width() <= 0 || nat.height() <= 0) {
        return {};
    }

    const double scale =
        qMin(1.0, qMin(static_cast<double>(maxW) / nat.width(), static_cast<double>(maxH) / nat.height()));
    const QSize scaledNat(qMax(16, static_cast<int>(std::lround(nat.width() * scale))),
                          qMax(16, static_cast<int>(std::lround(nat.height() * scale))));

    const int sx = qBound(0, static_cast<int>(std::floor(rx * scale)), scaledNat.width() - 1);
    const int sy = qBound(0, static_cast<int>(std::floor(ry * scale)), scaledNat.height() - 1);
    const int sw = qBound(1, static_cast<int>(std::ceil(rw * scale)), scaledNat.width() - sx);
    const int sh = qBound(1, static_cast<int>(std::ceil(rh * scale)), scaledNat.height() - sy);

    reader.setScaledSize(scaledNat);
    reader.setScaledClipRect(QRect(sx, sy, sw, sh));
    QImage img = reader.read();
    if (!img.isNull()) {
        if (img.format() != QImage::Format_RGB32) {
            img = img.convertToFormat(QImage::Format_RGB32);
        }
        DockWallpaperAnalyzer::saveCachedStrip(cachePath, img);
    }
    DockWallpaperAnalyzer::trimHeapIfSupported();

    if (size && !img.isNull()) {
        *size = img.size();
    }
    return img;
}
