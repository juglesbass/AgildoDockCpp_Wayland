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

namespace
{
double s_dockBlurIgnoreAlpha = 0.035;
double s_topBarBlurIgnoreAlpha = 0.035;
bool s_dockBlurInitialized = false;
bool s_topBarBlurInitialized = false;

double computeBlurIgnoreAlpha(double surfaceAlpha)
{
    // Limita o corte de blur a ~42% da opacidade efetiva da superfície (em passos de 0.02):
    // em temas como Hyprland Notch (0.88 → 0.36) mantém o vidro fosco sem halo serrilhado
    // nas curvas, sem abrir buracos no Liquid Glass translúcido (0.03).
    const double quantized = qRound(surfaceAlpha * 0.42 * 50.0) / 50.0;
    return qBound(0.03, quantized, 0.42);
}
} // namespace

void DockHyprlandHelper::updateBarBlurIgnoreAlpha(bool isTopBar, double surfaceAlpha)
{
    if (!isHyprlandActive()) {
        return;
    }
    const double nextAlpha = computeBlurIgnoreAlpha(surfaceAlpha);
    bool &initialized = isTopBar ? s_topBarBlurInitialized : s_dockBlurInitialized;
    double &alphaSlot = isTopBar ? s_topBarBlurIgnoreAlpha : s_dockBlurIgnoreAlpha;
    if (initialized && qAbs(alphaSlot - nextAlpha) < 0.005) {
        return;
    }
    initialized = true;
    alphaSlot = nextAlpha;
    const QString scope = isTopBar ? QStringLiteral("agildodock-topbar") : QStringLiteral("agildodock");
    const QString alphaStr = QString::number(nextAlpha, 'f', 3);
    if (usesLuaIpc()) {
        const QString stmt =
            QStringLiteral("hl.layer_rule({ name = ") + luaString(QStringLiteral("agildodock-blur-") + scope) +
            QStringLiteral(", match = { namespace = ") + luaString(QLatin1Char('^') + scope + QLatin1Char('$')) +
            QStringLiteral(" }, blur = true, ignore_alpha = ") + alphaStr + QStringLiteral(", no_anim = true })");
        runLua(stmt);
        return;
    }
    if (useModernLayerRuleSyntax()) {
        applyKeyword({QStringLiteral("layerrule"), QStringLiteral("blur on, match:namespace ") + scope});
        applyKeyword({QStringLiteral("layerrule"),
                      QStringLiteral("ignore_alpha ") + alphaStr + QStringLiteral(", match:namespace ") + scope});
    }
}

void DockHyprlandHelper::applyDockLayerRules()
{
    if (!isHyprlandActive()) {
        return;
    }

    // Escopos LayerShell com vidro translúcido usados pela doca e barra superior.
    struct LayerScopeRule {
        QLatin1String scope;
        bool noAnim;
        const char *animation;
        double ignoreAlpha; // -1.0 = doca, -2.0 = barra superior
    };
    static const LayerScopeRule rules[] = {
        {QLatin1String("agildodock"), true, nullptr, -1.0},
        {QLatin1String("agildodock-topbar"), true, nullptr, -2.0},
        {QLatin1String("agildodock-topbar-tip"), true, nullptr, 0.20},
        {QLatin1String("agildodock-appmenu"), false, "popin 85%", 0.20},
        {QLatin1String("agildodock-stack"), false, "popin 88%", 0.20},
        {QLatin1String("agildodock-contextmenu"), false, "popin 90%", 0.20},
        {QLatin1String("agildodock-contextmenu-sub"), false, "popin 90%", 0.20},
        {QLatin1String("agildodock-preview"), false, "popin 90%", 0.20},
        {QLatin1String("agildodock-topbar-popup"), false, "popin 90%", 0.20},
        {QLatin1String("agildodock-topbar-osd"), false, "popin 90%", 0.20},
        {QLatin1String("agildodock-topbar-toast"), false, "popin 90%", 0.20},
    };

    auto resolvedAlpha = [](double raw) {
        if (raw == -1.0) {
            return s_dockBlurIgnoreAlpha;
        }
        if (raw == -2.0) {
            return s_topBarBlurIgnoreAlpha;
        }
        return raw;
    };

    if (usesLuaIpc()) {
        QStringList stmts;
        stmts.reserve(sizeof(rules) / sizeof(rules[0]));
        for (const LayerScopeRule &r : rules) {
            const QString scope(r.scope);
            const QString alphaStr = QString::number(resolvedAlpha(r.ignoreAlpha), 'f', 3);
            QString stmt =
                QStringLiteral("hl.layer_rule({ name = ") + luaString(QStringLiteral("agildodock-blur-") + scope) +
                QStringLiteral(", match = { namespace = ") + luaString(QLatin1Char('^') + scope + QLatin1Char('$')) +
                QStringLiteral(" }, blur = true, ignore_alpha = ") + alphaStr;
            if (r.noAnim) {
                stmt += QStringLiteral(", no_anim = true");
            } else if (r.animation) {
                stmt += QStringLiteral(", animation = ") + luaString(QString::fromLatin1(r.animation));
            }
            stmt += QStringLiteral(" })");
            stmts.append(stmt);
        }
        stmts.append(QStringLiteral("hl.window_rule({ name = 'agildodock-config-runtime', match = { class = "
                                    "'^org\\\\.agildosoft\\\\.agildodock$' }, "
                                    "float = true, center = true, size = '900 720', animation = 'popin 88%', rounding "
                                    "= 16, border_size = 0 })"));
        runLua(stmts.join(QStringLiteral("; ")));
        return;
    }

    const bool modern = useModernLayerRuleSyntax();

    for (const LayerScopeRule &r : rules) {
        const QString scope(r.scope);
        const QString alphaStr = QString::number(resolvedAlpha(r.ignoreAlpha), 'f', 3);
        if (modern) {
            applyKeyword({QStringLiteral("layerrule"), QStringLiteral("blur on, match:namespace ") + scope});
            applyKeyword({QStringLiteral("layerrule"),
                          QStringLiteral("ignore_alpha ") + alphaStr + QStringLiteral(", match:namespace ") + scope});
            if (r.noAnim) {
                applyKeyword({QStringLiteral("layerrule"), QStringLiteral("animation none, match:namespace ") + scope});
            } else if (r.animation) {
                applyKeyword({QStringLiteral("layerrule"), QString::fromLatin1("animation ") +
                                                               QString::fromLatin1(r.animation) +
                                                               QStringLiteral(", match:namespace ") + scope});
            }
        } else {
            applyKeyword({QStringLiteral("layerrule"), QStringLiteral("blur,") + scope});
            applyKeyword({QStringLiteral("layerrule"), QStringLiteral("ignorezero,") + scope});
            if (r.animation) {
                applyKeyword(
                    {QStringLiteral("layerrule"),
                     QString::fromLatin1("animation ") + QString::fromLatin1(r.animation) + QLatin1Char(',') + scope});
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
    connect(m_socket, &QLocalSocket::connected, this, [this]() {
        const bool wasReconnect = m_reconnectDelayMs > 0;
        m_reconnectDelayMs = 0;
        if (wasReconnect) {
            Q_EMIT workspacesChanged();
            Q_EMIT windowsChanged();
        }
    });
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
        if (line.startsWith("submap>>")) {
            const QString name = QString::fromUtf8(line.mid(8)).trimmed();
            Q_EMIT submapChanged(name.compare(QLatin1String("default"), Qt::CaseInsensitive) == 0 ? QString() : name);
            continue;
        }
        if (line.startsWith("activespecialv2>>") || line.startsWith("activespecial>>")) {
            const int sep = line.indexOf(">>");
            const QString payload = QString::fromUtf8(line.mid(sep + 2));
            const QStringList parts = payload.split(QLatin1Char(','));
            // activespecialv2>><id>,<wsname>,<mon>  |  activespecial>><wsname>,<mon>
            QString wsName = line.startsWith("activespecialv2>>")
                                 ? (parts.size() >= 2 ? parts.at(1).trimmed() : QString())
                                 : (!parts.isEmpty() ? parts.at(0).trimmed() : QString());
            if (wsName.startsWith(QLatin1String("special:"), Qt::CaseInsensitive)) {
                wsName = wsName.mid(8);
            }
            Q_EMIT specialWorkspaceChanged(wsName);
            Q_EMIT windowsChanged();
            continue;
        }
        if (line.startsWith("urgent>>")) {
            QString addr = QString::fromUtf8(line.mid(8)).trimmed().toLower();
            if (!addr.isEmpty() && !addr.startsWith(QLatin1String("0x"))) {
                addr.prepend(QStringLiteral("0x"));
            }
            if (!addr.isEmpty()) {
                Q_EMIT urgentWindowChanged(addr);
                Q_EMIT windowsChanged();
            }
            continue;
        }
        static const QList<QByteArray> kWorkspaceEvents = {
            QByteArrayLiteral("workspacev2>>"),        QByteArrayLiteral("workspace>>"),
            QByteArrayLiteral("createworkspacev2>>"),  QByteArrayLiteral("createworkspace>>"),
            QByteArrayLiteral("destroyworkspacev2>>"), QByteArrayLiteral("destroyworkspace>>"),
            QByteArrayLiteral("moveworkspacev2>>"),    QByteArrayLiteral("moveworkspace>>"),
            QByteArrayLiteral("focusedmonv2>>"),       QByteArrayLiteral("focusedmon>>"),
        };
        bool handledWs = false;
        for (const QByteArray &ev : kWorkspaceEvents) {
            if (line.startsWith(ev)) {
                Q_EMIT workspacesChanged();
                Q_EMIT windowsChanged();
                handledWs = true;
                break;
            }
        }
        if (handledWs) {
            continue;
        }
        static const QList<QByteArray> kWindowEvents = {
            QByteArrayLiteral("openwindow"),    QByteArrayLiteral("closewindow"),
            QByteArrayLiteral("movewindow"),    QByteArrayLiteral("activewindow"),
            QByteArrayLiteral("fullscreen"),    QByteArrayLiteral("changefloatingmode"),
            QByteArrayLiteral("pin>>"),         QByteArrayLiteral("windowtitlev2>>"),
            QByteArrayLiteral("windowtitle>>"),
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
