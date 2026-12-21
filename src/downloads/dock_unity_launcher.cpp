#include "dock_unity_launcher.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>

DockUnityLauncherService::DockUnityLauncherService(QObject *parent) : QObject(parent)
{
    registerUnityService();
    connectUpdateSignal();
}

void DockUnityLauncherService::registerUnityService()
{
    QDBusConnection session = QDBusConnection::sessionBus();
    const QString unityService = QStringLiteral("com.canonical.Unity");

    // Latte/outra dock pode já possuir o nome — só escutamos LauncherEntry nesse caso.
    if (QDBusConnectionInterface *bus = session.interface()) {
        if (bus->isServiceRegistered(unityService)) {
            m_unityServiceRegistered = false;
            return;
        }
    }

    session.registerObject(QStringLiteral("/Unity"), this);
    m_unityServiceRegistered = session.registerService(unityService);
}

void DockUnityLauncherService::connectUpdateSignal()
{
    // A especificação com.canonical.Unity.LauncherEntry publica atualizações por broadcast
    // do sinal Update(s a{sv}); nunca fazemos Introspect bloqueante em worker threads sobre
    // sessionBus(), evitando corrupção de estado do QDBusConnection e saturação do QThreadPool.
    m_updateSignalConnected = QDBusConnection::sessionBus().connect(
        QString(), QString(), QStringLiteral("com.canonical.Unity.LauncherEntry"), QStringLiteral("Update"), this,
        SLOT(onUnityLauncherUpdate(QString, QMap<QString, QVariant>)));
}

bool DockUnityLauncherService::introspectionContainsLauncherEntry(const QString &xml)
{
    return xml.contains(QStringLiteral("com.canonical.Unity.LauncherEntry"));
}

void DockUnityLauncherService::rescanExistingLauncherEntries()
{
    // Mantido por compatibilidade de API: LauncherEntry é 100% orientado a sinais broadcast.
}

void DockUnityLauncherService::onUnityLauncherUpdate(const QString &appUri, const QMap<QString, QVariant> &properties)
{
    emit launcherUpdateReceived(appUri, properties);
}

bool DockUnityLauncherService::unityServiceRegistered() const
{
    return m_unityServiceRegistered;
}

bool DockUnityLauncherService::updateSignalConnected() const
{
    return m_updateSignalConnected;
}
