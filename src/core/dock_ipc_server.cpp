#include "dock_ipc_server.h"

#include <QCryptographicHash>
#include <QDebug>
#include <QDir>
#include <QFileInfo>
#include <QLocalServer>
#include <QLocalSocket>
#include <QStandardPaths>

#include <unistd.h>

namespace {
    const char *kCmdOpenSettings = "open-settings";
    const char *kCmdToggleDock = "toggle-dock";
    constexpr qsizetype kMaxSocketPathBytes = 100;
    constexpr qint64 kMaxLineBytes = 256;
    constexpr qint64 kMaxBufferBytes = 1024;
}

QString DockIpcServer::socketName()
{
    QString baseDir;
    const QByteArray xdgRuntime = qgetenv("XDG_RUNTIME_DIR");
    if (!xdgRuntime.isEmpty()) {
        const QString candidate = QDir::cleanPath(QString::fromLocal8Bit(xdgRuntime).trimmed());
        if (!candidate.isEmpty() && QFileInfo(candidate).isDir()) {
            baseDir = candidate;
        }
    }
    if (baseDir.isEmpty()) {
        const QString runtimeLoc = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
        if (!runtimeLoc.isEmpty()) {
            const QString candidate = QDir::cleanPath(runtimeLoc);
            if (QFileInfo(candidate).isDir()) {
                baseDir = candidate;
            }
        }
    }

    bool useUidPrefix = false;
    if (baseDir.isEmpty()) {
        baseDir = QStringLiteral("/tmp");
        useUidPrefix = true;
    } else if (baseDir == QLatin1String("/tmp")) {
        useUidPrefix = true;
    }

    const QByteArray display = qgetenv("WAYLAND_DISPLAY");
    QString suffix = display.isEmpty() ? QStringLiteral("default")
                                       : QString::fromLocal8Bit(display).trimmed();
    suffix.replace(QLatin1Char('/'), QLatin1Char('_'));
    suffix.replace(QLatin1Char('\\'), QLatin1Char('_'));
    if (suffix.isEmpty()) {
        suffix = QStringLiteral("default");
    }

    const QString uidStr = QString::number(static_cast<qulonglong>(::getuid()));
    const QString prefix = useUidPrefix
        ? QStringLiteral("agildodock-%1-").arg(uidStr)
        : QStringLiteral("agildodock-");

    QString fullPath = baseDir + QLatin1Char('/') + prefix + suffix;
    if (fullPath.toLocal8Bit().size() > kMaxSocketPathBytes) {
        const QByteArray digest = QCryptographicHash::hash(fullPath.toUtf8(), QCryptographicHash::Sha256)
                                      .toHex()
                                      .left(16);
        const QString hashStr = QString::fromLatin1(digest);
        fullPath = baseDir + QLatin1Char('/') + prefix + hashStr;
        if (fullPath.toLocal8Bit().size() > kMaxSocketPathBytes) {
            fullPath = QStringLiteral("/tmp/agildodock-%1-%2").arg(uidStr, hashStr);
        }
    }
    return fullPath;
}

bool DockIpcServer::sendToRunningInstance(const QString &command, int timeoutMs)
{
    QLocalSocket socket;
    socket.connectToServer(socketName(), QIODevice::WriteOnly);
    if (!socket.waitForConnected(timeoutMs)) {
        return false;
    }

    socket.write(command.toUtf8() + '\n');
    if (!socket.waitForBytesWritten(timeoutMs)) {
        return false;
    }
    socket.disconnectFromServer();
    return true;
}

bool DockIpcServer::isAnotherInstanceRunning(int timeoutMs)
{
    QLocalSocket socket;
    socket.connectToServer(socketName(), QIODevice::ReadOnly);
    if (!socket.waitForConnected(timeoutMs)) {
        return false;
    }
    socket.disconnectFromServer();
    return true;
}

DockIpcServer::DockIpcServer(QObject *parent)
    : QObject(parent)
{
}

bool DockIpcServer::listen()
{
    if (m_server) {
        return m_server->isListening();
    }

    const QString name = socketName();

    // Limpa socket orfao deixado por um crash anterior. Sem isto o listen()
    // falha com AddressInUseError e a doca perde os atalhos globais para
    // sempre, ate' o utilizador apagar o ficheiro a' mao.
    //
    // Mas SO' se ninguem estiver do outro lado: antes esta linha corria sempre,
    // e por isso uma segunda doca roubava o socket a' primeira -- o canal de
    // instancia unica ficava a apontar para a instancia errada, e as duas docas
    // continuavam a correr sobrepostas.
    if (!isAnotherInstanceRunning(200)) {
        QLocalServer::removeServer(name);
    }

    m_server = new QLocalServer(this);
    m_server->setSocketOptions(QLocalServer::UserAccessOption);
    connect(m_server, &QLocalServer::newConnection, this, &DockIpcServer::onNewConnection);

    if (!m_server->listen(name)) {
        qWarning() << "AgildoDock: nao foi possivel escutar no socket" << name
                   << "-" << m_server->errorString();
        delete m_server;
        m_server = nullptr;
        return false;
    }
    return true;
}

void DockIpcServer::onNewConnection()
{
    while (QLocalSocket *client = m_server->nextPendingConnection()) {
        connect(client, &QLocalSocket::disconnected, client, &QLocalSocket::deleteLater);
        connect(client, &QLocalSocket::readyRead, this, [this, client]() {
            if (client->bytesAvailable() > kMaxBufferBytes) {
                client->disconnectFromServer();
                return;
            }
            while (client->canReadLine()) {
                const QByteArray raw = client->readLine(kMaxLineBytes);
                if (!raw.endsWith('\n')) {
                    client->disconnectFromServer();
                    return;
                }
                const QByteArray line = raw.trimmed();
                if (line == kCmdOpenSettings) {
                    Q_EMIT openSettingsRequested();
                } else if (line == kCmdToggleDock) {
                    Q_EMIT toggleDockRequested();
                }
            }
            if (client->bytesAvailable() >= kMaxLineBytes) {
                client->disconnectFromServer();
            }
        });
    }
}
