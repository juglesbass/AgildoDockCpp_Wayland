#pragma once

#include <QHash>
#include <QList>
#include <QObject>
#include <QQuickWindow>
#include <QRect>
#include <QString>
#include <QStringList>
#include <QVariantMap>

struct PlasmaWindowInfo {
    QString uuid;
    QString appId;
    QString resourceName;
    QString title;
    QString procCmdlineLower;
    QString appMenuServiceName;
    QString appMenuObjectPath;
    QStringList virtualDesktops;
    QRect geometry;
    quint32 pid = 0;
    quint32 state = 0;
    bool hasParent = false;
    bool initialStateDone = false;

    bool isActive() const { return (state & 0x1u) != 0; }
    bool isMinimized() const { return (state & 0x2u) != 0; }
    bool isMaximized() const { return (state & 0x4u) != 0; }
    bool isFullscreen() const { return (state & 0x8u) != 0; }
    bool demandsAttention() const { return (state & 0x80u) != 0; }
    bool skipTaskbar() const { return (state & 0x1000u) != 0; }
    bool isShaded() const { return (state & 0x4000u) != 0; }

    QString combinedClassLower() const
    {
        const QString a = appId.trimmed().toLower();
        const QString r = resourceName.trimmed().toLower();
        if (a.isEmpty()) {
            return r;
        }
        if (r.isEmpty() || r == a) {
            return a;
        }
        return a + QLatin1Char(' ') + r;
    }
};

class PlasmaWaylandManager : public QObject
{
    Q_OBJECT
  public:
    static PlasmaWaylandManager *instance();

    bool isAvailable() const;
    bool isScreencastAvailable() const;
    bool filterByCurrentDesktop() const;
    void setFilterByCurrentDesktop(bool enabled);

    /// Lista ordenada de áreas de trabalho virtuais ({id, name, position, active}).
    QVariantList virtualDesktops() const;
    /// Ativa uma área de trabalho virtual pelo ID Wayland.
    void activateVirtualDesktop(const QString &desktopId);

    /// Snapshot thread-safe das janelas atualmente rastreadas pelo protocolo Wayland.
    QList<PlasmaWindowInfo> windows() const;
    /// Janelas gerenciáveis na área de trabalho atual (ignorando shell/skiptaskbar), em ordem de criação.
    QList<PlasmaWindowInfo> manageableWindows() const;
    /// Retorna true se a janela Wayland pertence ao comando informado.
    bool windowMatchesCommand(const PlasmaWindowInfo &w, const QString &command,
                              const QHash<QString, QVariantMap> &knownApps) const;
    /// Janelas atualmente minimizadas (ignorando skiptaskbar e a própria doca).
    QList<PlasmaWindowInfo> minimizedWindows() const;
    /// Janela atualmente ativa (ignorando skiptaskbar e a própria doca).
    PlasmaWindowInfo activeWindow() const;
    /// Retorna as janelas pertencentes ao comando (ordem de empilhamento, topo primeiro).
    QList<PlasmaWindowInfo> windowsForCommand(const QString &command,
                                              const QHash<QString, QVariantMap> &knownApps) const;
    /// Retorna os UUIDs de janelas pertencentes ao comando (ordem de empilhamento, topo primeiro).
    QStringList windowUuidsForCommand(const QString &command, const QHash<QString, QVariantMap> &knownApps) const;
    /// Retorna true se alguma janela não ativa do app estiver pedindo atenção (state_demands_attention).
    bool commandDemandsAttention(const QString &command, const QHash<QString, QVariantMap> &knownApps) const;
    /// Verifica se alguma janela visível/não minimizada intercepta a área lógica dada.
    bool areaCoveredByWindow(const QRect &areaLogical) const;
    /// Verifica se há alguma janela visível em tela cheia (ou borderless cobrindo 100% do monitor) na área de trabalho atual.
    bool hasFullscreenWindowOnScreen(const QRect &screenGeom) const;
    /// Verifica se a janela em foco (ou pai de diálogo ativo) está maximizada na área de trabalho atual e monitor dado.
    bool hasMaximizedWindowOnScreen(const QRect &screenGeom) const;
    /// Retorna se a janela identificada por uuid está marcada como ativa.
    bool isWindowActive(const QString &uuid) const;

    /// Ações nativas via protocolo Wayland (sem processos externos).
    bool activateWindow(const QString &uuid);
    bool minimizeWindow(const QString &uuid);
    bool closeWindow(const QString &uuid);

    /// Screencast sob demanda (zkde_screencast_unstable_v1) com contagem de referências.
    void acquireWindowStream(const QString &uuid);
    void releaseWindowStream(const QString &uuid);
    void releaseAllWindowStreams();
    QVariantMap windowStreamInfo(const QString &uuid) const;

    Q_INVOKABLE void reportIconGeometry(const QString &uuid, int x, int y, int width, int height,
                                        QQuickWindow *dockWindow);
    void reportDefaultMinimizedGeometry(int x, int y, int width, int height, QQuickWindow *dockWindow);
    void clearDefaultMinimizedGeometry();

  Q_SIGNALS:
    /// Emitido (coalescido) quando janelas são criadas, fechadas, focadas, movidas ou mudam de título.
    void windowsChanged();
    /// Emitido quando uma janela fecha/desmapeia (permite atualizar estado de processos imediatamente).
    void windowUnmapped();
    /// Emitido com o UUID exato da janela desmapeada (permite liberar cache de miniatura).
    void windowRemoved(const QString &uuid);
    /// Emitido imediatamente quando uma janela entra em estado minimizado.
    void windowMinimized(const QString &uuid);
    /// Emitido quando um stream PipeWire solicitado via zkde_screencast_unstable_v1 fica pronto.
    void windowStreamReady(const QString &uuid, quint32 nodeId, quint64 objectSerial);
    /// Emitido quando o compositor fecha ou falha um stream PipeWire.
    void windowStreamClosed(const QString &uuid);

  private:
    explicit PlasmaWaylandManager(QObject *parent = nullptr);
    ~PlasmaWaylandManager() override;

    struct Private;
    Private *d;
};
