#ifndef DOCK_PROCESS_SCANNER_H
#define DOCK_PROCESS_SCANNER_H

#include <QString>
#include <QStringList>
#include <QVariantMap>

class DockProcessScanner
{
  public:
    static QString readProcCmdlineFile(const QString &path);
    static QStringList splitCmdlineArgv(const QString &cmdLineLower);
    static QString commandExecBasename(const QString &command);
    static QString canonicalAppToken(const QString &command);
    static QString primaryExecToken(const QString &cmdLineLower);
    static QStringList execAliases(const QString &execBase);
    static bool isIgnoredBackgroundProcess(const QString &cmdLineLower);
    static bool commandMatchesRunningCmdLine(const QString &cmdLineLower, const QString &command);
    static bool appMatchesRunningCmdLine(const QString &cmdLineLower, const QVariantMap &app);
};

#endif // DOCK_PROCESS_SCANNER_H
