#include "dock_topbar_backend.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QSettings>
#include <QUrl>

// ────────────────────────── Previsão do Tempo (Open-Meteo) ──────────────────────────

namespace
{

static bool usePortugueseLocale()
{
    const QByteArray forced = qgetenv("AGILDO_DOCK_LOCALE").trimmed();
    if (!forced.isEmpty()) {
        return forced.startsWith("pt");
    }
    return QLocale().language() == QLocale::Portuguese;
}

static QString weatherConditionForWmo(int code)
{
    if (code == 0)
        return QCoreApplication::translate("DockTopBarBackend", "Céu limpo");
    if (code == 1 || code == 2)
        return QCoreApplication::translate("DockTopBarBackend", "Parcialmente nublado");
    if (code == 3)
        return QCoreApplication::translate("DockTopBarBackend", "Nublado");
    if (code == 45 || code == 48)
        return QCoreApplication::translate("DockTopBarBackend", "Neblina");
    if (code >= 51 && code <= 57)
        return QCoreApplication::translate("DockTopBarBackend", "Garoa");
    if (code >= 61 && code <= 67)
        return QCoreApplication::translate("DockTopBarBackend", "Chuva");
    if (code >= 71 && code <= 77)
        return QCoreApplication::translate("DockTopBarBackend", "Neve");
    if (code >= 80 && code <= 82)
        return QCoreApplication::translate("DockTopBarBackend", "Pancadas de chuva");
    if (code >= 85 && code <= 86)
        return QCoreApplication::translate("DockTopBarBackend", "Neve forte");
    if (code >= 95)
        return QCoreApplication::translate("DockTopBarBackend", "Tempestade");
    return QCoreApplication::translate("DockTopBarBackend", "Clima");
}

static QString weatherIconForWmo(int code, bool isDay)
{
    if (code == 0)
        return isDay ? QStringLiteral("weather-clear-symbolic") : QStringLiteral("weather-clear-night-symbolic");
    if (code == 1 || code == 2)
        return isDay ? QStringLiteral("weather-few-clouds-symbolic")
                     : QStringLiteral("weather-few-clouds-night-symbolic");
    if (code == 3)
        return QStringLiteral("weather-clouds-symbolic");
    if (code == 45 || code == 48)
        return QStringLiteral("weather-fog-symbolic");
    if (code >= 51 && code <= 57)
        return QStringLiteral("weather-showers-scattered-symbolic");
    if ((code >= 61 && code <= 67) || (code >= 80 && code <= 82))
        return QStringLiteral("weather-showers-symbolic");
    if ((code >= 71 && code <= 77) || (code >= 85 && code <= 86))
        return QStringLiteral("weather-snow-symbolic");
    if (code >= 95)
        return QStringLiteral("weather-storm-symbolic");
    return isDay ? QStringLiteral("weather-clear-symbolic") : QStringLiteral("weather-clear-night-symbolic");
}

} // namespace

bool DockTopBarBackend::parseOpenMeteoJson(const QByteArray &raw, int &tempC, int &minC, int &maxC, int &wmoCode,
                                           bool &isDay)
{
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(raw, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) {
        return false;
    }
    const QJsonObject root = doc.object();
    const QJsonObject cur = root.value(QStringLiteral("current")).toObject();
    if (!cur.contains(QStringLiteral("temperature_2m"))) {
        return false;
    }
    tempC = qRound(cur.value(QStringLiteral("temperature_2m")).toDouble());
    wmoCode = cur.value(QStringLiteral("weather_code")).toInt(0);
    isDay = cur.value(QStringLiteral("is_day")).toInt(1) != 0;

    minC = tempC;
    maxC = tempC;
    const QJsonObject daily = root.value(QStringLiteral("daily")).toObject();
    const QJsonArray mins = daily.value(QStringLiteral("temperature_2m_min")).toArray();
    const QJsonArray maxs = daily.value(QStringLiteral("temperature_2m_max")).toArray();
    if (!mins.isEmpty()) {
        minC = qRound(mins.first().toDouble());
    }
    if (!maxs.isEmpty()) {
        maxC = qRound(maxs.first().toDouble());
    }
    return true;
}

bool DockTopBarBackend::parseOpenMeteoGeocodeJson(const QByteArray &raw, double &lat, double &lon,
                                                  QString &resolvedName)
{
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(raw, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) {
        return false;
    }
    const QJsonArray results = doc.object().value(QStringLiteral("results")).toArray();
    if (results.isEmpty() || !results.first().isObject()) {
        return false;
    }
    const QJsonObject first = results.first().toObject();
    if (!first.contains(QStringLiteral("latitude")) || !first.contains(QStringLiteral("longitude"))) {
        return false;
    }
    lat = first.value(QStringLiteral("latitude")).toDouble();
    lon = first.value(QStringLiteral("longitude")).toDouble();
    resolvedName = first.value(QStringLiteral("name")).toString().trimmed();
    return true;
}

void DockTopBarBackend::refreshWeather(bool force)
{
    if (!m_weatherEnabled) {
        return;
    }
    if (!force && m_weatherLoading) {
        return;
    }
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    if (!force && m_weatherLoaded && (nowMs - m_lastWeatherFetchMs) < 30 * 60 * 1000) {
        return;
    }
    if (!m_netManager) {
        m_netManager = new QNetworkAccessManager(this);
    }

    // Sequência monotônica: se o usuário editar a cidade manual durante um request em voo,
    // respostas antigas são descartadas e nunca sobrescrevem o valor novo.
    const quint64 seq = ++m_weatherRequestSeq;
    m_weatherLoading = true;
    emit weatherChanged();

    const QString manualQuery = m_weatherManualCity.trimmed();
    const bool manualMatchesCache = !manualQuery.isEmpty() && m_hasWeatherCoords &&
                                    manualQuery.compare(m_weatherGeocodedQuery, Qt::CaseInsensitive) == 0;
    const bool autoMatchesCache = manualQuery.isEmpty() && m_hasWeatherCoords && m_weatherGeocodedQuery.isEmpty();

    if ((manualMatchesCache || autoMatchesCache) && (!force || manualMatchesCache)) {
        fetchWeatherForCoordinates(m_weatherLat, m_weatherLon, seq);
        return;
    }

    // Cidade manual informada pelo usuário → Geocoding Open-Meteo (sem chave de API)
    if (!manualQuery.isEmpty()) {
        const QString geoLang = usePortugueseLocale() ? QStringLiteral("pt") : QStringLiteral("en");
        const QString geoUrl =
            QStringLiteral("https://geocoding-api.open-meteo.com/v1/search?name=%1&count=1&language=%2&format=json")
                .arg(QString::fromUtf8(QUrl::toPercentEncoding(manualQuery)), geoLang);
        QNetworkRequest req{QUrl(geoUrl)};
        req.setTransferTimeout(6000);
        req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("AgildoDock/" AGILDO_DOCK_VERSION));
        QNetworkReply *rep = m_netManager->get(req);
        connect(rep, &QNetworkReply::finished, this, [this, rep, manualQuery, seq]() {
            const QByteArray payload = (rep->error() == QNetworkReply::NoError) ? rep->readAll() : QByteArray();
            rep->deleteLater();
            if (seq != m_weatherRequestSeq) {
                return;
            }
            double lat = 0.0;
            double lon = 0.0;
            QString resolvedName;
            if (parseOpenMeteoGeocodeJson(payload, lat, lon, resolvedName)) {
                m_weatherLat = lat;
                m_weatherLon = lon;
                m_hasWeatherCoords = true;
                m_weatherGeocodedQuery = manualQuery;
                m_weatherCity = resolvedName.isEmpty() ? manualQuery : resolvedName;
                QSettings cached(QStringLiteral("AgildoSoft"), QStringLiteral("AgildoDock"));
                cached.setValue(QStringLiteral("TopBarCache/weatherLat"), m_weatherLat);
                cached.setValue(QStringLiteral("TopBarCache/weatherLon"), m_weatherLon);
                cached.setValue(QStringLiteral("TopBarCache/weatherCity"), m_weatherCity);
                cached.setValue(QStringLiteral("TopBarCache/weatherGeocodedQuery"), m_weatherGeocodedQuery);
                fetchWeatherForCoordinates(m_weatherLat, m_weatherLon, seq);
                return;
            }
            m_weatherLoading = false;
            emit weatherChanged();
        });
        return;
    }

    QNetworkRequest geoReq(QUrl(QStringLiteral("https://get.geojs.io/v1/ip/geo.json")));
    geoReq.setTransferTimeout(6000);
    geoReq.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("AgildoDock/" AGILDO_DOCK_VERSION));
    QNetworkReply *geoRep = m_netManager->get(geoReq);
    connect(geoRep, &QNetworkReply::finished, this, [this, geoRep, seq]() {
        const QByteArray payload = (geoRep->error() == QNetworkReply::NoError) ? geoRep->readAll() : QByteArray();
        geoRep->deleteLater();
        if (seq != m_weatherRequestSeq) {
            return;
        }
        QJsonParseError err;
        const QJsonDocument doc = QJsonDocument::fromJson(payload, &err);
        if (err.error == QJsonParseError::NoError && doc.isObject()) {
            const QJsonObject obj = doc.object();
            const double lat = obj.value(QStringLiteral("latitude")).toString().toDouble();
            const double lon = obj.value(QStringLiteral("longitude")).toString().toDouble();
            const QString city = obj.value(QStringLiteral("city")).toString().trimmed();
            if (!qFuzzyIsNull(lat) || !qFuzzyIsNull(lon)) {
                m_weatherLat = lat;
                m_weatherLon = lon;
                m_hasWeatherCoords = true;
                m_weatherGeocodedQuery.clear();
                if (!city.isEmpty()) {
                    m_weatherCity = city;
                }
                QSettings cached(QStringLiteral("AgildoSoft"), QStringLiteral("AgildoDock"));
                cached.setValue(QStringLiteral("TopBarCache/weatherLat"), m_weatherLat);
                cached.setValue(QStringLiteral("TopBarCache/weatherLon"), m_weatherLon);
                cached.setValue(QStringLiteral("TopBarCache/weatherCity"), m_weatherCity);
                cached.setValue(QStringLiteral("TopBarCache/weatherGeocodedQuery"), QString());
                fetchWeatherForCoordinates(m_weatherLat, m_weatherLon, seq);
                return;
            }
        }
        if (m_hasWeatherCoords) {
            fetchWeatherForCoordinates(m_weatherLat, m_weatherLon, seq);
            return;
        }
        m_weatherLoading = false;
        emit weatherChanged();
    });
}

void DockTopBarBackend::fetchWeatherForCoordinates(double lat, double lon, quint64 requestSeq)
{
    if (!m_netManager) {
        m_netManager = new QNetworkAccessManager(this);
    }
    const QString urlStr = QStringLiteral("https://api.open-meteo.com/v1/forecast?latitude=%1&longitude=%2"
                                          "&current=temperature_2m,weather_code,is_day"
                                          "&daily=temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=1")
                               .arg(QString::number(lat, 'f', 4), QString::number(lon, 'f', 4));
    QNetworkRequest req{QUrl(urlStr)};
    req.setTransferTimeout(7000);
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("AgildoDock/" AGILDO_DOCK_VERSION));
    QNetworkReply *rep = m_netManager->get(req);
    connect(rep, &QNetworkReply::finished, this, [this, rep, requestSeq]() {
        const QByteArray body = (rep->error() == QNetworkReply::NoError) ? rep->readAll() : QByteArray();
        rep->deleteLater();
        if (requestSeq != m_weatherRequestSeq) {
            return;
        }
        int tempC = 0;
        int minC = 0;
        int maxC = 0;
        int wmo = 0;
        bool isDay = true;
        if (parseOpenMeteoJson(body, tempC, minC, maxC, wmo, isDay)) {
            m_weatherTempC = tempC;
            m_weatherMinC = minC;
            m_weatherMaxC = maxC;
            m_weatherCondition = weatherConditionForWmo(wmo);
            m_weatherIconName = weatherIconForWmo(wmo, isDay);
            m_weatherLoaded = true;
            m_lastWeatherFetchMs = QDateTime::currentMSecsSinceEpoch();
        }
        m_weatherLoading = false;
        emit weatherChanged();
    });
}

// ────────────────────────── Modo Foco / Pomodoro ──────────────────────────

QString DockTopBarBackend::focusTimeText() const
{
    const int rem = qMax(0, m_focusRemainingSec);
    const int mins = rem / 60;
    const int secs = rem % 60;
    return QStringLiteral("%1:%2").arg(mins, 2, 10, QLatin1Char('0')).arg(secs, 2, 10, QLatin1Char('0'));
}

void DockTopBarBackend::startFocusTimer(int minutes, bool autoDnd)
{
    const int clampedMin = qBound(1, minutes, 180);
    m_focusDurationSec = clampedMin * 60;
    m_focusRemainingSec = m_focusDurationSec;
    m_focusRunning = true;
    m_focusPaused = false;

    if (autoDnd && !m_focusAutoDndActive) {
        m_focusPrevDndState = m_doNotDisturb;
        m_focusAutoDndActive = true;
        if (!m_doNotDisturb) {
            setDoNotDisturb(true);
        }
    }
    if (m_focusTimer) {
        m_focusTimer->start();
    }
    emit focusTimerChanged();
    triggerOsd(QStringLiteral("chronometer-symbolic"), tr("Modo Foco"), 100,
               QString::number(clampedMin) + QStringLiteral(" min"), false);
}

void DockTopBarBackend::togglePauseFocusTimer()
{
    if (!m_focusRunning) {
        return;
    }
    m_focusPaused = !m_focusPaused;
    if (m_focusTimer) {
        if (m_focusPaused) {
            m_focusTimer->stop();
        } else {
            m_focusTimer->start();
        }
    }
    emit focusTimerChanged();
}

void DockTopBarBackend::stopFocusTimer()
{
    if (m_focusTimer) {
        m_focusTimer->stop();
    }
    const bool wasRunning = m_focusRunning;
    m_focusRunning = false;
    m_focusPaused = false;
    m_focusRemainingSec = 0;
    if (m_focusAutoDndActive) {
        m_focusAutoDndActive = false;
        if (m_doNotDisturb != m_focusPrevDndState) {
            setDoNotDisturb(m_focusPrevDndState);
        }
    }
    if (wasRunning) {
        emit focusTimerChanged();
    }
}

void DockTopBarBackend::onFocusTimerTick()
{
    if (!m_focusRunning || m_focusPaused) {
        return;
    }
    if (m_focusRemainingSec > 1) {
        --m_focusRemainingSec;
        emit focusTimerChanged();
        return;
    }

    stopFocusTimer();
    QVariantMap hints;
    hints.insert(QStringLiteral("urgency"), 2);
    handleIncomingNotification(QStringLiteral("AgildoDock"), 0, QStringLiteral("chronometer-symbolic"),
                               tr("Sessão de Foco concluída!"), tr("Hora de fazer uma breve pausa."), {}, hints, 7000);
    triggerOsd(QStringLiteral("chronometer-symbolic"), tr("Foco concluído"), 100, QStringLiteral("OK"), false);
}
