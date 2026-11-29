#include "dock_browser_utils.h"

#include <QFileInfo>
#include <QRegularExpression>

namespace DockBrowserUtils {

QString execBasenameFromCommand(const QString &command)
{
    QString trimmed = command.trimmed();
    if (trimmed.isEmpty()) {
        return QString();
    }
    const int space = trimmed.indexOf(QLatin1Char(' '));
    if (space > 0) {
        trimmed = trimmed.left(space);
    }
    trimmed.remove(QLatin1Char('"')).remove(QLatin1Char('\''));
    return QFileInfo(trimmed).fileName().toLower();
}

bool commandLooksLikeChromiumBrowser(const QString &command)
{
    const QString base = execBasenameFromCommand(command);
    if (base.isEmpty()) {
        return false;
    }
    static const QStringList kChromiumBases = {
        QStringLiteral("chromium"),
        QStringLiteral("chromium-browser"),
        QStringLiteral("google-chrome"),
        QStringLiteral("google-chrome-stable"),
        QStringLiteral("microsoft-edge"),
        QStringLiteral("microsoft-edge-stable"),
        QStringLiteral("brave"),
        QStringLiteral("brave-browser"),
        QStringLiteral("opera"),
        QStringLiteral("vivaldi"),
    };
    for (const QString &known : kChromiumBases) {
        if (base == known || base.startsWith(known + QLatin1Char('-'))) {
            return true;
        }
    }
    return false;
}

bool commandLooksLikeGeckoBrowser(const QString &command)
{
    const QString base = execBasenameFromCommand(command);
    if (base.isEmpty()) {
        return false;
    }
    return base.contains(QStringLiteral("firefox"))
        || base.contains(QStringLiteral("zen"))
        || base.contains(QStringLiteral("librewolf"))
        || base.contains(QStringLiteral("waterfox"));
}

bool commandLooksLikeBrowser(const QString &command)
{
    return commandLooksLikeChromiumBrowser(command) || commandLooksLikeGeckoBrowser(command);
}

QStringList chromiumConfigRoots()
{
    return {
        QStringLiteral("chromium"),
        QStringLiteral("google-chrome"),
        QStringLiteral("microsoft-edge"),
        QStringLiteral("brave"),
        QStringLiteral("brave-browser"),
        QStringLiteral("opera"),
        QStringLiteral("vivaldi"),
    };
}

QStringList geckoConfigRoots()
{
    return {
        QStringLiteral("zen"),
        QStringLiteral("mozilla/firefox"),
        QStringLiteral("librewolf"),
        QStringLiteral("waterfox"),
    };
}

QString browserFamilyForCommand(const QString &command)
{
    if (commandLooksLikeChromiumBrowser(command)) {
        return QStringLiteral("chromium");
    }
    if (commandLooksLikeGeckoBrowser(command)) {
        return QStringLiteral("gecko");
    }
    return QString();
}

bool commandMatchesWmClass(const QString &command, const QString &wmClassLower)
{
    const QString cls = wmClassLower.trimmed().toLower();
    if (cls.isEmpty()) {
        return false;
    }
    const QString base = execBasenameFromCommand(command);
    if (base.isEmpty()) {
        return false;
    }
    if (cls.contains(base) || base.contains(cls)) {
        return true;
    }
    const QString family = browserFamilyForCommand(command);
    if (family == QStringLiteral("chromium")) {
        return cls.contains(QStringLiteral("chrom")) || cls.contains(QStringLiteral("chrome"))
            || cls.contains(QStringLiteral("edge")) || cls.contains(QStringLiteral("brave"))
            || cls.contains(QStringLiteral("opera")) || cls.contains(QStringLiteral("vivaldi"));
    }
    if (family == QStringLiteral("gecko")) {
        return cls.contains(QStringLiteral("firefox")) || cls.contains(QStringLiteral("zen"))
            || cls.contains(QStringLiteral("librewolf")) || cls.contains(QStringLiteral("waterfox"));
    }
    return false;
}

bool processRunsExec(const QString &exePath, const QStringList &argv, const QString &execBase)
{
    const QString wanted = execBase.trimmed().toLower();
    if (wanted.isEmpty()) {
        return false;
    }

    // Interpretadores e lançadores genéricos não identificam app nenhum
    // sozinhos: "python3" casaria com todo programa em Python aberto.
    static const QRegularExpression kGeneric(QStringLiteral(
        "^(python[0-9.]*|bash|sh|dash|zsh|fish|perl|ruby|node|nodejs|java|env|electron[0-9]*)$"));
    if (kGeneric.match(wanted).hasMatch()) {
        return false;
    }

    // O binário que o kernel informa não muda quando o programa reescreve a
    // própria linha de comando -- e Electron e Chromium fazem isso.
    const QString exeName = QFileInfo(exePath).fileName().toLower();
    if (exeName == wanted) {
        return true;
    }

    // Linha de comando reescrita (Electron/Chromium): chega num elemento só,
    // com os argumentos separados por espaço em vez de '\0'.
    QStringList args = argv;
    if (args.size() == 1 && args.first().contains(QLatin1Char(' '))) {
        args = args.first().split(QLatin1Char(' '), Qt::SkipEmptyParts);
    }
    if (args.isEmpty()) {
        return false;
    }

    const QString program = QFileInfo(args.first()).fileName().toLower();
    if (program == wanted) {
        return true;
    }
    if (!kGeneric.match(program).hasMatch()) {
        return false;
    }

    // Script rodando num interpretador ("python3 /usr/bin/agildomonitor") ou
    // encadeado com env ("env FOO=1 python3 /usr/bin/agildomonitor"): o primeiro
    // argumento que não é opção, atribuição nem outro lançador genérico é o app.
    QString currentGeneric = program;
    for (int i = 1; i < args.size(); ++i) {
        const QString &arg = args.at(i);
        if (arg.startsWith(QLatin1Char('-'))) {
            if (currentGeneric == QLatin1String("env")
                && (arg == QLatin1String("-u") || arg == QLatin1String("-C") || arg == QLatin1String("-a"))) {
                ++i;
            } else if (currentGeneric == QLatin1String("java")
                       && (arg == QLatin1String("-cp") || arg == QLatin1String("-classpath")
                           || arg == QLatin1String("-p") || arg == QLatin1String("--module-path"))) {
                ++i;
            } else if (currentGeneric != QLatin1String("env")
                       && (arg == QLatin1String("-c") || arg == QLatin1String("-e"))) {
                return false;
            }
            continue;
        }
        if (arg.contains(QLatin1Char('='))) {
            continue;
        }
        const QFileInfo script(arg);
        const QString scriptName = script.fileName().toLower();
        if (scriptName == wanted || script.completeBaseName().toLower() == wanted) {
            return true;
        }
        if (kGeneric.match(scriptName).hasMatch()) {
            currentGeneric = scriptName;
            continue;
        }
        return false;
    }
    return false;
}

} // namespace DockBrowserUtils
