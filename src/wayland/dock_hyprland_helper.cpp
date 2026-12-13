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
#include <QTextStream>
#include <QThread>

#include <limits>
#include <utility>

namespace
{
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

static bool isFileManagerClass(const QString &clsLower, const QString &initialClsLower)
{
    static const QStringList fms = {QStringLiteral("dolphin"),  QStringLiteral("thunar"),  QStringLiteral("nautilus"),
                                    QStringLiteral("nemo"),     QStringLiteral("pcmanfm"), QStringLiteral("caja")};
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
        if (s_cachedClients.timestampMs > 0 && (nowMs - s_cachedClients.timestampMs) < 40) {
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
        c.fullscreen = obj.value(QStringLiteral("fullscreen")).toInt(0) != 0;
        c.focusHistoryId = obj.value(QStringLiteral("focusHistoryID")).toInt(-1);
        const QJsonArray at = obj.value(QStringLiteral("at")).toArray();
        const QJsonArray sz = obj.value(QStringLiteral("size")).toArray();
        if (at.size() == 2 && sz.size() == 2) {
            c.geometry = QRect(at.at(0).toInt(), at.at(1).toInt(), sz.at(0).toInt(), sz.at(1).toInt());
        }
        c.workspaceId = obj.value(QStringLiteral("workspace")).toObject().value(QStringLiteral("id")).toInt(-1);
        list.append(c);
    }

    {
        QMutexLocker locker(&s_hyprMutex);
        s_cachedClients.timestampMs = nowMs;
        s_cachedClients.clients = list;
    }
    pruneArgvCache(list);
    return list;
}

void DockHyprlandHelper::refreshClientsCache()
{
    if (!isHyprlandActive()) {
        return;
    }
    {
        QMutexLocker locker(&s_hyprMutex);
        s_cachedClients.timestampMs = 0;
    }
    (void)getClients();
}

namespace
{

// Workspaces activos por monitor. A lente pergunta uma vez por segundo, mas
// isto so' consulta o compositor de dois em dois: trocar de workspace muda a
// resposta, e dois segundos de atraso num efeito que ja' desvanece em 260ms
// nao se notam -- enquanto um processo novo a cada pergunta notava-se.
QSet<int> activeWorkspaceIds()
{
    static QSet<int> cache;
    static qint64 quando = 0;
    const qint64 agora = QDateTime::currentMSecsSinceEpoch();
    if (quando > 0 && (agora - quando) < 2000) {
        return cache;
    }

    QByteArray data;
    if (!DockHyprlandIpc::sendHyprlandCommandSync(QByteArrayLiteral("j/monitors"), &data, 120)) {
        return cache;
    }
    const QJsonDocument doc = QJsonDocument::fromJson(data);
    if (!doc.isArray()) {
        return cache;
    }

    QSet<int> encontrados;
    const QJsonArray arr = doc.array();
    for (const QJsonValue &v : arr) {
        const QJsonObject m = v.toObject();
        encontrados.insert(m.value(QStringLiteral("activeWorkspace")).toObject().value(QStringLiteral("id")).toInt(-1));
    }
    cache = encontrados;
    quando = agora;
    return cache;
}

} // namespace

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

bool DockHyprlandHelper::hasFullscreenWindowOnScreen(const QRect &screenGeom)
{
    if (!isHyprlandActive()) {
        return false;
    }
    const QSet<int> activos = activeWorkspaceIds();
    const QList<HyprClient> clientes = getClients();
    for (const HyprClient &c : clientes) {
        if (!c.mapped || !c.visible || c.hidden) {
            continue;
        }
        if (!activos.isEmpty() && !activos.contains(c.workspaceId)) {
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

bool DockHyprlandHelper::hasMaximizedWindowOnScreen(const QRect &screenGeom)
{
    if (!isHyprlandActive()) {
        return false;
    }
    const QSet<int> activos = activeWorkspaceIds();
    const QList<HyprClient> clientes = getClients();
    for (const HyprClient &c : clientes) {
        if (!c.mapped || !c.visible || c.hidden) {
            continue;
        }
        if (!activos.isEmpty() && !activos.contains(c.workspaceId)) {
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
        if (s_cachedActive.timestampMs > 0 && (nowMs - s_cachedActive.timestampMs) < 40) {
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
    c.fullscreen = obj.value(QStringLiteral("fullscreen")).toInt(0) != 0;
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
    }
    return c;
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
        const bool matchesOwnFm =
            isDolphinCmd
                ? (clientClsLower.contains(QStringLiteral("dolphin")) || initialClsLower.contains(QStringLiteral("dolphin")))
                : (clientClsLower.contains(QStringLiteral("thunar")) || initialClsLower.contains(QStringLiteral("thunar")));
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
            if (clientClsLower == wmClass || initialClsLower == wmClass || clientClsLower.contains(wmClass) ||
                wmClass.contains(clientClsLower)) {
                return true;
            }
        }
        const QString appName = app.value(QStringLiteral("name")).toString().toLower();
        if (!appName.isEmpty()) {
            if (clientTitleLower.contains(appName) || clientClsLower == appName || initialClsLower == appName) {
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
    if (command.isEmpty()) {
        return false;
    }

    const QList<HyprClient> clients = getClients();
    for (const HyprClient &c : clients) {
        if (c.mapped && clientMatchesCommand(c, command, knownApps)) {
            return true;
        }
    }

    // Dolphin, Thunar e LACT dependem estritamente de janelas mapeadas no Hyprland (para não acenderem juntos via /proc)
    const QString execBase = DockProcessScanner::commandExecBasename(command);
    if (execBase == QLatin1String("dolphin") || execBase.contains(QLatin1String("dolphin")) ||
        command.contains(QLatin1String("dolphin"), Qt::CaseInsensitive) || execBase == QLatin1String("thunar") ||
        execBase.contains(QLatin1String("thunar")) || command.contains(QLatin1String("thunar"), Qt::CaseInsensitive) ||
        execBase == QLatin1String("lact") || command.contains(QLatin1String("lact"), Qt::CaseInsensitive)) {
        return false;
    }

    // Fallback para processos sem janela mapeada (ex: apps inicializando)
    QVariantMap appMap = knownApps.value(command);
    if (appMap.isEmpty()) {
        appMap.insert(QStringLiteral("cmd"), command);
    }
    for (const QString &r : runningCmdLines) {
        if (DockProcessScanner::appMatchesRunningCmdLine(r, appMap)) {
            return true;
        }
    }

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
