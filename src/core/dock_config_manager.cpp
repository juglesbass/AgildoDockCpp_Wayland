#include "dock_config_manager.h"
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QSaveFile>
#include <QSettings>
#include <QStandardPaths>
#include <QUrl>
#include <QDebug>

namespace {
    static bool debugLogsEnabled() {
        const QByteArray v = qgetenv("AGILDO_DOCK_DEBUG").trimmed();
        return !v.isEmpty() && v != "0" && v.toLower() != "false" && v.toLower() != "off";
    }
    
    static bool persistLogEnabled() {
        if (!debugLogsEnabled()) return false;
        const QString raw = QString::fromUtf8(qgetenv("AGILDO_DOCK_DEBUG_CATS")).trimmed().toLower();
        if (raw.isEmpty()) return true;
        const QStringList parts = raw.split(',', Qt::SkipEmptyParts);
        for (const QString &p : parts) {
            if (p.trimmed() == QLatin1String("persist")) return true;
        }
        return false;
    }
}

QString DockConfigManager::dockAppsSnapshotPath()
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation);
    return dir + QStringLiteral("/dock_apps_snapshot.json");
}

QString DockConfigManager::dockAppsSnapshotBackupPath()
{
    return dockAppsSnapshotPath() + QStringLiteral(".bak");
}

bool DockConfigManager::saveDockAppsSnapshot(const QString &dockAppsJson)
{
    if (dockAppsJson.trimmed().isEmpty()) {
        return false;
    }

    QJsonParseError jerr;
    QJsonDocument doc = QJsonDocument::fromJson(dockAppsJson.toUtf8(), &jerr);
    if (jerr.error != QJsonParseError::NoError) {
        if (debugLogsEnabled()) {
            qWarning() << "AgildoDock[debug]: snapshot dockApps inválido, ignorando:"
                       << jerr.errorString();
        }
        return false;
    }

    QJsonObject obj = doc.object();
    QJsonArray appsArr = obj.value(QStringLiteral("apps")).toArray();

    const QString targetPath = dockAppsSnapshotPath();
    const QString backupPath = dockAppsSnapshotBackupPath();
    const QString targetDir = QFileInfo(targetPath).absolutePath();
    QDir().mkpath(targetDir);

    if (!appsArr.isEmpty() && QFile::exists(targetPath)) {
        QFile::remove(backupPath);
        QFile::copy(targetPath, backupPath);
    }

    QSaveFile out(targetPath);
    if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        qWarning() << "AgildoDock: falha ao abrir snapshot dockApps para escrita:" << targetPath;
        return false;
    }
    out.write(dockAppsJson.toUtf8());
    if (!out.commit()) {
        qWarning() << "AgildoDock: falha ao gravar snapshot dockApps:" << targetPath;
        return false;
    }

    if (debugLogsEnabled()) {
        qInfo() << "AgildoDock[debug]: snapshot dockApps salvo em" << targetPath;
    }
    return true;
}

QString DockConfigManager::loadDockAppsSnapshot()
{
    const QStringList paths = {dockAppsSnapshotPath(), dockAppsSnapshotBackupPath()};
    for (const QString &p : paths) {
        QFile f(p);
        if (!f.exists() || !f.open(QIODevice::ReadOnly)) {
            continue;
        }
        const QByteArray raw = f.readAll();
        f.close();
        if (raw.trimmed().isEmpty()) {
            continue;
        }
        QJsonParseError jerr;
        QJsonDocument doc = QJsonDocument::fromJson(raw, &jerr);
        if (jerr.error != QJsonParseError::NoError) {
            continue;
        }
        // Skip snapshots with empty apps array — keep looking in .bak
        QJsonObject obj = doc.object();
        QJsonArray apps = obj.value(QStringLiteral("apps")).toArray();
        if (apps.isEmpty()) {
            if (debugLogsEnabled()) {
                qInfo() << "AgildoDock[debug]: snapshot" << p << "has empty apps array, skipping";
            }
            continue;
        }
        if (debugLogsEnabled()) {
            qInfo() << "AgildoDock[debug]: snapshot dockApps carregado de" << p;
        }
        return QString::fromUtf8(raw);
    }
    return {};
}

QString DockConfigManager::appDataPathForFile(const QString &relativeName)
{
    QString safe = relativeName;
    safe.replace('\\', '/');
    safe.remove(QStringLiteral(".."));
    while (safe.startsWith('/')) {
        safe.remove(0, 1);
    }
    QString dir = QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation);
    if (dir.isEmpty()) {
        dir = QDir::tempPath() + QStringLiteral("/agildodock");
    }
    return dir + QLatin1Char('/') + safe;
}

bool DockConfigManager::writeUserJsonFile(const QString &relativeName, const QString &jsonText)
{
    if (relativeName.trimmed().isEmpty() || jsonText.trimmed().isEmpty()) {
        return false;
    }
    QJsonParseError err;
    QJsonDocument doc = QJsonDocument::fromJson(jsonText.toUtf8(), &err);
    if (err.error != QJsonParseError::NoError) {
        qWarning() << "AgildoDock[debug][persist]: JSON inválido para" << relativeName << err.errorString();
        return false;
    }
    const QString outPath = appDataPathForFile(relativeName);
    const QString outDir = QFileInfo(outPath).absolutePath();
    bool mkOk = QDir().mkpath(outDir);
    if (!mkOk) {
        qWarning() << "AgildoDock[debug][persist]: mkpath falhou para" << outDir;
    }
    QSaveFile out(outPath);
    if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        qWarning() << "AgildoDock[debug][persist]: Falha ao abrir QSaveFile" << outPath << out.errorString();
        return false;
    }
    out.write(jsonText.toUtf8());
    const bool ok = out.commit();
    if (!ok) {
        qWarning() << "AgildoDock[debug][persist]: Falha ao dar commit QSaveFile" << outPath << out.errorString();
    } else if (persistLogEnabled()) {
        qInfo() << "AgildoDock[debug][persist]: arquivo salvo" << outPath;
    }
    return ok;
}

QString DockConfigManager::readUserJsonFile(const QString &relativeName)
{
    if (relativeName.trimmed().isEmpty()) {
        return {};
    }
    const QString inPath = appDataPathForFile(relativeName);
    QFile in(inPath);
    if (!in.exists() || !in.open(QIODevice::ReadOnly)) {
        return {};
    }
    const QByteArray raw = in.readAll();
    in.close();
    if (raw.trimmed().isEmpty()) {
        return {};
    }
    QJsonParseError err;
    QJsonDocument::fromJson(raw, &err);
    if (err.error != QJsonParseError::NoError) {
        if (persistLogEnabled()) {
            qWarning() << "AgildoDock[debug][persist]: JSON inválido em" << inPath << err.errorString();
        }
        return {};
    }
    return QString::fromUtf8(raw);
}

namespace {

static QString normalizeBackupLocalPath(const QString &filePathOrUrl)
{
    const QString trimmed = filePathOrUrl.trimmed();
    if (trimmed.isEmpty()) {
        return {};
    }
    if (trimmed.startsWith(QLatin1String("file://"), Qt::CaseInsensitive)) {
        return QUrl(trimmed).toLocalFile();
    }
    return trimmed;
}

static QJsonValue variantToBackupJson(const QVariant &v)
{
    switch (v.typeId()) {
    case QMetaType::Bool:
        return QJsonValue(v.toBool());
    case QMetaType::Int:
    case QMetaType::LongLong:
        return QJsonValue(v.toLongLong());
    case QMetaType::UInt:
    case QMetaType::ULongLong:
        return QJsonValue(static_cast<qint64>(v.toULongLong()));
    case QMetaType::Double:
    case QMetaType::Float:
        return QJsonValue(v.toDouble());
    case QMetaType::QStringList:
        return QJsonArray::fromStringList(v.toStringList());
    default:
        return QJsonValue(v.toString());
    }
}

static QVariant backupJsonToVariant(const QJsonValue &val)
{
    if (val.isBool()) {
        return val.toBool();
    }
    if (val.isDouble()) {
        const double d = val.toDouble();
        if (d == static_cast<double>(static_cast<qint64>(d)) && d >= -2147483648.0 && d <= 2147483647.0) {
            return static_cast<int>(d);
        }
        return d;
    }
    if (val.isArray()) {
        QStringList out;
        const QJsonArray arr = val.toArray();
        for (const QJsonValue &el : arr) {
            out.append(el.toString());
        }
        return out;
    }
    return val.toString();
}

} // namespace

QVariantMap DockConfigManager::exportFullBackup(const QString &filePathOrUrl)
{
    QVariantMap res;
    const QString targetPath = normalizeBackupLocalPath(filePathOrUrl);
    if (targetPath.isEmpty()) {
        res.insert(QStringLiteral("ok"), false);
        res.insert(QStringLiteral("error"), QStringLiteral("Caminho de destino inválido."));
        return res;
    }

    QSettings settings(QStringLiteral("AgildoSoft"), QStringLiteral("AgildoDock"));
    settings.sync();

    QJsonObject settingsObj;
    const QStringList keys = settings.allKeys();
    for (const QString &k : keys) {
        settingsObj.insert(k, variantToBackupJson(settings.value(k)));
    }

    QJsonObject filesObj;
    const QString snap = loadDockAppsSnapshot();
    if (!snap.isEmpty()) {
        filesObj.insert(QStringLiteral("dock_apps_snapshot.json"), snap);
    }
    const QStringList userFiles = {
        QStringLiteral("profiles.json"),
        QStringLiteral("app_rules.json"),
        QStringLiteral("custom_commands.json"),
        QStringLiteral("widgets.json")
    };
    for (const QString &name : userFiles) {
        const QString content = readUserJsonFile(name);
        if (!content.isEmpty()) {
            filesObj.insert(name, content);
        }
    }

    QJsonObject root;
    root.insert(QStringLiteral("format"), QStringLiteral("agildodock-backup"));
    root.insert(QStringLiteral("version"), 1);
#ifdef AGILDO_DOCK_VERSION
    root.insert(QStringLiteral("appVersion"), QStringLiteral(AGILDO_DOCK_VERSION));
#endif
    root.insert(QStringLiteral("exportedAt"), QDateTime::currentDateTimeUtc().toString(Qt::ISODate));
    root.insert(QStringLiteral("settings"), settingsObj);
    root.insert(QStringLiteral("files"), filesObj);

    const QString outDir = QFileInfo(targetPath).absolutePath();
    if (!outDir.isEmpty()) {
        QDir().mkpath(outDir);
    }
    QSaveFile out(targetPath);
    if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        res.insert(QStringLiteral("ok"), false);
        res.insert(QStringLiteral("error"), out.errorString());
        return res;
    }
    out.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
    if (!out.commit()) {
        res.insert(QStringLiteral("ok"), false);
        res.insert(QStringLiteral("error"), out.errorString());
        return res;
    }

    res.insert(QStringLiteral("ok"), true);
    res.insert(QStringLiteral("path"), targetPath);
    res.insert(QStringLiteral("keysCount"), static_cast<int>(settingsObj.size()));
    res.insert(QStringLiteral("filesCount"), static_cast<int>(filesObj.size()));
    return res;
}

QVariantMap DockConfigManager::importFullBackup(const QString &filePathOrUrl)
{
    QVariantMap res;
    const QString srcPath = normalizeBackupLocalPath(filePathOrUrl);
    if (srcPath.isEmpty()) {
        res.insert(QStringLiteral("ok"), false);
        res.insert(QStringLiteral("error"), QStringLiteral("Arquivo de backup inválido."));
        return res;
    }

    QFile in(srcPath);
    if (!in.open(QIODevice::ReadOnly)) {
        res.insert(QStringLiteral("ok"), false);
        res.insert(QStringLiteral("error"), in.errorString());
        return res;
    }
    const QByteArray raw = in.readAll();
    in.close();

    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(raw, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) {
        res.insert(QStringLiteral("ok"), false);
        res.insert(QStringLiteral("error"), QStringLiteral("JSON inválido: ") + err.errorString());
        return res;
    }

    const QJsonObject root = doc.object();
    if (root.value(QStringLiteral("format")).toString() != QLatin1String("agildodock-backup")
        || !root.value(QStringLiteral("settings")).isObject()) {
        res.insert(QStringLiteral("ok"), false);
        res.insert(QStringLiteral("error"), QStringLiteral("Arquivo não é um backup válido da AgildoDock."));
        return res;
    }

    const QJsonObject settingsObj = root.value(QStringLiteral("settings")).toObject();
    QSettings settings(QStringLiteral("AgildoSoft"), QStringLiteral("AgildoDock"));
    QVariantMap restoredGeneralMap;
    int restoredKeys = 0;
    for (auto it = settingsObj.constBegin(); it != settingsObj.constEnd(); ++it) {
        const QVariant val = backupJsonToVariant(it.value());
        settings.setValue(it.key(), val);
        QString propKey = it.key();
        if (propKey.startsWith(QLatin1String("General/"))) {
            propKey = propKey.mid(8);
            restoredGeneralMap.insert(propKey, val);
        } else if (!propKey.contains(QLatin1Char('/'))) {
            restoredGeneralMap.insert(propKey, val);
        }
        ++restoredKeys;
    }
    settings.sync();

    int restoredFiles = 0;
    const QJsonObject filesObj = root.value(QStringLiteral("files")).toObject();
    const QString snap = filesObj.value(QStringLiteral("dock_apps_snapshot.json")).toString();
    if (!snap.isEmpty() && saveDockAppsSnapshot(snap)) {
        ++restoredFiles;
    }
    const QStringList allowedFiles = {
        QStringLiteral("profiles.json"),
        QStringLiteral("app_rules.json"),
        QStringLiteral("custom_commands.json"),
        QStringLiteral("widgets.json")
    };
    for (const QString &name : allowedFiles) {
        const QString content = filesObj.value(name).toString();
        if (!content.isEmpty() && writeUserJsonFile(name, content)) {
            ++restoredFiles;
        }
    }

    res.insert(QStringLiteral("ok"), true);
    res.insert(QStringLiteral("path"), srcPath);
    res.insert(QStringLiteral("keysCount"), restoredKeys);
    res.insert(QStringLiteral("filesCount"), restoredFiles);
    res.insert(QStringLiteral("settings"), restoredGeneralMap);
    res.insert(QStringLiteral("dockAppsSnapshot"), snap);
    return res;
}
