#include "dock_process_scanner.h"
#include "dock_browser_utils.h"

#include <QByteArray>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>

#include <cerrno>
#include <fcntl.h>
#include <unistd.h>

namespace
{

const QRegularExpression &genericExecRegex()
{
    static const QRegularExpression kGeneric(
        QStringLiteral("^(python[0-9.]*|bash|sh|dash|zsh|fish|perl|ruby|node|nodejs|java|env|electron[0-9]*)$"));
    return kGeneric;
}

QString stripQuotes(QString token)
{
    token = token.trimmed();
    token.remove(QLatin1Char('"')).remove(QLatin1Char('\''));
    return token;
}

QString stripKnownScriptExtension(const QString &fileNameLower)
{
    static const QStringList kScriptExts = {
        QStringLiteral(".py"), QStringLiteral(".sh"),  QStringLiteral(".pl"),  QStringLiteral(".rb"),
        QStringLiteral(".js"), QStringLiteral(".mjs"), QStringLiteral(".cjs"), QStringLiteral(".jar"),
    };
    for (const QString &ext : kScriptExts) {
        if (fileNameLower.endsWith(ext) && fileNameLower.size() > ext.size()) {
            return fileNameLower.left(fileNameLower.size() - ext.size());
        }
    }
    return fileNameLower;
}

QString extractEffectiveExec(const QStringList &rawTokens)
{
    const auto &kGeneric = genericExecRegex();
    bool inGenericWrapper = false;
    bool viaScriptInterpreter = false;
    QString currentGeneric;

    for (int i = 0; i < rawTokens.size(); ++i) {
        const QString tok = stripQuotes(rawTokens.at(i));
        if (tok.isEmpty()) {
            continue;
        }

        if (!inGenericWrapper) {
            if (!tok.startsWith(QLatin1Char('/')) && tok.contains(QLatin1Char('='))) {
                continue;
            }
            const QString base = QFileInfo(tok).fileName().toLower();
            if (base.isEmpty()) {
                continue;
            }
            if (kGeneric.match(base).hasMatch()) {
                inGenericWrapper = true;
                currentGeneric = base;
                viaScriptInterpreter = (base != QLatin1String("env"));
                continue;
            }
            return base;
        }

        if (tok.startsWith(QLatin1Char('-'))) {
            if (currentGeneric == QLatin1String("env") &&
                (tok == QLatin1String("-u") || tok == QLatin1String("-C") || tok == QLatin1String("-a"))) {
                ++i;
            } else if (currentGeneric == QLatin1String("java") &&
                       (tok == QLatin1String("-cp") || tok == QLatin1String("-classpath") ||
                        tok == QLatin1String("-p") || tok == QLatin1String("--module-path"))) {
                ++i;
            } else if (currentGeneric != QLatin1String("env") &&
                       (tok == QLatin1String("-c") || tok == QLatin1String("-e"))) {
                return {};
            }
            continue;
        }

        if (tok.contains(QLatin1Char('='))) {
            continue;
        }

        const QString nextBase = QFileInfo(tok).fileName().toLower();
        if (nextBase.isEmpty()) {
            continue;
        }
        if (kGeneric.match(nextBase).hasMatch()) {
            currentGeneric = nextBase;
            viaScriptInterpreter = viaScriptInterpreter || (nextBase != QLatin1String("env"));
            continue;
        }
        return viaScriptInterpreter ? stripKnownScriptExtension(nextBase) : nextBase;
    }

    return {};
}

QString extractAppIdToken(const QString &command)
{
    QStringList parts = QProcess::splitCommand(command.trimmed());
    if (parts.isEmpty() && !command.trimmed().isEmpty()) {
        parts = command.trimmed().split(QLatin1Char(' '), Qt::SkipEmptyParts);
    }
    for (const QString &rawPart : std::as_const(parts)) {
        const QString part = stripQuotes(rawPart).toLower();
        if (part.startsWith(QLatin1String("--app-id=")) && part.size() > 9) {
            return part;
        }
    }
    return {};
}

} // namespace

QString DockProcessScanner::readProcCmdlineFile(const QString &path)
{
    const QByteArray pathBa = path.toLocal8Bit();
    const int fd = ::open(pathBa.constData(), O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        return {};
    }

    constexpr qsizetype kMaxCmdlineBytes = 8192;
    char buffer[kMaxCmdlineBytes];
    qsizetype totalRead = 0;
    while (totalRead < kMaxCmdlineBytes) {
        const ssize_t n = ::read(fd, buffer + totalRead, static_cast<size_t>(kMaxCmdlineBytes - totalRead));
        if (n > 0) {
            totalRead += static_cast<qsizetype>(n);
        } else if (n == 0) {
            break;
        } else if (errno != EINTR) {
            break;
        }
    }
    ::close(fd);

    while (totalRead > 0 && buffer[totalRead - 1] == '\0') {
        --totalRead;
    }
    if (totalRead <= 0) {
        return {};
    }

    return QString::fromUtf8(buffer, totalRead).toLower();
}

QStringList DockProcessScanner::splitCmdlineArgv(const QString &cmdLineLower)
{
    if (cmdLineLower.isEmpty()) {
        return {};
    }
    if (cmdLineLower.contains(QLatin1Char('\0'))) {
        QStringList parts = cmdLineLower.split(QLatin1Char('\0'), Qt::SkipEmptyParts);
        if (parts.size() == 1 && parts.first().contains(QLatin1Char(' '))) {
            parts = parts.first().split(QLatin1Char(' '), Qt::SkipEmptyParts);
        }
        return parts;
    }
    return cmdLineLower.split(QLatin1Char(' '), Qt::SkipEmptyParts);
}

QString DockProcessScanner::commandExecBasename(const QString &command)
{
    const QString trimmed = command.trimmed();
    if (trimmed.isEmpty()) {
        return {};
    }
    QStringList tokens = QProcess::splitCommand(trimmed);
    if (tokens.isEmpty()) {
        tokens = trimmed.split(QLatin1Char(' '), Qt::SkipEmptyParts);
    }
    return extractEffectiveExec(tokens);
}

QString DockProcessScanner::canonicalAppToken(const QString &command)
{
    const QString trimmed = command.trimmed();
    if (trimmed.isEmpty()) {
        return {};
    }
    const QString pwaId = extractAppIdToken(trimmed);
    if (!pwaId.isEmpty()) {
        return pwaId;
    }

    QStringList tokens = QProcess::splitCommand(trimmed);
    if (tokens.isEmpty()) {
        tokens = trimmed.split(QLatin1Char(' '), Qt::SkipEmptyParts);
    }
    if (tokens.isEmpty()) {
        return {};
    }

    // Procura `flatpak run ... <app.id>` mesmo quando precedido por `env VAR=1`.
    for (int i = 0; i < tokens.size(); ++i) {
        const QString tok = stripQuotes(tokens.at(i));
        if (tok.isEmpty()) {
            continue;
        }
        if (!tok.startsWith(QLatin1Char('/')) && tok.contains(QLatin1Char('='))) {
            continue;
        }
        const QString base = QFileInfo(tok).fileName().toLower();
        if (base == QLatin1String("env")) {
            continue;
        }
        if (base == QLatin1String("flatpak")) {
            bool sawRun = false;
            for (int j = i + 1; j < tokens.size(); ++j) {
                const QString arg = stripQuotes(tokens.at(j));
                if (arg.isEmpty() || arg == QLatin1String("@@") || arg == QLatin1String("@@u")) {
                    continue;
                }
                if (!sawRun) {
                    if (arg == QLatin1String("run")) {
                        sawRun = true;
                    }
                    continue;
                }
                if (arg == QLatin1String("--")) {
                    continue;
                }
                if (arg.startsWith(QLatin1Char('-'))) {
                    if (!arg.contains(QLatin1Char('=')) &&
                        (arg == QLatin1String("--branch") || arg == QLatin1String("--arch") ||
                         arg == QLatin1String("--command") || arg == QLatin1String("--cwd") ||
                         arg == QLatin1String("--env") || arg == QLatin1String("--filesystem") ||
                         arg == QLatin1String("--socket") || arg == QLatin1String("--share") ||
                         arg == QLatin1String("--unshare") || arg == QLatin1String("--device") ||
                         arg == QLatin1String("--talk-name") || arg == QLatin1String("--own-name") ||
                         arg == QLatin1String("--persist") || arg == QLatin1String("--runtime") ||
                         arg == QLatin1String("--runtime-version") || arg == QLatin1String("--installation") ||
                         arg == QLatin1String("--commit") || arg == QLatin1String("--subpath"))) {
                        ++j;
                    }
                    continue;
                }
                if (arg.startsWith(QLatin1Char('%'))) {
                    continue;
                }
                // `flatpak run` aceita `<app.id>` ou `<app.id>/<arch>/<branch>`.
                return arg.section(QLatin1Char('/'), 0, 0).toLower();
            }
            return QStringLiteral("flatpak");
        }
        break;
    }

    return extractEffectiveExec(tokens);
}

QString DockProcessScanner::primaryExecToken(const QString &cmdLineLower)
{
    const QStringList argv = splitCmdlineArgv(cmdLineLower.toLower());
    if (argv.isEmpty()) {
        return {};
    }
    return extractEffectiveExec(argv);
}

QStringList DockProcessScanner::execAliases(const QString &execBase)
{
    const QString exec = execBase.trimmed().toLower();
    if (exec.isEmpty()) {
        return {};
    }
    if (exec == QLatin1String("google-chrome-stable") || exec == QLatin1String("google-chrome") ||
        exec == QLatin1String("chrome")) {
        return {QStringLiteral("google-chrome-stable"), QStringLiteral("google-chrome"), QStringLiteral("chrome")};
    }
    if (exec == QLatin1String("microsoft-edge-stable") || exec == QLatin1String("microsoft-edge") ||
        exec == QLatin1String("msedge")) {
        return {QStringLiteral("microsoft-edge-stable"), QStringLiteral("microsoft-edge"), QStringLiteral("msedge")};
    }
    if (exec == QLatin1String("brave-browser") || exec == QLatin1String("brave")) {
        return {QStringLiteral("brave-browser"), QStringLiteral("brave")};
    }
    if (exec == QLatin1String("zen-browser") || exec == QLatin1String("zen") || exec == QLatin1String("zen-bin")) {
        return {QStringLiteral("zen-browser"), QStringLiteral("zen"), QStringLiteral("zen-bin")};
    }
    if (exec == QLatin1String("firefox") || exec == QLatin1String("firefox-bin")) {
        return {QStringLiteral("firefox"), QStringLiteral("firefox-bin")};
    }
    return {exec};
}

bool DockProcessScanner::isIgnoredBackgroundProcess(const QString &cmdLineLower)
{
    if (cmdLineLower.isEmpty()) {
        return false;
    }

    const QString lower = cmdLineLower.toLower();
    const QStringList argv = splitCmdlineArgv(lower);
    if (argv.isEmpty()) {
        return false;
    }

    const QString primary = extractEffectiveExec(argv);
    if (primary == QLatin1String("noctalia") || primary == QLatin1String("lact-daemon")) {
        return true;
    }
    if (primary == QLatin1String("lact")) {
        for (int i = 1; i < argv.size(); ++i) {
            if (stripQuotes(argv.at(i)) == QLatin1String("daemon")) {
                return true;
            }
        }
    }

    QString normalized = lower;
    normalized.replace(QLatin1Char('\0'), QLatin1Char(' '));
    return normalized.contains(QLatin1String("lact daemon")) || normalized.contains(QLatin1String("lact-daemon")) ||
           normalized.contains(QLatin1String("noctalia"));
}

bool DockProcessScanner::commandMatchesRunningCmdLine(const QString &cmdLineLower, const QString &command)
{
    if (cmdLineLower.isEmpty() || command.trimmed().isEmpty()) {
        return false;
    }
    if (isIgnoredBackgroundProcess(cmdLineLower)) {
        return false;
    }

    const QString lower = cmdLineLower.toLower();
    const QStringList argv = splitCmdlineArgv(lower);
    if (argv.isEmpty()) {
        return false;
    }

    if (command.contains(QLatin1String("--app-id="), Qt::CaseInsensitive)) {
        const QString appId = extractAppIdToken(command);
        if (appId.isEmpty()) {
            return false;
        }
        for (const QString &arg : argv) {
            if (stripQuotes(arg) == appId) {
                return true;
            }
        }
        return false;
    }

    const QString appExec = commandExecBasename(command);
    if (appExec.isEmpty()) {
        return false;
    }

    const QStringList aliases = execAliases(appExec);
    bool isBrowser = false;
    for (const QString &alt : aliases) {
        if (DockBrowserUtils::commandLooksLikeBrowser(alt)) {
            isBrowser = true;
            break;
        }
    }

    if (isBrowser) {
        for (const QString &rawArg : argv) {
            const QString arg = stripQuotes(rawArg);
            if (arg.startsWith(QLatin1String("--app-id=")) || arg == QLatin1String("--type=renderer") ||
                arg == QLatin1String("--type=zygote")) {
                return false;
            }
        }
    }

    for (const QString &alt : aliases) {
        if (DockBrowserUtils::processRunsExec(QString(), argv, alt)) {
            return true;
        }
    }
    return false;
}

bool DockProcessScanner::appMatchesRunningCmdLine(const QString &cmdLineLower, const QVariantMap &app)
{
    return commandMatchesRunningCmdLine(cmdLineLower, app.value(QStringLiteral("cmd")).toString());
}
