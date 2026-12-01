#pragma once

#include <QColor>
#include <QString>

namespace DockWallpaperAnalyzer
{
struct CachedWallpaperMeta {
    QString path;
    qint64 fileSize = -1;
    qint64 mtimeMs = -1;
    int natW = 0;
    int natH = 0;
    qreal bottomLuminance = 0.35;
    qreal topLuminance = 0.35;
    QColor accentIdle = QColor(QStringLiteral("#00E5FF"));
    QColor accentFocus = QColor(QStringLiteral("#00FFCC"));
    bool valid = false;
};

struct WallpaperAnalysisResult {
    qreal bottomLuminance = 0.35;
    qreal topLuminance = 0.35;
    QColor accentIdle = QColor(QStringLiteral("#00E5FF"));
    QColor accentFocus = QColor(QStringLiteral("#00FFCC"));
    bool valid = false;
};

void trimHeapIfSupported();
CachedWallpaperMeta loadCachedWallpaperMeta(const QString &path, qint64 fileSize, qint64 mtimeMs);
void saveCachedWallpaperMeta(const CachedWallpaperMeta &meta);
WallpaperAnalysisResult computeWallpaperAnalysis(const QString &path);
} // namespace DockWallpaperAnalyzer
