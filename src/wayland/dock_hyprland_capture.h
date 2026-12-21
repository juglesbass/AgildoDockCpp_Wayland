#ifndef DOCK_HYPRLAND_CAPTURE_H
#define DOCK_HYPRLAND_CAPTURE_H

#include <QImage>
#include <QString>

class DockHyprlandCapture
{
  public:
    // Sonda uma vez se o compositor Hyprland anuncia hyprland_toplevel_export_manager_v1.
    static bool isSupported();

    // Captura um frame SHM nativo da janela (address ex.: "0x5574b2f00330") usando uma
    // conexão Wayland isolada. Deve ser chamado fora da GUI thread (ex.: QtConcurrent).
    static QImage captureWindow(const QString &address, int timeoutMs = 1200);
};

#endif // DOCK_HYPRLAND_CAPTURE_H
