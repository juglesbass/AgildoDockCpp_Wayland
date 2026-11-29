#include "dock_browser_utils.h"

#include <QTest>

class TestDockBrowserUtils : public QObject
{
    Q_OBJECT

  private slots:
    void execBasenameFromCommand_data();
    void execBasenameFromCommand();
    void chromiumBrowsers();
    void geckoBrowsers();
    void chromiumConfigRootsContainsForks();
    void wmClassMatching();
    void processRunsExec_data();
    void processRunsExec();
};

void TestDockBrowserUtils::execBasenameFromCommand_data()
{
    QTest::addColumn<QString>("command");
    QTest::addColumn<QString>("expected");

    QTest::newRow("path") << QStringLiteral("/usr/bin/chromium --ozone-platform=wayland") << QStringLiteral("chromium");
    QTest::newRow("quoted") << QStringLiteral("\"brave-browser\" %U") << QStringLiteral("brave-browser");
    QTest::newRow("plain") << QStringLiteral("firefox") << QStringLiteral("firefox");
}

void TestDockBrowserUtils::execBasenameFromCommand()
{
    QFETCH(QString, command);
    QFETCH(QString, expected);
    QCOMPARE(DockBrowserUtils::execBasenameFromCommand(command), expected);
}

void TestDockBrowserUtils::chromiumBrowsers()
{
    QVERIFY(DockBrowserUtils::commandLooksLikeChromiumBrowser(QStringLiteral("brave")));
    QVERIFY(DockBrowserUtils::commandLooksLikeChromiumBrowser(QStringLiteral("opera")));
    QVERIFY(DockBrowserUtils::commandLooksLikeChromiumBrowser(QStringLiteral("vivaldi-stable")));
    QVERIFY(!DockBrowserUtils::commandLooksLikeChromiumBrowser(QStringLiteral("firefox")));
}

void TestDockBrowserUtils::geckoBrowsers()
{
    QVERIFY(DockBrowserUtils::commandLooksLikeGeckoBrowser(QStringLiteral("zen")));
    QVERIFY(DockBrowserUtils::commandLooksLikeGeckoBrowser(QStringLiteral("zen-browser")));
    QVERIFY(DockBrowserUtils::commandLooksLikeGeckoBrowser(QStringLiteral("zen-bin")));
    QVERIFY(DockBrowserUtils::commandLooksLikeGeckoBrowser(QStringLiteral("firefox")));
    QVERIFY(DockBrowserUtils::commandLooksLikeGeckoBrowser(QStringLiteral("librewolf")));
    QVERIFY(DockBrowserUtils::commandLooksLikeGeckoBrowser(QStringLiteral("waterfox")));
    QVERIFY(!DockBrowserUtils::commandLooksLikeGeckoBrowser(QStringLiteral("brave")));
}

void TestDockBrowserUtils::chromiumConfigRootsContainsForks()
{
    const QStringList roots = DockBrowserUtils::chromiumConfigRoots();
    QVERIFY(roots.contains(QStringLiteral("brave")));
    QVERIFY(roots.contains(QStringLiteral("opera")));
    QVERIFY(roots.contains(QStringLiteral("vivaldi")));

    const QStringList geckoRoots = DockBrowserUtils::geckoConfigRoots();
    QVERIFY(geckoRoots.contains(QStringLiteral("zen")));
    QVERIFY(geckoRoots.contains(QStringLiteral("mozilla/firefox")));
}

void TestDockBrowserUtils::wmClassMatching()
{
    QVERIFY(DockBrowserUtils::commandMatchesWmClass(QStringLiteral("google-chrome-stable"),
                                                    QStringLiteral("google-chrome")));
    QVERIFY(DockBrowserUtils::commandMatchesWmClass(QStringLiteral("zen"), QStringLiteral("zen")));
    QVERIFY(!DockBrowserUtils::commandMatchesWmClass(QStringLiteral("firefox"), QStringLiteral("google-chrome")));
}

void TestDockBrowserUtils::processRunsExec_data()
{
    QTest::addColumn<QString>("exe");
    QTest::addColumn<QStringList>("argv");
    QTest::addColumn<QString>("execBase");
    QTest::addColumn<bool>("expected");

    const QString python = QStringLiteral("/usr/bin/python3.13");

    QTest::newRow("binario direto") << QStringLiteral("/usr/bin/konsole")
                                    << QStringList{QStringLiteral("/usr/bin/konsole")} << QStringLiteral("konsole")
                                    << true;
    QTest::newRow("jogo dentro da pasta da Steam")
        << QStringLiteral("/home/u/.local/share/Steam/steamapps/common/Jogo/jogo.exe")
        << QStringList{QStringLiteral("/home/u/.local/share/Steam/steamapps/common/Jogo/jogo.exe")}
        << QStringLiteral("steam") << false;
    QTest::newRow("script em Python") << python
                                      << QStringList{QStringLiteral("python3"),
                                                     QStringLiteral("/usr/bin/agildomonitor")}
                                      << QStringLiteral("agildomonitor") << true;
    QTest::newRow("script com opcao e extensao")
        << python
        << QStringList{QStringLiteral("/usr/bin/python3"), QStringLiteral("-u"),
                       QStringLiteral("/opt/app/agildomonitor.py")}
        << QStringLiteral("agildomonitor") << true;
    QTest::newRow("outro script em Python")
        << python << QStringList{QStringLiteral("python3"), QStringLiteral("/usr/bin/outroapp")}
        << QStringLiteral("agildomonitor") << false;
    QTest::newRow("env com variavel") << QString()
                                      << QStringList{QStringLiteral("env"), QStringLiteral("QT_SCALE=1"),
                                                     QStringLiteral("/usr/bin/kcalc")}
                                      << QStringLiteral("kcalc") << true;
    QTest::newRow("interpretador nunca identifica app")
        << QStringLiteral("/usr/bin/python3") << QStringList{QStringLiteral("/usr/bin/python3")}
        << QStringLiteral("python3") << false;
    QTest::newRow("sem dados do processo") << QString() << QStringList{} << QStringLiteral("konsole") << false;

    // Electron e Chromium reescrevem a linha de comando numa frase só; o
    // binário que o kernel informa continua o mesmo.
    QTest::newRow("Claude: argv reescrito, binario real")
        << QStringLiteral("/usr/lib/claude-desktop/claude-desktop")
        << QStringList{QStringLiteral("/usr/lib/claude-desktop/claude-desktop --ozone-platform-hint=auto "
                                      "--enable-features=WaylandWindowDecorations")}
        << QStringLiteral("claude-desktop") << true;
    QTest::newRow("argv reescrito, binario electron generico")
        << QStringLiteral("/usr/lib/electron37/electron")
        << QStringList{QStringLiteral("/usr/lib/claude-desktop/claude-desktop --ozone-platform-hint=auto")}
        << QStringLiteral("claude-desktop") << true;
    QTest::newRow("argv reescrito de outro app")
        << QStringLiteral("/usr/lib/electron37/electron")
        << QStringList{QStringLiteral("/usr/lib/slack/slack --enable-features=X")} << QStringLiteral("claude-desktop")
        << false;
}

void TestDockBrowserUtils::processRunsExec()
{
    QFETCH(QString, exe);
    QFETCH(QStringList, argv);
    QFETCH(QString, execBase);
    QFETCH(bool, expected);
    QCOMPARE(DockBrowserUtils::processRunsExec(exe, argv, execBase), expected);
}

QTEST_APPLESS_MAIN(TestDockBrowserUtils)
#include "test_dock_browser_utils.moc"
