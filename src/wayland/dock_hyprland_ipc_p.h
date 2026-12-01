#pragma once

#include <QByteArray>
#include <QString>

namespace DockHyprlandIpc
{
// Área para onde minimizar manda a janela, a mesma do window-minimize.sh.
constexpr int kMinimizedWorkspace = 99;

QString hyprlandSocketPath(const QString &socketFile);
bool sendHyprlandCommandSync(const QByteArray &payload, QByteArray *replyOut, int timeoutMs = 150);
void sendHyprlandCommandAsync(const QByteArray &payload, const QString &what, bool checkOkReply);
} // namespace DockHyprlandIpc
