#include "dock_hyprland_helper.h"
#include "dock_browser_utils.h"
#include "dock_process_scanner.h"
#include "dock_window_management.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalSocket>
#include <QMutex>
#include <QMutexLocker>
#include <QTextStream>
#include <QThread>

#include <limits>
#include <memory>
#include <utility>

namespace {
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

    static bool titleLooksLikeDownloads(const QString &titleLower)
    {
        return titleLower.contains(QStringLiteral("download"))
            || titleLower.contains(QStringLiteral("transferênc"))
            || titleLower.contains(QStringLiteral("descargas"));
    }

    static bool titleLooksLikeTrash(const QString &titleLower)
    {
        return titleLower.contains(QStringLiteral("trash"))
            || titleLower.contains(QStringLiteral("lixeira"))
            || titleLower.contains(QStringLiteral("corbeille"))
            || titleLower.contains(QStringLiteral("papelera"));
    }
}

namespace {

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

// Área para onde minimizar manda a janela, a mesma do window-minimize.sh.
constexpr int kMinimizedWorkspace = 99;

QString hyprlandSocketPath(const QString &socketFile)
{
    const QByteArray sig = qgetenv("HYPRLAND_INSTANCE_SIGNATURE");
    if (sig.isEmpty()) {
        return {};
    }
    const QString sigStr = QString::fromLocal8Bit(sig);
    const QByteArray runtimeDir = qgetenv("XDG_RUNTIME_DIR");
    if (!runtimeDir.isEmpty()) {
        const QString modernPath = QString::fromLocal8Bit(runtimeDir)
            + QStringLiteral("/hypr/") + sigStr + QLatin1Char('/') + socketFile;
        if (QFile::exists(modernPath)) {
            return modernPath;
        }
    }
    const QString legacyPath = QStringLiteral("/tmp/hypr/") + sigStr + QLatin1Char('/') + socketFile;
    if (QFile::exists(legacyPath)) {
        return legacyPath;
    }
    return {};
}

// Comunicação síncrona direta com o .socket.sock do Hyprland (< 0.2 ms, zero fork/exec).
bool sendHyprlandCommandSync(const QByteArray &payload, QByteArray *replyOut, int timeoutMs = 150)
{
    const QString path = hyprlandSocketPath(QStringLiteral(".socket.sock"));
    if (path.isEmpty()) {
        return false;
    }

    QLocalSocket sock;
    sock.connectToServer(path, QIODevice::ReadWrite);
    if (sock.state() != QLocalSocket::ConnectedState && !sock.waitForConnected(timeoutMs)) {
        return false;
    }

    if (sock.write(payload) != payload.size()) {
        sock.abort();
        return false;
    }
    sock.flush();
    if (sock.bytesToWrite() > 0 && !sock.waitForBytesWritten(timeoutMs)) {
        sock.abort();
        return false;
    }

    QByteArray data;
    QElapsedTimer timer;
    timer.start();
    while (true) {
        if (sock.bytesAvailable() > 0) {
            data.append(sock.readAll());
        }
        if (sock.state() != QLocalSocket::ConnectedState) {
            if (sock.bytesAvailable() > 0) {
                data.append(sock.readAll());
            }
            break;
        }
        const int remaining = timeoutMs - static_cast<int>(timer.elapsed());
        if (remaining <= 0) {
            break;
        }
        if (!sock.waitForReadyRead(remaining)) {
            if (sock.bytesAvailable() > 0) {
                data.append(sock.readAll());
            }
            break;
        }
    }

    if (replyOut) {
        *replyOut = data;
    }
    return !data.isEmpty() || sock.state() == QLocalSocket::UnconnectedState;
}

// Envio assíncrono pelo .socket.sock: não bloqueia a thread da GUI e, quando
// checkOkReply é true, valida a resposta "ok" (ou múltiplos "ok" em [[BATCH]])
// para registrar no journal qualquer sintaxe recusada pelo compositor.
void sendHyprlandCommandAsync(const QByteArray &payload, const QString &what, bool checkOkReply)
{
    const QString path = hyprlandSocketPath(QStringLiteral(".socket.sock"));
    if (path.isEmpty()) {
        return;
    }

    if (!QCoreApplication::instance() || !QThread::currentThread() || !QThread::currentThread()->eventDispatcher()) {
        QByteArray reply;
        sendHyprlandCommandSync(payload, &reply, 200);
        return;
    }

    struct AsyncIpcState {
        QByteArray reply;
        bool done = false;
    };
    auto state = std::make_shared<AsyncIpcState>();
    auto *sock = new QLocalSocket;
    auto *timeout = new QTimer(sock);
    timeout->setSingleShot(true);

    auto finalize = [sock, state, what, checkOkReply](bool ok, const QString &errText) {
        if (state->done) {
            return;
        }
        state->done = true;
        if (sock->bytesAvailable() > 0) {
            state->reply.append(sock->readAll());
        }
        if (checkOkReply) {
            const QString reply = QString::fromUtf8(state->reply).trimmed();
            const QStringList pedacos = reply.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
            bool todosOk = ok && !pedacos.isEmpty();
            for (const QString &pedaco : pedacos) {
                if (pedaco.trimmed().compare(QStringLiteral("ok"), Qt::CaseInsensitive) != 0) {
                    todosOk = false;
                    break;
                }
            }
            if (!todosOk) {
                const QString detail = !reply.isEmpty()
                    ? reply
                    : (!errText.isEmpty() ? errText : QStringLiteral("(sem resposta)"));
                qWarning().noquote() << "AgildoDock: o Hyprland recusou" << what << "->" << detail;
            }
        }
        sock->abort();
        sock->deleteLater();
    };

    QObject::connect(sock, &QLocalSocket::connected, sock, [sock, payload]() {
        sock->write(payload);
        sock->flush();
    });
    QObject::connect(sock, &QLocalSocket::readyRead, sock, [sock, state]() {
        state->reply.append(sock->readAll());
    });
    QObject::connect(sock, &QLocalSocket::disconnected, sock, [finalize]() {
        finalize(true, QString());
    });
    QObject::connect(sock, &QLocalSocket::errorOccurred, sock,
                     [sock, finalize](QLocalSocket::LocalSocketError err) {
        if (err == QLocalSocket::PeerClosedError) {
            finalize(true, QString());
        } else {
            finalize(false, sock->errorString());
        }
    });
    QObject::connect(timeout, &QTimer::timeout, sock, [finalize]() {
        finalize(false, QStringLiteral("timeout no .socket.sock"));
    });

    timeout->start(2000);
    sock->connectToServer(path, QIODevice::ReadWrite);
}

int currentWorkspaceId()
{
    QByteArray data;
    if (!sendHyprlandCommandSync(QByteArrayLiteral("j/activeworkspace"), &data, 100)) {
        return -1;
    }
    return QJsonDocument::fromJson(data)
        .object()
        .value(QStringLiteral("id"))
        .toInt(-1);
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

// A janela pertence ao processo do app fixado? Dolphin e LACT ficam de fora:
// têm regras próprias por título, e o processo não diz qual janela é a certa.
bool clientRunsCommand(const HyprClient &client, const QString &command)
{
    const QString lower = command.toLower();
    if (lower.contains(QLatin1String("dolphin")) || lower.contains(QLatin1String("lact"))) {
        return false;
    }
    const ProcessInfo info = processInfo(client.pid);
    return DockBrowserUtils::processRunsExec(info.exePath, info.argv,
                                             DockBrowserUtils::execBasenameFromCommand(command));
}

} // namespace

bool DockHyprlandHelper::isHyprlandActive()
{
    static const bool s_isHypr = !qgetenv("HYPRLAND_INSTANCE_SIGNATURE").isEmpty()
        || QString::fromLocal8Bit(qgetenv("XDG_CURRENT_DESKTOP")).contains(QLatin1String("Hyprland"), Qt::CaseInsensitive)
        || QString::fromLocal8Bit(qgetenv("XDG_SESSION_DESKTOP")).contains(QLatin1String("Hyprland"), Qt::CaseInsensitive);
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
    if (!sendHyprlandCommandSync(QByteArrayLiteral("j/clients"), &data, 120)) {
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
        if (!val.isObject()) continue;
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
            c.geometry = QRect(at.at(0).toInt(), at.at(1).toInt(),
                               sz.at(0).toInt(), sz.at(1).toInt());
        }
        c.workspaceId = obj.value(QStringLiteral("workspace"))
                            .toObject()
                            .value(QStringLiteral("id"))
                            .toInt(-1);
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

namespace {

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
    if (!sendHyprlandCommandSync(QByteArrayLiteral("j/monitors"), &data, 120)) {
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
        encontrados.insert(m.value(QStringLiteral("activeWorkspace"))
                               .toObject()
                               .value(QStringLiteral("id"))
                               .toInt(-1));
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
        if (c.fullscreen
            || (screenGeom.isValid() && !c.geometry.isEmpty()
                && DockWindowManagement::activeWindowProbablyCoversWorkArea(c.geometry.size(), screenGeom.size(), 0.94, 0.86))) {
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
    if (!sendHyprlandCommandSync(QByteArrayLiteral("j/activewindow"), &data, 100)) {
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
        c.geometry = QRect(at.at(0).toInt(), at.at(1).toInt(),
                           sz.at(0).toInt(), sz.at(1).toInt());
    }
    c.workspaceId = obj.value(QStringLiteral("workspace"))
                        .toObject()
                        .value(QStringLiteral("id"))
                        .toInt(-1);

    {
        QMutexLocker locker(&s_hyprMutex);
        s_cachedActive.timestampMs = nowMs;
        s_cachedActive.activeWin = c;
    }
    return c;
}

bool DockHyprlandHelper::clientMatchesCommand(const HyprClient &client,
                                              const QString &command,
                                              const QHash<QString, QVariantMap> &knownApps)
{
    if (command.isEmpty() || (client.cls.isEmpty() && client.initialClass.isEmpty())) {
        return false;
    }

    const QString clientClsLower = client.cls.toLower();
    const QString initialClsLower = client.initialClass.toLower();
    const QString clientTitleLower = client.title.toLower();

    // 1. Dolphin & Scoped Targets (Downloads, Lixeira)
    if (command.startsWith(QStringLiteral("dolphin"), Qt::CaseInsensitive)
        || command.contains(QStringLiteral("/dolphin"), Qt::CaseInsensitive)
        || command.contains(QStringLiteral("org.kde.dolphin"), Qt::CaseInsensitive)) {
        const bool isDolphin = clientClsLower.contains(QStringLiteral("dolphin"))
            || initialClsLower.contains(QStringLiteral("dolphin"));
        if (!isDolphin) return false;

        const QString cmdLower = command.toLower();
        const bool isTrash = cmdLower.contains(QStringLiteral("trash:/"))
            || cmdLower.contains(QStringLiteral("trash://"))
            || cmdLower.contains(QStringLiteral("trash"));
        const bool isDownloads = cmdLower.contains(QStringLiteral("downloads"))
            || cmdLower.contains(QStringLiteral("download"));

        if (isTrash) {
            return titleLooksLikeTrash(clientTitleLower);
        }
        if (isDownloads) {
            return titleLooksLikeDownloads(clientTitleLower);
        }

        // Se for o Dolphin principal/geral (não scoped):
        // NÃO deve dar match se a janela aberta for Downloads ou Lixeira!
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
            if (clientClsLower == wmClass || initialClsLower == wmClass
                || clientClsLower.contains(wmClass) || wmClass.contains(clientClsLower)) {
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
        if (clientClsLower == execBase || initialClsLower == execBase
            || clientClsLower.contains(execBase) || execBase.contains(clientClsLower)) {
            return true;
        }

        // Navegadores
        if (execBase.contains(QStringLiteral("zen")) && (clientClsLower.contains(QStringLiteral("zen")) || initialClsLower.contains(QStringLiteral("zen")))) return true;
        if (execBase.contains(QStringLiteral("firefox")) && (clientClsLower.contains(QStringLiteral("firefox")) || initialClsLower.contains(QStringLiteral("firefox")))) return true;
        if (execBase.contains(QStringLiteral("chrom")) && (clientClsLower.contains(QStringLiteral("chrom")) || initialClsLower.contains(QStringLiteral("chrom")))) return true;
        if (execBase.contains(QStringLiteral("brave")) && (clientClsLower.contains(QStringLiteral("brave")) || initialClsLower.contains(QStringLiteral("brave")))) return true;
        if (execBase.contains(QStringLiteral("edge")) && (clientClsLower.contains(QStringLiteral("edge")) || initialClsLower.contains(QStringLiteral("edge")))) return true;
    }

    return false;
}

bool DockHyprlandHelper::isAppRunning(const QString &command,
                                      const QHash<QString, QVariantMap> &knownApps,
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

    // Dolphin e LACT dependem estritamente de janelas mapeadas no Hyprland (para não acenderem juntos via /proc)
    const QString execBase = DockProcessScanner::commandExecBasename(command);
    if (execBase == QLatin1String("dolphin") || execBase.contains(QLatin1String("dolphin"))
        || command.contains(QLatin1String("dolphin"), Qt::CaseInsensitive)
        || execBase == QLatin1String("lact") || command.contains(QLatin1String("lact"), Qt::CaseInsensitive)) {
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

bool DockHyprlandHelper::isAppFocused(const QString &command,
                                      const QHash<QString, QVariantMap> &knownApps)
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

namespace {

// Janelas do app: primeiro pela classe (clientMatchesCommand); se nenhuma
// bater, pelo processo dono da janela. Sem esse segundo passe a doca ficava
// incoerente: a bolinha de "em execução" acende pelo processo (isAppRunning),
// mas o clique procurava só pela classe, não achava janela e mandava abrir o
// app de novo -- app de instância única não fazia nada, e a janela seguia
// escondida na área 99.
QList<HyprClient> clientsForCommand(const QString &command,
                                    const QHash<QString, QVariantMap> &knownApps)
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

int DockHyprlandHelper::appWindowCount(const QString &command,
                                       const QHash<QString, QVariantMap> &knownApps)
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
        const int group = (currentWs >= 0 && c.workspaceId == currentWs) ? 0
                          : (c.workspaceId == kMinimizedWorkspace)       ? 1
                                                                         : 2;
        const int recency = c.focusHistoryId >= 0 ? c.focusHistoryId
                                                  : std::numeric_limits<int>::max();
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
        runLua(QStringLiteral("hl.dispatch(hl.dsp.window.move({ workspace = ") + wsId
               + QStringLiteral(", window = ") + win + QStringLiteral(" })); hl.dispatch(hl.dsp.focus({ window = ")
               + win + QStringLiteral(" }))"));
        return;
    }
    const QString batch = QStringLiteral("[[BATCH]]dispatch movetoworkspace ") + wsId
        + QStringLiteral(",address:") + address
        + QStringLiteral(";dispatch focuswindow address:") + address;
    sendHyprlandCommandAsync(batch.toUtf8(), QStringLiteral("focusWindow"), false);
}

void DockHyprlandHelper::closeWindow(const QString &address)
{
    if (address.isEmpty()) {
        return;
    }
    if (usesLuaIpc()) {
        runLua(QStringLiteral("hl.dispatch(hl.dsp.window.close({ window = ")
               + luaString(QStringLiteral("address:") + address) + QStringLiteral(" }))"));
        return;
    }
    dispatch(QStringLiteral("closewindow"), QStringLiteral("address:") + address);
}

bool DockHyprlandHelper::anyDolphinWindowExists()
{
    const QList<HyprClient> clients = getClients();
    for (const HyprClient &c : clients) {
        if (c.cls.contains(QStringLiteral("dolphin"), Qt::CaseInsensitive)
            || c.initialClass.contains(QStringLiteral("dolphin"), Qt::CaseInsensitive)) {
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
        const bool isDolphin = c.cls.contains(QStringLiteral("dolphin"), Qt::CaseInsensitive)
            || c.initialClass.contains(QStringLiteral("dolphin"), Qt::CaseInsensitive);
        if (!isDolphin) continue;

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
        const bool isDolphin = c.cls.contains(QStringLiteral("dolphin"), Qt::CaseInsensitive)
            || c.initialClass.contains(QStringLiteral("dolphin"), Qt::CaseInsensitive);
        if (!isDolphin) continue;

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
        const bool isDolphin = c.cls.contains(QStringLiteral("dolphin"), Qt::CaseInsensitive)
            || c.initialClass.contains(QStringLiteral("dolphin"), Qt::CaseInsensitive);
        if (!isDolphin) continue;

        const QString titleLower = c.title.toLower();
        if (isTrash ? titleLooksLikeTrash(titleLower) : titleLooksLikeDownloads(titleLower)) {
            list.append(c.address);
        }
    }
    return list;
}

void DockHyprlandHelper::minimizeWindow(const QString &address)
{
    if (address.isEmpty()) return;
    if (usesLuaIpc()) {
        runLua(QStringLiteral("hl.dispatch(hl.dsp.window.move({ workspace = ") + QString::number(kMinimizedWorkspace)
               + QStringLiteral(", follow = false, window = ") + luaString(QStringLiteral("address:") + address)
               + QStringLiteral(" }))"));
        return;
    }
    dispatch(QStringLiteral("movetoworkspacesilent"),
             QString::number(kMinimizedWorkspace) + QStringLiteral(",address:") + address);
}

// ---------------------------------------------------------------------------
// Configuracao em runtime do compositor (.socket.sock)
// ---------------------------------------------------------------------------

void DockHyprlandHelper::dispatch(const QString &dispatcher, const QString &args)
{
    if (!isHyprlandActive() || dispatcher.isEmpty()) {
        return;
    }
    const QString cmd = args.isEmpty()
        ? (QStringLiteral("/dispatch ") + dispatcher)
        : (QStringLiteral("/dispatch ") + dispatcher + QLatin1Char(' ') + args);
    sendHyprlandCommandAsync(cmd.toUtf8(), QStringLiteral("dispatch ") + dispatcher, false);
}

void DockHyprlandHelper::applyKeyword(const QStringList &keywordArgs)
{
    if (!isHyprlandActive() || keywordArgs.isEmpty()) {
        return;
    }
    const QString joined = keywordArgs.join(QLatin1Char(' '));
    const QString payload = QStringLiteral("/keyword ") + joined;
    sendHyprlandCommandAsync(payload.toUtf8(), QStringLiteral("keyword ") + joined, true);
}

bool DockHyprlandHelper::usesLuaIpc()
{
    static const bool lua = []() -> bool {
        if (!isHyprlandActive()) {
            return false;
        }
        QByteArray data;
        if (!sendHyprlandCommandSync(QByteArrayLiteral("/eval return 1"), &data, 300)) {
            return false;
        }
        const QString reply = QString::fromUtf8(data).trimmed();
        return reply.compare(QStringLiteral("ok"), Qt::CaseInsensitive) == 0;
    }();
    return lua;
}

void DockHyprlandHelper::runLua(const QString &code)
{
    if (!isHyprlandActive() || code.isEmpty()) {
        return;
    }
    const QString payload = QStringLiteral("/eval ") + code;
    sendHyprlandCommandAsync(payload.toUtf8(), code, true);
}

QString DockHyprlandHelper::luaString(const QString &text)
{
    QString out = text;
    out.replace(QLatin1Char('\\'), QStringLiteral("\\\\"));
    out.replace(QLatin1Char('\''), QStringLiteral("\\'"));
    out.replace(QLatin1Char('\n'), QStringLiteral("\\n"));
    return QLatin1Char('\'') + out + QLatin1Char('\'');
}

namespace {
// "SUPER ALT, D" -> "SUPER + ALT + D" (formato de tecla do hl.bind)
QString luaKeyCombo(const QString &combo)
{
    const int comma = combo.indexOf(QLatin1Char(','));
    const QString mods = comma >= 0 ? combo.left(comma) : QString();
    const QString key = (comma >= 0 ? combo.mid(comma + 1) : combo).trimmed();
    QStringList parts = mods.split(QLatin1Char(' '), Qt::SkipEmptyParts);
    parts << key;
    return parts.join(QStringLiteral(" + "));
}
} // namespace

void DockHyprlandHelper::bindExec(const QString &combo, const QString &command)
{
    if (combo.isEmpty()) {
        return;
    }
    if (usesLuaIpc()) {
        runLua(QStringLiteral("hl.bind(") + luaString(luaKeyCombo(combo)) + QStringLiteral(", hl.dsp.exec_cmd(")
               + luaString(command) + QStringLiteral("))"));
        return;
    }
    applyKeyword({QStringLiteral("bind"), combo + QStringLiteral(", exec, ") + command});
}

void DockHyprlandHelper::rebindExec(const QString &combo, const QString &command)
{
    if (combo.isEmpty()) {
        return;
    }

    // Remover e registar na MESMA chamada, de proposito.
    //
    // O `hl.bind` (e o `hyprctl keyword bind` antes dele) ACRESCENTA um bind,
    // nao substitui. E os binds de runtime pertencem ao compositor, nao ao
    // processo: ao reiniciar a doca, o bind da instancia anterior continua la'.
    //
    // Em duas chamadas separadas os dois hyprctl correriam em paralelo e o bind
    // podia chegar antes do unbind -- que o apagaria a seguir. Numa chamada so'
    // a ordem fica garantida, e o resultado e' idempotente: chamar N vezes
    // deixa sempre exactamente um bind.
    if (usesLuaIpc()) {
        const QString chave = luaString(luaKeyCombo(combo));
        runLua(QStringLiteral("hl.unbind(") + chave + QStringLiteral("); hl.bind(") + chave
               + QStringLiteral(", hl.dsp.exec_cmd(") + luaString(command) + QStringLiteral("))"));
        return;
    }

    // O [[BATCH]] corre os comandos em sequencia numa unica ligacao no .socket.sock.
    const QString batch = QStringLiteral("[[BATCH]]keyword unbind ") + combo
        + QStringLiteral(";keyword bind ") + combo
        + QStringLiteral(", exec, ") + command;
    sendHyprlandCommandAsync(batch.toUtf8(), QStringLiteral("rebind ") + combo, true);
}

void DockHyprlandHelper::unbind(const QString &combo)
{
    if (combo.isEmpty()) {
        return;
    }
    if (usesLuaIpc()) {
        runLua(QStringLiteral("hl.unbind(") + luaString(luaKeyCombo(combo)) + QStringLiteral(")"));
        return;
    }
    applyKeyword({QStringLiteral("unbind"), combo});
}

namespace {

// O Hyprland 0.4x aceitava "layerrule = blur,<namespace>". A partir das series
// 0.5x a gramatica mudou para "layerrule = blur on, match:namespace <ns>", e a
// forma antiga passou a ser REJEITADA com "invalid field blur: missing a value"
// -- silenciosamente, porque o hyprctl devolve o erro mas ninguem o le.
//
// O efeito pratico da rejeicao era o ignorezero nunca chegar ao compositor: o
// blur passava a vazar pela parte transparente da superficie e deixava uma
// faixa borrada visivel no rodape quando o auto-ocultar recolhia a doca.
//
// Em vez de comparar numeros de versao (fragil, e a doca e' distribuida via
// AUR para utilizadores em versoes diferentes), sondamos uma vez: mandamos uma
// regra na sintaxe nova para um namespace inexistente e vemos se o compositor
// responde "ok". A sonda e' inofensiva -- a regra nunca casa com superficie
// nenhuma -- e o resultado fica em cache para o resto da sessao.
bool useModernLayerRuleSyntax()
{
    static const bool modern = []() -> bool {
        QByteArray data;
        if (!sendHyprlandCommandSync(
                QByteArrayLiteral("/keyword layerrule blur on, match:namespace agildodock-syntax-probe"),
                &data, 300)) {
            return false;
        }
        const QString reply = QString::fromUtf8(data).trimmed();
        return reply.compare(QStringLiteral("ok"), Qt::CaseInsensitive) == 0;
    }();
    return modern;
}

} // namespace

void DockHyprlandHelper::applyDockLayerRules()
{
    if (!isHyprlandActive()) {
        return;
    }

    // Os tres escopos LayerShell realmente usados pela doca:
    //   agildodock             -> main.cpp, a doca em si
    //   agildodock-appmenu     -> DockAppMenuWindow.qml, via initLayerShellPopup
    //   agildodock-contextmenu -> DockIconContextMenu.qml, via initLayerShellPopup
    // Se acrescentares outra superficie LayerShell, o escopo dela entra aqui.
    static const QStringList scopes = {
        QStringLiteral("agildodock"),
        QStringLiteral("agildodock-appmenu"),
        QStringLiteral("agildodock-contextmenu"),
    };

    if (usesLuaIpc()) {
        // Mesmo blur e mesmo limiar de ignore_alpha da sintaxe hyprlang abaixo
        // (o porque do 0.004 esta' explicado la').
        for (const QString &scope : scopes) {
            runLua(QStringLiteral("hl.layer_rule({ name = ") + luaString(QStringLiteral("agildodock-blur-") + scope)
                   + QStringLiteral(", match = { namespace = ") + luaString(QLatin1Char('^') + scope + QLatin1Char('$'))
                   + QStringLiteral(" }, blur = true, ignore_alpha = 0.004 })"));
        }
        return;
    }

    const bool modern = useModernLayerRuleSyntax();

    for (const QString &scope : scopes) {
        if (modern) {
            applyKeyword({QStringLiteral("layerrule"),
                          QStringLiteral("blur on, match:namespace ") + scope});
            // ignore_alpha e' o nome novo do antigo ignorezero: impede o blur de
            // "vazar" pelas zonas totalmente transparentes da superficie (cantos
            // arredondados, margens da doca -- e, sobretudo, a faixa fina que
            // sobra quando o auto-ocultar recolhe a doca).
            //
            // O valor e' deliberadamente minusculo para reproduzir a semantica do
            // ignorezero (ignorar apenas o que e' de fato transparente) sem
            // alcancar o fundo translucido da barra, que segue o bgOpacity do
            // utilizador e pode ser baixo.
            //
            // 0.01 ainda era alto demais: o preset Liquid Glass compunha ~0.0055
            // de alfa a meio da barra e essa faixa deixava de ser desfocada. O
            // limiar desce para 0.004 -- continua a excluir o que e' alfa zero
            // (cantos, doca recolhida) e ja' nao morde o vidro pintado. O piso
            // de 3% no substrato do DockBlurBackground faz o resto.
            applyKeyword({QStringLiteral("layerrule"),
                          QStringLiteral("ignore_alpha 0.004, match:namespace ") + scope});
        } else {
            applyKeyword({QStringLiteral("layerrule"), QStringLiteral("blur,") + scope});
            applyKeyword({QStringLiteral("layerrule"), QStringLiteral("ignorezero,") + scope});
        }
    }
}

// ---------------------------------------------------------------------------
// Listener de eventos (.socket2.sock)
// ---------------------------------------------------------------------------

DockHyprlandEventListener::DockHyprlandEventListener(QObject *parent)
    : QObject(parent)
{
}

bool DockHyprlandEventListener::start()
{
    if (!DockHyprlandHelper::isHyprlandActive() || m_socket) {
        return false;
    }
    return connectToSocket();
}

/*!
 * Volta a tentar a ligacao, com recuo progressivo de 1s ate' 30s.
 *
 * Sem isto, uma unica queda do socket deixava a doca surda para sempre: era
 * nessa ligacao que chegava o `configreloaded` que repoe as layerrule e os
 * atalhos (que o hyprctl aplica so' em runtime), e tambem os eventos de
 * janela. A doca continuava a funcionar, mas sem blur nem atalhos ate' ao
 * proximo reinicio -- e sem nada que ligasse uma coisa a outra.
 */
void DockHyprlandEventListener::scheduleReconnect()
{
    if (m_socket) {
        m_socket->deleteLater();
        m_socket = nullptr;
    }
    m_buffer.clear();

    if (!m_reconnectTimer) {
        m_reconnectTimer = new QTimer(this);
        m_reconnectTimer->setSingleShot(true);
        connect(m_reconnectTimer, &QTimer::timeout, this, [this]() {
            if (!connectToSocket()) {
                scheduleReconnect();
            }
        });
    }
    if (m_reconnectTimer->isActive()) {
        return;
    }

    m_reconnectDelayMs = m_reconnectDelayMs <= 0
        ? 1000
        : qMin(m_reconnectDelayMs * 2, 30000);
    m_reconnectTimer->start(m_reconnectDelayMs);
}

bool DockHyprlandEventListener::connectToSocket()
{
    const QString path = hyprlandSocketPath(QStringLiteral(".socket2.sock"));
    if (path.isEmpty()) {
        return false;
    }

    m_socket = new QLocalSocket(this);
    connect(m_socket, &QLocalSocket::readyRead, this, &DockHyprlandEventListener::onReadyRead);
    connect(m_socket, &QLocalSocket::connected, this, [this]() {
        // Ligou: zera o recuo para a proxima queda recomecar em 1s.
        m_reconnectDelayMs = 0;
    });
    connect(m_socket, &QLocalSocket::disconnected, this, &DockHyprlandEventListener::scheduleReconnect);
    connect(m_socket, &QLocalSocket::errorOccurred, this,
            [this](QLocalSocket::LocalSocketError) { scheduleReconnect(); });
    m_socket->connectToServer(path, QIODevice::ReadOnly);
    // Ligacao assincrona de proposito: nao ha' motivo para bloquear o arranque
    // da doca por causa disto. Se falhar, perde-se apenas a reaplicacao
    // automatica depois de um `hyprctl reload`.
    return true;
}

void DockHyprlandEventListener::onReadyRead()
{
    if (!m_socket) {
        return;
    }
    m_buffer.append(m_socket->readAll());

    // O protocolo do socket2 e' uma linha por evento: "nome>>dados".
    int nl;
    while ((nl = m_buffer.indexOf('\n')) >= 0) {
        const QByteArray line = m_buffer.left(nl);
        m_buffer.remove(0, nl + 1);
        if (line.startsWith("configreloaded")) {
            Q_EMIT configReloaded();
            continue;
        }
        // Eventos que mudam o conjunto de janelas ou o foco. Reagir a eles e'
        // mais barato e mais fresco do que esperar a varredura periodica: a
        // releitura corre fora da thread da GUI e deixa a cache quente antes
        // de o QML perguntar se a app esta' aberta ou em foco.
        static const QList<QByteArray> kWindowEvents = {
            QByteArrayLiteral("openwindow"),
            QByteArrayLiteral("closewindow"),
            QByteArrayLiteral("movewindow"),
            QByteArrayLiteral("activewindow"),
            QByteArrayLiteral("fullscreen"),
            QByteArrayLiteral("changefloatingmode"),
        };
        for (const QByteArray &ev : kWindowEvents) {
            if (line.startsWith(ev)) {
                Q_EMIT windowsChanged();
                break;
            }
        }
    }

    // Rede de seguranca: se algum evento gigante chegar sem newline, nao
    // deixar o buffer crescer sem limite.
    if (m_buffer.size() > 64 * 1024) {
        m_buffer.clear();
    }
}
