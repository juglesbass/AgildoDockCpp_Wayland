#ifndef DOCK_HYPRLAND_HELPER_H
#define DOCK_HYPRLAND_HELPER_H

#include <QRect>
#include <QString>
#include <QStringList>
#include <QList>
#include <QHash>
#include <QVariantMap>
#include <QSet>
#include <QObject>
#include <QByteArray>
#include <QTimer>
#include <QVariantList>

class QLocalSocket;

struct HyprClient {
    QString address;
    QString cls;
    QString initialClass;
    QString title;
    qint64 pid = 0;
    bool mapped = true;
    bool visible = true;
    // Geometria em coordenadas logicas do monitor. Serve a lente de vidro, que
    // so' pode refractar o wallpaper quando nao ha' janela nenhuma por tras.
    QRect geometry;
    int workspaceId = -1;
    bool hidden = false;
    bool fullscreen = false;
    // Modo bruto do Hyprland JSON (`fullscreen`: 0 = normal, 1 = maximizado/monocle, 2 = tela cheia real, 3 = ambos).
    int fullscreenMode = 0;
    // Ordem de uso do Hyprland: 0 é a janela em foco, 1 a anterior, e assim
    // por diante. -1 quando o compositor não informa.
    int focusHistoryId = -1;
};

class DockHyprlandHelper
{
  public:
    static bool isHyprlandActive();

    static QList<HyprClient> getClients();

    // Forca uma releitura dos clientes via .socket.sock, ignorando a cache.
    //
    // Pensada para ser chamada de uma thread secundaria: a leitura em si e'
    // bloqueante, e o objetivo e' precisamente que o bloqueio aconteca fora da
    // thread da GUI, deixando a cache quente para quem o QML perguntar depois.
    static void refreshClientsCache();

    // Ha' alguma janela visivel do workspace activo por cima desta area?
    // Coordenadas logicas do monitor. Usa a cache de getClients(), por isso
    // pode ser chamada com frequencia sem multiplicar chamadas ao compositor.
    static bool areaCoveredByWindow(const QRect &areaLogical);
    static bool hasWindowIntersectingDockEdge(const QRect &screenGeom, int dockEdge = 0, int bandPx = 88);
    static bool hasFullscreenWindowOnScreen(const QRect &screenGeom);
    static QSet<QString> parseBrowserClassList(const QString &csv);
    static bool clientMatchesAnyClass(const HyprClient &client, const QSet<QString> &allowedClassesLower);
    static bool evaluateFullscreenBrowserOnly(const QList<HyprClient> &clients, const QSet<int> &activeWorkspaces,
                                              const QString &activeAddress, const QRect &screenGeom,
                                              const QSet<QString> &allowedClassesLower,
                                              const HyprClient &activeHint = HyprClient());
    static bool hasFullscreenBrowserOnlyOnScreen(const QRect &screenGeom, const QSet<QString> &allowedClassesLower,
                                                 const HyprClient &activeHint = HyprClient());
    static bool hasMaximizedWindowOnScreen(const QRect &screenGeom);
    static bool hasUnsettledActiveWorkspaceClient();
    static HyprClient getActiveWindow();
    static int activeWorkspaceId();
    static void invalidateWorkspaceCaches();
    static QVariantList getVirtualDesktops(const QString &monitorName = QString());
    static void activateWorkspace(int workspaceId);
    static void markWindowUrgent(const QString &address);
    static void clearWindowUrgent(const QString &address);
    static bool isAppDemandingAttention(const QString &command, const QHash<QString, QVariantMap> &knownApps);

    static bool clientMatchesCommand(const HyprClient &client, const QString &command,
                                     const QHash<QString, QVariantMap> &knownApps);

    static bool isAppRunning(const QString &command, const QHash<QString, QVariantMap> &knownApps,
                             const QSet<QString> &runningCmdLines);

    static bool isAppFocused(const QString &command, const QHash<QString, QVariantMap> &knownApps);

    static int appWindowCount(const QString &command, const QHash<QString, QVariantMap> &knownApps);

    static QStringList windowAddressesForCommand(const QString &command, const QHash<QString, QVariantMap> &knownApps);

    // Entre as janelas do app, minimizadas incluídas, a que o usuário usou por
    // último (menor focusHistoryID). Vazio quando o app não tem janela.
    static QString preferredWindowForCommand(const QString &command, const QHash<QString, QVariantMap> &knownApps);

    static void focusWindow(const QString &address);
    static void minimizeWindow(const QString &address);
    static void closeWindow(const QString &address);

    // --- Configuracao em runtime do compositor (.socket.sock) ----------------
    //
    // Tudo o que segue fala direto com o socket IPC do Hyprland, sem fork/exec
    // de `hyprctl`. Alteracoes em runtime nao escrevem no hyprland.conf e
    // perdem-se num reload -- por isso o DockHyprlandEventListener existe.

    // Envia `/dispatch <dispatcher> [args]` pelo .socket.sock. No-op fora do Hyprland.
    static void dispatch(const QString &dispatcher, const QString &args = QString());

    // Envia `/keyword <args...>` pelo .socket.sock. No-op fora do Hyprland.
    static void applyKeyword(const QStringList &keywordArgs);

    // O Hyprland 0.57 trocou o hyprlang por Lua: `keyword` deixou de existir e
    // `dispatch` passou a esperar dispatchers hl.dsp.*. Sondado uma vez por
    // sessao (`/eval` so' existe nas versoes Lua).
    static bool usesLuaIpc();
    // Envia `/eval <codigo>` pelo .socket.sock. No-op fora do Hyprland.
    static void runLua(const QString &code);
    // Literal de string Lua entre aspas simples, com escapes.
    static QString luaString(const QString &text);
    // Atalho global: no formato antigo "SUPER ALT, D"; vira "SUPER + ALT + D".
    static void bindExec(const QString &combo, const QString &command);

    // Registo idempotente: remove o bind existente e volta a registar, numa
    // unica chamada ao compositor. Use isto em vez de bindExec sempre que o
    // bind possa ja' existir (arranque da doca, reaplicacao pos-reload).
    static void rebindExec(const QString &combo, const QString &command);
    static void unbind(const QString &combo);

    // Injeta as layerrule de blur para os escopos LayerShell da doca e barra superior.
    // Idempotente: pode ser chamada quantas vezes for preciso.
    static void applyDockLayerRules();
    static void updateBarBlurIgnoreAlpha(bool isTopBar, double surfaceAlpha);

    static bool anyDolphinWindowExists();
    static bool anyDolphinWindowMatchesScopedTarget(const QString &commandLower);
    static QString firstScopedDolphinWindowId(const QString &commandLower);
    static QStringList allScopedDolphinWindowIds(const QString &commandLower);
};

/*!
 * Ouve o socket de eventos do Hyprland (.socket2.sock) apenas para saber quando
 * a config foi recarregada.
 *
 * Motivo: layerrule e bind aplicados com `hyprctl keyword` sao de runtime e
 * desaparecem num `hyprctl reload`. Sem isto, o utilizador perdia o blur e os
 * atalhos globais da doca a cada reload, sem relacao obvia com a causa.
 *
 * Nao substitui o polling de `hyprctl clients` -- isto ouve UM evento, nada mais.
 */
class DockHyprlandEventListener : public QObject
{
    Q_OBJECT

  public:
    explicit DockHyprlandEventListener(QObject *parent = nullptr);

    // Liga ao socket. No-op (e devolve false) fora do Hyprland ou se o socket
    // nao existir.
    bool start();

  Q_SIGNALS:
    void configReloaded();

    // O conjunto de janelas (ou o foco) mudou. Serve para a doca reagir ao
    // evento em vez de esperar pela proxima varredura periodica.
    void windowsChanged();

    // Submapa de teclas ativo no compositor (vazio quando em "default").
    void submapChanged(const QString &submapName);

    // Áreas de trabalho virtuais do Hyprland (criação, remoção, troca de foco ou monitor).
    void workspacesChanged();

    // Workspace especial ativo no compositor (ex.: "term"), vazio quando fechado.
    void specialWorkspaceChanged(const QString &specialName);

    // Janela pediu atenção no compositor (urgência).
    void urgentWindowChanged(const QString &address);

  private:
    void onReadyRead();
    bool connectToSocket();
    void scheduleReconnect();

    QLocalSocket *m_socket = nullptr;
    QByteArray m_buffer;
    QTimer *m_reconnectTimer = nullptr;
    int m_reconnectDelayMs = 0;
};

#endif // DOCK_HYPRLAND_HELPER_H
