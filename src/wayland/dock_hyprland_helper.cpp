#include "dock_hyprland_helper.h"
#include "dock_hyprland_ipc_p.h"
#include "dock_browser_utils.h"
#include "dock_process_scanner.h"
#include "dock_window_management.h"

#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QMutexLocker>
#include <QRegularExpression>
#include <QTextStream>
#include <QThread>

#include <algorithm>
#include <limits>
#include <utility>

namespace
{
constexpr qint64 kWarmCacheTtlMs = 250;

struct CachedClients {
    qint64 timestampMs = 0;
    QList<HyprClient> clients;
};
static QMutex s_hyprMutex;
static CachedClients s_cachedClients;

struct CachedActiveWin {
    qint64 timestampMs = 0;
    HyprClient activeWin;
};
static CachedActiveWin s_cachedActive;

struct CachedActiveWsIds {
    qint64 timestampMs = 0;
    QSet<int> ids;
};
static CachedActiveWsIds s_cachedActiveWsIds;

struct HyprWorkspaceEntry {
    int id = -1;
    QString name;
    QString monitor;
    int windows = 0;
};
struct CachedWorkspaces {
    qint64 timestampMs = 0;
    int activeId = -1;
    QList<HyprWorkspaceEntry> list;
};
static CachedWorkspaces s_cachedWorkspaces;
static QSet<QString> s_urgentAddresses;

static QString normalizeAddress(const QString &address)
{
    QString norm = address.trimmed().toLower();
    if (!norm.isEmpty() && !norm.startsWith(QLatin1String("0x"))) {
        norm.prepend(QStringLiteral("0x"));
    }
    return norm;
}

static bool isFileManagerClass(const QString &clsLower, const QString &initialClsLower)
{
    static const QStringList fms = {QStringLiteral("dolphin"), QStringLiteral("thunar"),  QStringLiteral("nautilus"),
                                    QStringLiteral("nemo"),    QStringLiteral("pcmanfm"), QStringLiteral("caja")};
    for (const QString &fm : fms) {
        if (clsLower.contains(fm) || initialClsLower.contains(fm)) {
            return true;
        }
    }
    return false;
}

static bool titleLooksLikeDownloads(const QString &titleLower)
{
    return titleLower.contains(QStringLiteral("download")) || titleLower.contains(QStringLiteral("transferênc")) ||
           titleLower.contains(QStringLiteral("descargas"));
}

static bool titleLooksLikeTrash(const QString &titleLower)
{
    return titleLower.contains(QStringLiteral("trash")) || titleLower.contains(QStringLiteral("lixeira")) ||
           titleLower.contains(QStringLiteral("corbeille")) || titleLower.contains(QStringLiteral("papelera"));
}
} // namespace

namespace
{

// Binário e argv de cada processo dono de janela, por PID. isAppFocused e
// appWindowCount rodam para cada ícone a cada atualização da doca, então ler
// /proc toda vez seria desperdício. getClients() poda a cache: sai quem não
// tem mais janela, o que também evita confundir um PID reciclado.
struct ProcessInfo {
    QString exePath;
    QStringList argv;
};
QMutex s_argvMutex;
QHash<qint64, ProcessInfo> s_argvByPid;

int currentWorkspaceId()
{
    QByteArray data;
    if (!DockHyprlandIpc::sendHyprlandCommandSync(QByteArrayLiteral("j/activeworkspace"), &data, 100)) {
        return -1;
    }
    return QJsonDocument::fromJson(data).object().value(QStringLiteral("id")).toInt(-1);
}

ProcessInfo processInfo(qint64 pid)
{
    if (pid <= 0) {
        return {};
    }
    {
        QMutexLocker locker(&s_argvMutex);
        const auto it = s_argvByPid.constFind(pid);
        if (it != s_argvByPid.constEnd()) {
            return it.value();
        }
    }

    ProcessInfo info;
    info.exePath = QFile::symLinkTarget(QStringLiteral("/proc/%1/exe").arg(pid));
    QFile file(QStringLiteral("/proc/%1/cmdline").arg(pid));
    if (file.open(QIODevice::ReadOnly)) {
        const QList<QByteArray> parts = file.readAll().split('\0');
        for (const QByteArray &part : parts) {
            if (!part.isEmpty()) {
                info.argv.append(QString::fromLocal8Bit(part));
            }
        }
    }

    QMutexLocker locker(&s_argvMutex);
    s_argvByPid.insert(pid, info);
    return info;
}

void pruneArgvCache(const QList<HyprClient> &clients)
{
    QSet<qint64> alive;
    for (const HyprClient &c : clients) {
        alive.insert(c.pid);
    }
    QMutexLocker locker(&s_argvMutex);
    for (auto it = s_argvByPid.begin(); it != s_argvByPid.end();) {
        if (alive.contains(it.key())) {
            ++it;
        } else {
            it = s_argvByPid.erase(it);
        }
    }
}

// A janela pertence ao processo do app fixado? Gerenciadores de arquivos e LACT ficam de fora:
// têm regras próprias por título, e o processo não diz qual janela é a certa (ex.: Downloads/Lixeira).
bool clientRunsCommand(const HyprClient &client, const QString &command)
{
    const QString lower = command.toLower();
    if (lower.contains(QLatin1String("dolphin")) || lower.contains(QLatin1String("thunar")) ||
        lower.contains(QLatin1String("nautilus")) || lower.contains(QLatin1String("lact"))) {
        return false;
    }
    const ProcessInfo info = processInfo(client.pid);
    return DockBrowserUtils::processRunsExec(info.exePath, info.argv,
                                             DockBrowserUtils::execBasenameFromCommand(command));
}

} // namespace

bool DockHyprlandHelper::isHyprlandActive()
{
    static const bool s_isHypr =
        !qgetenv("HYPRLAND_INSTANCE_SIGNATURE").isEmpty() ||
        QString::fromLocal8Bit(qgetenv("XDG_CURRENT_DESKTOP"))
            .contains(QLatin1String("Hyprland"), Qt::CaseInsensitive) ||
        QString::fromLocal8Bit(qgetenv("XDG_SESSION_DESKTOP")).contains(QLatin1String("Hyprland"), Qt::CaseInsensitive);
    return s_isHypr;
}

QList<HyprClient> DockHyprlandHelper::getClients()
{
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    {
        QMutexLocker locker(&s_hyprMutex);
        if (s_cachedClients.timestampMs > 0 && (nowMs - s_cachedClients.timestampMs) < kWarmCacheTtlMs) {
            return s_cachedClients.clients;
        }
    }

    QByteArray data;
    if (!DockHyprlandIpc::sendHyprlandCommandSync(QByteArrayLiteral("j/clients"), &data, 120)) {
        QMutexLocker locker(&s_hyprMutex);
        return s_cachedClients.clients;
    }

    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(data, &err);
    if (err.error != QJsonParseError::NoError || !doc.isArray()) {
        QMutexLocker locker(&s_hyprMutex);
        return s_cachedClients.clients;
    }

    QList<HyprClient> list;
    QSet<QString> aliveAddresses;
    const QJsonArray arr = doc.array();
    list.reserve(arr.size());
    for (const QJsonValue &val : arr) {
        if (!val.isObject())
            continue;
        const QJsonObject obj = val.toObject();
        HyprClient c;
        c.address = obj.value(QStringLiteral("address")).toString();
        c.cls = obj.value(QStringLiteral("class")).toString();
        c.initialClass = obj.value(QStringLiteral("initialClass")).toString();
        c.title = obj.value(QStringLiteral("title")).toString();
        c.pid = obj.value(QStringLiteral("pid")).toVariant().toLongLong();
        c.mapped = obj.value(QStringLiteral("mapped")).toBool(true);
        c.visible = obj.value(QStringLiteral("visible")).toBool(true);
        c.hidden = obj.value(QStringLiteral("hidden")).toBool(false);
        const QJsonValue fsVal = obj.value(QStringLiteral("fullscreen"));
        c.fullscreenMode = fsVal.isBool() ? (fsVal.toBool() ? 2 : 0) : fsVal.toInt(0);
        c.fullscreen = (c.fullscreenMode != 0);
        c.focusHistoryId = obj.value(QStringLiteral("focusHistoryID")).toInt(-1);
        const QJsonArray at = obj.value(QStringLiteral("at")).toArray();
        const QJsonArray sz = obj.value(QStringLiteral("size")).toArray();
        if (at.size() == 2 && sz.size() == 2) {
            c.geometry = QRect(at.at(0).toInt(), at.at(1).toInt(), sz.at(0).toInt(), sz.at(1).toInt());
        }
        c.workspaceId = obj.value(QStringLiteral("workspace")).toObject().value(QStringLiteral("id")).toInt(-1);
        if (!c.address.isEmpty()) {
            aliveAddresses.insert(normalizeAddress(c.address));
        }
        list.append(c);
    }

    {
        QMutexLocker locker(&s_hyprMutex);
        s_cachedClients.timestampMs = nowMs;
        s_cachedClients.clients = list;
        for (auto it = s_urgentAddresses.begin(); it != s_urgentAddresses.end();) {
            if (aliveAddresses.contains(*it)) {
                ++it;
            } else {
                it = s_urgentAddresses.erase(it);
            }
        }
    }
    pruneArgvCache(list);
    return list;
}

namespace
{

// Workspaces activos por monitor (protegido por s_hyprMutex e invalidado por eventos de workspace).
QSet<int> activeWorkspaceIds()
{
    const qint64 agora = QDateTime::currentMSecsSinceEpoch();
    {
        QMutexLocker locker(&s_hyprMutex);
        if (s_cachedActiveWsIds.timestampMs > 0 && (agora - s_cachedActiveWsIds.timestampMs) < 2000) {
            return s_cachedActiveWsIds.ids;
        }
    }

    QByteArray data;
    if (!DockHyprlandIpc::sendHyprlandCommandSync(QByteArrayLiteral("j/monitors"), &data, 120)) {
        QMutexLocker locker(&s_hyprMutex);
        return s_cachedActiveWsIds.ids;
    }
    const QJsonDocument doc = QJsonDocument::fromJson(data);
    if (!doc.isArray()) {
        QMutexLocker locker(&s_hyprMutex);
        return s_cachedActiveWsIds.ids;
    }

    QSet<int> encontrados;
    const QJsonArray arr = doc.array();
    for (const QJsonValue &v : arr) {
        const QJsonObject m = v.toObject();
        encontrados.insert(m.value(QStringLiteral("activeWorkspace")).toObject().value(QStringLiteral("id")).toInt(-1));
    }
    {
        QMutexLocker locker(&s_hyprMutex);
        s_cachedActiveWsIds.ids = encontrados;
        s_cachedActiveWsIds.timestampMs = agora;
    }
    return encontrados;
}

} // namespace

void DockHyprlandHelper::refreshClientsCache()
{
    if (!isHyprlandActive()) {
        return;
    }
    {
        QMutexLocker locker(&s_hyprMutex);
        s_cachedClients.timestampMs = 0;
        s_cachedActive.timestampMs = 0;
        s_cachedActiveWsIds.timestampMs = 0;
    }
    (void)getClients();
    (void)getActiveWindow();
    (void)activeWorkspaceIds();
}

bool DockHyprlandHelper::areaCoveredByWindow(const QRect &areaLogical)
{
    if (!isHyprlandActive() || areaLogical.isEmpty()) {
        return false;
    }

    const QSet<int> activos = activeWorkspaceIds();
    const QList<HyprClient> clientes = getClients();
    for (const HyprClient &c : clientes) {
        if (!c.mapped || c.hidden || c.geometry.isEmpty()) {
            continue;
        }
        if (!activos.isEmpty() && !activos.contains(c.workspaceId)) {
            continue;
        }
        if (c.geometry.intersects(areaLogical)) {
            return true;
        }
    }
    return false;
}

namespace
{
bool isClientRelevantOnActiveWorkspace(const HyprClient &c, const QSet<int> &activos, const QString &activeAddr)
{
    if (!c.mapped || c.hidden) {
        return false;
    }
    if (!activos.isEmpty() && !activos.contains(c.workspaceId)) {
        return false;
    }
    // No Hyprland 0.57+ com layout scrolling, janelas recém-abertas chegam em openwindow>>
    // com visible=false durante o 1º quadro (~16-30 ms) antes do compositor pintar o frame.
    // A janela ativa no workspace atual não deve ser ignorada nessa janela de transição.
    if (!c.visible && (activeAddr.isEmpty() || normalizeAddress(c.address) != activeAddr)) {
        return false;
    }
    return true;
}
} // namespace

bool DockHyprlandHelper::hasUnsettledActiveWorkspaceClient()
{
    if (!isHyprlandActive()) {
        return false;
    }
    const QSet<int> activos = activeWorkspaceIds();
    const QList<HyprClient> clientes = getClients();
    for (const HyprClient &c : clientes) {
        if (!c.mapped || c.hidden) {
            continue;
        }
        if (c.cls.compare(QLatin1String("org.agildosoft.agildodock"), Qt::CaseInsensitive) == 0) {
            continue;
        }
        if (!activos.isEmpty() && !activos.contains(c.workspaceId)) {
            continue;
        }
        if (!c.visible || c.geometry.isEmpty()) {
            return true;
        }
    }
    return false;
}

bool DockHyprlandHelper::hasWindowIntersectingDockEdge(const QRect &screenGeom, int dockEdge, int bandPx)
{
    if (!isHyprlandActive() || !screenGeom.isValid() || screenGeom.isEmpty()) {
        return false;
    }

    const QSet<int> activos = activeWorkspaceIds();
    const QString activeAddr = normalizeAddress(getActiveWindow().address);
    const QList<HyprClient> clientes = getClients();
    for (const HyprClient &c : clientes) {
        if (c.geometry.isEmpty() || !isClientRelevantOnActiveWorkspace(c, activos, activeAddr)) {
            continue;
        }
        if (c.cls.compare(QLatin1String("org.agildosoft.agildodock"), Qt::CaseInsensitive) == 0) {
            continue;
        }
        if (DockWindowManagement::windowIntersectsDockEdge(c.geometry, screenGeom, dockEdge, bandPx)) {
            return true;
        }
    }
    return false;
}

bool DockHyprlandHelper::hasFullscreenWindowOnScreen(const QRect &screenGeom)
{
    if (!isHyprlandActive()) {
        return false;
    }
    const QSet<int> activos = activeWorkspaceIds();
    const QString activeAddr = normalizeAddress(getActiveWindow().address);
    const QList<HyprClient> clientes = getClients();
    for (const HyprClient &c : clientes) {
        if (!isClientRelevantOnActiveWorkspace(c, activos, activeAddr)) {
            continue;
        }
        if (!DockWindowManagement::windowBelongsToScreen(c.geometry, screenGeom)) {
            continue;
        }
        if (c.fullscreen || DockWindowManagement::windowGeometryCoversScreen(c.geometry, screenGeom, 2)) {
            return true;
        }
    }
    return false;
}

QSet<QString> DockHyprlandHelper::parseBrowserClassList(const QString &csv)
{
    QSet<QString> out;
    const QStringList parts = csv.split(QRegularExpression(QStringLiteral("[,;\\s]+")), Qt::SkipEmptyParts);
    for (const QString &part : parts) {
        const QString token = part.trimmed().toLower();
        if (!token.isEmpty()) {
            out.insert(token);
        }
    }
    return out;
}

bool DockHyprlandHelper::clientMatchesAnyClass(const HyprClient &client, const QSet<QString> &allowedClassesLower)
{
    if (allowedClassesLower.isEmpty()) {
        return false;
    }
    const QString clsLower = client.cls.trimmed().toLower();
    if (!clsLower.isEmpty() && allowedClassesLower.contains(clsLower)) {
        return true;
    }
    const QString initLower = client.initialClass.trimmed().toLower();
    if (!initLower.isEmpty() && allowedClassesLower.contains(initLower)) {
        return true;
    }
    return false;
}

bool DockHyprlandHelper::evaluateFullscreenBrowserOnly(const QList<HyprClient> &clients,
                                                       const QSet<int> &activeWorkspaces, const QString &activeAddress,
                                                       const QRect &screenGeom,
                                                       const QSet<QString> &allowedClassesLower,
                                                       const HyprClient &activeHint)
{
    if (allowedClassesLower.isEmpty()) {
        return false;
    }

    bool foundFullscreenOnScreen = false;
    for (const HyprClient &c : clients) {
        if (!isClientRelevantOnActiveWorkspace(c, activeWorkspaces, activeAddress)) {
            continue;
        }
        if (c.cls.compare(QLatin1String("org.agildosoft.agildodock"), Qt::CaseInsensitive) == 0) {
            continue;
        }
        if (!DockWindowManagement::windowBelongsToScreen(c.geometry, screenGeom)) {
            continue;
        }
        const bool isFullscreen =
            ((c.fullscreenMode & 2) != 0) || c.fullscreen ||
            DockWindowManagement::windowGeometryCoversScreen(c.geometry, screenGeom, 2);
        if (!isFullscreen) {
            continue;
        }
        foundFullscreenOnScreen = true;
        if (!clientMatchesAnyClass(c, allowedClassesLower)) {
            // Regra fail-safe: qualquer janela em tela cheia fora da lista (ex.: jogos/Steam/emuladores)
            // desativa imediatamente o modo de revelação sobre navegadores.
            return false;
        }
    }

    const bool activeHintValid =
        !activeHint.address.isEmpty() &&
        activeHint.cls.compare(QLatin1String("org.agildosoft.agildodock"), Qt::CaseInsensitive) != 0;
    const bool activeOnTargetScreen =
        !screenGeom.isValid() || activeHint.geometry.isEmpty() ||
        DockWindowManagement::windowBelongsToScreen(activeHint.geometry, screenGeom);
    if (activeHintValid && activeHint.fullscreen && activeOnTargetScreen) {
        foundFullscreenOnScreen = true;
        if (!clientMatchesAnyClass(activeHint, allowedClassesLower)) {
            return false;
        }
    }

    return foundFullscreenOnScreen;
}

bool DockHyprlandHelper::hasFullscreenBrowserOnlyOnScreen(const QRect &screenGeom,
                                                          const QSet<QString> &allowedClassesLower,
                                                          const HyprClient &activeHint)
{
    if (!isHyprlandActive() || allowedClassesLower.isEmpty()) {
        return false;
    }
    const QSet<int> activos = activeWorkspaceIds();
    const HyprClient resolvedActive = activeHint.address.isEmpty() ? getActiveWindow() : activeHint;
    const QString activeAddr = normalizeAddress(resolvedActive.address);
    const QList<HyprClient> clientes = getClients();
    return evaluateFullscreenBrowserOnly(clientes, activos, activeAddr, screenGeom, allowedClassesLower,
                                         resolvedActive);
}

bool DockHyprlandHelper::hasMaximizedWindowOnScreen(const QRect &screenGeom)
{
    if (!isHyprlandActive()) {
        return false;
    }
    const QSet<int> activos = activeWorkspaceIds();
    const QString activeAddr = normalizeAddress(getActiveWindow().address);
    const QList<HyprClient> clientes = getClients();
    for (const HyprClient &c : clientes) {
        if (!isClientRelevantOnActiveWorkspace(c, activos, activeAddr)) {
            continue;
        }
        if (!DockWindowManagement::windowBelongsToScreen(c.geometry, screenGeom)) {
            continue;
        }
        if (c.fullscreen || (screenGeom.isValid() && !c.geometry.isEmpty() &&
                             DockWindowManagement::activeWindowProbablyCoversWorkArea(c.geometry.size(),
                                                                                      screenGeom.size(), 0.94, 0.86))) {
            return true;
        }
    }
    return false;
}

HyprClient DockHyprlandHelper::getActiveWindow()
{
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    {
        QMutexLocker locker(&s_hyprMutex);
        if (s_cachedActive.timestampMs > 0 && (nowMs - s_cachedActive.timestampMs) < kWarmCacheTtlMs) {
            return s_cachedActive.activeWin;
        }
    }

    QByteArray data;
    if (!DockHyprlandIpc::sendHyprlandCommandSync(QByteArrayLiteral("j/activewindow"), &data, 100)) {
        QMutexLocker locker(&s_hyprMutex);
        return s_cachedActive.activeWin;
    }

    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(data, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) {
        QMutexLocker locker(&s_hyprMutex);
        return s_cachedActive.activeWin;
    }

    const QJsonObject obj = doc.object();
    HyprClient c;
    c.address = obj.value(QStringLiteral("address")).toString();
    c.cls = obj.value(QStringLiteral("class")).toString();
    c.initialClass = obj.value(QStringLiteral("initialClass")).toString();
    c.title = obj.value(QStringLiteral("title")).toString();
    c.pid = obj.value(QStringLiteral("pid")).toVariant().toLongLong();
    const QJsonValue fsVal = obj.value(QStringLiteral("fullscreen"));
    c.fullscreenMode = fsVal.isBool() ? (fsVal.toBool() ? 2 : 0) : fsVal.toInt(0);
    c.fullscreen = (c.fullscreenMode != 0);
    const QJsonArray at = obj.value(QStringLiteral("at")).toArray();
    const QJsonArray sz = obj.value(QStringLiteral("size")).toArray();
    if (at.size() == 2 && sz.size() == 2) {
        c.geometry = QRect(at.at(0).toInt(), at.at(1).toInt(), sz.at(0).toInt(), sz.at(1).toInt());
    }
    c.workspaceId = obj.value(QStringLiteral("workspace")).toObject().value(QStringLiteral("id")).toInt(-1);

    {
        QMutexLocker locker(&s_hyprMutex);
        s_cachedActive.timestampMs = nowMs;
        s_cachedActive.activeWin = c;
        if (!c.address.isEmpty()) {
            s_urgentAddresses.remove(normalizeAddress(c.address));
        }
    }
    return c;
}

int DockHyprlandHelper::activeWorkspaceId()
{
    if (!isHyprlandActive()) {
        return -1;
    }
    return currentWorkspaceId();
}

void DockHyprlandHelper::invalidateWorkspaceCaches()
{
    QMutexLocker locker(&s_hyprMutex);
    s_cachedActiveWsIds.timestampMs = 0;
    s_cachedWorkspaces.timestampMs = 0;
    s_cachedActive.timestampMs = 0;
}

QVariantList DockHyprlandHelper::getVirtualDesktops(const QString &monitorName)
{
    QVariantList out;
    if (!isHyprlandActive()) {
        return out;
    }

    int activeId = -1;
    QList<HyprWorkspaceEntry> entries;
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    bool useCache = false;
    {
        QMutexLocker locker(&s_hyprMutex);
        if (s_cachedWorkspaces.timestampMs > 0 && (nowMs - s_cachedWorkspaces.timestampMs) < kWarmCacheTtlMs) {
            activeId = s_cachedWorkspaces.activeId;
            entries = s_cachedWorkspaces.list;
            useCache = true;
        }
    }

    if (!useCache) {
        QByteArray wsData;
        if (!DockHyprlandIpc::sendHyprlandCommandSync(QByteArrayLiteral("j/workspaces"), &wsData, 120)) {
            QMutexLocker locker(&s_hyprMutex);
            activeId = s_cachedWorkspaces.activeId;
            entries = s_cachedWorkspaces.list;
        } else {
            const QJsonDocument doc = QJsonDocument::fromJson(wsData);
            if (doc.isArray()) {
                const QJsonArray arr = doc.array();
                entries.reserve(arr.size());
                for (const QJsonValue &val : arr) {
                    if (!val.isObject()) {
                        continue;
                    }
                    const QJsonObject obj = val.toObject();
                    const int id = obj.value(QStringLiteral("id")).toInt(-1);
                    if (id <= 0 || id == DockHyprlandIpc::kMinimizedWorkspace) {
                        continue;
                    }
                    HyprWorkspaceEntry e;
                    e.id = id;
                    e.name = obj.value(QStringLiteral("name")).toString();
                    e.monitor = obj.value(QStringLiteral("monitor")).toString();
                    e.windows = obj.value(QStringLiteral("windows")).toInt(0);
                    entries.append(e);
                }
                std::sort(entries.begin(), entries.end(),
                          [](const HyprWorkspaceEntry &a, const HyprWorkspaceEntry &b) { return a.id < b.id; });
            }
            activeId = currentWorkspaceId();
            QMutexLocker locker(&s_hyprMutex);
            s_cachedWorkspaces.timestampMs = nowMs;
            s_cachedWorkspaces.activeId = activeId;
            s_cachedWorkspaces.list = entries;
        }
    }

    bool hasMonitorMatch = false;
    if (!monitorName.isEmpty()) {
        for (const HyprWorkspaceEntry &e : entries) {
            if (e.monitor == monitorName) {
                hasMonitorMatch = true;
                break;
            }
        }
    }

    out.reserve(entries.size());
    for (const HyprWorkspaceEntry &e : entries) {
        if (hasMonitorMatch && e.monitor != monitorName) {
            continue;
        }
        QVariantMap item;
        item.insert(QStringLiteral("id"), QString::number(e.id));
        item.insert(QStringLiteral("name"), e.name.isEmpty() ? QString::number(e.id) : e.name);
        item.insert(QStringLiteral("index"), e.id);
        item.insert(QStringLiteral("active"), e.id == activeId);
        item.insert(QStringLiteral("occupied"), e.windows > 0);
        item.insert(QStringLiteral("windows"), e.windows);
        out.append(item);
    }
    return out;
}

void DockHyprlandHelper::activateWorkspace(int workspaceId)
{
    if (!isHyprlandActive() || workspaceId <= 0) {
        return;
    }
    if (usesLuaIpc()) {
        runLua(QStringLiteral("hl.dispatch(hl.dsp.focus({ workspace = %1 }))").arg(workspaceId));
    } else {
        dispatch(QStringLiteral("workspace"), QString::number(workspaceId));
    }
}

void DockHyprlandHelper::markWindowUrgent(const QString &address)
{
    const QString norm = normalizeAddress(address);
    if (norm.isEmpty()) {
        return;
    }
    QMutexLocker locker(&s_hyprMutex);
    s_urgentAddresses.insert(norm);
}

void DockHyprlandHelper::clearWindowUrgent(const QString &address)
{
    const QString norm = normalizeAddress(address);
    if (norm.isEmpty()) {
        return;
    }
    QMutexLocker locker(&s_hyprMutex);
    s_urgentAddresses.remove(norm);
}

bool DockHyprlandHelper::isAppDemandingAttention(const QString &command, const QHash<QString, QVariantMap> &knownApps)
{
    if (!isHyprlandActive() || command.isEmpty()) {
        return false;
    }
    QSet<QString> urgentCopy;
    {
        QMutexLocker locker(&s_hyprMutex);
        if (s_urgentAddresses.isEmpty()) {
            return false;
        }
        urgentCopy = s_urgentAddresses;
    }

    const HyprClient active = getActiveWindow();
    const QString activeNorm = normalizeAddress(active.address);
    const QList<HyprClient> clients = getClients();
    for (const HyprClient &c : clients) {
        if (!c.mapped || c.address.isEmpty()) {
            continue;
        }
        const QString norm = normalizeAddress(c.address);
        if (norm == activeNorm || !urgentCopy.contains(norm)) {
            continue;
        }
        if (clientMatchesCommand(c, command, knownApps) || clientRunsCommand(c, command)) {
            return true;
        }
    }
    return false;
}

bool DockHyprlandHelper::clientMatchesCommand(const HyprClient &client, const QString &command,
                                              const QHash<QString, QVariantMap> &knownApps)
{
    if (command.isEmpty() || (client.cls.isEmpty() && client.initialClass.isEmpty())) {
        return false;
    }

    const QString clientClsLower = client.cls.toLower();
    const QString initialClsLower = client.initialClass.toLower();
    const QString clientTitleLower = client.title.toLower();

    // 1. Gerenciador de arquivos (Dolphin/Thunar/etc.) & alvos dedicados (Downloads, Lixeira)
    const QString cmdLower = command.toLower();
    const bool isDolphinCmd = command.startsWith(QStringLiteral("dolphin"), Qt::CaseInsensitive) ||
                              command.contains(QStringLiteral("/dolphin"), Qt::CaseInsensitive) ||
                              command.contains(QStringLiteral("org.kde.dolphin"), Qt::CaseInsensitive);
    const bool isThunarCmd = command.startsWith(QStringLiteral("thunar"), Qt::CaseInsensitive) ||
                             command.contains(QStringLiteral("/thunar"), Qt::CaseInsensitive) ||
                             command.contains(QStringLiteral("org.xfce.thunar"), Qt::CaseInsensitive);
    if (isDolphinCmd || isThunarCmd) {
        const bool isTrash = cmdLower.contains(QStringLiteral("trash:/")) ||
                             cmdLower.contains(QStringLiteral("trash://")) ||
                             cmdLower.contains(QStringLiteral("trash"));
        const bool isDownloads =
            cmdLower.contains(QStringLiteral("downloads")) || cmdLower.contains(QStringLiteral("download"));

        if (isTrash || isDownloads) {
            if (!isFileManagerClass(clientClsLower, initialClsLower)) {
                return false;
            }
            return isTrash ? titleLooksLikeTrash(clientTitleLower) : titleLooksLikeDownloads(clientTitleLower);
        }

        // Gerenciador principal (não scoped): casa apenas a própria classe e exclui Downloads/Lixeira.
        const bool matchesOwnFm = isDolphinCmd ? (clientClsLower.contains(QStringLiteral("dolphin")) ||
                                                  initialClsLower.contains(QStringLiteral("dolphin")))
                                               : (clientClsLower.contains(QStringLiteral("thunar")) ||
                                                  initialClsLower.contains(QStringLiteral("thunar")));
        if (!matchesOwnFm) {
            return false;
        }
        if (titleLooksLikeTrash(clientTitleLower) || titleLooksLikeDownloads(clientTitleLower)) {
            return false;
        }
        return true;
    }

    // 2. Metadados do .desktop (wmClass, name)
    if (knownApps.contains(command)) {
        const QVariantMap &app = knownApps[command];
        const QString wmClass = app.value(QStringLiteral("wmclass")).toString().toLower();
        if (!wmClass.isEmpty()) {
            if (clientClsLower == wmClass || initialClsLower == wmClass ||
                (!clientClsLower.isEmpty() && (clientClsLower.contains(wmClass) || wmClass.contains(clientClsLower)))) {
                return true;
            }
        }
        const QString appName = app.value(QStringLiteral("name")).toString().toLower();
        if (!appName.isEmpty()) {
            const bool isWebApp = cmdLower.contains(QStringLiteral("--app-id="));
            if (clientClsLower == appName || initialClsLower == appName ||
                (isWebApp && clientTitleLower.contains(appName))) {
                return true;
            }
        }
    }

    // 3. Executável base do comando
    const QString execBase = DockBrowserUtils::execBasenameFromCommand(command).toLower();
    if (!execBase.isEmpty()) {
        if (clientClsLower == execBase || initialClsLower == execBase || clientClsLower.contains(execBase) ||
            execBase.contains(clientClsLower)) {
            return true;
        }

        // Navegadores
        if (execBase.contains(QStringLiteral("zen")) &&
            (clientClsLower.contains(QStringLiteral("zen")) || initialClsLower.contains(QStringLiteral("zen"))))
            return true;
        if (execBase.contains(QStringLiteral("firefox")) &&
            (clientClsLower.contains(QStringLiteral("firefox")) || initialClsLower.contains(QStringLiteral("firefox"))))
            return true;
        if (execBase.contains(QStringLiteral("chrom")) &&
            (clientClsLower.contains(QStringLiteral("chrom")) || initialClsLower.contains(QStringLiteral("chrom"))))
            return true;
        if (execBase.contains(QStringLiteral("brave")) &&
            (clientClsLower.contains(QStringLiteral("brave")) || initialClsLower.contains(QStringLiteral("brave"))))
            return true;
        if (execBase.contains(QStringLiteral("edge")) &&
            (clientClsLower.contains(QStringLiteral("edge")) || initialClsLower.contains(QStringLiteral("edge"))))
            return true;
    }

    return false;
}

bool DockHyprlandHelper::isAppRunning(const QString &command, const QHash<QString, QVariantMap> &knownApps,
                                      const QSet<QString> &runningCmdLines)
{
    Q_UNUSED(runningCmdLines);
    if (command.isEmpty()) {
        return false;
    }

    const QList<HyprClient> clients = getClients();
    for (const HyprClient &c : clients) {
        if (c.mapped && (clientMatchesCommand(c, command, knownApps) || clientRunsCommand(c, command))) {
            return true;
        }
    }

    // No Hyprland consideramos o aplicativo em execução apenas quando existe
    // janela mapeada no compositor, evitando que fallbacks via /proc cancelem
    // a animação de pulo antes de a janela realmente aparecer.
    return false;
}

bool DockHyprlandHelper::isAppFocused(const QString &command, const QHash<QString, QVariantMap> &knownApps)
{
    if (command.isEmpty()) {
        return false;
    }

    const HyprClient active = getActiveWindow();
    if (active.address.isEmpty()) {
        return false;
    }

    return clientMatchesCommand(active, command, knownApps) || clientRunsCommand(active, command);
}

namespace
{

// Janelas do app: primeiro pela classe (clientMatchesCommand); se nenhuma
// bater, pelo processo dono da janela. Sem esse segundo passe a doca ficava
// incoerente: a bolinha de "em execução" acende pelo processo (isAppRunning),
// mas o clique procurava só pela classe, não achava janela e mandava abrir o
// app de novo -- app de instância única não fazia nada, e a janela seguia
// escondida na área 99.
QList<HyprClient> clientsForCommand(const QString &command, const QHash<QString, QVariantMap> &knownApps)
{
    QList<HyprClient> matched;
    if (command.isEmpty()) {
        return matched;
    }
    const QList<HyprClient> clients = DockHyprlandHelper::getClients();
    for (const HyprClient &c : clients) {
        if (c.mapped && DockHyprlandHelper::clientMatchesCommand(c, command, knownApps)) {
            matched.append(c);
        }
    }
    if (matched.isEmpty()) {
        for (const HyprClient &c : clients) {
            if (c.mapped && clientRunsCommand(c, command)) {
                matched.append(c);
            }
        }
    }
    return matched;
}

} // namespace

int DockHyprlandHelper::appWindowCount(const QString &command, const QHash<QString, QVariantMap> &knownApps)
{
    return clientsForCommand(command, knownApps).size();
}

QStringList DockHyprlandHelper::windowAddressesForCommand(const QString &command,
                                                          const QHash<QString, QVariantMap> &knownApps)
{
    QStringList list;
    const QList<HyprClient> matched = clientsForCommand(command, knownApps);
    for (const HyprClient &c : matched) {
        list.append(c.address);
    }
    return list;
}

QString DockHyprlandHelper::preferredWindowForCommand(const QString &command,
                                                      const QHash<QString, QVariantMap> &knownApps)
{
    const QList<HyprClient> matched = clientsForCommand(command, knownApps);
    if (matched.isEmpty()) {
        return {};
    }

    // Qual janela o clique no ícone traz. Antes era sempre "a primeira da
    // lista", que podia ser uma janela de outra área enquanto a minimizada
    // continuava escondida. Agora, em ordem:
    //   1. janela já visível na área atual (só ganha o foco);
    //   2. janela minimizada (volta para a área atual);
    //   3. janela de outra área.
    // Dentro de cada grupo, a usada por último (menor focusHistoryID).
    const int currentWs = currentWorkspaceId();
    const auto rank = [currentWs](const HyprClient &c) {
        const int group = (currentWs >= 0 && c.workspaceId == currentWs)            ? 0
                          : (c.workspaceId == DockHyprlandIpc::kMinimizedWorkspace) ? 1
                                                                                    : 2;
        const int recency = c.focusHistoryId >= 0 ? c.focusHistoryId : std::numeric_limits<int>::max();
        return std::make_pair(group, recency);
    };
    const HyprClient *best = &matched.first();
    for (const HyprClient &c : matched) {
        if (rank(c) < rank(*best)) {
            best = &c;
        }
    }
    return best->address;
}

void DockHyprlandHelper::focusWindow(const QString &address)
{
    if (address.isEmpty()) {
        return;
    }
    clearWindowUrgent(address);
    const int activeWs = currentWorkspaceId();
    const QString wsId = QString::number(activeWs >= 0 ? activeWs : 1);
    if (usesLuaIpc()) {
        const QString win = luaString(QStringLiteral("address:") + address);
        runLua(QStringLiteral("hl.dispatch(hl.dsp.window.move({ workspace = ") + wsId + QStringLiteral(", window = ") +
               win + QStringLiteral(" })); hl.dispatch(hl.dsp.focus({ window = ") + win + QStringLiteral(" }))"));
        return;
    }
    const QString batch = QStringLiteral("[[BATCH]]dispatch movetoworkspace ") + wsId + QStringLiteral(",address:") +
                          address + QStringLiteral(";dispatch focuswindow address:") + address;
    DockHyprlandIpc::sendHyprlandCommandAsync(batch.toUtf8(), QStringLiteral("focusWindow"), false);
}

void DockHyprlandHelper::closeWindow(const QString &address)
{
    if (address.isEmpty()) {
        return;
    }
    if (usesLuaIpc()) {
        runLua(QStringLiteral("hl.dispatch(hl.dsp.window.close({ window = ") +
               luaString(QStringLiteral("address:") + address) + QStringLiteral(" }))"));
        return;
    }
    dispatch(QStringLiteral("closewindow"), QStringLiteral("address:") + address);
}

bool DockHyprlandHelper::anyDolphinWindowExists()
{
    const QList<HyprClient> clients = getClients();
    for (const HyprClient &c : clients) {
        if (isFileManagerClass(c.cls.toLower(), c.initialClass.toLower())) {
            return true;
        }
    }
    return false;
}

bool DockHyprlandHelper::anyDolphinWindowMatchesScopedTarget(const QString &commandLower)
{
    const bool isTrash = commandLower.contains(QStringLiteral("trash:/"));
    const QList<HyprClient> clients = getClients();
    for (const HyprClient &c : clients) {
        if (!isFileManagerClass(c.cls.toLower(), c.initialClass.toLower()))
            continue;

        const QString titleLower = c.title.toLower();
        if (isTrash ? titleLooksLikeTrash(titleLower) : titleLooksLikeDownloads(titleLower)) {
            return true;
        }
    }
    return false;
}

QString DockHyprlandHelper::firstScopedDolphinWindowId(const QString &commandLower)
{
    const bool isTrash = commandLower.contains(QStringLiteral("trash:/"));
    const QList<HyprClient> clients = getClients();
    for (const HyprClient &c : clients) {
        if (!isFileManagerClass(c.cls.toLower(), c.initialClass.toLower()))
            continue;

        const QString titleLower = c.title.toLower();
        if (isTrash ? titleLooksLikeTrash(titleLower) : titleLooksLikeDownloads(titleLower)) {
            return c.address;
        }
    }
    return {};
}

QStringList DockHyprlandHelper::allScopedDolphinWindowIds(const QString &commandLower)
{
    const bool isTrash = commandLower.contains(QStringLiteral("trash:/"));
    QStringList list;
    const QList<HyprClient> clients = getClients();
    for (const HyprClient &c : clients) {
        if (!isFileManagerClass(c.cls.toLower(), c.initialClass.toLower()))
            continue;

        const QString titleLower = c.title.toLower();
        if (isTrash ? titleLooksLikeTrash(titleLower) : titleLooksLikeDownloads(titleLower)) {
            list.append(c.address);
        }
    }
    return list;
}

void DockHyprlandHelper::minimizeWindow(const QString &address)
{
    if (address.isEmpty())
        return;
    if (usesLuaIpc()) {
        runLua(QStringLiteral("hl.dispatch(hl.dsp.window.move({ workspace = ") +
               QString::number(DockHyprlandIpc::kMinimizedWorkspace) + QStringLiteral(", follow = false, window = ") +
               luaString(QStringLiteral("address:") + address) + QStringLiteral(" }))"));
        return;
    }
    dispatch(QStringLiteral("movetoworkspacesilent"),
             QString::number(DockHyprlandIpc::kMinimizedWorkspace) + QStringLiteral(",address:") + address);
}
