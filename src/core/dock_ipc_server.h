#ifndef DOCK_IPC_SERVER_H
#define DOCK_IPC_SERVER_H

#include <QObject>
#include <QString>

#include <memory>

class QLocalServer;
class QLockFile;

/*!
 * Canal de instancia unica da doca.
 *
 * Existe por causa dos atalhos globais no Hyprland: como nao ha' KGlobalAccel,
 * os atalhos sao registados no compositor com `hyprctl keyword bind ... exec,
 * agildodock --toggle-dock`. Cada pressao arranca um processo novo, que precisa
 * de falar com a doca que JA' esta' a correr em vez de subir uma segunda doca.
 *
 * Protocolo: uma linha de texto por comando ("toggle-dock" ou "open-settings").
 */
class DockIpcServer : public QObject
{
    Q_OBJECT

public:
    enum class InstanceLockResult {
        Acquired,
        AlreadyRunning,
        Error
    };

    // Nome do socket, derivado do WAYLAND_DISPLAY para nao colidir entre
    // sessoes simultaneas do mesmo utilizador.
    static QString socketName();

    // Caminho do arquivo de lock atomico associado a esta sessao Wayland.
    static QString lockFilePath();

    /*!
     * Tenta adquirir de forma atomica (QLockFile) o lock de instancia unica
     * desta sessao. Recupera automaticamente locks orfaos deixados por
     * encerramentos inesperados (PID morto), sem interferir em instancias vivas.
     */
    static InstanceLockResult tryAcquireInstanceLock(std::unique_ptr<QLockFile> &lockOut);

    /*!
     * Tenta entregar \a command a uma doca ja' em execucao.
     * Devolve true se houve uma doca do outro lado que aceitou o comando --
     * nesse caso quem chamou deve simplesmente sair.
     */
    static bool sendToRunningInstance(const QString &command, int timeoutMs = 400);

    /*!
     * Versao com retentativas curtas para o caso em que outra instancia acabou
     * de adquirir o lock mas ainda esta' a inicializar o socket IPC.
     */
    static bool sendToRunningInstanceWithRetry(const QString &command,
                                               int retryWindowMs = 1500,
                                               int attemptTimeoutMs = 400);

    /*!
     * Ha' outra doca viva nesta sessao?
     *
     * Limita-se a tentar ligar ao socket, sem escrever nada: se alguem atende,
     * ha' doca do outro lado. Serve para o arranque SEM argumentos, que ate'
     * agora nao verificava nada e subia uma segunda doca por cima da primeira.
     */
    static bool isAnotherInstanceRunning(int timeoutMs = 400);

    explicit DockIpcServer(QObject *parent = nullptr);

    // Comeca a escutar. Devolve false se nao conseguir (ou se outra instancia
    // ja' estiver ativa no socket).
    bool listen();

Q_SIGNALS:
    void openSettingsRequested();
    void toggleDockRequested();

private:
    void onNewConnection();

    QLocalServer *m_server = nullptr;
};

#endif // DOCK_IPC_SERVER_H
