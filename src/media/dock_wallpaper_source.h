#pragma once

#include <QColor>
#include <QMutex>
#include <QObject>
#include <QPointer>
#include <QQuickImageProvider>
#include <QSize>
#include <QString>
#include <QStringList>

class QFileSystemWatcher;
class QTimer;

// Descobre qual imagem esta' neste momento no fundo do ecra', extrai
// luminosidade da faixa da doca (Liquid Glass adaptativo) e cor dominante
// vibrante (destaque dinamico), sem bloquear a GUI nem inflar a RAM.
class DockWallpaperSource : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString imagePath READ imagePath NOTIFY imagePathChanged)
    Q_PROPERTY(QSize imageSize READ imageSize NOTIFY imagePathChanged)
    Q_PROPERTY(int revision READ revision NOTIFY imagePathChanged)
    Q_PROPERTY(QString outputName READ outputName WRITE setOutputName NOTIFY outputNameChanged)
    Q_PROPERTY(bool active READ isActive WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(qreal dockStripLuminance READ dockStripLuminance NOTIFY analysisChanged)
    Q_PROPERTY(qreal topStripLuminance READ topStripLuminance NOTIFY analysisChanged)
    Q_PROPERTY(QColor accentColor READ accentColor NOTIFY analysisChanged)
    Q_PROPERTY(QColor accentFocusColor READ accentFocusColor NOTIFY analysisChanged)

  public:
    explicit DockWallpaperSource(QObject *parent = nullptr);
    ~DockWallpaperSource() override;

    QString imagePath() const { return m_imagePath; }
    QString currentImagePathThreadSafe() const;

    // Dimensao natural, lida do cabecalho do ficheiro sem descodificar os
    // pixels. E' o que permite ao QML recortar so' a faixa que fica atras da
    // doca em vez de carregar o wallpaper inteiro para a placa grafica.
    QSize imageSize() const { return m_imageSize; }
    int revision() const { return m_revision; }

    QString outputName() const { return m_outputName; }
    void setOutputName(const QString &name);

    // Enquanto inactivo nao ha' processos nem temporizadores: a lente desligada
    // nao deve custar nada.
    bool isActive() const { return m_active; }
    void setActive(bool on);

    qreal dockStripLuminance() const { return m_dockStripLuminance; }
    qreal topStripLuminance() const { return m_topStripLuminance; }
    QColor accentColor() const { return m_accentColor; }
    QColor accentFocusColor() const { return m_accentFocusColor; }

  public Q_SLOTS:
    void refresh();

  Q_SIGNALS:
    void imagePathChanged();
    void outputNameChanged();
    void activeChanged();
    void analysisChanged();

  private Q_SLOTS:
    void onPlasmaWallpaperChanged(uint screenNum);

  private:
    void applyPath(const QString &path);
    void analyzeWallpaperAsync(const QString &path, int rev);
    void queryPlasmaWallpaperAsync();
    void querySwww();
    QString parseSwwwOutput(const QString &texto) const;
    QString plasmaWallpaperFromConfig() const;
    QString fallbackFromFiles() const;
    void rearmWatcher();

    mutable QMutex m_pathMutex;
    QString m_imagePath;
    QSize m_imageSize;
    int m_revision = 0;
    QString m_outputName;
    bool m_active = false;
    bool m_plasmaDbusConnected = false;
    bool m_plasmaQueryPending = false;
    qreal m_dockStripLuminance = 0.35;
    qreal m_topStripLuminance = 0.35;
    QColor m_accentColor = QColor(QStringLiteral("#00E5FF"));
    QColor m_accentFocusColor = QColor(QStringLiteral("#00FFCC"));
    QFileSystemWatcher *m_watcher = nullptr;
    QTimer *m_debounce = nullptr;
    QTimer *m_safetyNet = nullptr;
    QStringList m_watchedFiles;
};

// Decodifica e recorta apenas a faixa do wallpaper em resolucao de ecra'
// usando QImageReader::setScaledSize + setScaledClipRect + malloc_trim(0),
// evitando o pico de +100 MB de RAM ao abrir wallpapers 4K/6K no QML.
class DockWallpaperProvider : public QQuickImageProvider
{
  public:
    explicit DockWallpaperProvider(DockWallpaperSource *source);

    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

  private:
    QPointer<DockWallpaperSource> m_source;
};
