#ifndef DOCK_AUDIO_CLIENT_H
#define DOCK_AUDIO_CLIENT_H

#include <QObject>
#include <QString>
#include <QVariantList>

#include <cstdint>

class QTimer;
struct pa_context;
struct pa_glib_mainloop;
struct pa_server_info;
struct pa_sink_info;

/**
 * Cliente nativo libpulse (integrado ao GMainContext do Qt via pa_glib_mainloop).
 * Zero threads extras, zero subprocessos (wpctl/pactl) e atualização por eventos.
 */
class DockAudioClient : public QObject
{
    Q_OBJECT

  public:
    explicit DockAudioClient(QObject *parent = nullptr);
    ~DockAudioClient() override;

    void ensureConnected();
    void refresh();

    bool isReady() const { return m_ready; }
    int volumePercent() const { return m_volumePercent; }
    bool isMuted() const { return m_muted; }
    QString defaultSinkName() const { return m_defaultSinkName; }
    QVariantList outputs() const { return m_sinks; }

    void setVolumePercent(int percent);
    void adjustVolumeDelta(int deltaPercent);
    void toggleMute();
    void setDefaultSink(const QString &sinkName);

    static int volumeFromPa(uint32_t paAvgVol);
    static uint32_t paVolumeFromPercent(int percent);
    static QString iconNameForSink(const QString &name, const QString &label, const QString &iconProp,
                                   const QString &busProp);

  Q_SIGNALS:
    void audioChanged(int volumePercent, bool muted);
    void outputsChanged(const QVariantList &outputs, const QString &defaultSinkName);

  private:
    void cleanupContext();
    void scheduleReconnect();
    void requestServerInfo();
    void requestSinksList();
    void scheduleEventRefresh();
    void updateActiveFlagsInSinks();

    static void onContextState(pa_context *ctx, void *userdata);
    static void onSubscribeEvent(pa_context *ctx, int type, uint32_t idx, void *userdata);
    static void onServerInfo(pa_context *ctx, const pa_server_info *info, void *userdata);
    static void onSinkInfo(pa_context *ctx, const pa_sink_info *info, int eol, void *userdata);

    void handleContextState(pa_context *ctx);
    void handleServerInfo(const pa_server_info *info);
    void handleSinkInfo(const pa_sink_info *info, int eol, QVariantList &accum);

    pa_glib_mainloop *m_mainloop = nullptr;
    pa_context *m_ctx = nullptr;
    QTimer *m_reconnectTimer = nullptr;
    QTimer *m_refreshCoalesceTimer = nullptr;

    bool m_ready = false;
    bool m_destroying = false;
    int m_reconnectAttempt = 0;

    QString m_defaultSinkName;
    int m_volumePercent = 100;
    bool m_muted = false;
    int m_defaultChannels = 2;

    QVariantList m_sinks;
    quint64 m_sinksRequestGen = 0;
};

#endif // DOCK_AUDIO_CLIENT_H
