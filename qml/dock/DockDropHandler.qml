import QtQuick

// Recebe arrastos externos (.desktop, pastas, plasmoids e URLs) diretamente sobre a doca.
DropArea {
    id: mainDropArea

    required property var dockRoot

    enabled: !dockRoot.dockContextMenuOpen
    keys: ["text/uri-list", "text/plain", "application/x-desktop", "text/x-plasmoidservicename", "text/x-plasma-widget", "appItemDrag"]

    onEntered: function(drag) {
        if (drag.keys && drag.keys.indexOf("appItemDrag") >= 0) return
        drag.acceptProposedAction()
        dockRoot.dockRetracted = false
        dockRoot.dockAutoHideLatched = false
        dockRoot.applyDockRetractedState()

        dockRoot.isDraggingOverDock = true
        dockRoot.dockMouseX = drag.x
        dockRoot.dockMouseY = drag.y
        // Na doca vertical o eixo da onda e' o Y, mas a posicao continua a
        // viver em logicalMouseX -- nao existe nenhum logicalMouseY, e
        // escrever nele era um erro em tempo de execucao que deixava a onda
        // parada ao arrastar arquivos para uma doca lateral.
        if (!dockRoot.dockLayoutVertical) {
            dockRoot.setWaveAnchorLogicalX(drag.x - (dockRoot.mainRowRef ? dockRoot.mainRowRef.x : 0))
        } else {
            dockRoot.setWaveAnchorLogicalX(drag.y - (dockRoot.mainColumnRef ? dockRoot.mainColumnRef.y : 0))
        }
    }

    onPositionChanged: function(drag) {
        if (drag.keys && drag.keys.indexOf("appItemDrag") >= 0) return
        drag.acceptProposedAction()
        dockRoot.dockMouseX = drag.x
        dockRoot.dockMouseY = drag.y
        if (!dockRoot.dockLayoutVertical) {
            dockRoot.setWaveAnchorLogicalX(drag.x - (dockRoot.mainRowRef ? dockRoot.mainRowRef.x : 0))
        } else {
            dockRoot.setWaveAnchorLogicalX(drag.y - (dockRoot.mainColumnRef ? dockRoot.mainColumnRef.y : 0))
        }
    }

    onExited: {
        dockRoot.isDraggingOverDock = false
    }

    onContainsDragChanged: {
        if (containsDrag) {
            dockRoot.dockRetracted = false
            dockRoot.dockAutoHideLatched = false
            dockRoot.applyDockRetractedState()
        } else {
            dockRoot.isDraggingOverDock = false
        }
    }

    onDropped: function(drop) {
        dockRoot.isDraggingOverDock = false
        drop.acceptProposedAction()
        var plasmoidId = ""
        var hasPlasmoidFormat = drop.keys ? drop.keys.indexOf("text/x-plasmoidservicename") >= 0 : false
        var hasWidgetFormat = drop.keys ? drop.keys.indexOf("text/x-plasma-widget") >= 0 : false
        var hasDesktopFormat = drop.keys ? drop.keys.indexOf("application/x-desktop") >= 0 : false

        if (hasPlasmoidFormat) {
            plasmoidId = String(drop.getDataAsString("text/x-plasmoidservicename")).trim()
        } else if (hasWidgetFormat) {
            plasmoidId = String(drop.getDataAsString("text/x-plasma-widget")).trim()
        }

        if (!plasmoidId && drop.hasText) {
            var txt = String(drop.text).trim()
            if (txt.indexOf("org.kde.plasma.") >= 0) {
                plasmoidId = txt
            }
        }

        if (plasmoidId) {
            let info = taskBackend.parsePlasmoidDropInfo(plasmoidId)
            if (info && info.name) {
                dockRoot.addPlasmoidFromDropInfo(info)
                return
            }
        }

        if (hasDesktopFormat) {
            var desktopPath = String(drop.getDataAsString("application/x-desktop")).trim()
            if (desktopPath) {
                dockRoot.addPinnedAppFromDesktopUrl(desktopPath)
                return
            }
        }

        if (drop.hasUrls && drop.urls.length > 0) {
            for (var i = 0; i < drop.urls.length; i++) {
                var urlStr = drop.urls[i].toString()

                if (urlStr.indexOf("org.kde.plasma.") >= 0 || urlStr.indexOf("/plasma/plasmoids/") >= 0) {
                    let info = taskBackend.parsePlasmoidDropInfo(urlStr)
                    if (info && info.name) {
                        dockRoot.addPlasmoidFromDropInfo(info)
                        continue
                    }
                }

                if (taskBackend.isLocalDirectory(urlStr)) {
                    dockRoot.addFolderStackFromUrl(urlStr)
                    continue
                }

                dockRoot.addPinnedAppFromDesktopUrl(urlStr)
            }
            return
        }

        if (drop.hasText && drop.text) {
            var textLines = String(drop.text).split("\n")
            for (var j = 0; j < textLines.length; j++) {
                var line = textLines[j].trim()
                if (line.length > 0) {
                    if (taskBackend.isLocalDirectory(line)) {
                        dockRoot.addFolderStackFromUrl(line)
                    } else {
                        dockRoot.addPinnedAppFromDesktopUrl(line)
                    }
                }
            }
        }
    }
}
