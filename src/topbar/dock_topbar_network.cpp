#include "dock_topbar_backend.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QProcess>
#include <QStandardPaths>

#include <algorithm>

void DockTopBarBackend::onNetworkStateChanged()
{
    if (m_enabled) {
        refreshNetwork();
    }
}

void DockTopBarBackend::refreshNetwork()
{
    QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.NetworkManager"), QStringLiteral("/org/freedesktop/NetworkManager"),
        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Get"));
    msg << QStringLiteral("org.freedesktop.NetworkManager") << QStringLiteral("PrimaryConnection");

    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1000), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
        const QDBusPendingReply<QDBusVariant> reply = *watcher;
        watcher->deleteLater();
        if (reply.isError()) {
            return;
        }
        const QString connPath = reply.value().variant().value<QDBusObjectPath>().path();
        if (connPath.isEmpty() || connPath == QLatin1String("/")) {
            if (m_networkConnected || m_networkType != QLatin1String("offline")) {
                m_networkConnected = false;
                m_networkType = QStringLiteral("offline");
                m_networkName.clear();
                m_networkIcon = QStringLiteral("network-offline-symbolic");
                emit networkChanged();
            }
            return;
        }

        QDBusMessage connMsg =
            QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.NetworkManager"), connPath,
                                           QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("GetAll"));
        connMsg << QStringLiteral("org.freedesktop.NetworkManager.Connection.Active");

        auto *cw = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(connMsg, 1000), this);
        connect(cw, &QDBusPendingCallWatcher::finished, this, [this, cw]() {
            const QDBusPendingReply<QVariantMap> crep = *cw;
            cw->deleteLater();
            if (crep.isError()) {
                return;
            }
            const QVariantMap props = crep.value();
            const QString rawType = props.value(QStringLiteral("Type")).toString();
            const QString id = props.value(QStringLiteral("Id")).toString();
            const bool isWifi = rawType.contains(QLatin1String("wireless"), Qt::CaseInsensitive);
            const QString nextType = isWifi ? QStringLiteral("wifi") : QStringLiteral("ethernet");
            const QString nextIcon = isWifi ? QStringLiteral("network-wireless-signal-excellent-symbolic")
                                            : QStringLiteral("network-wired-symbolic");

            if (!m_networkConnected || m_networkType != nextType || m_networkName != id || m_networkIcon != nextIcon) {
                m_networkConnected = true;
                m_networkType = nextType;
                m_networkName = id;
                m_networkIcon = nextIcon;
                emit networkChanged();
            }
        });
    });
}

void DockTopBarBackend::refreshBluetooth()
{
    QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.bluez"), QStringLiteral("/"),
                                                      QStringLiteral("org.freedesktop.DBus.ObjectManager"),
                                                      QStringLiteral("GetManagedObjects"));
    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg, 800), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
        const QDBusMessage reply = watcher->reply();
        watcher->deleteLater();
        if (reply.type() == QDBusMessage::ErrorMessage || reply.arguments().isEmpty()) {
            if (m_bluetoothAvailable) {
                m_bluetoothAvailable = false;
                m_bluetoothPowered = false;
                m_bluetoothAdapterPath.clear();
                emit bluetoothChanged();
            }
            return;
        }
        // Parse a{oa{sa{sv}}} procurando org.bluez.Adapter1 e dispositivos pareados org.bluez.Device1
        const QDBusArgument top = reply.arguments().first().value<QDBusArgument>();
        QString foundPath;
        bool powered = false;
        QVariantList devices;
        top.beginMap();
        while (!top.atEnd()) {
            QDBusObjectPath objPath;
            QVariantMap ifaces;
            top.beginMapEntry();
            top >> objPath >> ifaces;
            top.endMapEntry();
            if (foundPath.isEmpty() && ifaces.contains(QStringLiteral("org.bluez.Adapter1"))) {
                foundPath = objPath.path();
                const QVariant adapterVar = ifaces.value(QStringLiteral("org.bluez.Adapter1"));
                if (adapterVar.canConvert<QDBusArgument>()) {
                    QVariantMap adapterProps;
                    adapterVar.value<QDBusArgument>() >> adapterProps;
                    powered = adapterProps.value(QStringLiteral("Powered")).toBool();
                }
            }
            if (ifaces.contains(QStringLiteral("org.bluez.Device1"))) {
                const QVariant devVar = ifaces.value(QStringLiteral("org.bluez.Device1"));
                if (devVar.canConvert<QDBusArgument>()) {
                    QVariantMap devProps;
                    devVar.value<QDBusArgument>() >> devProps;
                    const bool paired = devProps.value(QStringLiteral("Paired")).toBool();
                    const bool connected = devProps.value(QStringLiteral("Connected")).toBool();
                    if (paired || connected) {
                        QString name = devProps.value(QStringLiteral("Alias")).toString().trimmed();
                        if (name.isEmpty()) {
                            name = devProps.value(QStringLiteral("Name")).toString().trimmed();
                        }
                        if (name.isEmpty()) {
                            name = devProps.value(QStringLiteral("Address")).toString().trimmed();
                        }
                        QString icon = devProps.value(QStringLiteral("Icon")).toString().trimmed();
                        if (icon.isEmpty()) {
                            icon = QStringLiteral("network-bluetooth-symbolic");
                        } else if (!icon.endsWith(QLatin1String("-symbolic"))) {
                            icon += QStringLiteral("-symbolic");
                        }
                        int batteryPct = -1;
                        if (ifaces.contains(QStringLiteral("org.bluez.Battery1"))) {
                            const QVariant batVar = ifaces.value(QStringLiteral("org.bluez.Battery1"));
                            if (batVar.canConvert<QDBusArgument>()) {
                                QVariantMap batProps;
                                batVar.value<QDBusArgument>() >> batProps;
                                if (batProps.contains(QStringLiteral("Percentage"))) {
                                    batteryPct = batProps.value(QStringLiteral("Percentage")).toInt();
                                }
                            }
                        }
                        QVariantMap row;
                        row.insert(QStringLiteral("path"), objPath.path());
                        row.insert(QStringLiteral("name"), name);
                        row.insert(QStringLiteral("address"), devProps.value(QStringLiteral("Address")).toString());
                        row.insert(QStringLiteral("iconName"), icon);
                        row.insert(QStringLiteral("connected"), connected);
                        row.insert(QStringLiteral("batteryPercent"), batteryPct);
                        devices.append(row);
                    }
                }
            }
        }
        top.endMap();

        std::sort(devices.begin(), devices.end(), [](const QVariant &a, const QVariant &b) {
            const QVariantMap ma = a.toMap();
            const QVariantMap mb = b.toMap();
            const bool ca = ma.value(QStringLiteral("connected")).toBool();
            const bool cb = mb.value(QStringLiteral("connected")).toBool();
            if (ca != cb) {
                return ca;
            }
            return QString::localeAwareCompare(ma.value(QStringLiteral("name")).toString(),
                                               mb.value(QStringLiteral("name")).toString()) < 0;
        });

        const bool avail = !foundPath.isEmpty();
        if (avail && foundPath != m_bluetoothAdapterPath) {
            QDBusConnection::systemBus().connect(QStringLiteral("org.bluez"), foundPath,
                                                 QStringLiteral("org.freedesktop.DBus.Properties"),
                                                 QStringLiteral("PropertiesChanged"), this,
                                                 SLOT(onBluetoothPropertiesChanged(QString, QVariantMap, QStringList)));
        }
        if (avail != m_bluetoothAvailable || powered != m_bluetoothPowered || foundPath != m_bluetoothAdapterPath ||
            devices != m_bluetoothDevices) {
            m_bluetoothAvailable = avail;
            m_bluetoothPowered = powered;
            m_bluetoothAdapterPath = foundPath;
            m_bluetoothDevices = std::move(devices);
            emit bluetoothChanged();
        }
    });
}

void DockTopBarBackend::refreshBluetoothDevices()
{
    refreshBluetooth();
}

void DockTopBarBackend::toggleBluetoothDevice(const QString &devicePath, bool connectDev)
{
    if (devicePath.trimmed().isEmpty()) {
        return;
    }
    QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg =
        QDBusMessage::createMethodCall(QStringLiteral("org.bluez"), devicePath, QStringLiteral("org.bluez.Device1"),
                                       connectDev ? QStringLiteral("Connect") : QStringLiteral("Disconnect"));
    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(msg, 12000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w]() {
        w->deleteLater();
        QTimer::singleShot(350, this, &DockTopBarBackend::refreshBluetooth);
    });
}

// ────────────────────────── Rede Expansível (Wi-Fi / VPN) ──────────────────────────

QVariantList DockTopBarBackend::parseNmcliWifiOutput(const QString &raw)
{
    QVariantList out;
    QHash<QString, int> seenIdx;
    const QStringList lines = raw.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        // nmcli -t escapa ':' como '\:'. Separa respeitando escapes.
        QStringList cols;
        QString cur;
        for (int i = 0; i < line.size(); ++i) {
            if (line[i] == QLatin1Char('\\') && i + 1 < line.size() && line[i + 1] == QLatin1Char(':')) {
                cur.append(QLatin1Char(':'));
                ++i;
            } else if (line[i] == QLatin1Char(':')) {
                cols.append(cur);
                cur.clear();
            } else {
                cur.append(line[i]);
            }
        }
        cols.append(cur);
        if (cols.size() < 4) {
            continue;
        }
        const bool active =
            (cols.at(0).trimmed() == QLatin1String("yes") || cols.at(0).trimmed() == QLatin1String("*"));
        const QString ssid = cols.at(1).trimmed();
        if (ssid.isEmpty()) {
            continue;
        }
        const int signal = qBound(0, cols.at(2).trimmed().toInt(), 100);
        const QString security = cols.at(3).trimmed();
        const bool secured = !security.isEmpty() && security != QLatin1String("--");

        if (seenIdx.contains(ssid)) {
            const int idx = seenIdx.value(ssid);
            QVariantMap existing = out.at(idx).toMap();
            if (active || signal > existing.value(QStringLiteral("signal")).toInt()) {
                existing.insert(QStringLiteral("active"), active || existing.value(QStringLiteral("active")).toBool());
                existing.insert(QStringLiteral("signal"),
                                qMax(signal, existing.value(QStringLiteral("signal")).toInt()));
                out[idx] = existing;
            }
            continue;
        }

        QVariantMap row;
        row.insert(QStringLiteral("ssid"), ssid);
        row.insert(QStringLiteral("active"), active);
        row.insert(QStringLiteral("signal"), signal);
        row.insert(QStringLiteral("secured"), secured);
        row.insert(QStringLiteral("iconName"),
                   signal >= 75
                       ? QStringLiteral("network-wireless-signal-excellent-symbolic")
                       : (signal >= 50 ? QStringLiteral("network-wireless-signal-good-symbolic")
                                       : (signal >= 25 ? QStringLiteral("network-wireless-signal-ok-symbolic")
                                                       : QStringLiteral("network-wireless-signal-weak-symbolic"))));
        seenIdx.insert(ssid, out.size());
        out.append(row);
    }

    std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap ma = a.toMap();
        const QVariantMap mb = b.toMap();
        const bool actA = ma.value(QStringLiteral("active")).toBool();
        const bool actB = mb.value(QStringLiteral("active")).toBool();
        if (actA != actB) {
            return actA;
        }
        return ma.value(QStringLiteral("signal")).toInt() > mb.value(QStringLiteral("signal")).toInt();
    });
    if (out.size() > 10) {
        out = out.mid(0, 10);
    }
    return out;
}

QVariantList DockTopBarBackend::parseNmcliVpnOutput(const QString &raw)
{
    QVariantList out;
    const QStringList lines = raw.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        QStringList cols;
        QString cur;
        for (int i = 0; i < line.size(); ++i) {
            if (line[i] == QLatin1Char('\\') && i + 1 < line.size() && line[i + 1] == QLatin1Char(':')) {
                cur.append(QLatin1Char(':'));
                ++i;
            } else if (line[i] == QLatin1Char(':')) {
                cols.append(cur);
                cur.clear();
            } else {
                cur.append(line[i]);
            }
        }
        cols.append(cur);
        if (cols.size() < 3) {
            continue;
        }
        const QString name = cols.at(0).trimmed();
        const QString type = cols.at(1).trimmed().toLower();
        const bool active = (cols.at(2).trimmed() == QLatin1String("yes"));
        if (name.isEmpty()) {
            continue;
        }
        if (type == QLatin1String("vpn") || type == QLatin1String("wireguard")) {
            QVariantMap row;
            row.insert(QStringLiteral("name"), name);
            row.insert(QStringLiteral("type"), type);
            row.insert(QStringLiteral("active"), active);
            out.append(row);
        }
    }
    return out;
}

void DockTopBarBackend::refreshNetworkDetails(bool rescan)
{
    if (m_networkDetailsBusy) {
        return;
    }
    const QString nmcli = QStandardPaths::findExecutable(QStringLiteral("nmcli"));
    if (nmcli.isEmpty()) {
        return;
    }
    m_networkDetailsBusy = true;
    emit networkDetailsChanged();

    auto *wifiProc = new QProcess(this);
    connect(wifiProc, &QProcess::finished, this, [this, wifiProc, nmcli](int exitCode, QProcess::ExitStatus) {
        const QString wifiOut = (exitCode == 0) ? QString::fromUtf8(wifiProc->readAllStandardOutput()) : QString();
        wifiProc->deleteLater();
        m_wifiNetworks = parseNmcliWifiOutput(wifiOut);

        auto *vpnProc = new QProcess(this);
        connect(vpnProc, &QProcess::finished, this, [this, vpnProc](int vpnExit, QProcess::ExitStatus) {
            const QString vpnOut = (vpnExit == 0) ? QString::fromUtf8(vpnProc->readAllStandardOutput()) : QString();
            vpnProc->deleteLater();
            m_vpnConnections = parseNmcliVpnOutput(vpnOut);
            m_networkDetailsBusy = false;
            emit networkDetailsChanged();
        });
        connect(vpnProc, &QProcess::errorOccurred, this, [this, vpnProc](QProcess::ProcessError) {
            vpnProc->deleteLater();
            m_networkDetailsBusy = false;
            emit networkDetailsChanged();
        });
        vpnProc->start(nmcli, {QStringLiteral("-t"), QStringLiteral("-f"), QStringLiteral("NAME,TYPE,ACTIVE"),
                               QStringLiteral("connection"), QStringLiteral("show")});
    });
    connect(wifiProc, &QProcess::errorOccurred, this, [this, wifiProc](QProcess::ProcessError) {
        wifiProc->deleteLater();
        m_networkDetailsBusy = false;
        emit networkDetailsChanged();
    });
    QStringList wifiArgs = {
        QStringLiteral("-t"),     QStringLiteral("-f"),   QStringLiteral("ACTIVE,SSID,SIGNAL,SECURITY"),
        QStringLiteral("device"), QStringLiteral("wifi"), QStringLiteral("list")};
    if (rescan) {
        wifiArgs << QStringLiteral("--rescan") << QStringLiteral("yes");
    }
    wifiProc->start(nmcli, wifiArgs);
}

void DockTopBarBackend::connectWifiNetwork(const QString &ssid)
{
    const QString trimmed = ssid.trimmed();
    const QString nmcli = QStandardPaths::findExecutable(QStringLiteral("nmcli"));
    if (trimmed.isEmpty() || nmcli.isEmpty()) {
        return;
    }
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        proc->deleteLater();
        if (exitCode != 0) {
            // Rede nova protegida por senha: abre configurações do sistema para digitar credenciais.
            openSystemSettings(QStringLiteral("kcm_networkmanagement"));
        }
        refreshNetwork();
        QTimer::singleShot(450, this, [this]() { refreshNetworkDetails(false); });
    });
    proc->start(nmcli, {QStringLiteral("device"), QStringLiteral("wifi"), QStringLiteral("connect"), trimmed});
}

void DockTopBarBackend::toggleVpnConnection(const QString &name, bool currentlyActive)
{
    const QString trimmed = name.trimmed();
    const QString nmcli = QStandardPaths::findExecutable(QStringLiteral("nmcli"));
    if (trimmed.isEmpty() || nmcli.isEmpty()) {
        return;
    }
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int, QProcess::ExitStatus) {
        proc->deleteLater();
        refreshNetwork();
        QTimer::singleShot(400, this, [this]() { refreshNetworkDetails(false); });
    });
    proc->start(nmcli, {QStringLiteral("connection"), currentlyActive ? QStringLiteral("down") : QStringLiteral("up"),
                        trimmed});
}

void DockTopBarBackend::onBluetoothPropertiesChanged(const QString &iface, const QVariantMap &changed,
                                                     const QStringList &invalidated)
{
    Q_UNUSED(invalidated);
    if (iface == QLatin1String("org.bluez.Adapter1") && changed.contains(QStringLiteral("Powered"))) {
        const bool next = changed.value(QStringLiteral("Powered")).toBool();
        if (next != m_bluetoothPowered) {
            m_bluetoothPowered = next;
            emit bluetoothChanged();
        }
    }
}

void DockTopBarBackend::toggleBluetooth()
{
    if (!m_bluetoothAvailable || m_bluetoothAdapterPath.isEmpty()) {
        return;
    }
    const bool next = !m_bluetoothPowered;
    m_bluetoothPowered = next;
    emit bluetoothChanged();

    QDBusMessage msg =
        QDBusMessage::createMethodCall(QStringLiteral("org.bluez"), m_bluetoothAdapterPath,
                                       QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Set"));
    msg << QStringLiteral("org.bluez.Adapter1") << QStringLiteral("Powered") << QVariant::fromValue(QDBusVariant(next));
    QDBusConnection::systemBus().asyncCall(msg);
}
