#include "dock_hyprland_helper.h"
#include "dock_hyprland_ipc_p.h"

#include <QCoreApplication>
#include <QDebug>
#include <QElapsedTimer>
#include <QFile>
#include <QLocalSocket>
#include <QThread>
#include <QTimer>

#include <memory>

namespace DockHyprlandIpc
{

QString hyprlandSocketPath(const QString &socketFile)
{
    const QByteArray sig = qgetenv("HYPRLAND_INSTANCE_SIGNATURE");
    if (sig.isEmpty()) {
        return {};
    }
    const QString sigStr = QString::fromLocal8Bit(sig);
    const QByteArray runtimeDir = qgetenv("XDG_RUNTIME_DIR");
    if (!runtimeDir.isEmpty()) {
        const QString modernPath =
            QString::fromLocal8Bit(runtimeDir) + QStringLiteral("/hypr/") + sigStr + QLatin1Char('/') + socketFile;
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
bool sendHyprlandCommandSync(const QByteArray &payload, QByteArray *replyOut, int timeoutMs)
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
                const QString detail =
                    !reply.isEmpty() ? reply : (!errText.isEmpty() ? errText : QStringLiteral("(sem resposta)"));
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
    QObject::connect(sock, &QLocalSocket::readyRead, sock, [sock, state]() { state->reply.append(sock->readAll()); });
    QObject::connect(sock, &QLocalSocket::disconnected, sock, [finalize]() { finalize(true, QString()); });
    QObject::connect(sock, &QLocalSocket::errorOccurred, sock, [sock, finalize](QLocalSocket::LocalSocketError err) {
        if (err == QLocalSocket::PeerClosedError) {
            finalize(true, QString());
        } else {
            finalize(false, sock->errorString());
        }
    });
    QObject::connect(timeout, &QTimer::timeout, sock,
                     [finalize]() { finalize(false, QStringLiteral("timeout no .socket.sock")); });

    timeout->start(2000);
    sock->connectToServer(path, QIODevice::ReadWrite);
}

} // namespace DockHyprlandIpc

// ---------------------------------------------------------------------------
// Configuracao em runtime do compositor (.socket.sock)
// ---------------------------------------------------------------------------

void DockHyprlandHelper::dispatch(const QString &dispatcher, const QString &args)
{
    if (!isHyprlandActive() || dispatcher.isEmpty()) {
        return;
    }
    const QString cmd = args.isEmpty() ? (QStringLiteral("/dispatch ") + dispatcher)
                                       : (QStringLiteral("/dispatch ") + dispatcher + QLatin1Char(' ') + args);
    DockHyprlandIpc::sendHyprlandCommandAsync(cmd.toUtf8(), QStringLiteral("dispatch ") + dispatcher, false);
}

void DockHyprlandHelper::applyKeyword(const QStringList &keywordArgs)
{
    if (!isHyprlandActive() || keywordArgs.isEmpty()) {
        return;
    }
    const QString joined = keywordArgs.join(QLatin1Char(' '));
    const QString payload = QStringLiteral("/keyword ") + joined;
    DockHyprlandIpc::sendHyprlandCommandAsync(payload.toUtf8(), QStringLiteral("keyword ") + joined, true);
}

bool DockHyprlandHelper::usesLuaIpc()
{
    static const bool lua = []() -> bool {
        if (!isHyprlandActive()) {
            return false;
        }
        QByteArray data;
        if (!DockHyprlandIpc::sendHyprlandCommandSync(QByteArrayLiteral("/eval return 1"), &data, 300)) {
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
    DockHyprlandIpc::sendHyprlandCommandAsync(payload.toUtf8(), code, true);
}

QString DockHyprlandHelper::luaString(const QString &text)
{
    QString out = text;
    out.replace(QLatin1Char('\\'), QStringLiteral("\\\\"));
    out.replace(QLatin1Char('\''), QStringLiteral("\\'"));
    out.replace(QLatin1Char('\n'), QStringLiteral("\\n"));
    return QLatin1Char('\'') + out + QLatin1Char('\'');
}

namespace
{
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

// O Hyprland 0.4x aceitava "layerrule = blur,<namespace>". A partir das series
// 0.5x a gramatica mudou para "layerrule = blur on, match:namespace <ns>", e a
// forma antiga passou a ser REJEITADA com "invalid field blur: missing a value"
// -- silenciosamente, porque o hyprctl devolve o erro mas ninguem o le.
bool useModernLayerRuleSyntax()
{
    static const bool modern = []() -> bool {
        QByteArray data;
        if (!DockHyprlandIpc::sendHyprlandCommandSync(
                QByteArrayLiteral("/keyword layerrule blur on, match:namespace agildodock-syntax-probe"), &data, 300)) {
            return false;
        }
        const QString reply = QString::fromUtf8(data).trimmed();
        return reply.compare(QStringLiteral("ok"), Qt::CaseInsensitive) == 0;
    }();
    return modern;
}
} // namespace

void DockHyprlandHelper::bindExec(const QString &combo, const QString &command)
{
    if (combo.isEmpty()) {
        return;
    }
    if (usesLuaIpc()) {
        runLua(QStringLiteral("hl.bind(") + luaString(luaKeyCombo(combo)) + QStringLiteral(", hl.dsp.exec_cmd(") +
               luaString(command) + QStringLiteral("))"));
        return;
    }
    applyKeyword({QStringLiteral("bind"), combo + QStringLiteral(", exec, ") + command});
}

void DockHyprlandHelper::rebindExec(const QString &combo, const QString &command)
{
    if (combo.isEmpty()) {
        return;
    }

    // Remover e registar na MESMA chamada, de proposito (ver notas históricas de race condition).
    if (usesLuaIpc()) {
        const QString chave = luaString(luaKeyCombo(combo));
        runLua(QStringLiteral("hl.unbind(") + chave + QStringLiteral("); hl.bind(") + chave +
               QStringLiteral(", hl.dsp.exec_cmd(") + luaString(command) + QStringLiteral("))"));
        return;
    }

    // O [[BATCH]] corre os comandos em sequencia numa unica ligacao no .socket.sock.
    const QString batch = QStringLiteral("[[BATCH]]keyword unbind ") + combo + QStringLiteral(";keyword bind ") +
                          combo + QStringLiteral(", exec, ") + command;
    DockHyprlandIpc::sendHyprlandCommandAsync(batch.toUtf8(), QStringLiteral("rebind ") + combo, true);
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

void DockHyprlandHelper::applyDockLayerRules()
{
    if (!isHyprlandActive()) {
        return;
    }

    // Escopos LayerShell com vidro translúcido usados pela doca e barra superior.
    static const QStringList scopes = {
        QStringLiteral("agildodock"),
        QStringLiteral("agildodock-appmenu"),
        QStringLiteral("agildodock-contextmenu"),
        QStringLiteral("agildodock-topbar"),
        QStringLiteral("agildodock-topbar-popup"),
    };

    if (usesLuaIpc()) {
        for (const QString &scope : scopes) {
            const bool isAppMenu = (scope == QLatin1String("agildodock-appmenu"));
            const bool isNoAnimLayer = (scope == QLatin1String("agildodock") || scope == QLatin1String("agildodock-topbar"));
            runLua(QStringLiteral("hl.layer_rule({ name = ") + luaString(QStringLiteral("agildodock-blur-") + scope) +
                   QStringLiteral(", match = { namespace = ") + luaString(QLatin1Char('^') + scope + QLatin1Char('$')) +
                   QStringLiteral(" }, blur = true, ignore_alpha = 0.004") +
                   (isAppMenu ? QStringLiteral(", animation = 'popin 85%'")
                              : (isNoAnimLayer ? QStringLiteral(", no_anim = true") : QString())) +
                   QStringLiteral(" })"));
        }
        return;
    }

    const bool modern = useModernLayerRuleSyntax();

    for (const QString &scope : scopes) {
        const bool isAppMenu = (scope == QLatin1String("agildodock-appmenu"));
        const bool isNoAnimLayer = (scope == QLatin1String("agildodock") || scope == QLatin1String("agildodock-topbar"));
        if (modern) {
            applyKeyword({QStringLiteral("layerrule"), QStringLiteral("blur on, match:namespace ") + scope});
            applyKeyword({QStringLiteral("layerrule"), QStringLiteral("ignore_alpha 0.004, match:namespace ") + scope});
            if (isAppMenu) {
                applyKeyword(
                    {QStringLiteral("layerrule"), QStringLiteral("animation popin 85%, match:namespace ") + scope});
            } else if (isNoAnimLayer) {
                applyKeyword({QStringLiteral("layerrule"), QStringLiteral("animation none, match:namespace ") + scope});
            }
        } else {
            applyKeyword({QStringLiteral("layerrule"), QStringLiteral("blur,") + scope});
            applyKeyword({QStringLiteral("layerrule"), QStringLiteral("ignorezero,") + scope});
            if (isAppMenu) {
                applyKeyword({QStringLiteral("layerrule"), QStringLiteral("animation popin 85%,") + scope});
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Listener de eventos (.socket2.sock)
// ---------------------------------------------------------------------------

DockHyprlandEventListener::DockHyprlandEventListener(QObject *parent) : QObject(parent) {}

bool DockHyprlandEventListener::start()
{
    if (!DockHyprlandHelper::isHyprlandActive() || m_socket) {
        return false;
    }
    return connectToSocket();
}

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

    m_reconnectDelayMs = m_reconnectDelayMs <= 0 ? 1000 : qMin(m_reconnectDelayMs * 2, 30000);
    m_reconnectTimer->start(m_reconnectDelayMs);
}

bool DockHyprlandEventListener::connectToSocket()
{
    const QString path = DockHyprlandIpc::hyprlandSocketPath(QStringLiteral(".socket2.sock"));
    if (path.isEmpty()) {
        return false;
    }

    m_socket = new QLocalSocket(this);
    connect(m_socket, &QLocalSocket::readyRead, this, &DockHyprlandEventListener::onReadyRead);
    connect(m_socket, &QLocalSocket::connected, this, [this]() { m_reconnectDelayMs = 0; });
    connect(m_socket, &QLocalSocket::disconnected, this, &DockHyprlandEventListener::scheduleReconnect);
    connect(m_socket, &QLocalSocket::errorOccurred, this,
            [this](QLocalSocket::LocalSocketError) { scheduleReconnect(); });
    m_socket->connectToServer(path, QIODevice::ReadOnly);
    return true;
}

void DockHyprlandEventListener::onReadyRead()
{
    if (!m_socket) {
        return;
    }
    m_buffer.append(m_socket->readAll());

    int nl;
    while ((nl = m_buffer.indexOf('\n')) >= 0) {
        const QByteArray line = m_buffer.left(nl);
        m_buffer.remove(0, nl + 1);
        if (line.startsWith("configreloaded")) {
            Q_EMIT configReloaded();
            continue;
        }
        static const QList<QByteArray> kWindowEvents = {
            QByteArrayLiteral("openwindow"), QByteArrayLiteral("closewindow"),
            QByteArrayLiteral("movewindow"), QByteArrayLiteral("activewindow"),
            QByteArrayLiteral("fullscreen"), QByteArrayLiteral("changefloatingmode"),
        };
        for (const QByteArray &ev : kWindowEvents) {
            if (line.startsWith(ev)) {
                Q_EMIT windowsChanged();
                break;
            }
        }
    }

    if (m_buffer.size() > 64 * 1024) {
        m_buffer.clear();
    }
}
