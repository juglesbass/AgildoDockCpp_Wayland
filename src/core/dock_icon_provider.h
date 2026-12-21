#pragma once

#include <QQuickImageProvider>
#include <QImage>
#include <QSize>
#include <QString>

// Provedor nativo de ícones da doca em resolução física exata (DPR * maxVisualSize),
// permitindo Image { mipmap: true } com filtragem trilinear na GPU sem cintilação na onda.
class DockIconProvider final : public QQuickImageProvider
{
  public:
    DockIconProvider();

    static void clearCache();

    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;
};
