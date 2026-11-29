#pragma once

#include <QString>
#include <QStringList>

// Utilitários partilhados para deteção de navegadores e paths de configuração.
namespace DockBrowserUtils
{

QString execBasenameFromCommand(const QString &command);
bool commandLooksLikeBrowser(const QString &command);
bool commandLooksLikeChromiumBrowser(const QString &command);
bool commandLooksLikeGeckoBrowser(const QString &command);

// Raízes relativas a QStandardPaths::ConfigLocation (Chromium / forks).
QStringList chromiumConfigRoots();
// Raízes relativas a ConfigLocation (Gecko: Firefox, Zen, etc.).
QStringList geckoConfigRoots();

QString browserFamilyForCommand(const QString &command);

// Compara comando .desktop / exec com classe WM / app_id da janela ativa (KWin/Wayland/Hyprland).
bool commandMatchesWmClass(const QString &command, const QString &wmClassLower);

// Diz se um processo roda o executável `execBase`, a partir do binário que o
// kernel informa (/proc/<pid>/exe) e da linha de comando (argv). Serve para
// achar a janela de um app pelo PID quando a classe da janela não bate com o
// comando fixado na doca. Compara o nome do executável (ou do script, quando o
// processo é um interpretador), nunca um trecho qualquer do caminho: "/steam"
// aparece no caminho de todo jogo da Steam.
bool processRunsExec(const QString &exePath, const QStringList &argv, const QString &execBase);

} // namespace DockBrowserUtils
