#include "dock_topbar_backend.h"

#include <KModifierKeyInfo>
#include <QClipboard>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QRegularExpression>
#include <QtMath>

#include <fcntl.h>
#include <unistd.h>

namespace
{

static QString readFirstLineFile(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    return QString::fromUtf8(f.readLine()).trimmed();
}

} // namespace

// ────────────────────────── Perfil de Energia ──────────────────────────

void DockTopBarBackend::refreshPowerProfile()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        refreshPowerProfileUPower();
        return;
    }

    QDBusMessage choicesMsg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.Solid.PowerManagement"),
        QStringLiteral("/org/kde/Solid/PowerManagement/Actions/PowerProfile"),
        QStringLiteral("org.kde.Solid.PowerManagement.Actions.PowerProfile"), QStringLiteral("profileChoices"));
    auto *wChoices = new QDBusPendingCallWatcher(bus.asyncCall(choicesMsg, 800), this);
    connect(wChoices, &QDBusPendingCallWatcher::finished, this, [this, wChoices]() {
        const QDBusPendingReply<QStringList> rep = *wChoices;
        wChoices->deleteLater();
        if (rep.isError() || rep.value().isEmpty()) {
            refreshPowerProfileUPower();
            return;
        }
        const QStringList choices = rep.value();
        QDBusMessage curMsg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.Solid.PowerManagement"),
            QStringLiteral("/org/kde/Solid/PowerManagement/Actions/PowerProfile"),
            QStringLiteral("org.kde.Solid.PowerManagement.Actions.PowerProfile"), QStringLiteral("currentProfile"));
        auto *wCur = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(curMsg, 800), this);
        connect(wCur, &QDBusPendingCallWatcher::finished, this, [this, wCur, choices]() {
            const QDBusPendingReply<QString> curRep = *wCur;
            wCur->deleteLater();
            if (curRep.isError()) {
                refreshPowerProfileUPower();
                return;
            }
            m_powerProfileUsesPowerDevil = true;
            const QString nextCur = curRep.value();
            if (choices != m_powerProfileChoices || nextCur != m_powerProfile) {
                m_powerProfileChoices = choices;
                m_powerProfile = nextCur;
                emit powerProfileChanged();
            }
        });
    });
}

void DockTopBarBackend::refreshPowerProfileUPower()
{
    QDBusConnection sys = QDBusConnection::systemBus();
    if (!sys.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.UPower.PowerProfiles"), QStringLiteral("/org/freedesktop/UPower/PowerProfiles"),
        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("GetAll"));
    msg << QStringLiteral("org.freedesktop.UPower.PowerProfiles");
    auto *w = new QDBusPendingCallWatcher(sys.asyncCall(msg, 800), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w]() {
        const QDBusPendingReply<QVariantMap> rep = *w;
        w->deleteLater();
        if (rep.isError()) {
            if (!m_powerProfileChoices.isEmpty()) {
                m_powerProfileChoices.clear();
                m_powerProfile.clear();
                emit powerProfileChanged();
            }
            return;
        }
        const QVariantMap props = rep.value();
        const QString active = props.value(QStringLiteral("ActiveProfile")).toString();
        QStringList choices;
        const QVariant profilesVar = props.value(QStringLiteral("Profiles"));
        if (profilesVar.canConvert<QDBusArgument>()) {
            const QDBusArgument arg = profilesVar.value<QDBusArgument>();
            arg.beginArray();
            while (!arg.atEnd()) {
                QVariantMap entry;
                arg >> entry;
                const QString p = entry.value(QStringLiteral("Profile")).toString();
                if (!p.isEmpty() && !choices.contains(p)) {
                    choices.append(p);
                }
            }
            arg.endArray();
        }
        if (choices.isEmpty() && !active.isEmpty()) {
            choices = {QStringLiteral("power-saver"), QStringLiteral("balanced"), QStringLiteral("performance")};
        }
        m_powerProfileUsesPowerDevil = false;
        if (choices != m_powerProfileChoices || active != m_powerProfile) {
            m_powerProfileChoices = choices;
            m_powerProfile = active;
            emit powerProfileChanged();
        }
    });
}

void DockTopBarBackend::onPowerProfileChanged(const QString &profile)
{
    if (!m_enabled || profile.isEmpty() || profile == m_powerProfile) {
        return;
    }
    m_powerProfile = profile;
    emit powerProfileChanged();
}

void DockTopBarBackend::onUPowerProfilesChanged(const QString &iface, const QVariantMap &changed,
                                                const QStringList &invalidated)
{
    Q_UNUSED(invalidated);
    if (!m_enabled || iface != QLatin1String("org.freedesktop.UPower.PowerProfiles")) {
        return;
    }
    if (changed.contains(QStringLiteral("ActiveProfile"))) {
        const QString next = changed.value(QStringLiteral("ActiveProfile")).toString();
        if (!next.isEmpty() && next != m_powerProfile) {
            m_powerProfile = next;
            emit powerProfileChanged();
        }
    }
}

void DockTopBarBackend::setPowerProfile(const QString &profile)
{
    if (profile.isEmpty() || !m_powerProfileChoices.contains(profile)) {
        return;
    }
    if (m_powerProfile != profile) {
        m_powerProfile = profile;
        emit powerProfileChanged();
    }
    if (m_powerProfileUsesPowerDevil) {
        QDBusConnection bus = QDBusConnection::sessionBus();
        if (bus.isConnected()) {
            QDBusMessage msg = QDBusMessage::createMethodCall(
                QStringLiteral("org.kde.Solid.PowerManagement"),
                QStringLiteral("/org/kde/Solid/PowerManagement/Actions/PowerProfile"),
                QStringLiteral("org.kde.Solid.PowerManagement.Actions.PowerProfile"), QStringLiteral("setProfile"));
            msg << profile;
            bus.asyncCall(msg);
            return;
        }
    }
    QDBusConnection sys = QDBusConnection::systemBus();
    if (sys.isConnected()) {
        QDBusMessage msg =
            QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.UPower.PowerProfiles"),
                                           QStringLiteral("/org/freedesktop/UPower/PowerProfiles"),
                                           QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Set"));
        msg << QStringLiteral("org.freedesktop.UPower.PowerProfiles") << QStringLiteral("ActiveProfile")
            << QVariant::fromValue(QDBusVariant(profile));
        sys.asyncCall(msg);
    }
}

// ────────────────────────── Impedir Bloqueio de Tela & Suspensão ──────────────────────────

void DockTopBarBackend::setScreenLockInhibited(bool inhibited)
{
    if (m_screenLockInhibited == inhibited) {
        return;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!inhibited) {
        releaseInhibitions();
        m_screenLockInhibited = false;
        emit screenLockInhibitedChanged();
        return;
    }

    m_screenLockInhibited = true;
    emit screenLockInhibitedChanged();

    if (!bus.isConnected()) {
        return;
    }

    // 1) Inibe bloqueio e descanso de tela (KScreenLocker / FreeDesktop ScreenSaver)
    QDBusMessage ssMsg =
        QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("/ScreenSaver"),
                                       QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("Inhibit"));
    ssMsg << QStringLiteral("AgildoDock") << QStringLiteral("Manter tela acesa (bloqueio impedido pelo usuário)");
    auto *wSs = new QDBusPendingCallWatcher(bus.asyncCall(ssMsg, 1000), this);
    connect(wSs, &QDBusPendingCallWatcher::finished, this, [this, wSs]() {
        const QDBusPendingReply<uint> rep = *wSs;
        wSs->deleteLater();
        if (!rep.isError()) {
            const uint cookie = rep.value();
            if (!m_screenLockInhibited) {
                QDBusMessage unMsg = QDBusMessage::createMethodCall(
                    QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("/ScreenSaver"),
                    QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("UnInhibit"));
                unMsg << cookie;
                QDBusConnection::sessionBus().asyncCall(unMsg);
            } else {
                m_screenSaverInhibitCookie = cookie;
            }
        }
    });

    // 2) Inibe suspensão automática do sistema (PowerDevil / FreeDesktop PowerManagement)
    QDBusMessage pmMsg = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
                                                        QStringLiteral("/org/freedesktop/PowerManagement/Inhibit"),
                                                        QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
                                                        QStringLiteral("Inhibit"));
    pmMsg << QStringLiteral("AgildoDock") << QStringLiteral("Manter tela acesa (suspensão impedida pelo usuário)");
    auto *wPm = new QDBusPendingCallWatcher(bus.asyncCall(pmMsg, 1000), this);
    connect(wPm, &QDBusPendingCallWatcher::finished, this, [this, wPm]() {
        const QDBusPendingReply<uint> rep = *wPm;
        wPm->deleteLater();
        if (!rep.isError()) {
            const uint cookie = rep.value();
            if (!m_screenLockInhibited) {
                QDBusMessage unMsg = QDBusMessage::createMethodCall(
                    QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
                    QStringLiteral("/org/freedesktop/PowerManagement/Inhibit"),
                    QStringLiteral("org.freedesktop.PowerManagement.Inhibit"), QStringLiteral("UnInhibit"));
                unMsg << cookie;
                QDBusConnection::sessionBus().asyncCall(unMsg);
            } else {
                m_powerInhibitCookie = cookie;
            }
        }
    });
}

void DockTopBarBackend::toggleScreenLockInhibited()
{
    setScreenLockInhibited(!m_screenLockInhibited);
}

void DockTopBarBackend::releaseInhibitions()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (m_screenSaverInhibitCookie != 0) {
        if (bus.isConnected()) {
            QDBusMessage msg = QDBusMessage::createMethodCall(
                QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("/ScreenSaver"),
                QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("UnInhibit"));
            msg << m_screenSaverInhibitCookie;
            bus.asyncCall(msg);
        }
        m_screenSaverInhibitCookie = 0;
    }
    if (m_powerInhibitCookie != 0) {
        if (bus.isConnected()) {
            QDBusMessage msg = QDBusMessage::createMethodCall(
                QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
                QStringLiteral("/org/freedesktop/PowerManagement/Inhibit"),
                QStringLiteral("org.freedesktop.PowerManagement.Inhibit"), QStringLiteral("UnInhibit"));
            msg << m_powerInhibitCookie;
            bus.asyncCall(msg);
        }
        m_powerInhibitCookie = 0;
    }
}

// ────────────────────────── Liquid Glass OSD ──────────────────────────

void DockTopBarBackend::setControlCenterOpen(bool open)
{
    m_controlCenterOpen = open;
}

void DockTopBarBackend::triggerOsd(const QString &icon, const QString &label, int value, const QString &valueText,
                                   bool muted)
{
    if (!m_enabled || !m_osdEnabled) {
        return;
    }
    ++m_osdSeq;
    QVariantMap next;
    next.insert(QStringLiteral("active"), true);
    next.insert(QStringLiteral("seq"), static_cast<qulonglong>(m_osdSeq));
    next.insert(QStringLiteral("icon"), icon);
    next.insert(QStringLiteral("label"), label);
    next.insert(QStringLiteral("value"), qBound(0, value, 100));
    next.insert(QStringLiteral("valueText"), valueText);
    next.insert(QStringLiteral("muted"), muted);
    m_osdState = std::move(next);
    emit osdStateChanged();
    if (m_osdHideTimer) {
        m_osdHideTimer->start(1650);
    }
}

void DockTopBarBackend::dismissOsd()
{
    if (m_osdHideTimer) {
        m_osdHideTimer->stop();
    }
    if (m_osdState.value(QStringLiteral("active")).toBool()) {
        m_osdState.insert(QStringLiteral("active"), false);
        emit osdStateChanged();
    }
}

void DockTopBarBackend::copyToClipboard(const QString &text, const QString &osdLabel)
{
    if (text.isEmpty()) {
        return;
    }
    if (QClipboard *cb = QGuiApplication::clipboard()) {
        cb->setText(text);
    }
    if (!osdLabel.isEmpty()) {
        triggerOsd(QStringLiteral("edit-copy-symbolic"), osdLabel, 100, text, false);
    }
}

QString DockTopBarBackend::extractOtpCode(const QString &summary, const QString &body)
{
    const QString combined = summary + QLatin1Char(' ') + body;
    if (combined.trimmed().isEmpty()) {
        return {};
    }
    static const QRegularExpression ctxRe(
        QStringLiteral(
            R"(\b(c[oó]digo|code|otp|token|pin|2fa|verific\w*|autentic\w*|confirm\w*|acesso|login|seguran[cç]a|security|passcode)\b)"),
        QRegularExpression::CaseInsensitiveOption);
    if (!ctxRe.match(combined).hasMatch()) {
        return {};
    }
    // Aceita formatos comuns: 6 dígitos (482910), 4-8 dígitos ou 3+3 separados por traço/espaço (482-910).
    static const QRegularExpression dashedRe(QStringLiteral(R"((?<!\d)(\d{3})[-\s](\d{3})(?!\d))"));
    const QRegularExpressionMatch dm = dashedRe.match(combined);
    if (dm.hasMatch()) {
        return dm.captured(1) + dm.captured(2);
    }
    static const QRegularExpression digitsRe(QStringLiteral(R"((?<!\d)(\d{4,8})(?!\d))"));
    auto it = digitsRe.globalMatch(combined);
    while (it.hasNext()) {
        const QString cand = it.next().captured(1);
        // Ignora anos típicos (1990..2099) quando há 4 dígitos
        if (cand.size() == 4) {
            const int yr = cand.toInt();
            if (yr >= 1990 && yr <= 2099) {
                continue;
            }
        }
        return cand;
    }
    return {};
}

void DockTopBarBackend::discoverCapsLockLedPath()
{
    m_capsLockLedPath.clear();
    const QDir ledsDir(QStringLiteral("/sys/class/leds"));
    const QStringList entries =
        ledsDir.entryList({QStringLiteral("*::capslock")}, QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const QString &e : entries) {
        const QString p = ledsDir.filePath(e + QStringLiteral("/brightness"));
        if (QFileInfo::exists(p)) {
            m_capsLockLedPath = p.toUtf8();
            return;
        }
    }
}

void DockTopBarBackend::syncCapsLockTimerState()
{
    if (!m_capsLockTimer) {
        return;
    }
    const bool pausedForFullscreenOrGame = m_activeWindowFullscreen || m_hyprGameMode;
    if (m_enabled && m_osdEnabled && !pausedForFullscreenOrGame) {
        if (!m_modifierKeyInfo && QGuiApplication::platformName() != QLatin1String("offscreen")) {
            m_modifierKeyInfo = new KModifierKeyInfo(this);
            connect(m_modifierKeyInfo, &KModifierKeyInfo::keyLocked, this, [this](Qt::Key key, bool locked) {
                if (key != Qt::Key_CapsLock || !m_enabled || !m_osdEnabled) {
                    return;
                }
                const int nextState = locked ? 1 : 0;
                if (nextState == m_lastCapsLockState) {
                    return;
                }
                m_lastCapsLockState = nextState;
                if (m_osdHydrated) {
                    triggerOsd(QStringLiteral("input-caps-on"), QStringLiteral("Caps Lock"), locked ? 100 : 0,
                               locked ? QStringLiteral("Ativado") : QStringLiteral("Desativado"), !locked);
                }
            });
        }
        if (m_modifierKeyInfo && m_modifierKeyInfo->knowsKey(Qt::Key_CapsLock)) {
            m_capsLockUsesNativeModifier = true;
            if (m_capsLockTimer->isActive()) {
                m_capsLockTimer->stop();
            }
            m_lastCapsLockState = m_modifierKeyInfo->isKeyLocked(Qt::Key_CapsLock) ? 1 : 0;
            return;
        }
        m_capsLockUsesNativeModifier = false;
        if (m_capsLockLedPath.isEmpty()) {
            discoverCapsLockLedPath();
        }
        m_lastCapsLockState = -1;
        if (!m_capsLockTimer->isActive()) {
            m_capsLockTimer->start();
        }
    } else if (m_capsLockTimer->isActive()) {
        m_capsLockTimer->stop();
        m_lastCapsLockState = -1;
    }
}

void DockTopBarBackend::pollCapsLockLed()
{
    if (!m_enabled || !m_osdEnabled || m_capsLockUsesNativeModifier) {
        return;
    }
    if (m_capsLockLedPath.isEmpty()) {
        if (++m_capsLockRescanCounter >= 28) { // ~10s entre re-descobertas caso teclado plugue depois
            m_capsLockRescanCounter = 0;
            discoverCapsLockLedPath();
        }
        return;
    }
    const int fd = ::open(m_capsLockLedPath.constData(), O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        m_capsLockLedPath.clear();
        m_lastCapsLockState = -1;
        return;
    }
    char buf[4] = {};
    const ssize_t n = ::read(fd, buf, sizeof(buf) - 1);
    ::close(fd);
    if (n <= 0) {
        return;
    }
    const int state = (buf[0] != '0') ? 1 : 0;
    if (m_lastCapsLockState < 0) {
        m_lastCapsLockState = state;
        return;
    }
    if (state != m_lastCapsLockState) {
        m_lastCapsLockState = state;
        if (m_osdHydrated) {
            triggerOsd(QStringLiteral("input-caps-on"), QStringLiteral("Caps Lock"), state ? 100 : 0,
                       state ? QStringLiteral("Ativado") : QStringLiteral("Desativado"), state == 0);
        }
    }
}

void DockTopBarBackend::onUPowerDisplayDeviceChanged(const QString &iface, const QVariantMap &changed,
                                                     const QStringList &invalidated)
{
    Q_UNUSED(changed);
    Q_UNUSED(invalidated);
    if (m_enabled && iface == QLatin1String("org.freedesktop.UPower.Device")) {
        refreshBattery();
    }
}

void DockTopBarBackend::refreshBattery()
{
    QDBusConnection sys = QDBusConnection::systemBus();
    if (!sys.isConnected()) {
        refreshBatteryFromSysfsFallback();
        return;
    }

    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.UPower"), QStringLiteral("/org/freedesktop/UPower/devices/DisplayDevice"),
        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("GetAll"));
    msg << QStringLiteral("org.freedesktop.UPower.Device");

    auto *watcher = new QDBusPendingCallWatcher(sys.asyncCall(msg, 800), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
        const QDBusPendingReply<QVariantMap> rep = *watcher;
        watcher->deleteLater();
        if (rep.isError()) {
            refreshBatteryFromSysfsFallback();
            return;
        }
        const QVariantMap props = rep.value();
        const bool isPresent = props.value(QStringLiteral("IsPresent")).toBool();
        const uint type = props.value(QStringLiteral("Type")).toUInt();
        const bool found = isPresent && (type == 2u);
        const int pct = found ? qBound(0, qRound(props.value(QStringLiteral("Percentage")).toDouble()), 100) : 100;
        const uint st = props.value(QStringLiteral("State")).toUInt();
        const bool charging = found && (st == 1u || st == 4u || st == 5u);

        if (found != m_hasBattery || pct != m_batteryPercent || charging != m_batteryCharging) {
            m_hasBattery = found;
            m_batteryPercent = pct;
            m_batteryCharging = charging;
            emit batteryChanged();
        }
    });
}

void DockTopBarBackend::refreshBatteryFromSysfsFallback()
{
    QDir psDir(QStringLiteral("/sys/class/power_supply"));
    bool found = false;
    int pct = 100;
    bool charging = false;

    const QStringList entries = psDir.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QString &name : entries) {
        const QString base = psDir.filePath(name);
        const QString type = readFirstLineFile(base + QStringLiteral("/type"));
        if (type.compare(QLatin1String("Battery"), Qt::CaseInsensitive) != 0) {
            continue;
        }
        // Ignora baterias de periféricos (mouse/teclado HID) — exibe apenas bateria principal do sistema.
        const QString scope = readFirstLineFile(base + QStringLiteral("/scope"));
        if (scope.compare(QLatin1String("Device"), Qt::CaseInsensitive) == 0) {
            continue;
        }
        const QString capStr = readFirstLineFile(base + QStringLiteral("/capacity"));
        if (capStr.isEmpty()) {
            continue;
        }
        found = true;
        pct = qBound(0, capStr.toInt(), 100);
        const QString st = readFirstLineFile(base + QStringLiteral("/status"));
        charging = (st.compare(QLatin1String("Charging"), Qt::CaseInsensitive) == 0 ||
                    st.compare(QLatin1String("Full"), Qt::CaseInsensitive) == 0);
        break;
    }

    if (found != m_hasBattery || pct != m_batteryPercent || charging != m_batteryCharging) {
        m_hasBattery = found;
        m_batteryPercent = pct;
        m_batteryCharging = charging;
        emit batteryChanged();
    }
}
