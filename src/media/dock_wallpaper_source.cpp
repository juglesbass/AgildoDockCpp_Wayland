#include "dock_wallpaper_source.h"
#include "dock_hyprland_helper.h"
#include "dock_wallpaper_analyzer_p.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusVariant>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QImageReader>
#include <QMetaObject>
#include <QMutexLocker>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTextStream>
#include <QTimer>
#include <QUrl>
#include <QtConcurrent/QtConcurrentRun>

namespace
{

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

QStringList swwwCacheDirs()
{
    const QString cacheHome =
        qEnvironmentVariable("XDG_CACHE_HOME", QDir::homePath() + QStringLiteral("/.cache"));
    QStringList dirs;
    const QString awwwRoot = cacheHome + QStringLiteral("/awww");
    if (QFileInfo::exists(awwwRoot)) {
        dirs << awwwRoot;
        const QStringList subdirs = QDir(awwwRoot).entryList(QDir::Dirs | QDir::NoDotAndDotDot);
        for (const QString &sub : subdirs) {
            dirs << (awwwRoot + QLatin1Char('/') + sub);
        }
    }
    const QString swwwRoot = cacheHome + QStringLiteral("/swww");
    if (QFileInfo::exists(swwwRoot)) {
        dirs << swwwRoot;
    }
    return dirs;
}

QString parseSwwwCacheFile(const QString &filePath)
{
    QFile f(filePath);
    if (!f.open(QIODevice::ReadOnly)) {
        return QString();
    }
    const QByteArray raw = f.read(16384);
    const QList<QByteArray> parts = raw.split('\0');
    for (int i = parts.size() - 1; i >= 0; --i) {
        const QString candidate = QString::fromUtf8(parts.at(i)).trimmed();
        if (candidate.startsWith(QLatin1Char('/')) && QFileInfo::exists(candidate)) {
            return candidate;
        }
    }
    return QString();
}

QString readSwwwCacheWallpaper(const QString &outputName)
{
    const QStringList dirs = swwwCacheDirs();
    qint64 bestOutputMtime = -1;
    QString bestOutputWall;
    qint64 bestFallbackMtime = -1;
    QString bestFallbackWall;

    for (const QString &dirPath : dirs) {
        QDir dir(dirPath);
        if (!outputName.isEmpty()) {
            const QString direct = dir.filePath(outputName);
            const QFileInfo directInfo(direct);
            if (directInfo.exists() && directInfo.isFile()) {
                const QString found = parseSwwwCacheFile(direct);
                const qint64 mtime = directInfo.lastModified().toMSecsSinceEpoch();
                if (!found.isEmpty() && (bestOutputWall.isEmpty() || mtime > bestOutputMtime)) {
                    bestOutputMtime = mtime;
                    bestOutputWall = found;
                }
            }
        }
        const QFileInfoList entries = dir.entryInfoList(QDir::Files | QDir::NoDotAndDotDot, QDir::Time);
        for (const QFileInfo &fi : entries) {
            const QString found = parseSwwwCacheFile(fi.filePath());
            if (!found.isEmpty()) {
                const qint64 mtime = fi.lastModified().toMSecsSinceEpoch();
                if (bestFallbackWall.isEmpty() || mtime > bestFallbackMtime) {
                    bestFallbackMtime = mtime;
                    bestFallbackWall = found;
                }
                break;
            }
        }
    }
    return !bestOutputWall.isEmpty() ? bestOutputWall : bestFallbackWall;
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
        QStringLiteral("*.png"),  QStringLiteral("*.jpg"),  QStringLiteral("*.jpeg"),
        QStringLiteral("*.webp"), QStringLiteral("*.avif"),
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

} // namespace

DockWallpaperSource::DockWallpaperSource(QObject *parent) : QObject(parent)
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
                QStringLiteral("org.kde.plasmashell"), QStringLiteral("/PlasmaShell"),
                QStringLiteral("org.kde.PlasmaShell"), QStringLiteral("wallpaperChanged"), this,
                SLOT(onPlasmaWallpaperChanged(uint)));
            m_plasmaDbusConnected = false;
        }
        // Devolve páginas do heap após o QML soltar a textura da lente.
        QTimer::singleShot(350, this, []() { DockWallpaperAnalyzer::trimHeapIfSupported(); });
        return;
    }

    m_watcher = new QFileSystemWatcher(this);
    auto onWatchTriggered = [this]() {
        m_debounce->start();
        // Re-armar tarde: quem escreveu pode ainda estar a substituir o ficheiro.
        QTimer::singleShot(400, this, &DockWallpaperSource::rearmWatcher);
    };
    connect(m_watcher, &QFileSystemWatcher::fileChanged, this, onWatchTriggered);
    connect(m_watcher, &QFileSystemWatcher::directoryChanged, this, onWatchTriggered);
    if (isKdePlasmaSession() && !m_plasmaDbusConnected) {
        m_plasmaDbusConnected = QDBusConnection::sessionBus().connect(
            QStringLiteral("org.kde.plasmashell"), QStringLiteral("/PlasmaShell"),
            QStringLiteral("org.kde.PlasmaShell"), QStringLiteral("wallpaperChanged"), this,
            SLOT(onPlasmaWallpaperChanged(uint)));
    }
    rearmWatcher();
    const bool hasInotifyTargets = !m_watcher->files().isEmpty() || !m_watcher->directories().isEmpty();
    if (m_plasmaDbusConnected) {
        m_safetyNet->setInterval(60000);
        m_safetyNet->start();
    } else if (hasInotifyTargets) {
        m_safetyNet->stop();
    } else {
        m_safetyNet->setInterval(3000);
        m_safetyNet->start();
    }

    // Pré-carrega imediatamente o caminho salvo em disco (appletsrc / hyprpaper / waypaper)
    // antes do roundtrip D-Bus/swww: com o cache de faixa da lente, o vidro líquido já nasce
    // refratando no primeiro quadro sem ficar fosco esperando o compositor responder.
    if (m_imagePath.isEmpty()) {
        const QString instantPath = isKdePlasmaSession() ? plasmaWallpaperFromConfig() : fallbackFromFiles();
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
        if (QFile::exists(f) && !m_watcher->files().contains(f)) {
            m_watcher->addPath(f);
        }
    }
    for (const QString &dirPath : swwwCacheDirs()) {
        if (!m_watcher->directories().contains(dirPath)) {
            m_watcher->addPath(dirPath);
        }
        const QStringList entries = QDir(dirPath).entryList(QDir::Files | QDir::NoDotAndDotDot);
        for (const QString &name : entries) {
            const QString fp = QDir(dirPath).filePath(name);
            if (QFile::exists(fp) && !m_watcher->files().contains(fp)) {
                m_watcher->addPath(fp);
            }
        }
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
    const QString cachedWall = readSwwwCacheWallpaper(m_outputName);
    if (!cachedWall.isEmpty()) {
        applyPath(cachedWall);
        return;
    }

    QString exe = QStandardPaths::findExecutable(QStringLiteral("awww"));
    if (exe.isEmpty()) {
        exe = QStandardPaths::findExecutable(QStringLiteral("swww"));
    }
    if (exe.isEmpty()) {
        applyPath(fallbackFromFiles());
        return;
    }

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int code, QProcess::ExitStatus) {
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
    static const QRegularExpression re(QStringLiteral("^:?\\s*([^:]+):.*?image:\\s*(.+?)\\s*$"));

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

    QDBusMessage call =
        QDBusMessage::createMethodCall(QStringLiteral("org.kde.plasmashell"), QStringLiteral("/PlasmaShell"),
                                       QStringLiteral("org.kde.PlasmaShell"), QStringLiteral("wallpaper"));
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
    const QString cfgPath = QDir::homePath() + QStringLiteral("/.config/plasma-org.kde.plasma.desktop-appletsrc");
    QFile f(cfgPath);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }

    static const QRegularExpression containmentRe(QStringLiteral("^\\[Containments\\]\\[(\\d+)\\]$"));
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
        const bool isDesktop =
            plugin == QLatin1String("org.kde.plasma.folder") || plugin == QLatin1String("org.kde.desktopcontainment");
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
    } else {
        const QString swwwCached = readSwwwCacheWallpaper(m_outputName);
        if (!swwwCached.isEmpty()) {
            return swwwCached;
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
        const DockWallpaperAnalyzer::CachedWallpaperMeta cached =
            DockWallpaperAnalyzer::loadCachedWallpaperMeta(limpo, fSize, fMtime);
        if (cached.valid) {
            metaCacheHit = true;
            m_imageSize = QSize(cached.natW, cached.natH);
            analysisUpdated = !qFuzzyCompare(m_dockStripLuminance + 1.0, cached.bottomLuminance + 1.0) ||
                              !qFuzzyCompare(m_topStripLuminance + 1.0, cached.topLuminance + 1.0) ||
                              m_accentColor != cached.accentIdle || m_accentFocusColor != cached.accentFocus;
            m_dockStripLuminance = cached.bottomLuminance;
            m_topStripLuminance = cached.topLuminance;
            m_accentColor = cached.accentIdle;
            m_accentFocusColor = cached.accentFocus;
        } else {
            if (QImageReader::allocationLimit() > 0 && QImageReader::allocationLimit() < 1024) {
                QImageReader::setAllocationLimit(1024);
            }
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
        const DockWallpaperAnalyzer::WallpaperAnalysisResult res =
            DockWallpaperAnalyzer::computeWallpaperAnalysis(path);
        if (res.valid) {
            const QFileInfo fi(path);
            if (fi.exists() && natSize.isValid()) {
                DockWallpaperAnalyzer::CachedWallpaperMeta meta;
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
                DockWallpaperAnalyzer::saveCachedWallpaperMeta(meta);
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
                const bool changed = !qFuzzyCompare(alvo->m_dockStripLuminance + 1.0, res.bottomLuminance + 1.0) ||
                                     !qFuzzyCompare(alvo->m_topStripLuminance + 1.0, res.topLuminance + 1.0) ||
                                     alvo->m_accentColor != res.accentIdle ||
                                     alvo->m_accentFocusColor != res.accentFocus;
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
