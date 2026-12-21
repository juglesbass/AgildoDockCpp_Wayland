#ifndef DOCK_HARDWARE_MONITOR_H
#define DOCK_HARDWARE_MONITOR_H

#include <QHash>
#include <QList>
#include <QObject>
#include <QString>
#include <QTimer>
#include <QVariantList>

class DockHardwareMonitor : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(bool popupOpen READ popupOpen WRITE setPopupOpen NOTIFY popupOpenChanged)

    Q_PROPERTY(bool hasCpuTemp READ hasCpuTemp NOTIFY metricsChanged)
    Q_PROPERTY(int cpuTempC READ cpuTempC NOTIFY metricsChanged)
    Q_PROPERTY(int cpuUsagePercent READ cpuUsagePercent NOTIFY metricsChanged)

    Q_PROPERTY(bool hasGpuTemp READ hasGpuTemp NOTIFY metricsChanged)
    Q_PROPERTY(int gpuTempC READ gpuTempC NOTIFY metricsChanged)
    Q_PROPERTY(int gpuHotspotTempC READ gpuHotspotTempC NOTIFY metricsChanged)
    Q_PROPERTY(bool hasGpuUsage READ hasGpuUsage NOTIFY metricsChanged)
    Q_PROPERTY(int gpuUsagePercent READ gpuUsagePercent NOTIFY metricsChanged)
    Q_PROPERTY(bool hasGpuVram READ hasGpuVram NOTIFY metricsChanged)
    Q_PROPERTY(double gpuVramUsedGb READ gpuVramUsedGb NOTIFY metricsChanged)
    Q_PROPERTY(double gpuVramTotalGb READ gpuVramTotalGb NOTIFY metricsChanged)

    Q_PROPERTY(bool hasNvmeTemp READ hasNvmeTemp NOTIFY metricsChanged)
    Q_PROPERTY(int nvmeTempC READ nvmeTempC NOTIFY metricsChanged)

    Q_PROPERTY(int ramPercent READ ramPercent NOTIFY metricsChanged)
    Q_PROPERTY(double ramUsedGb READ ramUsedGb NOTIFY metricsChanged)
    Q_PROPERTY(double ramTotalGb READ ramTotalGb NOTIFY metricsChanged)

    Q_PROPERTY(QString netRateText READ netRateText NOTIFY metricsChanged)
    Q_PROPERTY(QString netDownText READ netDownText NOTIFY metricsChanged)
    Q_PROPERTY(QString netUpText READ netUpText NOTIFY metricsChanged)

    Q_PROPERTY(QString cpuModelName READ cpuModelName CONSTANT)
    Q_PROPERTY(QString gpuModelName READ gpuModelName CONSTANT)
    Q_PROPERTY(bool hasAgildoSpecs READ hasAgildoSpecs CONSTANT)
    Q_PROPERTY(bool hasAgildoCheats READ hasAgildoCheats CONSTANT)
    Q_PROPERTY(bool hasAgildoMonitor READ hasAgildoMonitor CONSTANT)

    Q_PROPERTY(QVariantList cpuHistory READ cpuHistory NOTIFY metricsChanged)
    Q_PROPERTY(QVariantList gpuHistory READ gpuHistory NOTIFY metricsChanged)
    Q_PROPERTY(QVariantList ramHistory READ ramHistory NOTIFY metricsChanged)
    Q_PROPERTY(QVariantList netHistory READ netHistory NOTIFY metricsChanged)
    Q_PROPERTY(
        bool topProcessesExpanded READ topProcessesExpanded WRITE setTopProcessesExpanded NOTIFY topProcessesChanged)
    Q_PROPERTY(QVariantList topProcesses READ topProcesses NOTIFY topProcessesChanged)

  public:
    explicit DockHardwareMonitor(QObject *parent = nullptr);

    bool active() const { return m_active; }
    void setActive(bool on);
    bool popupOpen() const { return m_popupOpen; }
    void setPopupOpen(bool open);

    bool hasCpuTemp() const { return m_hasCpuTemp; }
    int cpuTempC() const { return m_cpuTempC; }
    int cpuUsagePercent() const { return m_cpuUsagePercent; }

    bool hasGpuTemp() const { return m_hasGpuTemp; }
    int gpuTempC() const { return m_gpuTempC; }
    int gpuHotspotTempC() const { return m_gpuHotspotTempC; }
    bool hasGpuUsage() const { return m_hasGpuUsage; }
    int gpuUsagePercent() const { return m_gpuUsagePercent; }
    bool hasGpuVram() const { return m_hasGpuVram; }
    double gpuVramUsedGb() const { return m_gpuVramUsedGb; }
    double gpuVramTotalGb() const { return m_gpuVramTotalGb; }

    bool hasNvmeTemp() const { return m_hasNvmeTemp; }
    int nvmeTempC() const { return m_nvmeTempC; }

    int ramPercent() const { return m_ramPercent; }
    double ramUsedGb() const { return m_ramUsedGb; }
    double ramTotalGb() const { return m_ramTotalGb; }

    QString netRateText() const { return m_netRateText; }
    QString netDownText() const { return m_netDownText; }
    QString netUpText() const { return m_netUpText; }

    QString cpuModelName() const { return m_cpuModelName; }
    QString gpuModelName() const { return m_gpuModelName; }
    bool hasAgildoSpecs() const { return m_hasAgildoSpecs; }
    bool hasAgildoCheats() const { return m_hasAgildoCheats; }
    bool hasAgildoMonitor() const { return m_hasAgildoMonitor; }

    QVariantList cpuHistory() const;
    QVariantList gpuHistory() const;
    QVariantList ramHistory() const;
    QVariantList netHistory() const;
    bool topProcessesExpanded() const { return m_topProcessesExpanded; }
    void setTopProcessesExpanded(bool expanded);
    QVariantList topProcesses() const { return m_topProcesses; }

    Q_INVOKABLE void refreshNow();
    Q_INVOKABLE void launchTool(const QString &toolName);

    // Utilitários puros testáveis em unit tests
    static QString formatCompactNetRate(double bytesPerSec);
    static bool parseProcMeminfo(const QByteArray &raw, int &percent, double &usedGb, double &totalGb);
    static bool parseProcStatCpu(const QByteArray &raw, quint64 &totalTicks, quint64 &idleTicks);
    static bool parseProcNetDev(const QByteArray &raw, quint64 &rxBytes, quint64 &txBytes);
    static QVariantList normalizeSparkline(const QList<double> &values, double minFloor, double maxCeiling);

  Q_SIGNALS:
    void activeChanged();
    void popupOpenChanged();
    void metricsChanged();
    void topProcessesChanged();

  private:
    void discoverSensors();
    void loadStaticNames();
    void updatePollingState();
    void pollMetrics();
    void refreshTopProcesses();

    QTimer *m_timer = nullptr;
    bool m_active = false;
    bool m_popupOpen = false;
    bool m_sensorsDiscovered = false;
    bool m_topProcessesScanning = false;

    // Caminhos sysfs descobertos dinamicamente
    QString m_cpuTempPath;
    QString m_gpuTempPath;
    QString m_gpuHotspotPath;
    QString m_nvmeTempPath;
    QString m_gpuBusyPath;
    QString m_gpuVramUsedPath;
    QString m_gpuVramTotalPath;

    // Estado anterior para cálculo de delta CPU & Rede
    bool m_hasPrevCpu = false;
    quint64 m_prevCpuTotal = 0;
    quint64 m_prevCpuIdle = 0;

    bool m_hasPrevNet = false;
    quint64 m_prevNetRx = 0;
    quint64 m_prevNetTx = 0;
    qint64 m_prevNetTimestampMs = 0;

    // Métricas expostas
    bool m_hasCpuTemp = false;
    int m_cpuTempC = 0;
    int m_cpuUsagePercent = 0;

    bool m_hasGpuTemp = false;
    int m_gpuTempC = 0;
    int m_gpuHotspotTempC = 0;
    bool m_hasGpuUsage = false;
    int m_gpuUsagePercent = 0;
    bool m_hasGpuVram = false;
    double m_gpuVramUsedGb = 0.0;
    double m_gpuVramTotalGb = 0.0;

    bool m_hasNvmeTemp = false;
    int m_nvmeTempC = 0;

    int m_ramPercent = 0;
    double m_ramUsedGb = 0.0;
    double m_ramTotalGb = 0.0;

    QString m_netRateText = QStringLiteral("0B/s");
    QString m_netDownText = QStringLiteral("0B/s");
    QString m_netUpText = QStringLiteral("0B/s");

    QString m_cpuModelName;
    QString m_gpuModelName;
    bool m_hasAgildoSpecs = false;
    bool m_hasAgildoCheats = false;
    bool m_hasAgildoMonitor = false;

    QList<double> m_cpuHist;
    QList<double> m_gpuHist;
    QList<double> m_ramHist;
    QList<double> m_netHist;

    bool m_topProcessesExpanded = false;
    QVariantList m_topProcesses;
    QHash<qint64, quint64> m_prevProcTicks;
    quint64 m_prevProcSystemTicks = 0;
};

#endif // DOCK_HARDWARE_MONITOR_H
