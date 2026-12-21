#ifndef DOCK_UNITY_LAUNCHER_H
#define DOCK_UNITY_LAUNCHER_H

#include <QMap>
#include <QObject>
#include <QString>
#include <QVariant>

/// Escuta progresso e badges via com.canonical.Unity.LauncherEntry (sinais broadcast na thread principal).
class DockUnityLauncherService : public QObject
{
    Q_OBJECT

  public:
    explicit DockUnityLauncherService(QObject *parent = nullptr);

    void rescanExistingLauncherEntries();

    bool unityServiceRegistered() const;
    bool updateSignalConnected() const;

    static bool introspectionContainsLauncherEntry(const QString &xml);

  signals:
    void launcherUpdateReceived(const QString &appUri, const QMap<QString, QVariant> &properties);

  public slots:
    void onUnityLauncherUpdate(const QString &appUri, const QMap<QString, QVariant> &properties);

  private:
    void registerUnityService();
    void connectUpdateSignal();

    bool m_unityServiceRegistered = false;
    bool m_updateSignalConnected = false;
};

#endif // DOCK_UNITY_LAUNCHER_H
