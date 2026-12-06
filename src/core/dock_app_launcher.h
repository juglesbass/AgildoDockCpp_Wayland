#ifndef DOCK_APP_LAUNCHER_H
#define DOCK_APP_LAUNCHER_H

#include <QProcessEnvironment>
#include <QString>
#include <QStringList>

class TaskBackend;

class DockAppLauncher
{
  public:
    struct LaunchPlan {
        QString program;
        QStringList arguments;

        bool isValid() const { return !program.isEmpty(); }
    };

    struct DesktopLaunchInfo {
        QString appId;
        QString exec;
        QString workingDir;
        bool terminal = false;
        bool dbusActivatable = false;

        bool isValid() const { return !exec.isEmpty() || (dbusActivatable && !appId.isEmpty()); }
    };

    explicit DockAppLauncher(TaskBackend *backend);

    static LaunchPlan parseExecCommand(const QString &command);
    static DesktopLaunchInfo parseDesktopLaunchInfo(const QString &desktopPath);
    static bool isValidCustomCommandSyntax(const QString &command, QString *reasonOut = nullptr);
    static bool isValidCustomCommand(const QString &command, QString *reasonOut = nullptr);
    static LaunchPlan resolveLaunchPlan(const QString &command, const QString &desktopPath,
                                        const QString &kioclientExecutable, const QString &gioExecutable);
    static LaunchPlan resolveLaunchPlan(const QString &command, const QString &desktopPath = QString());
    static bool startDetachedInAppScope(const QString &program, const QStringList &arguments, const QString &workingDir,
                                        const QProcessEnvironment &env, const QString &appNameHint = QString());

    void forceLaunchApp(const QString &command);
    bool tryShowAppWindowOverview(const QString &command);
    void completeLaunchApp(const QString &command, const QString &winId);
    void launchApp(const QString &command);
    void completeCloseApp(const QString &command, const QString &winId);
    void closeApp(const QString &command);
    void minimizeApp(const QString &command);
    void cycleAppWindows(const QString &command, int direction);

  private:
    TaskBackend *m_backend;
};

#endif // DOCK_APP_LAUNCHER_H
