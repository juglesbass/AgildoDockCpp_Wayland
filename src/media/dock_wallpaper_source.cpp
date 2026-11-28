#include "dock_wallpaper_source.h"
#include "dock_hyprland_helper.h"

#include <QCryptographicHash>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusVariant>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QHash>
#include <QImage>
#include <QImageReader>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaObject>
#include <QMutexLocker>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTextStream>
#include <QTimer>
#include <QUrl>
#include <QVariantMap>
#include <QtConcurrent/QtConcurrentRun>

#include <array>
#include <cmath>
#include <cstring>

#if defined(__GLIBC__)
#include <malloc.h>
#endif

namespace {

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

struct CachedWallpaperMeta {
    QString path;
    qint64 fileSize = -1;
    qint64 mtimeMs = -1;
    int natW = 0;
    int natH = 0;
    qreal bottomLuminance = 0.35;
    qreal topLuminance = 0.35;
    QColor accentIdle = QColor(QStringLiteral("#00E5FF"));
    QColor accentFocus = QColor(QStringLiteral("#00FFCC"));
    bool valid = false;
};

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
    if (obj.value(QStringLiteral("path")).toString() != path
        || obj.value(QStringLiteral("fileSize")).toInteger(-1) != fileSize
        || obj.value(QStringLiteral("mtimeMs")).toInteger(-1) != mtimeMs) {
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

QString stripCacheFilePath(const QString &path, qint64 fileSize, qint64 mtimeMs,
                           int rx, int ry, int rw, int rh, int maxW, int maxH)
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
    if (hdr.magic != kStripCacheMagic || hdr.version != kStripCacheVersion
        || hdr.width == 0 || hdr.width > 4096 || hdr.height == 0 || hdr.height > 4096
        || hdr.format != static_cast<quint32>(QImage::Format_RGB32)) {
        return {};
    }
    const quint64 expectedBytes = static_cast<quint64>(hdr.width) * static_cast<quint64>(hdr.height) * 4ull;
    if (hdr.byteCount != expectedBytes
        || f.size() != static_cast<qint64>(sizeof(hdr) + expectedBytes)) {
        return {};
    }

    QImage img(static_cast<int>(hdr.width), static_cast<int>(hdr.height), QImage::Format_RGB32);
    if (img.isNull()) {
        return {};
    }
    const qint64 rowBytes = static_cast<qint64>(hdr.width) * 4;
    if (img.bytesPerLine() == rowBytes) {
        if (f.read(reinterpret_cast<char *>(img.bits()), static_cast<qint64>(expectedBytes))
            != static_cast<qint64>(expectedBytes)) {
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
    const QImage rgb = (src.format() == QImage::Format_RGB32)
        ? src
        : src.convertToFormat(QImage::Format_RGB32);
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
    const QFileInfoList strips = dir.entryInfoList(
        {QStringLiteral("strip_*.dat")}, QDir::Files, QDir::Time);
    for (int i = 4; i < strips.size(); ++i) {
        QFile::remove(strips.at(i).absoluteFilePath());
    }
}

// Ficheiros que mudam quando o wallpaper muda. Nenhum e' obrigatorio; observa-se
// os que existirem. O QFileSystemWatcher perde o alvo quando a escrita e' feita
// por substituicao (escrever para .tmp e mudar o nome), por isso o caminho e'
// re-armado depois de cada disparo.
QStringList ficheirosDeEstado()
{
    const QString lar = QDir::homePath();
    return {
        lar + QStringLiteral("/.config/plasma-org.kde.plasma.desktop-appletsrc"),
        lar + QStringLiteral("/.local/state/caelestia/wallpaper/path.txt"),
        lar + QStringLiteral("/.config/waypaper/config.ini"),
        lar + QStringLiteral("/.config/hypr/hyprpaper.conf"),
    };
}

bool isKdePlasmaSession()
{
    if (DockHyprlandHelper::isHyprlandActive()) {
        return false;
    }
    return qgetenv("XDG_CURRENT_DESKTOP").toLower().contains("kde");
}

bool isPlasmaShellActive()
{
    if (!isKdePlasmaSession()) {
        return false;
    }
    if (auto *iface = QDBusConnection::sessionBus().interface()) {
        return iface->isServiceRegistered(QStringLiteral("org.kde.plasmashell"));
    }
    return true;
}

QString expandeTil(QString caminho)
{
    if (caminho.startsWith(QLatin1Char('~'))) {
        caminho.replace(0, 1, QDir::homePath());
    }
    return caminho;
}

QString resolveWallpaperFile(QString raw)
{
    raw = raw.trimmed();
    if (raw.startsWith(QLatin1Char('"')) && raw.endsWith(QLatin1Char('"')) && raw.size() >= 2) {
        raw = raw.mid(1, raw.size() - 2);
    }
    if (raw.startsWith(QLatin1String("file://"), Qt::CaseInsensitive)) {
        raw = QUrl(raw).toLocalFile();
    }
    raw = expandeTil(raw);
    if (raw.isEmpty()) {
        return {};
    }

    const QFileInfo fi(raw);
    if (fi.isFile()) {
        return fi.absoluteFilePath();
    }
    if (!fi.isDir()) {
        return {};
    }

    // Pacote de wallpaper do Plasma (pasta com contents/images_dark ou contents/images).
    const QStringList candidates = {
        raw + QStringLiteral("/contents/images_dark"),
        raw + QStringLiteral("/contents/images"),
        raw,
    };
    const QStringList filters = {
        QStringLiteral("*.png"),
        QStringLiteral("*.jpg"),
        QStringLiteral("*.jpeg"),
        QStringLiteral("*.webp"),
        QStringLiteral("*.avif"),
    };
    for (const QString &sub : candidates) {
        QDir dir(sub);
        if (!dir.exists()) {
            continue;
        }
        const QFileInfoList files = dir.entryInfoList(filters, QDir::Files, QDir::Size);
        if (!files.isEmpty()) {
            return files.first().absoluteFilePath();
        }
    }
    return {};
}

struct WallpaperAnalysisResult {
    qreal bottomLuminance = 0.35;
    qreal topLuminance = 0.35;
    QColor accentIdle = QColor(QStringLiteral("#00E5FF"));
    QColor accentFocus = QColor(QStringLiteral("#00FFCC"));
    bool valid = false;
};

WallpaperAnalysisResult computeWallpaperAnalysis(const QString &path)
{
    WallpaperAnalysisResult out;
    if (path.isEmpty()) {
        return out;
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

    const QImage rgb = thumb.format() == QImage::Format_ARGB32
        ? thumb
        : thumb.convertToFormat(QImage::Format_ARGB32);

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
        const QColor focus = QColor::fromHslF(static_cast<float>(hue), static_cast<float>(qMin(0.95, sat + 0.06)), 0.76f);
        if (idle.isValid() && focus.isValid()) {
            out.accentIdle = idle;
            out.accentFocus = focus;
        }
    }

    out.valid = true;
    return out;
}

} // namespace

DockWallpaperSource::DockWallpaperSource(QObject *parent)
    : QObject(parent)
{
    m_debounce = new QTimer(this);
    m_debounce->setSingleShot(true);
    m_debounce->setInterval(350);
    connect(m_debounce, &QTimer::timeout, this, &DockWallpaperSource::refresh);

    // Rede de seguranca: no Plasma (que ja emite wallpaperChanged + fs watcher) roda a cada 60s
    // de forma 100% assincrona; fora do Plasma captura trocas via `swww img` a cada 3s.
    m_safetyNet = new QTimer(this);
    m_safetyNet->setInterval(3000);
    connect(m_safetyNet, &QTimer::timeout, this, &DockWallpaperSource::refresh);
}

DockWallpaperSource::~DockWallpaperSource() = default;

QString DockWallpaperSource::currentImagePathThreadSafe() const
{
    QMutexLocker locker(&m_pathMutex);
    return m_imagePath;
}

void DockWallpaperSource::setOutputName(const QString &name)
{
    if (m_outputName == name) {
        return;
    }
    m_outputName = name;
    Q_EMIT outputNameChanged();
    if (m_active) {
        refresh();
    }
}

void DockWallpaperSource::onPlasmaWallpaperChanged(uint screenNum)
{
    Q_UNUSED(screenNum);
    if (!m_active) {
        return;
    }
    refresh();
    // Segunda checagem curta caso o Plasma conclua a troca de imagem logo após emitir o sinal.
    m_debounce->start();
}

void DockWallpaperSource::setActive(bool on)
{
    if (m_active == on) {
        return;
    }
    m_active = on;
    Q_EMIT activeChanged();

    if (!m_active) {
        m_safetyNet->stop();
        m_debounce->stop();
        delete m_watcher;
        m_watcher = nullptr;
        m_watchedFiles.clear();
        if (m_plasmaDbusConnected) {
            QDBusConnection::sessionBus().disconnect(
                QStringLiteral("org.kde.plasmashell"),
                QStringLiteral("/PlasmaShell"),
                QStringLiteral("org.kde.PlasmaShell"),
                QStringLiteral("wallpaperChanged"),
                this,
                SLOT(onPlasmaWallpaperChanged(uint)));
            m_plasmaDbusConnected = false;
        }
        // Devolve páginas do heap após o QML soltar a textura da lente.
        QTimer::singleShot(350, this, []() { trimHeapIfSupported(); });
        return;
    }

    m_watcher = new QFileSystemWatcher(this);
    connect(m_watcher, &QFileSystemWatcher::fileChanged, this, [this]() {
        m_debounce->start();
        // Re-armar tarde: quem escreveu pode ainda estar a substituir o ficheiro.
        QTimer::singleShot(400, this, &DockWallpaperSource::rearmWatcher);
    });
    if (isKdePlasmaSession() && !m_plasmaDbusConnected) {
        m_plasmaDbusConnected = QDBusConnection::sessionBus().connect(
            QStringLiteral("org.kde.plasmashell"),
            QStringLiteral("/PlasmaShell"),
            QStringLiteral("org.kde.PlasmaShell"),
            QStringLiteral("wallpaperChanged"),
            this,
            SLOT(onPlasmaWallpaperChanged(uint)));
    }
    rearmWatcher();
    m_safetyNet->setInterval(m_plasmaDbusConnected ? 60000 : 3000);
    m_safetyNet->start();

    // Pré-carrega imediatamente o caminho salvo em disco (appletsrc / hyprpaper / waypaper)
    // antes do roundtrip D-Bus/swww: com o cache de faixa da lente, o vidro líquido já nasce
    // refratando no primeiro quadro sem ficar fosco esperando o compositor responder.
    if (m_imagePath.isEmpty()) {
        const QString instantPath = isKdePlasmaSession()
            ? plasmaWallpaperFromConfig()
            : fallbackFromFiles();
        if (!instantPath.isEmpty()) {
            applyPath(instantPath);
        }
    }
    refresh();
}

void DockWallpaperSource::rearmWatcher()
{
    if (!m_watcher) {
        return;
    }
    for (const QString &f : ficheirosDeEstado()) {
        if (!QFile::exists(f) || m_watcher->files().contains(f)) {
            continue;
        }
        m_watcher->addPath(f);
    }
}

void DockWallpaperSource::refresh()
{
    if (!m_active) {
        return;
    }
    rearmWatcher();

    // No KDE Plasma com plasmashell ativo, consulta assincronamente via D-Bus (zero bloqueio na GUI).
    if (isPlasmaShellActive()) {
        queryPlasmaWallpaperAsync();
        return;
    }

    querySwww();
}

void DockWallpaperSource::querySwww()
{
    const QString exe = QStandardPaths::findExecutable(QStringLiteral("swww"));
    if (exe.isEmpty()) {
        applyPath(fallbackFromFiles());
        return;
    }

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this,
            [this, proc](int code, QProcess::ExitStatus) {
                const QString saida = QString::fromUtf8(proc->readAllStandardOutput());
                proc->deleteLater();
                QString achado = (code == 0) ? parseSwwwOutput(saida) : QString();
                if (achado.isEmpty()) {
                    achado = fallbackFromFiles();
                }
                applyPath(achado);
            });
    connect(proc, &QProcess::errorOccurred, this, [this, proc]() {
        proc->deleteLater();
        applyPath(fallbackFromFiles());
    });
    proc->start(exe, {QStringLiteral("query")});
}

// Uma linha por saida:
//   ": HDMI-A-1: 1920x1080, scale: 2, currently displaying: image: /caminho.jpg"
QString DockWallpaperSource::parseSwwwOutput(const QString &texto) const
{
    static const QRegularExpression re(
        QStringLiteral("^:?\\s*([^:]+):.*?image:\\s*(.+?)\\s*$"));

    QString primeira;
    const QStringList linhas = texto.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString &linha : linhas) {
        const QRegularExpressionMatch m = re.match(linha.trimmed());
        if (!m.hasMatch()) {
            continue;
        }
        const QString saida = m.captured(1).trimmed();
        const QString caminho = m.captured(2).trimmed();
        if (caminho.isEmpty()) {
            continue;
        }
        if (!m_outputName.isEmpty() && saida == m_outputName) {
            return caminho;
        }
        if (primeira.isEmpty()) {
            primeira = caminho;
        }
    }
    return primeira;
}

void DockWallpaperSource::queryPlasmaWallpaperAsync()
{
    if (m_plasmaQueryPending) {
        return;
    }
    m_plasmaQueryPending = true;

    QDBusMessage call = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.plasmashell"),
        QStringLiteral("/PlasmaShell"),
        QStringLiteral("org.kde.PlasmaShell"),
        QStringLiteral("wallpaper"));
    call.setArguments({static_cast<uint>(0)});

    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(call, 500), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
        m_plasmaQueryPending = false;
        const QDBusMessage reply = watcher->reply();
        watcher->deleteLater();

        if (!m_active) {
            return;
        }

        QString plasmaWall;
        if (reply.type() == QDBusMessage::ReplyMessage && !reply.arguments().isEmpty()) {
            const QVariant first = reply.arguments().constFirst();
            if (first.metaType().id() == QMetaType::QVariantMap) {
                plasmaWall = resolveWallpaperFile(first.toMap().value(QStringLiteral("Image")).toString());
            } else if (first.canConvert<QDBusArgument>()) {
                const auto arg = first.value<QDBusArgument>();
                if (arg.currentType() == QDBusArgument::MapType) {
                    QString foundImage;
                    arg.beginMap();
                    while (!arg.atEnd()) {
                        QString key;
                        QDBusVariant val;
                        arg.beginMapEntry();
                        arg >> key >> val;
                        arg.endMapEntry();
                        if (key == QLatin1String("Image")) {
                            foundImage = val.variant().toString();
                        }
                    }
                    arg.endMap();
                    if (!foundImage.isEmpty()) {
                        plasmaWall = resolveWallpaperFile(foundImage);
                    }
                }
            }
        }

        if (plasmaWall.isEmpty()) {
            plasmaWall = plasmaWallpaperFromConfig();
        }
        if (!plasmaWall.isEmpty()) {
            applyPath(plasmaWall);
        } else {
            querySwww();
        }
    });
}

QString DockWallpaperSource::plasmaWallpaperFromConfig() const
{
    const QString cfgPath = QDir::homePath()
        + QStringLiteral("/.config/plasma-org.kde.plasma.desktop-appletsrc");
    QFile f(cfgPath);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }

    static const QRegularExpression containmentRe(
        QStringLiteral("^\\[Containments\\]\\[(\\d+)\\]$"));
    static const QRegularExpression wallpaperGeneralRe(
        QStringLiteral("^\\[Containments\\]\\[(\\d+)\\]\\[Wallpaper\\]\\[[^\\]]+\\]\\[General\\]$"));

    QHash<QString, QString> containmentPlugin;
    QHash<QString, int> containmentScreen;
    QHash<QString, QString> containmentImage;

    QString currentContainment;
    bool inWallpaperGeneral = false;

    QTextStream ts(&f);
    while (!ts.atEnd()) {
        const QString linha = ts.readLine().trimmed();
        if (linha.isEmpty() || linha.startsWith(QLatin1Char('#'))) {
            continue;
        }
        if (linha.startsWith(QLatin1Char('['))) {
            currentContainment.clear();
            inWallpaperGeneral = false;

            const auto cm = containmentRe.match(linha);
            if (cm.hasMatch()) {
                currentContainment = cm.captured(1);
                continue;
            }
            const auto wm = wallpaperGeneralRe.match(linha);
            if (wm.hasMatch()) {
                currentContainment = wm.captured(1);
                inWallpaperGeneral = true;
            }
            continue;
        }
        if (currentContainment.isEmpty()) {
            continue;
        }
        const int eq = linha.indexOf(QLatin1Char('='));
        if (eq <= 0) {
            continue;
        }
        const QString key = linha.left(eq).trimmed();
        const QString val = linha.mid(eq + 1).trimmed();

        if (!inWallpaperGeneral) {
            if (key == QLatin1String("plugin")) {
                containmentPlugin.insert(currentContainment, val);
            } else if (key == QLatin1String("lastScreen")) {
                containmentScreen.insert(currentContainment, val.toInt());
            }
        } else if (key == QLatin1String("Image") && !val.isEmpty()) {
            const QString resolved = resolveWallpaperFile(val);
            if (!resolved.isEmpty()) {
                containmentImage.insert(currentContainment, resolved);
            }
        }
    }

    QString bestFallback;
    for (auto it = containmentImage.cbegin(), end = containmentImage.cend(); it != end; ++it) {
        const QString &cid = it.key();
        const QString plugin = containmentPlugin.value(cid);
        const bool isDesktop = plugin == QLatin1String("org.kde.plasma.folder")
            || plugin == QLatin1String("org.kde.desktopcontainment");
        if (isDesktop && containmentScreen.value(cid, -1) == 0) {
            return it.value();
        }
        if (isDesktop && bestFallback.isEmpty()) {
            bestFallback = it.value();
        }
    }
    if (!bestFallback.isEmpty()) {
        return bestFallback;
    }
    return containmentImage.isEmpty() ? QString() : containmentImage.constBegin().value();
}

QString DockWallpaperSource::fallbackFromFiles() const
{
    const QString lar = QDir::homePath();

    // 0. Se estiver no Plasma (sem swww ativo), consulta o arquivo de config sem bloquear D-Bus.
    if (isKdePlasmaSession()) {
        const QString plasmaWall = plasmaWallpaperFromConfig();
        if (!plasmaWall.isEmpty()) {
            return plasmaWall;
        }
    }

    // 1. Estado do caelestia: uma linha, so' o caminho.
    QFile estado(lar + QStringLiteral("/.local/state/caelestia/wallpaper/path.txt"));
    if (estado.open(QIODevice::ReadOnly | QIODevice::Text)) {
        const QString linha = QString::fromUtf8(estado.readLine()).trimmed();
        if (!linha.isEmpty() && QFile::exists(expandeTil(linha))) {
            return expandeTil(linha);
        }
    }

    // 2. waypaper: "wallpaper = ~/Pictures/..."
    QFile way(lar + QStringLiteral("/.config/waypaper/config.ini"));
    if (way.open(QIODevice::ReadOnly | QIODevice::Text)) {
        QTextStream ts(&way);
        while (!ts.atEnd()) {
            const QString linha = ts.readLine().trimmed();
            if (!linha.startsWith(QStringLiteral("wallpaper"))) {
                continue;
            }
            const int igual = linha.indexOf(QLatin1Char('='));
            if (igual < 0) {
                continue;
            }
            const QString caminho = expandeTil(linha.mid(igual + 1).trimmed());
            if (QFile::exists(caminho)) {
                return caminho;
            }
        }
    }

    // 3. hyprpaper: "wallpaper = HDMI-A-1,/caminho" ou "wallpaper = ,/caminho"
    QFile hp(lar + QStringLiteral("/.config/hypr/hyprpaper.conf"));
    if (hp.open(QIODevice::ReadOnly | QIODevice::Text)) {
        QTextStream ts(&hp);
        while (!ts.atEnd()) {
            const QString linha = ts.readLine().trimmed();
            if (!linha.startsWith(QStringLiteral("wallpaper"))) {
                continue;
            }
            const int igual = linha.indexOf(QLatin1Char('='));
            if (igual < 0) {
                continue;
            }
            QString resto = linha.mid(igual + 1).trimmed();
            const int virgula = resto.indexOf(QLatin1Char(','));
            if (virgula >= 0) {
                resto = resto.mid(virgula + 1).trimmed();
            }
            const QString caminho = expandeTil(resto);
            if (QFile::exists(caminho)) {
                return caminho;
            }
        }
    }

    return QString();
}

void DockWallpaperSource::applyPath(const QString &path)
{
    const QString limpo = path.trimmed();
    if (limpo == m_imagePath) {
        return;
    }
    const QFileInfo fi(limpo);
    if (!limpo.isEmpty() && !fi.exists()) {
        return;
    }
    {
        QMutexLocker locker(&m_pathMutex);
        m_imagePath = limpo;
    }
    m_imageSize = QSize();

    bool metaCacheHit = false;
    bool analysisUpdated = false;
    if (!limpo.isEmpty()) {
        const qint64 fSize = fi.size();
        const qint64 fMtime = fi.lastModified().toMSecsSinceEpoch();
        const CachedWallpaperMeta cached = loadCachedWallpaperMeta(limpo, fSize, fMtime);
        if (cached.valid) {
            metaCacheHit = true;
            m_imageSize = QSize(cached.natW, cached.natH);
            analysisUpdated = !qFuzzyCompare(m_dockStripLuminance + 1.0, cached.bottomLuminance + 1.0)
                || !qFuzzyCompare(m_topStripLuminance + 1.0, cached.topLuminance + 1.0)
                || m_accentColor != cached.accentIdle
                || m_accentFocusColor != cached.accentFocus;
            m_dockStripLuminance = cached.bottomLuminance;
            m_topStripLuminance = cached.topLuminance;
            m_accentColor = cached.accentIdle;
            m_accentFocusColor = cached.accentFocus;
        } else {
            QImageReader leitor(limpo);
            leitor.setAutoTransform(true);
            m_imageSize = leitor.size();
        }
    }
    ++m_revision;
    Q_EMIT imagePathChanged();
    if (analysisUpdated) {
        Q_EMIT analysisChanged();
    }

    if (!limpo.isEmpty() && !metaCacheHit) {
        // Adia levemente a análise 64x64 em wallpapers inéditos para que o recorte da lente
        // (DockWallpaperProvider) decodifique primeiro com 100% da CPU sem disputar I/O/libpng.
        const int targetRev = m_revision;
        QPointer<DockWallpaperSource> guard = this;
        QTimer::singleShot(180, this, [guard, limpo, targetRev]() {
            if (DockWallpaperSource *self = guard.data()) {
                if (self->m_revision == targetRev && self->m_active) {
                    self->analyzeWallpaperAsync(limpo, targetRev);
                }
            }
        });
    }
}

void DockWallpaperSource::analyzeWallpaperAsync(const QString &path, int rev)
{
    const QSize natSize = m_imageSize;
    QPointer<DockWallpaperSource> guard = this;
    (void)QtConcurrent::run([guard, path, rev, natSize]() {
        const WallpaperAnalysisResult res = computeWallpaperAnalysis(path);
        if (res.valid) {
            const QFileInfo fi(path);
            if (fi.exists() && natSize.isValid()) {
                CachedWallpaperMeta meta;
                meta.path = path;
                meta.fileSize = fi.size();
                meta.mtimeMs = fi.lastModified().toMSecsSinceEpoch();
                meta.natW = natSize.width();
                meta.natH = natSize.height();
                meta.bottomLuminance = res.bottomLuminance;
                meta.topLuminance = res.topLuminance;
                meta.accentIdle = res.accentIdle;
                meta.accentFocus = res.accentFocus;
                meta.valid = true;
                saveCachedWallpaperMeta(meta);
            }
        }
        DockWallpaperSource *self = guard.data();
        if (!self || !res.valid) {
            return;
        }
        QMetaObject::invokeMethod(
            self,
            [guard, res, rev]() {
                DockWallpaperSource *alvo = guard.data();
                if (!alvo || alvo->m_revision != rev) {
                    return;
                }
                const bool changed = !qFuzzyCompare(alvo->m_dockStripLuminance + 1.0, res.bottomLuminance + 1.0)
                    || !qFuzzyCompare(alvo->m_topStripLuminance + 1.0, res.topLuminance + 1.0)
                    || alvo->m_accentColor != res.accentIdle
                    || alvo->m_accentFocusColor != res.accentFocus;
                alvo->m_dockStripLuminance = res.bottomLuminance;
                alvo->m_topStripLuminance = res.topLuminance;
                alvo->m_accentColor = res.accentIdle;
                alvo->m_accentFocusColor = res.accentFocus;
                if (changed) {
                    Q_EMIT alvo->analysisChanged();
                }
            },
            Qt::QueuedConnection);
    });
}

// -----------------------------------------------------------------------------
// DockWallpaperProvider — recorte + escala direta em C++ (~0.6 MB vs ~144 MB)
// -----------------------------------------------------------------------------

DockWallpaperProvider::DockWallpaperProvider(DockWallpaperSource *source)
    : QQuickImageProvider(QQuickImageProvider::Image, QQmlImageProviderBase::ForceAsynchronousImageLoading)
    , m_source(source)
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
    const QString cachePath = stripCacheFilePath(
        path, fi.size(), fi.lastModified().toMSecsSinceEpoch(), rx, ry, rw, rh, maxW, maxH);
    const QImage cached = loadCachedStrip(cachePath);
    if (!cached.isNull()) {
        if (size) {
            *size = cached.size();
        }
        return cached;
    }

    QImageReader reader(path);
    reader.setAutoTransform(true);
    const QSize nat = reader.size();
    if (!nat.isValid() || nat.width() <= 0 || nat.height() <= 0) {
        return {};
    }

    const double scale = qMin(1.0, qMin(static_cast<double>(maxW) / nat.width(),
                                        static_cast<double>(maxH) / nat.height()));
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
        saveCachedStrip(cachePath, img);
    }
    trimHeapIfSupported();

    if (size && !img.isNull()) {
        *size = img.size();
    }
    return img;
}
