#include "dock_topbar_backend.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QMap>
#include <QSharedPointer>

#include <algorithm>
#include <mutex>

using NmConnectionSettings = QMap<QString, QVariantMap>;
Q_DECLARE_METATYPE(NmConnectionSettings)

namespace
{
void ensureNmMetaTypesRegistered()
{
    static std::once_flag once;
    std::call_once(once, []() { qDBusRegisterMetaType<NmConnectionSettings>(); });
}

QString wifiIconForSignal(int signal)
{
    if (signal >= 75) {
        return QStringLiteral("network-wireless-signal-excellent-symbolic");
    }
    if (signal >= 50) {
        return QStringLiteral("network-wireless-signal-good-symbolic");
    }
    if (signal >= 25) {
        return QStringLiteral("network-wireless-signal-ok-symbolic");
    }
    return QStringLiteral("network-wireless-signal-weak-symbolic");
}

NmConnectionSettings decodeNmSettingsReply(const QDBusMessage &reply)
{
    NmConnectionSettings out;
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
        return out;
    }
    const QVariant first = reply.arguments().first();
    if (!first.canConvert<QDBusArgument>()) {
        return out;
    }
    const QDBusArgument top = first.value<QDBusArgument>();
    top.beginMap();
    while (!top.atEnd()) {
        QString section;
        QVariantMap map;
        top.beginMapEntry();
        top >> section >> map;
        top.endMapEntry();
        out.insert(section, map);
    }
    top.endMap();
    return out;
}
} // namespace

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
    QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        return;
    }
    ensureNmMetaTypesRegistered();

    m_networkDetailsBusy = true;
    emit networkDetailsChanged();

    struct NetDetailsState {
        bool wifiDone = false;
        bool settingsDone = false;
        QString wifiDevicePath;
        QVariantList wifiList;
        QHash<QString, int> seenWifiIdx;
        QHash<QString, QString> apPaths;
        QHash<QString, bool> apSecured;
        QVariantList vpnList;
        QHash<QString, QString> vpnSettingsPaths;
        QHash<QString, QString> vpnActivePaths;
        QHash<QString, QString> savedWifiPaths;
    };

    auto state = QSharedPointer<NetDetailsState>::create();
    QPointer<DockTopBarBackend> guard(this);

    auto finishIfDone = [guard, state]() {
        if (!state->wifiDone || !state->settingsDone || !guard) {
            return;
        }
        std::sort(state->wifiList.begin(), state->wifiList.end(), [](const QVariant &a, const QVariant &b) {
            const QVariantMap ma = a.toMap();
            const QVariantMap mb = b.toMap();
            const bool actA = ma.value(QStringLiteral("active")).toBool();
            const bool actB = mb.value(QStringLiteral("active")).toBool();
            if (actA != actB) {
                return actA;
            }
            return ma.value(QStringLiteral("signal")).toInt() > mb.value(QStringLiteral("signal")).toInt();
        });
        if (state->wifiList.size() > 10) {
            state->wifiList = state->wifiList.mid(0, 10);
        }

        std::sort(state->vpnList.begin(), state->vpnList.end(), [](const QVariant &a, const QVariant &b) {
            const QVariantMap ma = a.toMap();
            const QVariantMap mb = b.toMap();
            const bool actA = ma.value(QStringLiteral("active")).toBool();
            const bool actB = mb.value(QStringLiteral("active")).toBool();
            if (actA != actB) {
                return actA;
            }
            return QString::localeAwareCompare(ma.value(QStringLiteral("name")).toString(),
                                               mb.value(QStringLiteral("name")).toString()) < 0;
        });

        guard->m_wifiDevicePath = state->wifiDevicePath;
        guard->m_wifiApPaths = state->apPaths;
        guard->m_wifiApSecured = state->apSecured;
        guard->m_savedWifiSettingsPaths = state->savedWifiPaths;
        guard->m_vpnSettingsPaths = state->vpnSettingsPaths;
        guard->m_vpnActivePaths = state->vpnActivePaths;
        guard->m_wifiNetworks = std::move(state->wifiList);
        guard->m_vpnConnections = std::move(state->vpnList);
        guard->m_networkDetailsBusy = false;
        emit guard->networkDetailsChanged();
    };

    // ── Ramo 1: Dispositivos Wi-Fi e AccessPoints via D-Bus ──
    QDBusMessage devMsg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.NetworkManager"), QStringLiteral("/org/freedesktop/NetworkManager"),
        QStringLiteral("org.freedesktop.NetworkManager"), QStringLiteral("GetDevices"));
    auto *devWatcher = new QDBusPendingCallWatcher(bus.asyncCall(devMsg, 1000), this);
    connect(devWatcher, &QDBusPendingCallWatcher::finished, this, [guard, state, rescan, devWatcher, finishIfDone]() {
        const QDBusPendingReply<QList<QDBusObjectPath>> rep = *devWatcher;
        devWatcher->deleteLater();
        if (!guard) {
            return;
        }
        const QList<QDBusObjectPath> devices = rep.isError() ? QList<QDBusObjectPath>() : rep.value();
        if (devices.isEmpty()) {
            state->wifiDone = true;
            finishIfDone();
            return;
        }

        struct DevProbeState {
            int remaining = 0;
            QString foundWifiDev;
        };
        auto probe = QSharedPointer<DevProbeState>::create();
        probe->remaining = devices.size();
        QDBusConnection sbus = QDBusConnection::systemBus();

        for (const QDBusObjectPath &devObj : devices) {
            const QString devPath = devObj.path();
            QDBusMessage typeMsg = QDBusMessage::createMethodCall(
                QStringLiteral("org.freedesktop.NetworkManager"), devPath,
                QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Get"));
            typeMsg << QStringLiteral("org.freedesktop.NetworkManager.Device") << QStringLiteral("DeviceType");

            auto *tw = new QDBusPendingCallWatcher(sbus.asyncCall(typeMsg, 800), guard);
            connect(
                tw, &QDBusPendingCallWatcher::finished, guard,
                [guard, state, probe, devPath, rescan, tw, finishIfDone]() {
                    const QDBusPendingReply<QDBusVariant> trep = *tw;
                    tw->deleteLater();
                    if (!guard) {
                        return;
                    }
                    if (!trep.isError() && probe->foundWifiDev.isEmpty() &&
                        trep.value().variant().toUInt() == 2u) { // NM_DEVICE_TYPE_WIFI
                        probe->foundWifiDev = devPath;
                    }
                    if (--probe->remaining > 0) {
                        return;
                    }

                    if (probe->foundWifiDev.isEmpty()) {
                        state->wifiDone = true;
                        finishIfDone();
                        return;
                    }

                    state->wifiDevicePath = probe->foundWifiDev;
                    QDBusConnection wbus = QDBusConnection::systemBus();
                    if (rescan) {
                        QDBusMessage scanMsg = QDBusMessage::createMethodCall(
                            QStringLiteral("org.freedesktop.NetworkManager"), state->wifiDevicePath,
                            QStringLiteral("org.freedesktop.NetworkManager.Device.Wireless"),
                            QStringLiteral("RequestScan"));
                        scanMsg << QVariantMap{};
                        wbus.asyncCall(scanMsg, 1500);
                    }

                    QDBusMessage wPropsMsg = QDBusMessage::createMethodCall(
                        QStringLiteral("org.freedesktop.NetworkManager"), state->wifiDevicePath,
                        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("GetAll"));
                    wPropsMsg << QStringLiteral("org.freedesktop.NetworkManager.Device.Wireless");

                    auto *ww = new QDBusPendingCallWatcher(wbus.asyncCall(wPropsMsg, 1000), guard);
                    connect(ww, &QDBusPendingCallWatcher::finished, guard, [guard, state, ww, finishIfDone]() {
                        const QDBusPendingReply<QVariantMap> wrep = *ww;
                        ww->deleteLater();
                        if (!guard) {
                            return;
                        }
                        if (wrep.isError()) {
                            state->wifiDone = true;
                            finishIfDone();
                            return;
                        }
                        const QVariantMap wprops = wrep.value();
                        const QString activeApPath =
                            wprops.value(QStringLiteral("ActiveAccessPoint")).value<QDBusObjectPath>().path();

                        QDBusMessage apListMsg = QDBusMessage::createMethodCall(
                            QStringLiteral("org.freedesktop.NetworkManager"), state->wifiDevicePath,
                            QStringLiteral("org.freedesktop.NetworkManager.Device.Wireless"),
                            QStringLiteral("GetAllAccessPoints"));
                        auto *apw =
                            new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(apListMsg, 1000), guard);
                        connect(
                            apw, &QDBusPendingCallWatcher::finished, guard,
                            [guard, state, activeApPath, apw, finishIfDone]() {
                                const QDBusPendingReply<QList<QDBusObjectPath>> apsRep = *apw;
                                apw->deleteLater();
                                if (!guard) {
                                    return;
                                }
                                const QList<QDBusObjectPath> aps =
                                    apsRep.isError() ? QList<QDBusObjectPath>() : apsRep.value();
                                if (aps.isEmpty()) {
                                    state->wifiDone = true;
                                    finishIfDone();
                                    return;
                                }

                                auto apRem = QSharedPointer<int>::create(aps.size());
                                QDBusConnection apBus = QDBusConnection::systemBus();
                                for (const QDBusObjectPath &apObj : aps) {
                                    const QString apPath = apObj.path();
                                    QDBusMessage pMsg = QDBusMessage::createMethodCall(
                                        QStringLiteral("org.freedesktop.NetworkManager"), apPath,
                                        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("GetAll"));
                                    pMsg << QStringLiteral("org.freedesktop.NetworkManager.AccessPoint");

                                    auto *pw = new QDBusPendingCallWatcher(apBus.asyncCall(pMsg, 800), guard);
                                    connect(pw, &QDBusPendingCallWatcher::finished, guard,
                                            [guard, state, activeApPath, apPath, apRem, pw, finishIfDone]() {
                                                const QDBusPendingReply<QVariantMap> apPropsRep = *pw;
                                                pw->deleteLater();
                                                if (!guard) {
                                                    return;
                                                }
                                                if (!apPropsRep.isError()) {
                                                    const QVariantMap p = apPropsRep.value();
                                                    const QString ssid =
                                                        QString::fromUtf8(p.value(QStringLiteral("Ssid")).toByteArray())
                                                            .trimmed();
                                                    if (!ssid.isEmpty()) {
                                                        const bool active = (!activeApPath.isEmpty() &&
                                                                             activeApPath != QLatin1String("/") &&
                                                                             apPath == activeApPath);
                                                        const int signal =
                                                            qBound(0, p.value(QStringLiteral("Strength")).toInt(), 100);
                                                        const bool secured =
                                                            (p.value(QStringLiteral("Flags")).toUInt() != 0u ||
                                                             p.value(QStringLiteral("WpaFlags")).toUInt() != 0u ||
                                                             p.value(QStringLiteral("RsnFlags")).toUInt() != 0u);

                                                        if (state->seenWifiIdx.contains(ssid)) {
                                                            const int idx = state->seenWifiIdx.value(ssid);
                                                            QVariantMap existing = state->wifiList.at(idx).toMap();
                                                            const int prevSig =
                                                                existing.value(QStringLiteral("signal")).toInt();
                                                            const bool prevAct =
                                                                existing.value(QStringLiteral("active")).toBool();
                                                            if (active || signal > prevSig) {
                                                                const bool nextAct = active || prevAct;
                                                                const int nextSig = qMax(signal, prevSig);
                                                                existing.insert(QStringLiteral("active"), nextAct);
                                                                existing.insert(QStringLiteral("signal"), nextSig);
                                                                existing.insert(QStringLiteral("iconName"),
                                                                                wifiIconForSignal(nextSig));
                                                                state->wifiList[idx] = existing;
                                                                state->apPaths.insert(ssid, apPath);
                                                                state->apSecured.insert(ssid, secured);
                                                            }
                                                        } else {
                                                            QVariantMap row;
                                                            row.insert(QStringLiteral("ssid"), ssid);
                                                            row.insert(QStringLiteral("active"), active);
                                                            row.insert(QStringLiteral("signal"), signal);
                                                            row.insert(QStringLiteral("secured"), secured);
                                                            row.insert(QStringLiteral("iconName"),
                                                                       wifiIconForSignal(signal));
                                                            state->seenWifiIdx.insert(ssid, state->wifiList.size());
                                                            state->wifiList.append(row);
                                                            state->apPaths.insert(ssid, apPath);
                                                            state->apSecured.insert(ssid, secured);
                                                        }
                                                    }
                                                }
                                                if (--(*apRem) == 0) {
                                                    state->wifiDone = true;
                                                    finishIfDone();
                                                }
                                            });
                                }
                            });
                    });
                });
        }
    });

    // ── Ramo 2: Conexões salvas (Wi-Fi conhecidas + VPN / WireGuard) e ativas ──
    QDBusMessage activeMsg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.NetworkManager"), QStringLiteral("/org/freedesktop/NetworkManager"),
        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Get"));
    activeMsg << QStringLiteral("org.freedesktop.NetworkManager") << QStringLiteral("ActiveConnections");

    auto *activeWatcher = new QDBusPendingCallWatcher(bus.asyncCall(activeMsg, 1000), this);
    connect(activeWatcher, &QDBusPendingCallWatcher::finished, this, [guard, state, activeWatcher, finishIfDone]() {
        const QDBusPendingReply<QDBusVariant> rep = *activeWatcher;
        activeWatcher->deleteLater();
        if (!guard) {
            return;
        }
        const QList<QDBusObjectPath> activeObjs =
            rep.isError() ? QList<QDBusObjectPath>() : rep.value().variant().value<QList<QDBusObjectPath>>();

        auto activeBySettings = QSharedPointer<QHash<QString, QString>>::create();
        auto fetchSettingsConns = [guard, state, activeBySettings, finishIfDone]() {
            QDBusMessage listMsg = QDBusMessage::createMethodCall(
                QStringLiteral("org.freedesktop.NetworkManager"),
                QStringLiteral("/org/freedesktop/NetworkManager/Settings"),
                QStringLiteral("org.freedesktop.NetworkManager.Settings"), QStringLiteral("ListConnections"));
            auto *lw = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(listMsg, 1000), guard);
            connect(
                lw, &QDBusPendingCallWatcher::finished, guard, [guard, state, activeBySettings, lw, finishIfDone]() {
                    const QDBusPendingReply<QList<QDBusObjectPath>> lrep = *lw;
                    lw->deleteLater();
                    if (!guard) {
                        return;
                    }
                    const QList<QDBusObjectPath> conns = lrep.isError() ? QList<QDBusObjectPath>() : lrep.value();
                    if (conns.isEmpty()) {
                        state->settingsDone = true;
                        finishIfDone();
                        return;
                    }

                    auto rem = QSharedPointer<int>::create(conns.size());
                    QDBusConnection sbus = QDBusConnection::systemBus();
                    for (const QDBusObjectPath &cObj : conns) {
                        const QString connPath = cObj.path();
                        QDBusMessage getMsg = QDBusMessage::createMethodCall(
                            QStringLiteral("org.freedesktop.NetworkManager"), connPath,
                            QStringLiteral("org.freedesktop.NetworkManager.Settings.Connection"),
                            QStringLiteral("GetSettings"));
                        auto *gw = new QDBusPendingCallWatcher(sbus.asyncCall(getMsg, 800), guard);
                        connect(gw, &QDBusPendingCallWatcher::finished, guard,
                                [guard, state, activeBySettings, connPath, rem, gw, finishIfDone]() {
                                    const QDBusMessage reply = gw->reply();
                                    gw->deleteLater();
                                    if (!guard) {
                                        return;
                                    }
                                    const NmConnectionSettings settings = decodeNmSettingsReply(reply);
                                    if (!settings.isEmpty()) {
                                        const QVariantMap connMap = settings.value(QStringLiteral("connection"));
                                        const QString name = connMap.value(QStringLiteral("id")).toString().trimmed();
                                        const QString type =
                                            connMap.value(QStringLiteral("type")).toString().trimmed().toLower();
                                        if (type == QLatin1String("vpn") || type == QLatin1String("wireguard")) {
                                            if (!name.isEmpty()) {
                                                const QString activePath = activeBySettings->value(connPath);
                                                QVariantMap row;
                                                row.insert(QStringLiteral("name"), name);
                                                row.insert(QStringLiteral("type"), type);
                                                row.insert(QStringLiteral("active"), !activePath.isEmpty());
                                                state->vpnList.append(row);
                                                state->vpnSettingsPaths.insert(name, connPath);
                                                if (!activePath.isEmpty()) {
                                                    state->vpnActivePaths.insert(name, activePath);
                                                }
                                            }
                                        } else if (type == QLatin1String("802-11-wireless")) {
                                            const QVariantMap wifiMap =
                                                settings.value(QStringLiteral("802-11-wireless"));
                                            const QString ssid =
                                                QString::fromUtf8(wifiMap.value(QStringLiteral("ssid")).toByteArray())
                                                    .trimmed();
                                            if (!ssid.isEmpty() && !state->savedWifiPaths.contains(ssid)) {
                                                state->savedWifiPaths.insert(ssid, connPath);
                                            }
                                        }
                                    }
                                    if (--(*rem) == 0) {
                                        state->settingsDone = true;
                                        finishIfDone();
                                    }
                                });
                    }
                });
        };

        if (activeObjs.isEmpty()) {
            fetchSettingsConns();
            return;
        }

        auto actRem = QSharedPointer<int>::create(activeObjs.size());
        QDBusConnection sbus = QDBusConnection::systemBus();
        for (const QDBusObjectPath &aObj : activeObjs) {
            const QString activePath = aObj.path();
            QDBusMessage pMsg = QDBusMessage::createMethodCall(
                QStringLiteral("org.freedesktop.NetworkManager"), activePath,
                QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Get"));
            pMsg << QStringLiteral("org.freedesktop.NetworkManager.Connection.Active") << QStringLiteral("Connection");

            auto *aw = new QDBusPendingCallWatcher(sbus.asyncCall(pMsg, 800), guard);
            connect(aw, &QDBusPendingCallWatcher::finished, guard,
                    [guard, activeBySettings, activePath, actRem, aw, fetchSettingsConns]() {
                        const QDBusPendingReply<QDBusVariant> arep = *aw;
                        aw->deleteLater();
                        if (!guard) {
                            return;
                        }
                        if (!arep.isError()) {
                            const QString settingsPath = arep.value().variant().value<QDBusObjectPath>().path();
                            if (!settingsPath.isEmpty() && settingsPath != QLatin1String("/")) {
                                activeBySettings->insert(settingsPath, activePath);
                            }
                        }
                        if (--(*actRem) == 0) {
                            fetchSettingsConns();
                        }
                    });
        }
    });
}

void DockTopBarBackend::connectWifiNetwork(const QString &ssid)
{
    const QString trimmed = ssid.trimmed();
    QDBusConnection bus = QDBusConnection::systemBus();
    if (trimmed.isEmpty() || !bus.isConnected() || m_wifiDevicePath.isEmpty()) {
        if (!trimmed.isEmpty()) {
            openSystemSettings(QStringLiteral("kcm_networkmanagement"));
        }
        return;
    }

    ensureNmMetaTypesRegistered();
    const QString apPath = m_wifiApPaths.value(trimmed, QStringLiteral("/"));
    const QString savedPath = m_savedWifiSettingsPaths.value(trimmed);

    if (!savedPath.isEmpty()) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.NetworkManager"), QStringLiteral("/org/freedesktop/NetworkManager"),
            QStringLiteral("org.freedesktop.NetworkManager"), QStringLiteral("ActivateConnection"));
        msg << QVariant::fromValue(QDBusObjectPath(savedPath)) << QVariant::fromValue(QDBusObjectPath(m_wifiDevicePath))
            << QVariant::fromValue(QDBusObjectPath(apPath));

        auto *w = new QDBusPendingCallWatcher(bus.asyncCall(msg, 3000), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w]() {
            const QDBusPendingReply<QDBusObjectPath> rep = *w;
            w->deleteLater();
            if (rep.isError()) {
                openSystemSettings(QStringLiteral("kcm_networkmanagement"));
            }
            refreshNetwork();
            QTimer::singleShot(350, this, [this]() { refreshNetworkDetails(false); });
        });
        return;
    }

    if (!m_wifiApSecured.value(trimmed, true)) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.NetworkManager"), QStringLiteral("/org/freedesktop/NetworkManager"),
            QStringLiteral("org.freedesktop.NetworkManager"), QStringLiteral("AddAndActivateConnection"));
        msg << QVariant::fromValue(NmConnectionSettings{}) << QVariant::fromValue(QDBusObjectPath(m_wifiDevicePath))
            << QVariant::fromValue(QDBusObjectPath(apPath));

        auto *w = new QDBusPendingCallWatcher(bus.asyncCall(msg, 3000), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w]() {
            const QDBusPendingReply<QDBusObjectPath, QDBusObjectPath> rep = *w;
            w->deleteLater();
            if (rep.isError()) {
                openSystemSettings(QStringLiteral("kcm_networkmanagement"));
            }
            refreshNetwork();
            QTimer::singleShot(350, this, [this]() { refreshNetworkDetails(false); });
        });
        return;
    }

    // Rede protegida por senha ainda não salva: informa via OSD e abre gerenciador de rede para credenciais.
    triggerOsd(QStringLiteral("network-wireless-symbolic"), tr("Senha necessária"), 100, trimmed, false);
    openSystemSettings(QStringLiteral("kcm_networkmanagement"));
}

void DockTopBarBackend::toggleVpnConnection(const QString &name, bool currentlyActive)
{
    const QString trimmed = name.trimmed();
    QDBusConnection bus = QDBusConnection::systemBus();
    if (trimmed.isEmpty() || !bus.isConnected()) {
        return;
    }

    if (currentlyActive) {
        const QString activePath = m_vpnActivePaths.value(trimmed);
        if (activePath.isEmpty()) {
            return;
        }
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.NetworkManager"), QStringLiteral("/org/freedesktop/NetworkManager"),
            QStringLiteral("org.freedesktop.NetworkManager"), QStringLiteral("DeactivateConnection"));
        msg << QVariant::fromValue(QDBusObjectPath(activePath));

        auto *w = new QDBusPendingCallWatcher(bus.asyncCall(msg, 3000), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w]() {
            w->deleteLater();
            refreshNetwork();
            QTimer::singleShot(300, this, [this]() { refreshNetworkDetails(false); });
        });
        return;
    }

    const QString settingsPath = m_vpnSettingsPaths.value(trimmed);
    if (settingsPath.isEmpty()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.NetworkManager"), QStringLiteral("/org/freedesktop/NetworkManager"),
        QStringLiteral("org.freedesktop.NetworkManager"), QStringLiteral("ActivateConnection"));
    msg << QVariant::fromValue(QDBusObjectPath(settingsPath))
        << QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")))
        << QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")));

    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(msg, 3000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w]() {
        w->deleteLater();
        refreshNetwork();
        QTimer::singleShot(300, this, [this]() { refreshNetworkDetails(false); });
    });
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
