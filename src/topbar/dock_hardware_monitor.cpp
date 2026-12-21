#include "dock_hardware_monitor.h"
#include "dock_app_launcher.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QMetaObject>
#include <QPointer>
#include <QProcess>
#include <QProcessEnvironment>
#include <QStandardPaths>
#include <QVariantMap>
#include <QtConcurrent/QtConcurrentRun>
#include <QtMath>

#include <algorithm>
#include <dirent.h>
#include <unistd.h>

namespace
{

static QString readTrimmedSmallFile(const QString &path)
{
    if (path.isEmpty()) {
        return {};
    }
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    return QString::fromUtf8(f.read(256)).trimmed();
}

static bool readMilliCelsius(const QString &path, int &outCelsius)
{
    const QString s = readTrimmedSmallFile(path);
    if (s.isEmpty()) {
        return false;
    }
    bool ok = false;
    const qint64 raw = s.toLongLong(&ok);
    if (!ok || raw <= -50000 || raw > 250000) {
        return false;
    }
    outCelsius = qRound(raw / 1000.0);
    return true;
}

static bool readUint64File(const QString &path, quint64 &outVal)
{
    const QString s = readTrimmedSmallFile(path);
    if (s.isEmpty()) {
        return false;
    }
    bool ok = false;
    const quint64 v = s.toULongLong(&ok);
    if (!ok) {
        return false;
    }
    outVal = v;
    return true;
}

static QString findTempInputInHwmon(const QString &hwmonDir, const QStringList &preferredLabels)
{
    const QDir dir(hwmonDir);
    const QStringList inputs = dir.entryList({QStringLiteral("temp*_input")}, QDir::Files, QDir::Name);
    if (inputs.isEmpty()) {
        return {};
    }

    for (const QString &pref : preferredLabels) {
        for (const QString &inp : inputs) {
            QString labelFile = inp;
            labelFile.replace(QLatin1String("_input"), QLatin1String("_label"));
            const QString lbl = readTrimmedSmallFile(dir.filePath(labelFile)).toLower();
            if (!lbl.isEmpty() && lbl.contains(pref)) {
                return dir.filePath(inp);
            }
        }
    }

    return dir.filePath(inputs.first());
}

static void launchDetachedClean(const QString &program, const QStringList &args = {})
{
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.remove(QStringLiteral("QT_WAYLAND_SHELL_INTEGRATION"));
    DockAppLauncher::startDetachedInAppScope(program, args, QString(), env, program);
}

} // namespace

DockHardwareMonitor::DockHardwareMonitor(QObject *parent) : QObject(parent)
{
    m_hasAgildoSpecs = !QStandardPaths::findExecutable(QStringLiteral("agildospecs")).isEmpty();
    m_hasAgildoCheats = !QStandardPaths::findExecutable(QStringLiteral("agildocheats")).isEmpty();
    m_hasAgildoMonitor = !QStandardPaths::findExecutable(QStringLiteral("agildomonitor")).isEmpty();
    loadStaticNames();

    m_timer = new QTimer(this);
    m_timer->setInterval(2000);
    connect(m_timer, &QTimer::timeout, this, &DockHardwareMonitor::pollMetrics);
}

void DockHardwareMonitor::setActive(bool on)
{
    if (m_active == on) {
        return;
    }
    m_active = on;
    emit activeChanged();
    updatePollingState();
}

void DockHardwareMonitor::setPopupOpen(bool open)
{
    if (m_popupOpen == open) {
        return;
    }
    m_popupOpen = open;
    emit popupOpenChanged();
    updatePollingState();
    if (m_popupOpen) {
        refreshNow();
    } else {
        // Libera cache de processos imediatamente ao fechar o popup (custo zero ocioso)
        m_prevProcTicks.clear();
        m_prevProcSystemTicks = 0;
        if (!m_topProcesses.isEmpty()) {
            m_topProcesses.clear();
            emit topProcessesChanged();
        }
    }
}

void DockHardwareMonitor::setTopProcessesExpanded(bool expanded)
{
    if (m_topProcessesExpanded == expanded) {
        return;
    }
    m_topProcessesExpanded = expanded;
    if (!m_topProcessesExpanded) {
        m_prevProcTicks.clear();
        m_prevProcSystemTicks = 0;
        m_topProcesses.clear();
    }
    emit topProcessesChanged();
    if (m_topProcessesExpanded && m_popupOpen) {
        refreshTopProcesses();
        // Faz uma segunda leitura rápida (450ms) para exibir % de CPU real sem esperar o ciclo de 2s.
        QTimer::singleShot(450, this, [this]() {
            if (m_popupOpen && m_topProcessesExpanded) {
                refreshTopProcesses();
            }
        });
    }
}

QVariantList DockHardwareMonitor::normalizeSparkline(const QList<double> &values, double minFloor, double maxCeiling)
{
    QVariantList out;
    if (values.isEmpty()) {
        return out;
    }
    double lo = minFloor;
    double hi = maxCeiling;
    if (hi <= lo) {
        lo = values.first();
        hi = values.first();
        for (double v : values) {
            if (v < lo)
                lo = v;
            if (v > hi)
                hi = v;
        }
        if (hi - lo < 1.0) {
            hi = lo + 1.0;
        }
    } else {
        for (double v : values) {
            if (v > hi)
                hi = v;
        }
    }
    const double span = qMax(0.001, hi - lo);
    out.reserve(values.size());
    for (double v : values) {
        out.append(qBound(0.04, (v - lo) / span, 1.0));
    }
    return out;
}

QVariantList DockHardwareMonitor::cpuHistory() const
{
    return m_popupOpen ? normalizeSparkline(m_cpuHist, 0.0, 0.0) : QVariantList{};
}

QVariantList DockHardwareMonitor::gpuHistory() const
{
    return m_popupOpen ? normalizeSparkline(m_gpuHist, 0.0, 0.0) : QVariantList{};
}

QVariantList DockHardwareMonitor::ramHistory() const
{
    return m_popupOpen ? normalizeSparkline(m_ramHist, 0.0, 100.0) : QVariantList{};
}

QVariantList DockHardwareMonitor::netHistory() const
{
    return m_popupOpen ? normalizeSparkline(m_netHist, 0.0, 0.0) : QVariantList{};
}

void DockHardwareMonitor::refreshNow()
{
    if (!m_sensorsDiscovered) {
        discoverSensors();
    }
    pollMetrics();
}

void DockHardwareMonitor::launchTool(const QString &toolName)
{
    const QString key = toolName.trimmed().toLower();
    if (key == QLatin1String("agildospecs") && m_hasAgildoSpecs) {
        launchDetachedClean(QStringLiteral("agildospecs"));
        return;
    }
    if (key == QLatin1String("agildocheats") && m_hasAgildoCheats) {
        launchDetachedClean(QStringLiteral("agildocheats"));
        return;
    }
    if (key == QLatin1String("agildomonitor") && m_hasAgildoMonitor) {
        launchDetachedClean(QStringLiteral("agildomonitor"));
        return;
    }
    const QStringList fallbacks = {QStringLiteral("plasma-systemmonitor"), QStringLiteral("ksysguard"),
                                   QStringLiteral("btop"), QStringLiteral("htop")};
    for (const QString &bin : fallbacks) {
        if (!QStandardPaths::findExecutable(bin).isEmpty()) {
            launchDetachedClean(bin);
            return;
        }
    }
}

QString DockHardwareMonitor::formatCompactNetRate(double bytesPerSec)
{
    if (bytesPerSec < 1.0 || !qIsFinite(bytesPerSec)) {
        return QStringLiteral("0B/s");
    }
    if (bytesPerSec < 1024.0) {
        return QString::number(qRound(bytesPerSec)) + QStringLiteral("B/s");
    }
    const double kb = bytesPerSec / 1024.0;
    if (kb < 1024.0) {
        return QString::number(qRound(kb)) + QStringLiteral("KB/s");
    }
    const double mb = kb / 1024.0;
    if (mb < 100.0) {
        return QString::number(mb, 'f', 1) + QStringLiteral("MB/s");
    }
    if (mb < 1024.0) {
        return QString::number(qRound(mb)) + QStringLiteral("MB/s");
    }
    const double gb = mb / 1024.0;
    return QString::number(gb, 'f', 1) + QStringLiteral("GB/s");
}

bool DockHardwareMonitor::parseProcMeminfo(const QByteArray &raw, int &percent, double &usedGb, double &totalGb)
{
    quint64 memTotalKb = 0;
    quint64 memAvailableKb = 0;
    quint64 memFreeKb = 0;
    quint64 buffersKb = 0;
    quint64 cachedKb = 0;

    const QList<QByteArray> lines = raw.split('\n');
    for (const QByteArray &line : lines) {
        auto extractKb = [&line](const char *prefix, quint64 &target) {
            if (line.startsWith(prefix)) {
                const QList<QByteArray> parts = line.mid(static_cast<qsizetype>(qstrlen(prefix))).trimmed().split(' ');
                for (const QByteArray &p : parts) {
                    if (!p.isEmpty()) {
                        bool ok = false;
                        const quint64 v = p.toULongLong(&ok);
                        if (ok) {
                            target = v;
                        }
                        break;
                    }
                }
            }
        };
        extractKb("MemTotal:", memTotalKb);
        extractKb("MemAvailable:", memAvailableKb);
        extractKb("MemFree:", memFreeKb);
        extractKb("Buffers:", buffersKb);
        extractKb("Cached:", cachedKb);
    }

    if (memTotalKb == 0) {
        return false;
    }
    const quint64 availKb = (memAvailableKb > 0) ? memAvailableKb : (memFreeKb + buffersKb + cachedKb);
    const quint64 usedKb = (memTotalKb > availKb) ? (memTotalKb - availKb) : 0;

    percent = qBound(0, qRound((static_cast<double>(usedKb) * 100.0) / static_cast<double>(memTotalKb)), 100);
    constexpr double kKbPerGiB = 1024.0 * 1024.0;
    usedGb = std::round((static_cast<double>(usedKb) / kKbPerGiB) * 10.0) / 10.0;
    totalGb = std::round((static_cast<double>(memTotalKb) / kKbPerGiB) * 10.0) / 10.0;
    return true;
}

bool DockHardwareMonitor::parseProcStatCpu(const QByteArray &raw, quint64 &totalTicks, quint64 &idleTicks)
{
    const qsizetype nl = raw.indexOf('\n');
    const QByteArray firstLine = (nl >= 0) ? raw.left(nl) : raw;
    if (!firstLine.startsWith("cpu ")) {
        return false;
    }
    const QList<QByteArray> tokens = firstLine.simplified().split(' ');
    if (tokens.size() < 5) {
        return false;
    }
    quint64 total = 0;
    quint64 idle = 0;
    for (int i = 1; i < tokens.size(); ++i) {
        bool ok = false;
        const quint64 v = tokens.at(i).toULongLong(&ok);
        if (!ok) {
            continue;
        }
        total += v;
        if (i == 4 || i == 5) { // idle + iowait
            idle += v;
        }
    }
    if (total == 0) {
        return false;
    }
    totalTicks = total;
    idleTicks = idle;
    return true;
}

bool DockHardwareMonitor::parseProcNetDev(const QByteArray &raw, quint64 &rxBytes, quint64 &txBytes)
{
    quint64 rxSum = 0;
    quint64 txSum = 0;
    bool parsedAny = false;

    const QList<QByteArray> lines = raw.split('\n');
    for (const QByteArray &line : lines) {
        const qsizetype colon = line.indexOf(':');
        if (colon < 0) {
            continue;
        }
        const QByteArray iface = line.left(colon).trimmed();
        if (iface.isEmpty() || iface == "lo" || iface.startsWith("docker") || iface.startsWith("veth") ||
            iface.startsWith("br-")) {
            continue;
        }
        const QList<QByteArray> cols = line.mid(colon + 1).simplified().split(' ');
        if (cols.size() < 10) {
            continue;
        }
        bool okRx = false;
        bool okTx = false;
        const quint64 rx = cols.at(0).toULongLong(&okRx);
        const quint64 tx = cols.at(8).toULongLong(&okTx);
        if (okRx && okTx) {
            rxSum += rx;
            txSum += tx;
            parsedAny = true;
        }
    }
    if (!parsedAny) {
        return false;
    }
    rxBytes = rxSum;
    txBytes = txSum;
    return true;
}

void DockHardwareMonitor::loadStaticNames()
{
    QFile cpuFile(QStringLiteral("/proc/cpuinfo"));
    if (cpuFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
        const QByteArray raw = cpuFile.read(16384);
        const QList<QByteArray> lines = raw.split('\n');
        for (const QByteArray &line : lines) {
            if (line.startsWith("model name")) {
                const qsizetype colon = line.indexOf(':');
                if (colon >= 0) {
                    QString name = QString::fromUtf8(line.mid(colon + 1)).trimmed();
                    name.remove(QStringLiteral("(R)"));
                    name.remove(QStringLiteral("(TM)"));
                    name.replace(QStringLiteral("  "), QStringLiteral(" "));
                    m_cpuModelName = name.trimmed();
                    break;
                }
            }
        }
    }
    if (m_cpuModelName.isEmpty()) {
        m_cpuModelName = QStringLiteral("CPU");
    }

    // Descobre nome amigável da GPU a partir do driver/modalias ou rótulo DRM
    const QDir drmDir(QStringLiteral("/sys/class/drm"));
    const QStringList cards = drmDir.entryList({QStringLiteral("card[0-9]")}, QDir::Dirs, QDir::Name);
    for (const QString &card : cards) {
        const QString devDir = drmDir.filePath(card + QStringLiteral("/device"));
        if (QFileInfo::exists(devDir + QStringLiteral("/gpu_busy_percent")) ||
            QFileInfo::exists(devDir + QStringLiteral("/mem_info_vram_total"))) {
            const QString uevent = readTrimmedSmallFile(devDir + QStringLiteral("/uevent"));
            if (uevent.contains(QLatin1String("amdgpu"), Qt::CaseInsensitive)) {
                m_gpuModelName = QStringLiteral("AMD Radeon");
            } else if (uevent.contains(QLatin1String("nvidia"), Qt::CaseInsensitive) ||
                       uevent.contains(QLatin1String("nouveau"), Qt::CaseInsensitive)) {
                m_gpuModelName = QStringLiteral("NVIDIA GPU");
            } else if (uevent.contains(QLatin1String("i915"), Qt::CaseInsensitive) ||
                       uevent.contains(QLatin1String("xe"), Qt::CaseInsensitive)) {
                m_gpuModelName = QStringLiteral("Intel Graphics");
            } else {
                m_gpuModelName = QStringLiteral("GPU");
            }
            break;
        }
    }
    if (m_gpuModelName.isEmpty()) {
        m_gpuModelName = QStringLiteral("GPU");
    }
}

void DockHardwareMonitor::discoverSensors()
{
    m_sensorsDiscovered = true;
    m_cpuTempPath.clear();
    m_gpuTempPath.clear();
    m_gpuHotspotPath.clear();
    m_nvmeTempPath.clear();
    m_gpuBusyPath.clear();
    m_gpuVramUsedPath.clear();
    m_gpuVramTotalPath.clear();

    const QDir hwmonRoot(QStringLiteral("/sys/class/hwmon"));
    const QStringList hwmons = hwmonRoot.entryList({QStringLiteral("hwmon*")}, QDir::Dirs, QDir::Name);
    int bestCpuPriority = -1;
    int bestGpuPriority = -1;

    for (const QString &entry : hwmons) {
        const QString dirPath = hwmonRoot.filePath(entry);
        const QString sensorName = readTrimmedSmallFile(dirPath + QStringLiteral("/name")).toLower();

        // CPU temperature priority: k10temp/zenpower/coretemp > cpu_thermal > acpitz
        int cpuPrio = -1;
        if (sensorName == QLatin1String("k10temp") || sensorName == QLatin1String("zenpower")) {
            cpuPrio = 4;
        } else if (sensorName == QLatin1String("coretemp")) {
            cpuPrio = 4;
        } else if (sensorName.contains(QLatin1String("cpu")) || sensorName == QLatin1String("thinkpad")) {
            cpuPrio = 2;
        } else if (sensorName == QLatin1String("acpitz")) {
            cpuPrio = 1;
        }
        if (cpuPrio > bestCpuPriority) {
            const QString inp = findTempInputInHwmon(dirPath, {QStringLiteral("tctl"), QStringLiteral("tdie"),
                                                               QStringLiteral("package"), QStringLiteral("cpu")});
            if (!inp.isEmpty()) {
                m_cpuTempPath = inp;
                bestCpuPriority = cpuPrio;
            }
        }

        // GPU temperature
        int gpuPrio = -1;
        if (sensorName == QLatin1String("amdgpu") || sensorName == QLatin1String("radeon")) {
            gpuPrio = 4;
        } else if (sensorName == QLatin1String("nouveau") || sensorName == QLatin1String("nvidia")) {
            gpuPrio = 3;
        } else if (sensorName == QLatin1String("i915") || sensorName == QLatin1String("xe")) {
            gpuPrio = 2;
        }
        if (gpuPrio > bestGpuPriority) {
            const QString edge = findTempInputInHwmon(dirPath, {QStringLiteral("edge"), QStringLiteral("gpu")});
            if (!edge.isEmpty()) {
                m_gpuTempPath = edge;
                bestGpuPriority = gpuPrio;
                const QString hotspot =
                    findTempInputInHwmon(dirPath, {QStringLiteral("junction"), QStringLiteral("hotspot")});
                if (!hotspot.isEmpty() && hotspot != edge) {
                    m_gpuHotspotPath = hotspot;
                }
            }
        }

        // NVMe SSD temperature
        if (m_nvmeTempPath.isEmpty() && sensorName == QLatin1String("nvme")) {
            m_nvmeTempPath = findTempInputInHwmon(dirPath, {QStringLiteral("composite")});
        }
    }

    // DRM GPU busy % & VRAM usage
    const QDir drmDir(QStringLiteral("/sys/class/drm"));
    const QStringList cards = drmDir.entryList({QStringLiteral("card[0-9]")}, QDir::Dirs, QDir::Name);
    for (const QString &card : cards) {
        const QString devDir = drmDir.filePath(card + QStringLiteral("/device"));
        const QString busy = devDir + QStringLiteral("/gpu_busy_percent");
        const QString vUsed = devDir + QStringLiteral("/mem_info_vram_used");
        const QString vTotal = devDir + QStringLiteral("/mem_info_vram_total");
        if (QFileInfo::exists(busy)) {
            m_gpuBusyPath = busy;
        }
        if (QFileInfo::exists(vUsed) && QFileInfo::exists(vTotal)) {
            m_gpuVramUsedPath = vUsed;
            m_gpuVramTotalPath = vTotal;
        }
        if (!m_gpuBusyPath.isEmpty() || !m_gpuVramTotalPath.isEmpty()) {
            break;
        }
    }
}

void DockHardwareMonitor::updatePollingState()
{
    const bool shouldPoll = m_active || m_popupOpen;
    if (shouldPoll) {
        if (!m_sensorsDiscovered) {
            discoverSensors();
        }
        if (!m_timer->isActive()) {
            m_hasPrevNet = false;
            m_hasPrevCpu = false;
            pollMetrics();
            m_timer->start();
        }
    } else if (m_timer->isActive()) {
        m_timer->stop();
    }
}

void DockHardwareMonitor::pollMetrics()
{
    bool changed = false;

    // 1. CPU Temp
    int nextCpuTemp = 0;
    const bool hasCpu = readMilliCelsius(m_cpuTempPath, nextCpuTemp);
    if (hasCpu != m_hasCpuTemp || nextCpuTemp != m_cpuTempC) {
        m_hasCpuTemp = hasCpu;
        m_cpuTempC = nextCpuTemp;
        changed = true;
    }

    // 2. CPU Usage % (/proc/stat)
    {
        QFile statFile(QStringLiteral("/proc/stat"));
        if (statFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
            quint64 total = 0;
            quint64 idle = 0;
            if (parseProcStatCpu(statFile.read(512), total, idle)) {
                if (m_hasPrevCpu && total > m_prevCpuTotal) {
                    const quint64 dTotal = total - m_prevCpuTotal;
                    const quint64 dIdle = (idle >= m_prevCpuIdle) ? (idle - m_prevCpuIdle) : 0;
                    const int usage = qBound(0,
                                             qRound(((static_cast<double>(dTotal - qMin(dTotal, dIdle))) * 100.0) /
                                                    static_cast<double>(dTotal)),
                                             100);
                    if (usage != m_cpuUsagePercent) {
                        m_cpuUsagePercent = usage;
                        changed = true;
                    }
                }
                m_prevCpuTotal = total;
                m_prevCpuIdle = idle;
                m_hasPrevCpu = true;
            }
        }
    }

    // 3. GPU Temp + Hotspot + Busy + VRAM
    int nextGpuTemp = 0;
    const bool hasGpu = readMilliCelsius(m_gpuTempPath, nextGpuTemp);
    if (hasGpu != m_hasGpuTemp || nextGpuTemp != m_gpuTempC) {
        m_hasGpuTemp = hasGpu;
        m_gpuTempC = nextGpuTemp;
        changed = true;
    }

    int nextHotspot = 0;
    if (readMilliCelsius(m_gpuHotspotPath, nextHotspot) && nextHotspot != m_gpuHotspotTempC) {
        m_gpuHotspotTempC = nextHotspot;
        changed = true;
    }

    if (!m_gpuBusyPath.isEmpty()) {
        quint64 busy = 0;
        if (readUint64File(m_gpuBusyPath, busy)) {
            const int pct = qBound(0, static_cast<int>(busy), 100);
            if (!m_hasGpuUsage || pct != m_gpuUsagePercent) {
                m_hasGpuUsage = true;
                m_gpuUsagePercent = pct;
                changed = true;
            }
        }
    }

    if (!m_gpuVramUsedPath.isEmpty() && !m_gpuVramTotalPath.isEmpty()) {
        quint64 vUsed = 0;
        quint64 vTotal = 0;
        if (readUint64File(m_gpuVramUsedPath, vUsed) && readUint64File(m_gpuVramTotalPath, vTotal) && vTotal > 0) {
            constexpr double kBytesPerGiB = 1024.0 * 1024.0 * 1024.0;
            const double usedGb = std::round((static_cast<double>(vUsed) / kBytesPerGiB) * 10.0) / 10.0;
            const double totalGb = std::round((static_cast<double>(vTotal) / kBytesPerGiB) * 10.0) / 10.0;
            if (!m_hasGpuVram || !qFuzzyCompare(usedGb + 1.0, m_gpuVramUsedGb + 1.0) ||
                !qFuzzyCompare(totalGb + 1.0, m_gpuVramTotalGb + 1.0)) {
                m_hasGpuVram = true;
                m_gpuVramUsedGb = usedGb;
                m_gpuVramTotalGb = totalGb;
                changed = true;
            }
        }
    }

    // 4. NVMe Temp
    int nextNvme = 0;
    const bool hasNvme = readMilliCelsius(m_nvmeTempPath, nextNvme);
    if (hasNvme != m_hasNvmeTemp || nextNvme != m_nvmeTempC) {
        m_hasNvmeTemp = hasNvme;
        m_nvmeTempC = nextNvme;
        changed = true;
    }

    // 5. RAM (/proc/meminfo)
    {
        QFile memFile(QStringLiteral("/proc/meminfo"));
        if (memFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
            int nextPct = 0;
            double nextUsed = 0.0;
            double nextTotal = 0.0;
            if (parseProcMeminfo(memFile.read(4096), nextPct, nextUsed, nextTotal)) {
                if (nextPct != m_ramPercent || !qFuzzyCompare(nextUsed + 1.0, m_ramUsedGb + 1.0) ||
                    !qFuzzyCompare(nextTotal + 1.0, m_ramTotalGb + 1.0)) {
                    m_ramPercent = nextPct;
                    m_ramUsedGb = nextUsed;
                    m_ramTotalGb = nextTotal;
                    changed = true;
                }
            }
        }
    }

    // 6. Network rate (/proc/net/dev)
    double currentNetRate = 0.0;
    {
        QFile netFile(QStringLiteral("/proc/net/dev"));
        if (netFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
            quint64 rx = 0;
            quint64 tx = 0;
            const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
            if (parseProcNetDev(netFile.read(8192), rx, tx)) {
                if (m_hasPrevNet && nowMs > m_prevNetTimestampMs) {
                    const double dtSec = static_cast<double>(nowMs - m_prevNetTimestampMs) / 1000.0;
                    const double rxRate = (rx >= m_prevNetRx) ? (static_cast<double>(rx - m_prevNetRx) / dtSec) : 0.0;
                    const double txRate = (tx >= m_prevNetTx) ? (static_cast<double>(tx - m_prevNetTx) / dtSec) : 0.0;
                    currentNetRate = rxRate + txRate;
                    const QString nextTotalText = formatCompactNetRate(currentNetRate);
                    const QString nextDownText = formatCompactNetRate(rxRate);
                    const QString nextUpText = formatCompactNetRate(txRate);
                    if (nextTotalText != m_netRateText || nextDownText != m_netDownText || nextUpText != m_netUpText) {
                        m_netRateText = nextTotalText;
                        m_netDownText = nextDownText;
                        m_netUpText = nextUpText;
                        changed = true;
                    }
                }
                m_prevNetRx = rx;
                m_prevNetTx = tx;
                m_prevNetTimestampMs = nowMs;
                m_hasPrevNet = true;
            }
        }
    }

    // Ring-buffer leve (máx 28 amostras ≈ 1 minuto, ~900 bytes totais; zero QVariantList se popup fechado)
    auto pushSample = [](QList<double> &buf, double val) {
        constexpr int kMaxSamples = 28;
        if (buf.size() >= kMaxSamples) {
            buf.removeFirst();
        }
        buf.append(val);
    };
    pushSample(m_cpuHist, m_hasCpuTemp ? static_cast<double>(m_cpuTempC) : static_cast<double>(m_cpuUsagePercent));
    pushSample(m_gpuHist, m_hasGpuTemp ? static_cast<double>(m_gpuTempC) : static_cast<double>(m_gpuUsagePercent));
    pushSample(m_ramHist, static_cast<double>(m_ramPercent));
    pushSample(m_netHist, currentNetRate);

    if (changed || m_popupOpen) {
        emit metricsChanged();
    }
    if (m_popupOpen && m_topProcessesExpanded) {
        refreshTopProcesses();
    }
}

void DockHardwareMonitor::refreshTopProcesses()
{
    if (!m_popupOpen || !m_topProcessesExpanded || m_topProcessesScanning) {
        return;
    }
    m_topProcessesScanning = true;

    const QHash<qint64, quint64> prevTicks = m_prevProcTicks;
    const quint64 prevSysTicks = m_prevProcSystemTicks;
    QPointer<DockHardwareMonitor> guard(this);

    (void)QtConcurrent::run([guard, prevTicks, prevSysTicks]() {
        quint64 sysTotal = 0;
        quint64 sysIdle = 0;
        {
            QFile sf(QStringLiteral("/proc/stat"));
            if (sf.open(QIODevice::ReadOnly | QIODevice::Text)) {
                DockHardwareMonitor::parseProcStatCpu(sf.read(512), sysTotal, sysIdle);
            }
        }
        const quint64 dSys = (prevSysTicks > 0 && sysTotal > prevSysTicks) ? (sysTotal - prevSysTicks) : 0;
        const long pageSizeBytes = sysconf(_SC_PAGESIZE);
        const double pageToMb = (pageSizeBytes > 0) ? (static_cast<double>(pageSizeBytes) / (1024.0 * 1024.0))
                                                    : (4096.0 / (1024.0 * 1024.0));

        struct ProcRow {
            QString name;
            double cpuPct = 0.0;
            int memMb = 0;
            double score = 0.0;
        };
        QList<ProcRow> rows;
        QHash<qint64, quint64> nextTicks;

        DIR *dir = opendir("/proc");
        if (dir) {
            struct dirent *ent = nullptr;
            while ((ent = readdir(dir)) != nullptr) {
                if (ent->d_name[0] < '1' || ent->d_name[0] > '9') {
                    continue;
                }
                bool okPid = false;
                const qint64 pid = QByteArray(ent->d_name).toLongLong(&okPid);
                if (!okPid) {
                    continue;
                }
                QFile f(QStringLiteral("/proc/%1/stat").arg(pid));
                if (!f.open(QIODevice::ReadOnly)) {
                    continue;
                }
                const QByteArray raw = f.read(512);
                const qsizetype lp = raw.indexOf('(');
                const qsizetype rp = raw.lastIndexOf(')');
                if (lp < 0 || rp <= lp + 1) {
                    continue;
                }
                const QString comm = QString::fromUtf8(raw.mid(lp + 1, rp - lp - 1));
                const QList<QByteArray> fields = raw.mid(rp + 2).split(' ');
                if (fields.size() < 22) {
                    continue;
                }
                // Após ')': [11]=utime, [12]=stime, [21]=rss (em páginas)
                const quint64 utime = fields.at(11).toULongLong();
                const quint64 stime = fields.at(12).toULongLong();
                const qint64 rssPages = fields.at(21).toLongLong();
                const quint64 procTicks = utime + stime;
                nextTicks.insert(pid, procTicks);

                double cpuPct = 0.0;
                if (dSys > 0 && prevTicks.contains(pid)) {
                    const quint64 prevT = prevTicks.value(pid);
                    if (procTicks >= prevT) {
                        cpuPct = (static_cast<double>(procTicks - prevT) * 100.0) / static_cast<double>(dSys);
                    }
                }
                // Memória privada real via /proc/<pid>/statm (resident - shared), alinhada ao Monitor do Sistema.
                qint64 privatePages = qMax<qint64>(0, rssPages);
                QFile statmFile(QStringLiteral("/proc/%1/statm").arg(pid));
                if (statmFile.open(QIODevice::ReadOnly)) {
                    const QList<QByteArray> sm = statmFile.read(128).trimmed().split(' ');
                    if (sm.size() >= 3) {
                        const qint64 resP = sm.at(1).toLongLong();
                        const qint64 shrP = sm.at(2).toLongLong();
                        if (resP >= shrP) {
                            privatePages = resP - shrP;
                        }
                    }
                }
                const int memMb = qMax(0, qRound(static_cast<double>(privatePages) * pageToMb));
                if (memMb < 8 && cpuPct < 0.5) {
                    continue;
                }
                ProcRow r;
                r.name = comm;
                r.cpuPct = cpuPct;
                r.memMb = memMb;
                r.score = cpuPct * 40.0 + static_cast<double>(memMb);
                rows.append(r);
            }
            closedir(dir);
        }

        const bool hasBaseline = (dSys > 0);
        std::sort(rows.begin(), rows.end(), [](const ProcRow &a, const ProcRow &b) { return a.score > b.score; });

        QVariantList top;
        const int limit = qMin(3, static_cast<int>(rows.size()));
        for (int i = 0; i < limit; ++i) {
            QVariantMap m;
            m.insert(QStringLiteral("name"), rows.at(i).name);
            m.insert(QStringLiteral("cpuText"), hasBaseline
                                                    ? (QString::number(rows.at(i).cpuPct, 'f', 1) + QLatin1Char('%'))
                                                    : QStringLiteral("…"));
            m.insert(QStringLiteral("memText"), QString::number(rows.at(i).memMb) + QStringLiteral(" MB"));
            top.append(m);
        }

        DockHardwareMonitor *self = guard.data();
        if (!self) {
            return;
        }
        QMetaObject::invokeMethod(
            self,
            [guard, nextTicks = std::move(nextTicks), sysTotal, top = std::move(top)]() mutable {
                DockHardwareMonitor *alvo = guard.data();
                if (!alvo) {
                    return;
                }
                alvo->m_topProcessesScanning = false;
                if (!alvo->m_popupOpen || !alvo->m_topProcessesExpanded) {
                    return;
                }
                alvo->m_prevProcTicks = std::move(nextTicks);
                alvo->m_prevProcSystemTicks = sysTotal;
                if (top != alvo->m_topProcesses) {
                    alvo->m_topProcesses = std::move(top);
                    emit alvo->topProcessesChanged();
                }
            },
            Qt::QueuedConnection);
    });
}
