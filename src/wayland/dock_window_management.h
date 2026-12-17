#ifndef DOCK_WINDOW_MANAGEMENT_H
#define DOCK_WINDOW_MANAGEMENT_H

#include <QtGui/qwindowdefs.h>
#include <QHash>
#include <QRect>
#include <QSize>
#include <QString>
#include <QStringView>
#include <QVariantMap>

/*!
 * Helpers para localizar janelas e aplicar operações típicas de doca —
 * usando KWinStacking/X quando a sessão é X11 nativa, além de utilitários
 * partilhados com Plasma Wayland e Hyprland.
 */
namespace DockWindowManagement
{

// true quando esta app está em sessão/Qt X11 — KX11Extras e KWindowInfo funcionam como cliente.
bool nativeX11ClientUsable();

/*!
 * Compara comando da doca contra metadados de janela em primeiro plano
 * (usado por isAppFocused e pela varredura X11/Wayland).
 */
bool commandMatchesForegroundHints(const QString &command, QStringView wmCombinedClassLower, QStringView captionLower,
                                   const QHash<QString, QVariantMap> &knownApps);

// true se temos pelo menos uma via nativa para focar/minimizar/fechar janelas alheias.
bool fullForeignWindowCtlAvailable();

// Codifica/deserializa um WId do X para passar através da pilha atual (QString compatível).
QString encodeX11WId(WId wid);
bool decodeX11WId(const QString &packed, WId *out);

// Resolve janela alvo em sessões X11 nativas.
QString resolveWindowHandleForLaunch(const QString &command, const QHash<QString, QVariantMap> &knownApps);

// Todas as janelas pertencentes ao comando em sessões X11 nativas.
QStringList resolveAllWindowHandlesForLaunch(const QString &command, const QHash<QString, QVariantMap> &knownApps);

// Window View do KWin (estilo Exposé por app) — handles no formato UUID do KWin/Wayland.
bool activateKWinWindowView(const QStringList &handles);

// Retorna true quando o efeito Overview ou WindowView do KWin está ativo no momento.
bool isKWinOverviewOrWindowViewActive();

// Atualiza texto de classe+título WM da janela ativa em sessões X11 nativas.
bool fillActiveHintsFromNativeStacking(QString &outClassLower, QString &outTitleLower, QSize *outInnerSizeOpt,
                                       QSize *screenSizeOpt);

// Heurística «janela cobre área» a partir da geometria obtida do compositor.
bool activeWindowProbablyCoversWorkArea(const QSize &windowInner, const QSize &screenPx, qreal widthRatio = 0.88,
                                        qreal heightRatio = 0.82);

// Verifica se uma janela pertence ao monitor dado (centro dentro do monitor ou sobreposição >= 50%).
// Se a geometria da janela ou do monitor for inválida, devolve true como fallback seguro.
bool windowBelongsToScreen(const QRect &windowGeom, const QRect &screenGeom);

// Verifica se a geometria cobre integralmente o monitor (tela cheia sem borda / borderless fullscreen).
bool windowGeometryCoversScreen(const QRect &windowGeom, const QRect &screenGeom, int tolerancePx = 2);

// Verifica se a geometria de uma janela invade a faixa da borda ocupada pela doca
// (dockEdge: 0 = baixo, 1 = topo, 2 = esquerda, 3 = direita) no monitor dado.
bool windowIntersectsDockEdge(const QRect &windowGeom, const QRect &screenGeom, int dockEdge = 0, int bandPx = 88);

// Operações quando o identificador for x11:…
bool activatePackedOrMinimize(const QString &packedWin, bool minimizeIfFocused, const QString &commandForHints,
                              QString &outActiveAppClassGuess);

bool closePackedWindow(const QString &packedWin);

} // namespace DockWindowManagement

#endif
