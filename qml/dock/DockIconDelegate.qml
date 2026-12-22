import QtQuick
import QtQuick.Controls
import QtQuick.Window

Item {
    id: delegateRoot

    required property var dock
    required property int index
    required property var model

    property bool isRunning: false
    property bool isFocused: false
    property bool isDemandingAttention: false
    readonly property bool isGhost: model.isGhost === true
    property bool isDynamicItem: model.isDynamic === true
    property bool isSystemItem: model.isSystem === true
    property bool isLauncherItem: model.isLauncher === true
    property bool isPinned: !isDynamicItem && !isSystemItem && !isLauncherItem
    readonly property bool isPermanentPinned: isPinned && dock.isPermanentPinnedIndex(itemIndex)
    property int itemIndex: index
    property bool isLaunching: false
    property bool _launchCounted: false
    readonly property bool launchBounceBusy: isLaunching || launchAnim.running || launchNextHopAnim.running || launchSettleAnim.running
    onLaunchBounceBusyChanged: {
        if (!dock) {
            return
        }
        if (launchBounceBusy && !_launchCounted) {
            _launchCounted = true
            dock.launchingAppsCount += 1
        } else if (!launchBounceBusy && _launchCounted) {
            _launchCounted = false
            dock.launchingAppsCount = Math.max(0, dock.launchingAppsCount - 1)
        }
    }
    property int windowCount: 0
    property bool isValid: model.name !== undefined && model.icon !== ""
    property bool scheduledRemove: model.removing === true
    property real slotProgress: isDynamicItem ? 0.0 : 1.0
    property real exitFrozenSpanPx: 0
    property bool useExitFrozenSpan: false
    property bool _slotAnimCounted: false
    property real dynamicEntrySlide: 0
    readonly property real dynamicEntrySlideStartPx: Math.round(16 * dock.liveScaleFactor)
        * ((dock.liveDockEdge === 1 || dock.liveDockEdge === 2) ? -1 : 1)
    readonly property bool dynamicSlotAnimatingNow: isDynamicItem && (dynamicEntryAnim.running || exitAnim.running)
    onDynamicSlotAnimatingNowChanged: {
        if (dynamicSlotAnimatingNow && !_slotAnimCounted) {
            _slotAnimCounted = true
            dock.beginMinimizedSlotAnim()
        } else if (!dynamicSlotAnimatingNow && _slotAnimCounted) {
            _slotAnimCounted = false
            dock.endMinimizedSlotAnim()
        }
    }
    property bool reorderDragging: false
    onReorderDraggingChanged: {
        if (reorderDragging) {
            launchAnim.stop()
            launchNextHopAnim.stop()
            launchSettleAnim.stop()
            singleJumpAnim.stop()
            attentionBounceAnim.stop()
            stopLaunchAnim.restart()
        }
    }
    property bool dragWillUnpin: false
    property var appRule: dock.appRuleForCommand(model.cmd)
    readonly property int autoNotificationCount: (typeof taskBackend !== "undefined" && taskBackend && model.cmd && taskBackend.notificationBadges && taskBackend.notificationBadges[model.cmd] !== undefined)
        ? Number(taskBackend.notificationBadges[model.cmd])
        : 0
    readonly property string effectiveBadgeText: {
        if (appRule && appRule.badgeText !== undefined && String(appRule.badgeText).length > 0) {
            return String(appRule.badgeText)
        }
        if (autoNotificationCount > 0) {
            return autoNotificationCount > 99 ? "99+" : String(autoNotificationCount)
        }
        return ""
    }

    // Barra de progresso — estado local; permanece visível na onda (sem Loader)
    property real downloadProgress: 0
    property bool downloadProgressVisible: false
    property color downloadProgressColor: dock.accentFocus
    property string downloadProgressIcon: ""
    property string downloadProgressFileName: ""
    readonly property bool isDownloadsSystemItem: isSystemItem && model.icon === "folder-downloads"
    readonly property bool isFolderStackItem: isSystemItem && model.isFolderStack === true
    readonly property bool isSeparatorItem: model.isSeparator === true
        || String(model.cmd || "") === "__separator__"
        || String(model.cmd || "") === "separator"
    readonly property bool isTrashSystemItem: isSystemItem && (model.icon === "user-trash" || model.icon === "user-trash-full" || (model.cmd && String(model.cmd).includes("trash:/")))
    readonly property real reorderShiftPx: {
        if (!isPinned || reorderDragging) {
            return 0
        }
        const from = dock.draggingPinnedIndex
        const to = dock.draggingTargetIndex
        if (from < 0 || to < 0 || from === to) {
            return 0
        }
        const launcherSlots = dock.launcherModel.count
        if (from < to && itemIndex > from && itemIndex <= to) {
            // Item 1 cruza por cima do ícone "Aplicativos" ao assumir a 1ª posição (estilo macOS Tahoe)
            return (itemIndex === 1 && from === 0)
                ? -(dock.baseStride * (1 + launcherSlots))
                : -dock.baseStride
        }
        if (from > to && itemIndex >= to && itemIndex < from) {
            // Item 0 cruza por cima do ícone "Aplicativos" ao ceder a 1ª posição
            return (itemIndex === 0 && to === 0)
                ? (dock.baseStride * (1 + launcherSlots))
                : dock.baseStride
        }
        return 0
    }
    readonly property bool showDownloadFileIcon: downloadProgressVisible
        && dock.liveDownloadProgressDisplayMode === 2
        && downloadProgressFileName.length > 0
        && downloadProgressIcon.length > 0
        && isDownloadsSystemItem
        && !downloadCompleteFlash
    property bool downloadCompleteFlash: false

    function buildContextPayload() {
        return {
            cmd: model.cmd,
            name: model.name,
            icon: model.icon,
            logicalCenter: delegateRoot.myLogicalCenter,
            isLauncher: isLauncherItem,
            isSeparator: delegateRoot.isSeparatorItem,
            isSystem: isSystemItem,
            isWidget: model.isWidget === true,
            isDownloads: isDownloadsSystemItem,
            isFolderStack: isFolderStackItem,
            isDynamic: isDynamicItem,
            isRunning: delegateRoot.isRunning,
            isFocused: delegateRoot.isFocused,
            itemIndex: delegateRoot.itemIndex,
            delegate: delegateRoot
        }
    }

    function syncDownloadProgress() {
        if (!model.cmd) {
            if (downloadProgressVisible)
                downloadProgressVisible = false
            return
        }
        const lp = taskBackend.launcherProgress[model.cmd]
        const visible = lp !== undefined && lp.progressVisible === true
        if (visible) {
            const p = Math.max(0, Math.min(1, Number(lp.progress) || 0))
            const rule = dock.appRuleForCommand(model.cmd)
            const color = rule.progressColor ? rule.progressColor : dock.accentFocus
            const icon = lp.progressIcon !== undefined ? String(lp.progressIcon) : ""
            const fileName = lp.progressFileName !== undefined ? String(lp.progressFileName) : ""
            if (!downloadProgressVisible) {
                downloadProgressVisible = true
                downloadProgress = p
                downloadProgressColor = color
                downloadProgressIcon = icon
                downloadProgressFileName = fileName
            } else {
                if (downloadProgress !== p)
                    downloadProgress = p
                if (downloadProgressColor !== color)
                    downloadProgressColor = color
                if (icon.length > 0 && downloadProgressIcon !== icon)
                    downloadProgressIcon = icon
                if (downloadProgressFileName !== fileName)
                    downloadProgressFileName = fileName
            }
        } else if (downloadProgressVisible) {
            downloadProgressVisible = false
            downloadProgressIcon = ""
            downloadProgressFileName = ""
            if (isDownloadsSystemItem) {
                downloadCompleteFlash = true
                downloadFolderFlashTimer.restart()
            }
        }
    }

    Timer {
        id: downloadFolderFlashTimer
        interval: dock.animationDuration(700)
        repeat: false
        onTriggered: delegateRoot.downloadCompleteFlash = false
    }

    Accessible.role: Accessible.Button
    Accessible.name: isValid && model.name !== undefined ? model.name : ""
    Accessible.description: isLauncherItem ? qsTr("Lançador na doca")
    : isSystemItem ? qsTr("Item de sistema")
    : isDynamicItem ? qsTr("Aplicação em execução (área dinâmica)")
    : qsTr("Aplicação fixada na doca")
    Accessible.focusable: isValid

    function startDynamicEntryNow() {
        if (!isDynamicItem || !isValid || scheduledRemove) {
            return
        }
        exitAnim.stop()
        useExitFrozenSpan = false
        if (dock.liveAnimationProfile === 3) {
            slotProgress = 1.0
            visualItem.scale = 1.0
            visualItem.opacity = visualItem.entryOpacity
            dynamicEntrySlide = 0.0
            Qt.callLater(syncWaylandGeometry)
            return
        }
        dynamicEntryAnim.start()
    }

    function startDynamicExitNow() {
        if (!isDynamicItem) {
            return
        }
        dynamicEntryAnim.stop()
        exitFrozenSpanPx = fullSpanPx
        useExitFrozenSpan = true
        if (dock.liveAnimationProfile === 3) {
            slotProgress = 0.0
            visualItem.scale = 0.42
            visualItem.opacity = 0.0
            if (delegateRoot.scheduledRemove && model.removing === true) {
                dock.finalizeDynamicRemove(model.cmd)
            }
            return
        }
        exitAnim.start()
    }

    onScheduledRemoveChanged: {
        if (!isDynamicItem) {
            return
        }
        if (scheduledRemove) {
            startDynamicExitNow()
        } else {
            startDynamicEntryNow()
        }
    }

    onIsRunningChanged: {
        if (isRunning) {
            refreshWindowCount()
            Qt.callLater(syncWaylandGeometry)
        } else {
            windowCount = 0
        }
        if (isRunning && isLaunching) {
            delegateRoot.isLaunching = false
        }
        if (mouseArea.containsMouse && !hoverDelay.running) {
            refreshNameTip()
        }
    }

    onIsFocusedChanged: {
        if (isFocused) {
            dock.applyThemeForCommand(model.cmd)
        }
        if (mouseArea.containsMouse && !hoverDelay.running) {
            refreshNameTip()
        }
    }

    function refreshWindowCount() {
        if (!delegateRoot.isRunning || !model.cmd) {
            delegateRoot.windowCount = 0
            return
        }
        delegateRoot.windowCount = taskBackend.appWindowCount(model.cmd)
    }

    Connections {
        target: taskBackend
        function onWindowsUpdated() {
            if (!isLauncherItem && delegateRoot.isValid) {
                delegateRoot.isRunning = taskBackend.isAppRunning(model.cmd)
                delegateRoot.isFocused = delegateRoot.isRunning ? taskBackend.isAppFocused(model.cmd) : false
                delegateRoot.isDemandingAttention = (delegateRoot.isRunning && !delegateRoot.isFocused)
                    ? taskBackend.isAppDemandingAttention(model.cmd)
                    : false
            }
            if (!dock.waveBlurAnimating && delegateRoot.isRunning) {
                delegateRoot.refreshWindowCount()
                if (dock.liveMinimizedWindowsPosition === 0) {
                    Qt.callLater(delegateRoot.syncWaylandGeometry)
                }
            }
        }
        function onLauncherProgressForCommandChanged(cmd) {
            if (cmd === model.cmd)
                delegateRoot.syncDownloadProgress()
        }
    }

    Connections {
        target: dock
        function onWaveBlurAnimatingChanged() {
            if (!dock.waveBlurAnimating)
                delegateRoot.syncDownloadProgress()
        }
        function onIconGeometrySyncRevisionChanged() {
            if (delegateRoot.isRunning && dock.liveMinimizedWindowsPosition === 0) {
                Qt.callLater(delegateRoot.syncWaylandGeometry)
            }
        }
    }

    Timer {
        id: launchTimeoutTimer
        interval: 20000
        running: delegateRoot.isLaunching
        onTriggered: {
            delegateRoot.isLaunching = false
        }
    }

    property real myLogicalX: {
        const hasFirstPinned = dock.appModel.count > 0
        if (isLauncherItem) {
            // Posição macOS Tahoe: logo após o 1º ícone fixado (Finder / Gerenciador)
            return dock.leftMinOffsetPx + (((hasFirstPinned ? 1 : 0) + itemIndex) * dock.baseStride)
        }
        if (isSystemItem) {
            const appsEndX = dock.leftMinOffsetPx
                + ((dock.launcherModel.count + dock.appModel.count + dock.animatedDynamicCount) * dock.baseStride)
                + (dock.animatedDiv1Count * dock.dividerStride)
            if (isTrashSystemItem) {
                return appsEndX
                    + ((dock.div2Count + dock.animatedRightMinDivCount) * dock.dividerStride)
                    + ((dock.systemPreMinCount + dock.animatedRightMinCount + dock.systemTrashRank(itemIndex)) * dock.baseStride)
            }
            return appsEndX
                + (dock.div2Count * dock.dividerStride)
                + (dock.systemPreRank(itemIndex) * dock.baseStride)
        }
        if (isDynamicItem) {
            return dock.leftMinOffsetPx
            + ((dock.launcherModel.count + dock.appModel.count) * dock.baseStride)
            + (dock.animatedDiv1Count * dock.dividerStride) + (itemIndex * dock.baseStride)
        }
        // Apps fixados: índice 0 fica na 1ª posição; índices >= 1 vêm após o lançador Aplicativos
        return dock.leftMinOffsetPx + ((itemIndex === 0 ? 0 : (dock.launcherModel.count + itemIndex)) * dock.baseStride)
    }

    property real myLogicalCenter: myLogicalX + (dock.baseItemWidth / 2)

    property real targetIconSize: {
        var minSize = dock.baseMinSize
        var maxSize = Math.max(dock.liveMinIconSize, dock.liveMaxIconSize) * dock.liveScaleFactor * dock.axisFitFactor
        var effAmp = Math.max(0.0, Math.min(1.0, dock.waveAmplitude * dock.liveWaveIntensity))
        if (effAmp === 0.0 || maxSize <= minSize) {
            return minSize
        }
        var dist = Math.abs(dock.logicalMouseX - myLogicalCenter)
        var wRadius = dock.baseStride * dock.dockWaveRadiusStrideFactor
        if (dist >= wRadius) {
            return minSize
        }
        var curveT = Math.max(0, Math.min(1, dist / wRadius))
        // Curva cosseno quadrado (Hann / macOS Dock): derivada zero no pico e nas bordas (C1),
        // garantindo entrada/saída do raio sem arrancos bruscos em todos os perfis de inércia.
        var c = Math.cos(curveT * (Math.PI / 2))
        var baseHann = c * c
        var factor = (dock.liveWaveInertia === 0 || Math.abs(dock.liveWaveFalloff - 1.0) < 0.001)
            ? baseHann
            : Math.pow(baseHann, Math.max(0.75, dock.liveWaveFalloff))
        return minSize + ((maxSize - minSize) * factor * effAmp)
    }

    readonly property real fullSpanPx: targetIconSize + dock.baseItemPadding
    readonly property real activeSpanPx: (isDynamicItem && useExitFrozenSpan) ? exitFrozenSpanPx : fullSpanPx
    readonly property real slotGapPx: isDynamicItem ? (dock.baseSpacing * slotProgress) : 0
    readonly property real slotContentPx: isDynamicItem ? (activeSpanPx * slotProgress) : fullSpanPx
    readonly property real fullSlotSpanPx: slotContentPx + slotGapPx

    width: isValid ? (dock.dockLayoutVertical ? dock.effectiveBarThickness : fullSlotSpanPx) : 0
    height: isValid ? (dock.dockLayoutVertical ? fullSlotSpanPx : dock.effectiveBarThickness) : 0
    implicitWidth: width
    implicitHeight: height
    visible: isValid && (!isDynamicItem || slotProgress > 0.001)
    z: reorderDragging ? 5000 : 0

    Component.onCompleted: {
        syncDownloadProgress()
        if (!isLauncherItem && delegateRoot.isValid) {
            delegateRoot.isRunning = taskBackend.isAppRunning(model.cmd)
            delegateRoot.isFocused = delegateRoot.isRunning ? taskBackend.isAppFocused(model.cmd) : false
        }
    }

    Component.onDestruction: {
        if (_slotAnimCounted && dock) {
            _slotAnimCounted = false
            dock.endMinimizedSlotAnim()
        }
        if (_launchCounted && dock) {
            _launchCounted = false
            dock.launchingAppsCount = Math.max(0, dock.launchingAppsCount - 1)
        }
        if (delegateRoot.reorderDragging && dock) {
            dock.draggingPinnedIndex = -1
            dock.draggingTargetIndex = -1
        }
    }

    function syncWaylandGeometry() {
        if (!isLauncherItem && !isSystemItem && delegateRoot.isRunning && delegateRoot.isValid
                && (!isDynamicItem || slotProgress >= 0.99)
                && !dock.waveBlurAnimating && !dock.dockRetracted && !dock.dockSurfaceRetracted
                && !dock.dockSlideAnimating && delegateRoot.width > 4 && delegateRoot.height > 4) {
            if (dock.liveMinimizedWindowsPosition !== 0) {
                dock.syncMinimizedZoneGeometry()
                return
            }
            if (typeof taskBackend.reportIconGeometry === "function") {
                var pt = delegateRoot.mapToItem(null, 0, 0)
                taskBackend.reportIconGeometry(model.cmd, Math.round(pt.x), Math.round(pt.y), Math.round(delegateRoot.width), Math.round(delegateRoot.height))
            }
        }
    }

    function startLaunchBounce() {
        if (delegateRoot.isSystemItem || delegateRoot.isLauncherItem || delegateRoot.isRunning) {
            return
        }
        ripple.play()
        delegateRoot.isLaunching = true
        if (dock.liveAnimationProfile !== 3 && dock.liveLaunchBounceIntensity > 0.01) {
            launchNextHopAnim.stop()
            launchSettleAnim.stop()
            stopLaunchAnim.stop()
            singleJumpAnim.stop()
            attentionBounceAnim.stop()
            bounceSquash.bounceStretch = 1.045
            launchAnim.restart()
        }
    }

    function triggerSingleJump() {
        if (dock.liveAnimationProfile === 3 || dock.liveLaunchBounceIntensity <= 0.01) {
            return
        }
        if (launchAnim.running || launchNextHopAnim.running) {
            return
        }
        launchSettleAnim.stop()
        stopLaunchAnim.stop()
        attentionBounceAnim.stop()
        bounceSquash.bounceStretch = 1.035
        singleJumpAnim.restart()
    }

    function playFocusBounce() {
        triggerSingleJump()
    }

    property bool _tipRefreshScheduled: false

    function scheduleRefreshNameTip() {
        if (_tipRefreshScheduled) {
            return
        }
        _tipRefreshScheduled = true
        Qt.callLater(function() {
            delegateRoot._tipRefreshScheduled = false
            if (mouseArea.containsMouse && !hoverDelay.running && !dock.dockContextMenuOpen && !delegateRoot.reorderDragging) {
                delegateRoot.refreshNameTip()
            }
        })
    }

    function refreshNameTip() {
        if (!mouseArea.containsMouse || dock.dockContextMenuOpen || delegateRoot.reorderDragging) {
            dock.hideDockIconTip()
            return
        }
        if (!isLauncherItem && !isSystemItem && delegateRoot.isRunning && dock.liveShowWindowPreviews && model.cmd) {
            dock.hideDockIconTip()
            dock.showWindowPreview(appIcon, model.cmd, model.name, model.icon)
            return
        }
        if (dock.isWindowPreviewOpen) {
            dock.hideWindowPreviewImmediate()
        }
        var status = ""
        var statusColor = dock.accentIdle
        var hint = ""
        if (!isLauncherItem && !isSystemItem) {
            if (delegateRoot.isFocused) {
                status = "● " + qsTr("Em foco")
                statusColor = dock.accentFocus
            } else if (delegateRoot.isRunning) {
                status = "● " + qsTr("Em execução")
            } else if (isDynamicItem) {
                hint = qsTr("Clique para fixar na doca")
            }
        }
        if (downloadProgressVisible && downloadProgressFileName.length > 0 && isDownloadsSystemItem) {
            const pct = Math.round(downloadProgress * 100)
            dock.showDockIconTip(appIcon, downloadProgressFileName,
                                 qsTr("A transferir… %1%").arg(pct), dock.accentFocus, "")
            return
        }
        dock.showDockIconTip(appIcon, model.name, status, statusColor, hint)
    }

    Item {
        id: visualItem
        x: (delegateRoot.isDynamicItem && !dock.dockLayoutVertical) ? delegateRoot.slotGapPx : 0
        y: (delegateRoot.isDynamicItem && dock.dockLayoutVertical) ? delegateRoot.slotGapPx : 0
        width: (delegateRoot.isDynamicItem && !dock.dockLayoutVertical) ? delegateRoot.slotContentPx : parent.width
        height: (delegateRoot.isDynamicItem && dock.dockLayoutVertical) ? delegateRoot.slotContentPx : parent.height
        z: delegateRoot.reorderDragging ? 10 : 0

        property real entryOpacity: delegateRoot.isGhost ? 0.35 : 1.0
        opacity: delegateRoot.dragWillUnpin ? 0.52 : entryOpacity
        scale: 0.0

        transform: [
            Translate {
                id: reorderPartingTranslate
                x: dock.dockLayoutVertical ? 0 : delegateRoot.reorderShiftPx
                y: dock.dockLayoutVertical ? delegateRoot.reorderShiftPx : 0
                Behavior on x {
                    enabled: dock.draggingPinnedIndex >= 0 && !delegateRoot.reorderDragging && dock.liveAnimationProfile !== 3
                    NumberAnimation { duration: dock.animationDuration(170); easing.type: Easing.OutCubic }
                }
                Behavior on y {
                    enabled: dock.draggingPinnedIndex >= 0 && !delegateRoot.reorderDragging && dock.liveAnimationProfile !== 3
                    NumberAnimation { duration: dock.animationDuration(170); easing.type: Easing.OutCubic }
                }
            },
            Translate {
                id: visualEntrySlide
                x: dock.dockLayoutVertical ? delegateRoot.dynamicEntrySlide : 0
                y: dock.dockLayoutVertical ? 0 : delegateRoot.dynamicEntrySlide
            },
            Scale {
                id: dragLift
                origin.x: visualItem.width / 2
                origin.y: visualItem.height - (12 * dock.liveScaleFactor)
                xScale: delegateRoot.dragWillUnpin ? 0.84 : (delegateRoot.reorderDragging ? 1.14 : (iconDropArea.containsDrag ? 1.10 : 1.0))
                yScale: delegateRoot.dragWillUnpin ? 0.84 : (delegateRoot.reorderDragging ? 1.14 : (iconDropArea.containsDrag ? 1.10 : 1.0))
                Behavior on xScale {
                    NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 1.06 }
                }
                Behavior on yScale {
                    NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 1.06 }
                }
            }
        ]

        Behavior on opacity {
            enabled: !delegateRoot.isGhost && !delegateRoot.reorderDragging
                     && (!delegateRoot.isDynamicItem || (delegateRoot.slotProgress >= 0.99 && !delegateRoot.scheduledRemove && !dynamicEntryAnim.running && !exitAnim.running))
            NumberAnimation { duration: 280; easing.type: Easing.OutCubic }
        }

        property bool _awaitingStartupReveal: false

        Connections {
            target: dock
            enabled: visualItem._awaitingStartupReveal
            function onStartupRevealTriggered() {
                visualItem._awaitingStartupReveal = false
                var centerX = Math.max(1, dock.baseRowWidth * 0.5)
                var distSlots = Math.abs(delegateRoot.myLogicalCenter - centerX) / Math.max(1, dock.baseStride)
                startupIconDelay.duration = Math.min(110, Math.round(distSlots * 14))
                startupIconEntryAnim.start()
            }
        }

        Component.onCompleted: {
            if (delegateRoot.isDynamicItem) {
                delegateRoot.dynamicEntrySlide = delegateRoot.dynamicEntrySlideStartPx
                visualItem.scale = 0.42
                visualItem.opacity = 0.0
                if (delegateRoot.scheduledRemove) {
                    delegateRoot.startDynamicExitNow()
                } else {
                    Qt.callLater(delegateRoot.startDynamicEntryNow)
                }
            } else if (!dock.startupRevealStarted && dock.liveAnimationProfile !== 3) {
                visualItem.scale = 0.84
                visualItem.opacity = 0.0
                visualItem._awaitingStartupReveal = true
            } else if (dock.liveAnimationProfile === 3) {
                visualItem.scale = 1.0
                visualItem.opacity = visualItem.entryOpacity
            } else {
                entryAnim.start()
            }
        }

        SequentialAnimation {
            id: startupIconEntryAnim
            PauseAnimation {
                id: startupIconDelay
                duration: 0
            }
            ParallelAnimation {
                NumberAnimation {
                    target: visualItem
                    property: "scale"
                    from: 0.84
                    to: 1.0
                    duration: 500
                    easing.type: Easing.Bezier
                    easing.bezierCurve: [0.16, 1.0, 0.30, 1.0, 1.0, 1.0]
                }
                NumberAnimation {
                    target: visualItem
                    property: "opacity"
                    from: 0.0
                    to: visualItem.entryOpacity
                    duration: 320
                    easing.type: Easing.OutCubic
                }
            }
        }

        ParallelAnimation {
            id: entryAnim
            NumberAnimation {
                target: visualItem
                property: "scale"
                from: 0.0
                to: 1.0
                duration: 420
                easing.type: Easing.OutBack
                easing.overshoot: 1.3
            }
            NumberAnimation {
                target: visualItem
                property: "opacity"
                from: 0.0
                to: visualItem.entryOpacity
                duration: 280
                easing.type: Easing.OutCubic
            }
        }

        ParallelAnimation {
            id: dynamicEntryAnim
            NumberAnimation {
                target: delegateRoot
                property: "slotProgress"
                to: 1.0
                duration: dock.animationDuration(DockConstants.dockSlotOpenDurationMs)
                easing.type: Easing.Bezier
                easing.bezierCurve: DockConstants.dockSlotOpenBezier
            }
            SequentialAnimation {
                PauseAnimation { duration: Math.round(dock.animationDuration(45)) }
                ParallelAnimation {
                    NumberAnimation {
                        target: visualItem
                        property: "scale"
                        to: 1.0
                        duration: dock.animationDuration(315)
                        easing.type: Easing.Bezier
                        easing.bezierCurve: DockConstants.dockSlotOpenBezier
                    }
                    NumberAnimation {
                        target: delegateRoot
                        property: "dynamicEntrySlide"
                        to: 0.0
                        duration: dock.animationDuration(315)
                        easing.type: Easing.Bezier
                        easing.bezierCurve: DockConstants.dockSlotOpenBezier
                    }
                    NumberAnimation {
                        target: visualItem
                        property: "opacity"
                        to: visualItem.entryOpacity
                        duration: dock.animationDuration(240)
                        easing.type: Easing.OutCubic
                    }
                }
            }
            onFinished: {
                Qt.callLater(delegateRoot.syncWaylandGeometry)
            }
        }

        ParallelAnimation {
            id: exitAnim
            onFinished: {
                if (delegateRoot.scheduledRemove && model.removing === true) {
                    dock.finalizeDynamicRemove(model.cmd)
                }
            }
            NumberAnimation {
                target: delegateRoot
                property: "slotProgress"
                to: 0.0
                duration: dock.animationDuration(DockConstants.dockSlotCloseDurationMs)
                easing.type: Easing.Bezier
                easing.bezierCurve: DockConstants.dockSlotCloseBezier
            }
            NumberAnimation {
                target: visualItem
                property: "scale"
                to: 0.42
                duration: dock.animationDuration(260)
                easing.type: Easing.Bezier
                easing.bezierCurve: DockConstants.dockSlotCloseBezier
            }
            NumberAnimation {
                target: delegateRoot
                property: "dynamicEntrySlide"
                to: delegateRoot.dynamicEntrySlideStartPx
                duration: dock.animationDuration(260)
                easing.type: Easing.Bezier
                easing.bezierCurve: DockConstants.dockSlotCloseBezier
            }
            NumberAnimation {
                target: visualItem
                property: "opacity"
                to: 0.0
                duration: dock.animationDuration(220)
                easing.type: Easing.OutCubic
            }
        }

        Drag.active: delegateRoot.reorderDragging
        Drag.source: delegateRoot
        Drag.keys: ["appItemDrag"]
        Drag.hotSpot.x: width / 2
        Drag.hotSpot.y: height / 2

        Timer {
            id: hoverDelay
            interval: 200
            running: mouseArea.containsMouse && !dock.dockContextMenuOpen && !delegateRoot.reorderDragging
            repeat: false
            onTriggered: delegateRoot.refreshNameTip()
        }

        // Divisor visual quando o item é um Separador adicionado pelo usuário
        Rectangle {
            visible: delegateRoot.isSeparatorItem
            anchors.centerIn: parent
            width: dock.dockLayoutVertical ? Math.round(delegateRoot.targetIconSize * 0.62) : Math.max(2, Math.round(2 * dock.liveScaleFactor))
            height: dock.dockLayoutVertical ? Math.max(2, Math.round(2 * dock.liveScaleFactor)) : Math.round(delegateRoot.targetIconSize * 0.62)
            radius: 1
            color: dock.themeSeparator
            opacity: 0.85
        }

        // Renderização nativa em resolução física com mipmap trilinear na GPU (sem cintilação na onda).
        Image {
            id: appIcon
            visible: !delegateRoot.isSeparatorItem
            readonly property string rawIconSource: delegateRoot.showDownloadFileIcon
                ? delegateRoot.downloadProgressIcon
                : (delegateRoot.isTrashSystemItem
                   ? (taskBackend.trashIsEmpty ? "user-trash" : "user-trash-full")
                   : (model.icon ? String(model.icon) : ""))
            // Com liveAutoThemeByActiveApp ativo, evita re-rasterizar o ícone em CPU a cada troca de foco.
            readonly property string monoHex: dock.liveMonochromeIcons
                ? String((delegateRoot.isFocused && !dock.liveAutoThemeByActiveApp) ? dock.accentFocus : dock.themeTextPrimary)
                : ""
            readonly property real iconDpr: Math.round(Math.max(1.0, Screen.devicePixelRatio) * 100) / 100
            source: rawIconSource.length > 0
                ? ("image://dockicon/" + encodeURIComponent(rawIconSource)
                   + "?v=" + taskBackend.iconThemeRevision
                   + "&dpr=" + iconDpr
                   + (monoHex.length > 0 ? ("&mono=" + encodeURIComponent(monoHex)) : ""))
                : ""
            // Teto inteiro garante scale <= 1.0 no pico (evita upscale borrado) sem re-rasterizar na onda.
            property real maxVisualSize: Math.ceil(
                Math.max(dock.liveMinIconSize, dock.liveMaxIconSize) * dock.liveScaleFactor * dock.axisFitFactor)
            readonly property int maxPhysicalSize: Math.max(
                32, Math.min(512, Math.ceil(maxVisualSize * Math.max(1.0, Screen.devicePixelRatio))))
            sourceSize: Qt.size(maxPhysicalSize, maxPhysicalSize)
            width: maxVisualSize
            height: maxVisualSize
            scale: delegateRoot.targetIconSize / maxVisualSize
            fillMode: Image.PreserveAspectFit
            mipmap: true
            smooth: true
            antialiasing: true
            cache: true
            transformOrigin: dock.liveDockEdge === 1 ? Item.Top
                             : dock.liveDockEdge === 2 ? Item.Left
                             : dock.liveDockEdge === 3 ? Item.Right
                             : Item.Bottom
            // Eixo da onda 100% subpixel (sem Math.round) para eliminar saltos dente-de-serra em escalas fracionárias (ex.: 2.25x).
            x: dock.dockLayoutVertical
               ? (dock.liveDockEdge === 2 ? Math.round(10 * dock.liveScaleFactor) : Math.round(parent.width - maxVisualSize - 10 * dock.liveScaleFactor))
               : ((parent.width - maxVisualSize) * 0.5)
            y: dock.dockLayoutVertical
               ? ((parent.height - maxVisualSize) * 0.5)
               : (dock.liveDockEdge === 1 ? Math.round(10 * dock.liveScaleFactor) : Math.round(parent.height - maxVisualSize - 10 * dock.liveScaleFactor))

            // Bloco squircle discreto atrás de cada ícone no estilo Hyprland (z: -2, sem interceptar cliques)
            Rectangle {
                id: hyprIconTile
                z: -2
                opacity: (dock.liveBg3dStyle === 5 && !dock.isTaskbarMode && !delegateRoot.isGhost) ? 1.0 : 0.0
                visible: opacity > 0.005
                Behavior on opacity {
                    enabled: dock.presetTransitionActive && dock.liveAnimationProfile !== 3
                    NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                }
                anchors.centerIn: parent
                width: Math.round(parent.width * 1.12)
                height: Math.round(parent.height * 1.12)
                radius: Math.max(8, Math.round(width * 0.24))
                readonly property bool wallTint: dock.liveHyprWallpaperTint && Boolean(dock.hyprWallpaperColors)
                color: wallTint
                       ? (delegateRoot.isFocused
                          ? dock.hyprWallpaperColors.tileFocus
                          : (mouseArea.containsMouse ? dock.hyprWallpaperColors.tileHover : dock.hyprWallpaperColors.tileFill))
                       : (delegateRoot.isFocused
                          ? Qt.rgba(1, 1, 1, 0.10)
                          : (mouseArea.containsMouse ? Qt.rgba(1, 1, 1, 0.075) : Qt.rgba(1, 1, 1, 0.045)))
                border.width: 1
                border.color: wallTint
                              ? (delegateRoot.isFocused ? dock.hyprWallpaperColors.tileBorderFocus : dock.hyprWallpaperColors.tileBorder)
                              : (delegateRoot.isFocused ? Qt.rgba(1, 1, 1, 0.15) : Qt.rgba(1, 1, 1, 0.05))
                antialiasing: true
            }

            // Sombra de contato macOS (sutil em repouso sobre o vidro, aprofunda ao arrastar e suaviza no pulo).
            Item {
                id: iconContactShadow
                z: -1
                readonly property real bounceLiftRatio: Math.min(
                    1.0,
                    Math.hypot(bounceTranslate.x, bounceTranslate.y) / Math.max(1.0, appIcon.macBounceDistance)
                )
                readonly property real restOpacity: Math.max(0.0, Math.min(0.28, 0.24 * dock.liveShadowStrength))
                                                    * Math.max(0.18, 1.0 - bounceLiftRatio * 0.78)
                readonly property real targetOpacity: delegateRoot.isGhost
                    ? 0.0
                    : (delegateRoot.reorderDragging ? 0.44 : restOpacity)

                visible: opacity > 0.005
                opacity: targetOpacity
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: delegateRoot.reorderDragging
                    ? -Math.round(8 * dock.liveScaleFactor)
                    : -Math.round(3 * dock.liveScaleFactor)
                width: Math.round(parent.width * (delegateRoot.reorderDragging ? 0.76 : 0.68))
                height: Math.max(5, Math.round(parent.height * (delegateRoot.reorderDragging ? 0.14 : 0.10)))
                scale: delegateRoot.reorderDragging
                    ? (1.0 + Math.min(0.25, Math.max(Math.abs(visualItem.x), Math.abs(visualItem.y)) / Math.max(1, dock.baseStride)))
                    : (1.0 - bounceLiftRatio * 0.14)

                Behavior on opacity {
                    NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                }
                Behavior on scale {
                    NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                }
                Behavior on anchors.bottomMargin {
                    NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                }

                // Halo externo difuso
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width * 1.18
                    height: parent.height * 1.35
                    radius: height / 2
                    color: "#000000"
                    opacity: 0.32
                }
                // Núcleo da sombra de contato
                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: "#000000"
                    opacity: 0.68
                }
            }

            readonly property real macBounceDistance: 24 * dock.liveScaleFactor * dock.liveLaunchBounceIntensity

            readonly property real targetBounceX: {
                if (dock.liveDockEdge === 2) return macBounceDistance
                if (dock.liveDockEdge === 3) return -macBounceDistance
                return 0
            }

            readonly property real targetBounceY: {
                if (dock.dockLayoutVertical) return 0
                if (dock.liveDockEdge === 1) return macBounceDistance
                return -macBounceDistance
            }

            transform: [
                Scale {
                    id: bounceSquash
                    property real bounceStretch: 1.0
                    origin.x: dock.dockLayoutVertical
                        ? (dock.liveDockEdge === 2 ? 0 : appIcon.width)
                        : (appIcon.width * 0.5)
                    origin.y: dock.dockLayoutVertical
                        ? (appIcon.height * 0.5)
                        : (dock.liveDockEdge === 1 ? 0 : appIcon.height)
                    xScale: dock.dockLayoutVertical ? bounceStretch : (1.0 / Math.max(0.85, bounceStretch))
                    yScale: dock.dockLayoutVertical ? (1.0 / Math.max(0.85, bounceStretch)) : bounceStretch
                },
                Translate {
                    id: bounceTranslate
                    x: 0
                    y: 0
                }
            ]

            // Pulo único balístico (foco/drop): parábola OutQuad/InQuad + compressão e micro-rebote no pouso.
            SequentialAnimation {
                id: singleJumpAnim
                ParallelAnimation {
                    NumberAnimation {
                        target: bounceTranslate
                        property: "x"
                        to: appIcon.targetBounceX * 0.55
                        duration: dock.animationDuration(185)
                        easing.type: Easing.OutQuad
                    }
                    NumberAnimation {
                        target: bounceTranslate
                        property: "y"
                        to: appIcon.targetBounceY * 0.55
                        duration: dock.animationDuration(185)
                        easing.type: Easing.OutQuad
                    }
                    NumberAnimation {
                        target: bounceSquash
                        property: "bounceStretch"
                        to: 1.0
                        duration: dock.animationDuration(140)
                        easing.type: Easing.OutCubic
                    }
                }
                ParallelAnimation {
                    NumberAnimation {
                        target: bounceTranslate
                        property: "x"
                        to: 0
                        duration: dock.animationDuration(180)
                        easing.type: Easing.InQuad
                    }
                    NumberAnimation {
                        target: bounceTranslate
                        property: "y"
                        to: 0
                        duration: dock.animationDuration(180)
                        easing.type: Easing.InQuad
                    }
                }
                NumberAnimation {
                    target: bounceSquash
                    property: "bounceStretch"
                    to: 0.96
                    duration: dock.animationDuration(55)
                    easing.type: Easing.OutQuad
                }
                ParallelAnimation {
                    NumberAnimation {
                        target: bounceTranslate
                        property: "x"
                        to: appIcon.targetBounceX * 0.10
                        duration: dock.animationDuration(85)
                        easing.type: Easing.OutQuad
                    }
                    NumberAnimation {
                        target: bounceTranslate
                        property: "y"
                        to: appIcon.targetBounceY * 0.10
                        duration: dock.animationDuration(85)
                        easing.type: Easing.OutQuad
                    }
                    NumberAnimation {
                        target: bounceSquash
                        property: "bounceStretch"
                        to: 1.0
                        duration: dock.animationDuration(85)
                        easing.type: Easing.OutCubic
                    }
                }
                ParallelAnimation {
                    NumberAnimation {
                        target: bounceTranslate
                        property: "x"
                        to: 0
                        duration: dock.animationDuration(90)
                        easing.type: Easing.InQuad
                    }
                    NumberAnimation {
                        target: bounceTranslate
                        property: "y"
                        to: 0
                        duration: dock.animationDuration(90)
                        easing.type: Easing.InQuad
                    }
                }
            }

            // Salto de abertura estilo macOS Tahoe: 1 ciclo completo por vez, nunca interrompido no ar.
            SequentialAnimation {
                id: launchAnim
                loops: 1

                ParallelAnimation {
                    NumberAnimation {
                        target: bounceTranslate
                        property: "x"
                        to: appIcon.targetBounceX
                        duration: dock.animationDuration(270)
                        easing.type: Easing.OutQuad
                    }
                    NumberAnimation {
                        target: bounceTranslate
                        property: "y"
                        to: appIcon.targetBounceY
                        duration: dock.animationDuration(270)
                        easing.type: Easing.OutQuad
                    }
                    NumberAnimation {
                        target: bounceSquash
                        property: "bounceStretch"
                        to: 1.0
                        duration: dock.animationDuration(210)
                        easing.type: Easing.OutCubic
                    }
                }

                ParallelAnimation {
                    NumberAnimation {
                        target: bounceTranslate
                        property: "x"
                        to: 0
                        duration: dock.animationDuration(260)
                        easing.type: Easing.InQuad
                    }
                    NumberAnimation {
                        target: bounceTranslate
                        property: "y"
                        to: 0
                        duration: dock.animationDuration(260)
                        easing.type: Easing.InQuad
                    }
                }

                NumberAnimation {
                    target: bounceSquash
                    property: "bounceStretch"
                    to: 0.945
                    duration: dock.animationDuration(65)
                    easing.type: Easing.OutQuad
                }

                onFinished: {
                    if (delegateRoot.isLaunching && !delegateRoot.reorderDragging
                            && dock.liveAnimationProfile !== 3 && dock.liveLaunchBounceIntensity > 0.01) {
                        launchNextHopAnim.start()
                    } else if (!delegateRoot.reorderDragging) {
                        launchSettleAnim.start()
                    } else {
                        stopLaunchAnim.start()
                    }
                }
            }

            SequentialAnimation {
                id: launchNextHopAnim
                NumberAnimation {
                    target: bounceSquash
                    property: "bounceStretch"
                    to: 1.045
                    duration: dock.animationDuration(75)
                    easing.type: Easing.OutCubic
                }
                PauseAnimation { duration: dock.animationDuration(55) }
                onFinished: {
                    if (delegateRoot.isLaunching && !delegateRoot.reorderDragging
                            && dock.liveAnimationProfile !== 3 && dock.liveLaunchBounceIntensity > 0.01) {
                        launchAnim.start()
                    } else if (!delegateRoot.reorderDragging) {
                        launchSettleAnim.start()
                    } else {
                        stopLaunchAnim.start()
                    }
                }
            }

            // Acomodação elástica amortecida ao finalizar o lançamento.
            SequentialAnimation {
                id: launchSettleAnim
                ParallelAnimation {
                    NumberAnimation {
                        target: bounceTranslate
                        property: "x"
                        to: appIcon.targetBounceX * 0.18
                        duration: dock.animationDuration(115)
                        easing.type: Easing.OutQuad
                    }
                    NumberAnimation {
                        target: bounceTranslate
                        property: "y"
                        to: appIcon.targetBounceY * 0.18
                        duration: dock.animationDuration(115)
                        easing.type: Easing.OutQuad
                    }
                    NumberAnimation {
                        target: bounceSquash
                        property: "bounceStretch"
                        to: 1.015
                        duration: dock.animationDuration(115)
                        easing.type: Easing.OutCubic
                    }
                }
                ParallelAnimation {
                    NumberAnimation {
                        target: bounceTranslate
                        property: "x"
                        to: 0
                        duration: dock.animationDuration(120)
                        easing.type: Easing.InQuad
                    }
                    NumberAnimation {
                        target: bounceTranslate
                        property: "y"
                        to: 0
                        duration: dock.animationDuration(120)
                        easing.type: Easing.InQuad
                    }
                    NumberAnimation {
                        target: bounceSquash
                        property: "bounceStretch"
                        to: 1.0
                        duration: dock.animationDuration(120)
                        easing.type: Easing.OutCubic
                    }
                }
            }

            SequentialAnimation {
                id: stopLaunchAnim
                ParallelAnimation {
                    NumberAnimation {
                        target: bounceTranslate
                        property: "x"
                        to: 0
                        duration: dock.animationDuration(180)
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation {
                        target: bounceTranslate
                        property: "y"
                        to: 0
                        duration: dock.animationDuration(180)
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation {
                        target: bounceSquash
                        property: "bounceStretch"
                        to: 1.0
                        duration: dock.animationDuration(180)
                        easing.type: Easing.OutCubic
                    }
                }
            }

            Timer {
                id: attentionBounceTimer
                interval: 2100
                repeat: true
                running: delegateRoot.isDemandingAttention
                         && !delegateRoot.isFocused
                         && !delegateRoot.isLaunching
                         && !delegateRoot.reorderDragging
                         && dock.liveAnimationProfile !== 3
                         && dock.liveLaunchBounceIntensity > 0.01
                onRunningChanged: {
                    if (running && !launchAnim.running && !launchNextHopAnim.running
                            && !launchSettleAnim.running && !singleJumpAnim.running) {
                        attentionBounceAnim.restart()
                    }
                }
                onTriggered: {
                    if (!launchAnim.running && !launchNextHopAnim.running
                            && !launchSettleAnim.running && !singleJumpAnim.running && !attentionBounceAnim.running) {
                        attentionBounceAnim.restart()
                    }
                }
            }

            // Salto discreto estilo macOS quando o app sinaliza state_demands_attention.
            SequentialAnimation {
                id: attentionBounceAnim
                loops: 1
                ParallelAnimation {
                    NumberAnimation {
                        target: bounceTranslate
                        property: "x"
                        to: appIcon.targetBounceX * 0.55
                        duration: dock.animationDuration(210)
                        easing.type: Easing.OutQuad
                    }
                    NumberAnimation {
                        target: bounceTranslate
                        property: "y"
                        to: appIcon.targetBounceY * 0.55
                        duration: dock.animationDuration(210)
                        easing.type: Easing.OutQuad
                    }
                }
                ParallelAnimation {
                    NumberAnimation {
                        target: bounceTranslate
                        property: "x"
                        to: 0
                        duration: dock.animationDuration(205)
                        easing.type: Easing.InQuad
                    }
                    NumberAnimation {
                        target: bounceTranslate
                        property: "y"
                        to: 0
                        duration: dock.animationDuration(205)
                        easing.type: Easing.InQuad
                    }
                }
                ParallelAnimation {
                    NumberAnimation {
                        target: bounceTranslate
                        property: "x"
                        to: appIcon.targetBounceX * 0.12
                        duration: dock.animationDuration(90)
                        easing.type: Easing.OutQuad
                    }
                    NumberAnimation {
                        target: bounceTranslate
                        property: "y"
                        to: appIcon.targetBounceY * 0.12
                        duration: dock.animationDuration(90)
                        easing.type: Easing.OutQuad
                    }
                }
                ParallelAnimation {
                    NumberAnimation {
                        target: bounceTranslate
                        property: "x"
                        to: 0
                        duration: dock.animationDuration(95)
                        easing.type: Easing.InQuad
                    }
                    NumberAnimation {
                        target: bounceTranslate
                        property: "y"
                        to: 0
                        duration: dock.animationDuration(95)
                        easing.type: Easing.InQuad
                    }
                }
            }

            // Contador de múltiplas janelas (ancorado dentro do appIcon para acompanhar escala da onda e bounce)
            Rectangle {
                visible: delegateRoot.windowCount >= 2 && dock.liveBehaviorWindowOverviewOnRefocus
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.leftMargin: Math.round(parent.width * 0.02)
                anchors.bottomMargin: Math.round(parent.height * 0.02)
                readonly property real badgeH: Math.max(15, Math.round(parent.height * 0.27))
                width: Math.max(badgeH, winCountLabel.implicitWidth + Math.round(badgeH * 0.5))
                height: badgeH
                radius: badgeH / 2
                color: "#455A64"
                border.color: Qt.rgba(1, 1, 1, 0.45)
                border.width: 1
                z: 5

                Text {
                    id: winCountLabel
                    anchors.centerIn: parent
                    text: String(delegateRoot.windowCount)
                    color: "white"
                    font.pixelSize: Math.max(9, Math.round(parent.badgeH * 0.58))
                    font.bold: true
                }
            }

            // Badge estilo macOS colado ao canto superior direito do ícone (acompanha zoom da onda e bounce!)
            Rectangle {
                id: appNotificationBadge
                visible: delegateRoot.effectiveBadgeText.length > 0 && !delegateRoot.isTrashSystemItem
                readonly property real badgeH: Math.max(16, Math.round(parent.height * 0.30))
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.rightMargin: -Math.round(badgeH * 0.12)
                anchors.topMargin: -Math.round(badgeH * 0.12)
                width: Math.max(badgeH, badgeLabel.implicitWidth + Math.round(badgeH * 0.55))
                height: badgeH
                radius: badgeH / 2
                color: (appRule && appRule.badgeColor) ? appRule.badgeColor : "#FF3B30"
                border.color: Qt.rgba(1, 1, 1, 0.40)
                border.width: 1
                z: 6
                scale: visible ? 1.0 : 0.6
                Behavior on scale {
                    enabled: dock.liveAnimationProfile !== 3
                    NumberAnimation { duration: 170; easing.type: Easing.OutBack }
                }

                Text {
                    id: badgeLabel
                    anchors.centerIn: parent
                    text: delegateRoot.effectiveBadgeText
                    color: "white"
                    font.pixelSize: Math.max(9, Math.round(parent.badgeH * 0.58))
                    font.bold: true
                }
            }

            // Contador de itens na Lixeira (também dentro do appIcon para alinhar perfeitamente)
            Rectangle {
                id: trashBadge
                visible: delegateRoot.isTrashSystemItem && taskBackend.trashCount > 0 && (!appRule || !appRule.badgeText)
                readonly property real badgeH: Math.max(16, Math.round(parent.height * 0.28))
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.rightMargin: Math.round(parent.width * 0.02)
                anchors.topMargin: Math.round(parent.height * 0.02)
                width: Math.max(badgeH, trashBadgeLabel.implicitWidth + Math.round(badgeH * 0.5))
                height: badgeH
                radius: badgeH / 2
                color: dock.accentFocus
                border.color: Qt.rgba(1, 1, 1, 0.45)
                border.width: 1
                z: 5

                Text {
                    id: trashBadgeLabel
                    anchors.centerIn: parent
                    text: String(taskBackend.trashCount)
                    color: "white"
                    font.pixelSize: Math.max(9, Math.round(parent.badgeH * 0.58))
                    font.bold: true
                }
            }
        }

        Rectangle {
            id: activeIndicator
            readonly property real edgePad: Math.round(2 * dock.liveScaleFactor)
            x: dock.liveDockEdge === 2 ? edgePad
               : dock.liveDockEdge === 3 ? (parent.width - width - edgePad)
               : ((parent.width - width) * 0.5)
            y: dock.liveDockEdge === 1 ? edgePad
               : dock.liveDockEdge === 0 ? (parent.height - height - edgePad)
               : ((parent.height - height) * 0.5)
            width: {
                const scale = dock.liveIndicatorScale
                if (dock.dockLayoutVertical) {
                    if (dock.liveIndicatorStyle === 1) return (2 * dock.liveScaleFactor) * scale
                    if (dock.liveIndicatorStyle === 2) return (6 * dock.liveScaleFactor) * scale
                    if (dock.liveIndicatorStyle === 3) return (1.5 * dock.liveScaleFactor) * scale
                    return (delegateRoot.isFocused ? 4 : 6) * dock.liveScaleFactor * scale
                }
                if (dock.liveIndicatorStyle === 1) return (22 * dock.liveScaleFactor) * scale
                if (dock.liveIndicatorStyle === 2) return (26 * dock.liveScaleFactor) * scale
                if (dock.liveIndicatorStyle === 3) return (30 * dock.liveScaleFactor) * scale
                return (delegateRoot.isFocused ? 18 : 6) * dock.liveScaleFactor * scale
            }
            height: {
                const scale = dock.liveIndicatorScale
                if (dock.dockLayoutVertical) {
                    if (dock.liveIndicatorStyle === 1) return (22 * dock.liveScaleFactor) * scale
                    if (dock.liveIndicatorStyle === 2) return (26 * dock.liveScaleFactor) * scale
                    if (dock.liveIndicatorStyle === 3) return (30 * dock.liveScaleFactor) * scale
                    return (delegateRoot.isFocused ? 18 : 6) * dock.liveScaleFactor * scale
                }
                if (dock.liveIndicatorStyle === 1) return (2 * dock.liveScaleFactor) * scale
                if (dock.liveIndicatorStyle === 2) return (6 * dock.liveScaleFactor) * scale
                if (dock.liveIndicatorStyle === 3) return (1.5 * dock.liveScaleFactor) * scale
                return (delegateRoot.isFocused ? 4 : 6) * dock.liveScaleFactor * scale
            }
            radius: Math.max(1, Math.min(width, height) / 2)
            color: delegateRoot.isDemandingAttention
                   ? "#FFAB40"
                   : (delegateRoot.isFocused
                      ? (appRule.indicatorColorFocused ? appRule.indicatorColorFocused : dock.accentFocus)
                      : (appRule.indicatorColor ? appRule.indicatorColor : dock.accentIdle))
            property real pulseScale: 1.0
            property real pulseAlpha: 1.0
            readonly property bool pulseActive: dock.liveIndicatorStyle === 4
                                                && dock.visible
                                                && !dock.dockRetracted
                                                && delegateRoot.isRunning
                                                && delegateRoot.isFocused
                                                && !delegateRoot.isDemandingAttention
                                                && dock.liveAnimationProfile !== 3

            opacity: delegateRoot.isRunning ? pulseAlpha : 0.0
            scale: delegateRoot.isDemandingAttention
                   ? 1.25
                   : (pulseActive ? pulseScale : 1.0)

            SequentialAnimation {
                id: indicatorPulseAnim
                running: activeIndicator.pulseActive
                loops: Animation.Infinite
                onRunningChanged: {
                    if (!running) {
                        activeIndicator.pulseScale = 1.0
                        activeIndicator.pulseAlpha = 1.0
                    }
                }
                ParallelAnimation {
                    NumberAnimation { target: activeIndicator; property: "pulseScale"; to: 1.24; duration: 750; easing.type: Easing.InOutSine }
                    NumberAnimation { target: activeIndicator; property: "pulseAlpha"; to: 0.65; duration: 750; easing.type: Easing.InOutSine }
                }
                ParallelAnimation {
                    NumberAnimation { target: activeIndicator; property: "pulseScale"; to: 1.0; duration: 750; easing.type: Easing.InOutSine }
                    NumberAnimation { target: activeIndicator; property: "pulseAlpha"; to: 1.0; duration: 750; easing.type: Easing.InOutSine }
                }
            }

            Behavior on width  { NumberAnimation { duration: 280; easing.type: Easing.OutBack } }
            Behavior on height { NumberAnimation { duration: 280; easing.type: Easing.OutBack } }
            Behavior on opacity { enabled: !activeIndicator.pulseActive; NumberAnimation { duration: 200; easing.type: Easing.InOutQuad } }
            Behavior on color  { ColorAnimation  { duration: 280 } }
        }

        // Ripple de confirmação de clique — expande e desaparece ao lançar um app
        Rectangle {
            id: ripple
            anchors.horizontalCenter: appIcon.horizontalCenter
            anchors.verticalCenter: appIcon.verticalCenter
            width: Math.round(appIcon.width * 1.1)
            height: width
            radius: width / 2
            color: "transparent"
            border.color: Qt.rgba(1, 1, 1, 0.55)
            border.width: Math.max(1, Math.round(1.5 * dock.liveScaleFactor))
            scale: 0.0
            opacity: 0.0
            visible: opacity > 0.01
            z: 8

            function play() {
                rippleScaleAnim.restart()
                rippleOpacityAnim.restart()
            }

            NumberAnimation {
                id: rippleScaleAnim
                target: ripple
                property: "scale"
                from: 0.4
                to: 1.5
                duration: 480
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                id: rippleOpacityAnim
                target: ripple
                property: "opacity"
                from: 0.7
                to: 0.0
                duration: 480
                easing.type: Easing.OutCubic
            }
        }

        // Anel de destaque ao arrastar arquivos por cima de qualquer ícone da dock
        Rectangle {
            id: fileDropRing
            anchors.centerIn: appIcon
            width: visible ? Math.round(appIcon.width * appIcon.scale * 1.16) : 0
            height: width
            radius: Math.round(14 * dock.liveScaleFactor)
            color: delegateRoot.isTrashSystemItem
                   ? Qt.rgba(0.94, 0.27, 0.27, 0.20)
                   : Qt.rgba(dock.accentFocus.r, dock.accentFocus.g, dock.accentFocus.b, 0.18)
            border.color: delegateRoot.isTrashSystemItem ? "#FF6B6B" : dock.accentFocus
            border.width: 2
            opacity: iconDropArea.containsDrag ? 1.0 : 0.0
            visible: opacity > 0.01
            z: 9
            Behavior on opacity { NumberAnimation { duration: 120 } }
        }

        // Pill flutuante ao arrastar um ícone fixado para fora da dock (desafixar estilo macOS)
        Rectangle {
            visible: delegateRoot.dragWillUnpin
            anchors.centerIn: appIcon
            width: unpinHintText.implicitWidth + 16
            height: Math.round(22 * dock.liveScaleFactor)
            radius: height / 2
            color: "#EBDC2626"
            border.color: "#99FFFFFF"
            border.width: 1
            z: 15

            Text {
                id: unpinHintText
                anchors.centerIn: parent
                text: qsTr("Solte para remover")
                color: "#FFFFFF"
                font.pixelSize: 10.5 * dock.liveScaleFactor
                font.bold: true
            }
        }

        DropArea {
            id: iconDropArea
            anchors.fill: parent
            enabled: !delegateRoot.isLauncherItem && !delegateRoot.isGhost
            keys: ["text/uri-list", "text/plain"]
            onEntered: function(drag) {
                if (!delegateRoot.isTrashSystemItem) {
                    var ks = drag.keys || []
                    if (ks.indexOf("text/x-plasmoidservicename") >= 0
                            || ks.indexOf("text/x-plasma-widget") >= 0
                            || ks.indexOf("application/x-desktop") >= 0) {
                        drag.accepted = false
                        return
                    }
                    if (drag.hasUrls && drag.urls.length > 0) {
                        var allDesktop = true
                        var allDirs = true
                        for (var i = 0; i < drag.urls.length; ++i) {
                            var rawUrl = drag.urls[i].toString()
                            var u = rawUrl.toLowerCase()
                            if (!u.endsWith(".desktop") && u.indexOf("org.kde.plasma.") < 0) {
                                allDesktop = false
                            }
                            if (!taskBackend.isLocalDirectory(rawUrl)) {
                                allDirs = false
                            }
                        }
                        if (allDesktop || (allDirs && delegateRoot.isSystemItem)) {
                            drag.accepted = false
                            return
                        }
                    }
                }
                drag.acceptProposedAction()
                dock.dockRetracted = false
                dock.dockAutoHideLatched = false
                dock.applyDockRetractedState()
            }
            onDropped: function(drop) {
                var list = []
                if (drop.hasUrls) {
                    for (var i = 0; i < drop.urls.length; ++i) {
                        list.push(drop.urls[i].toString())
                    }
                } else if (drop.hasText && drop.text) {
                    var t = String(drop.text).trim()
                    if (t.length > 0) {
                        list.push(t)
                    }
                }
                if (list.length === 0) {
                    return
                }
                if (delegateRoot.isTrashSystemItem) {
                    taskBackend.moveToTrash(list)
                } else if (model.cmd) {
                    ripple.play()
                    delegateRoot.triggerSingleJump()
                    taskBackend.launchAppWithUrls(model.cmd, list)
                }
                drop.accept()
            }
        }

        Item {
            id: progressBarRoot
            visible: downloadProgressVisible
            z: 6
            anchors.horizontalCenter: appIcon.horizontalCenter
            anchors.bottom: appIcon.bottom
            anchors.bottomMargin: 1 * dock.liveScaleFactor
            width: visible ? Math.round(appIcon.width * appIcon.scale * 0.84) : 0
            height: Math.max(2, Math.round(3 * dock.liveScaleFactor))

            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: "#55000000"
            }
            Rectangle {
                height: parent.height
                width: Math.max(0, Math.round(parent.width * downloadProgress))
                radius: height / 2
                color: downloadProgressColor

                Behavior on width {
                    enabled: !dock.waveBlurAnimating
                    NumberAnimation {
                        duration: dock.animationDuration(120)
                        easing.type: Easing.OutCubic
                    }
                }
            }
        }
    }

    // MouseArea fora do visualItem: arrastar o filho a partir daqui funciona no Wayland.
    MouseArea {
        id: mouseArea
        z: 100
        readonly property real waveHitOverflowPx: Math.max(
            0,
            delegateRoot.targetIconSize - (dock.dockLayoutVertical ? delegateRoot.width : delegateRoot.height) + (10 * dock.liveScaleFactor)
        )
        anchors.fill: parent
        anchors.topMargin: dock.dockLayoutVertical ? (-dock.baseSpacing / 2) : (dock.liveDockEdge === 1 ? -40 : -waveHitOverflowPx)
        anchors.bottomMargin: dock.dockLayoutVertical ? (-dock.baseSpacing / 2) : (dock.liveDockEdge === 1 ? -waveHitOverflowPx : -40)
        anchors.leftMargin: dock.dockLayoutVertical ? (dock.liveDockEdge === 2 ? -40 : -waveHitOverflowPx) : (-dock.baseSpacing / 2)
        anchors.rightMargin: dock.dockLayoutVertical ? (dock.liveDockEdge === 2 ? -waveHitOverflowPx : -40) : (-dock.baseSpacing / 2)
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        propagateComposedEvents: false

        readonly property real reorderDragThreshold: Math.max(8, Math.round(14 * dock.liveScaleFactor))
        readonly property real unpinPullThreshold: Math.round(82 * dock.liveScaleFactor)
        property bool suppressNextClick: false
        property int reorderStartIndex: delegateRoot.itemIndex
        property real reorderPressAxis: 0
        property real reorderPressCross: 0

        property int wheelAccumY: 0

        Timer {
            id: wheelAccumResetTimer
            interval: 250
            repeat: false
            onTriggered: mouseArea.wheelAccumY = 0
        }

        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: (event) => {
                if (delegateRoot.isLaunching || delegateRoot.reorderDragging) {
                    return
                }
                if (dock.liveScrollWheelAction === 0 && !delegateRoot.isRunning) {
                    return
                }
                const rawDelta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.pixelDelta.y
                if (rawDelta === 0) {
                    return
                }
                // Acumula micro-passos de touchpads de alta resolucao (ex.: K400 Plus
                // envia ~15 por evento) para so' disparar 1 passo a cada clique cheio (120).
                if (event.angleDelta.y !== 0) {
                    mouseArea.wheelAccumY += event.angleDelta.y
                } else {
                    mouseArea.wheelAccumY += rawDelta * 3
                }
                wheelAccumResetTimer.restart()
                if (Math.abs(mouseArea.wheelAccumY) < 120) {
                    event.accepted = true
                    return
                }
                const delta = mouseArea.wheelAccumY > 0 ? 1 : -1
                mouseArea.wheelAccumY = 0
                if (dock.liveScrollWheelAction === 0) {
                    taskBackend.cycleAppWindows(model.cmd, delta)
                } else if (dock.liveScrollWheelAction === 1) {
                    taskBackend.adjustVolume(delta)
                } else {
                    taskBackend.adjustBrightness(delta)
                }
                event.accepted = true
            }
        }

        onPressed: (mouse) => {
            if (mouse.button !== Qt.LeftButton) {
                return
            }
            if (delegateRoot.isPinned && !delegateRoot.isPermanentPinned) {
                reorderStartIndex = delegateRoot.itemIndex
                reorderPressAxis = dock.dockLayoutVertical ? mouse.y : mouse.x
                reorderPressCross = dock.dockLayoutVertical ? mouse.x : mouse.y
                delegateRoot.reorderDragging = false
                delegateRoot.dragWillUnpin = false
            }
        }

        onPositionChanged: (mouse) => {
            if ((mouse.buttons & Qt.LeftButton) && delegateRoot.isPinned && !delegateRoot.isPermanentPinned) {
                const curAxis = dock.dockLayoutVertical ? mouse.y : mouse.x
                const curCross = dock.dockLayoutVertical ? mouse.x : mouse.y
                const delta = curAxis - reorderPressAxis
                const crossDelta = curCross - reorderPressCross
                const pullAway = dock.liveDockEdge === 1
                    ? crossDelta
                    : (dock.liveDockEdge === 2 ? crossDelta : (dock.liveDockEdge === 3 ? -crossDelta : -crossDelta))

                if (!delegateRoot.reorderDragging && (Math.abs(delta) >= reorderDragThreshold || pullAway >= reorderDragThreshold * 1.4)) {
                    delegateRoot.reorderDragging = true
                    dock.draggingPinnedIndex = reorderStartIndex
                    dock.draggingTargetIndex = reorderStartIndex
                    dock.hideDockIconTip()
                    dock.waveAmplitude = 0
                }
                if (delegateRoot.reorderDragging) {
                    const willUnpin = pullAway >= unpinPullThreshold
                    delegateRoot.dragWillUnpin = willUnpin
                    const clampedPull = Math.min(pullAway * 0.55, 56 * dock.liveScaleFactor)
                    if (dock.dockLayoutVertical) {
                        visualItem.y = delta
                        visualItem.x = pullAway > 18 ? (dock.liveDockEdge === 3 ? -clampedPull : clampedPull) : 0
                    } else {
                        visualItem.x = delta
                        visualItem.y = pullAway > 18 ? (dock.liveDockEdge === 1 ? clampedPull : -clampedPull) : 0
                    }
                    if (willUnpin) {
                        dock.draggingTargetIndex = reorderStartIndex
                    } else {
                        const launcherSlots = dock.launcherModel.count
                        const startVisual = reorderStartIndex === 0 ? 0 : (reorderStartIndex + launcherSlots)
                        const liveVisual = Math.round(startVisual + (delta / Math.max(1, dock.baseStride)))
                        let mappedTarget = 0
                        if (liveVisual <= 0) {
                            mappedTarget = 0
                        } else if (liveVisual <= launcherSlots) {
                            mappedTarget = reorderStartIndex === 0 ? Math.min(1, dock.appModel.count - 1) : 0
                        } else {
                            mappedTarget = Math.min(dock.appModel.count - 1, liveVisual - launcherSlots)
                        }
                        const minTarget = dock.isPermanentPinnedIndex(0) ? 1 : 0
                        dock.draggingTargetIndex = Math.max(minTarget, Math.min(dock.appModel.count - 1, mappedTarget))
                    }
                }
            }

            if (mouseArea.containsMouse && !hoverDelay.running && !dock.dockContextMenuOpen && !delegateRoot.reorderDragging) {
                delegateRoot.scheduleRefreshNameTip()
            }
        }

        onContainsMouseChanged: {
            if (!mouseArea.containsMouse) {
                dock.hideDockIconTip()
                if (dock.liveShowWindowPreviews) {
                    dock.scheduleWindowPreviewHide()
                }
            } else if (!isLauncherItem && !isSystemItem && delegateRoot.isRunning && dock.liveShowWindowPreviews) {
                dock.cancelWindowPreviewHide()
                if (dock.isWindowPreviewOpen && model.cmd) {
                    dock.showWindowPreview(appIcon, model.cmd, model.name, model.icon)
                }
            } else if (dock.liveShowWindowPreviews && dock.isWindowPreviewOpen) {
                dock.scheduleWindowPreviewHide()
            }
        }

        onReleased: (mouse) => {
            if (delegateRoot.reorderDragging) {
                suppressNextClick = true
                const startIdx = reorderStartIndex
                const shouldUnpin = delegateRoot.dragWillUnpin
                const axisOffset = dock.dockLayoutVertical ? visualItem.y : visualItem.x
                const stride = Math.max(1, dock.baseStride)
                const launcherSlots = dock.launcherModel.count
                const startVisual = startIdx === 0 ? 0 : (startIdx + launcherSlots)
                const endVisual = Math.round(startVisual + (axisOffset / stride))
                let target = 0
                if (endVisual <= 0) {
                    target = 0
                } else if (endVisual <= launcherSlots) {
                    target = startIdx === 0 ? Math.min(1, dock.appModel.count - 1) : 0
                } else {
                    target = Math.min(dock.appModel.count - 1, endVisual - launcherSlots)
                }
                const minTarget = dock.isPermanentPinnedIndex(0) ? 1 : 0
                target = Math.max(minTarget, Math.min(dock.appModel.count - 1, target))

                visualItem.x = 0
                visualItem.y = 0
                delegateRoot.dragWillUnpin = false
                delegateRoot.reorderDragging = false
                dock.draggingPinnedIndex = -1
                dock.draggingTargetIndex = -1

                if (shouldUnpin && startIdx >= 0 && !dock.isPermanentPinnedIndex(startIdx)) {
                    dock.unpinApp(startIdx)
                } else if (target !== startIdx) {
                    dock.appModel.move(startIdx, target, 1)
                    dock.saveApps()
                }

                if (dock.dockHovered) {
                    dock.waveAmplitude = 1.0
                }
                mouse.accepted = true
                return
            }
            if (visualItem.x !== 0 || visualItem.y !== 0) {
                visualItem.x = 0
                visualItem.y = 0
            }
        }

        onCanceled: {
            if (delegateRoot.reorderDragging) {
                visualItem.x = 0
                visualItem.y = 0
                delegateRoot.dragWillUnpin = false
                delegateRoot.reorderDragging = false
                dock.draggingPinnedIndex = -1
                dock.draggingTargetIndex = -1
                if (dock.dockHovered) {
                    dock.waveAmplitude = 1.0
                }
            }
        }

        onClicked: (mouse) => {
            dock.hideWindowPreviewImmediate()
            if (suppressNextClick) {
                suppressNextClick = false
                return
            }
            if (mouse.button === Qt.RightButton) {
                var clickPt = mouseArea.mapToItem(null, mouse.x, mouse.y)
                var payload = buildContextPayload()
                payload.clickRootX = clickPt.x
                payload.clickRootY = clickPt.y
                dock.showIconContextMenu(appIcon, payload)
                return
            }
            if (mouse.button === Qt.MiddleButton) {
                const midAct = dock.effectiveMiddleClickAction(model.cmd)
                if (midAct === 1) {
                    taskBackend.closeApp(model.cmd)
                    return
                }
                if (midAct === 2) {
                    taskBackend.forceLaunchApp(model.cmd)
                    return
                }
                if (midAct === 3 && delegateRoot.isRunning) {
                    taskBackend.minimizeApp(model.cmd)
                    return
                }
                return
            }
            if (isLauncherItem) {
                ripple.play()
                var gPos = appIcon.mapToItem(null, appIcon.width / 2, appIcon.height / 2)
                dock.toggleAppMenu(appIcon, gPos.x, gPos.y)
                return
            }
            if (delegateRoot.isDownloadsSystemItem || delegateRoot.isFolderStackItem) {
                ripple.play()
                const stackTarget = (model.folderPath && String(model.folderPath).length > 0)
                    ? String(model.folderPath)
                    : model.cmd
                dock.toggleFolderStack(appIcon, model.name, stackTarget, model.icon)
                return
            }
            if (delegateRoot.isSeparatorItem) {
                return
            }
            if (dock.handleBuiltinWidgetCommand(model.cmd)) {
                ripple.play()
                return
            }
            if (delegateRoot.isLaunching) {
                return
            }
            if (delegateRoot.autoNotificationCount > 0 && model.cmd) {
                taskBackend.clearAppNotificationBadge(model.cmd)
            }
            const leftAct = dock.effectiveLeftClickAction(model.cmd)
            if (leftAct === 1) {
                var leftClickPt = mouseArea.mapToItem(null, mouse.x, mouse.y)
                var leftPayload = buildContextPayload()
                leftPayload.clickRootX = leftClickPt.x
                leftPayload.clickRootY = leftClickPt.y
                dock.showIconContextMenu(appIcon, leftPayload)
                return
            }
            if (leftAct === 2) {
                taskBackend.forceLaunchApp(model.cmd)
                return
            }
            const willShowOverviewNow = !isSystemItem && delegateRoot.isFocused
                && dock.liveBehaviorWindowOverviewOnRefocus && taskBackend.appWindowCount(model.cmd) >= 2
            const minimizeFocusedOnClick = !isSystemItem && delegateRoot.isRunning && delegateRoot.isFocused
                && !willShowOverviewNow && (dock.isTaskbarMode || dock.liveMinimizedWindowsPosition === 0)

            if (!delegateRoot.isRunning) {
                delegateRoot.startLaunchBounce()
            } else {
                if (dock.liveMinimizedWindowsPosition !== 0 && !dock.isTaskbarMode) {
                    dock.syncMinimizedZoneGeometry(true)
                } else if (typeof taskBackend.reportIconGeometry === "function") {
                    var pt = delegateRoot.mapToItem(null, 0, 0)
                    taskBackend.reportIconGeometry(model.cmd, Math.round(pt.x), Math.round(pt.y), Math.round(delegateRoot.width), Math.round(delegateRoot.height))
                }
                if (minimizeFocusedOnClick) {
                    ripple.play()
                    taskBackend.minimizeApp(model.cmd)
                    return
                }
                if (willShowOverviewNow) {
                    // Recolhe a onda e o tooltip imediatamente para não disputar com a transição do WindowView no KWin.
                    dock.hideDockIconTip()
                    dock.waveAmplitude = 0
                } else {
                    ripple.play()
                    if (!delegateRoot.isFocused) {
                        delegateRoot.triggerSingleJump()
                    }
                }
            }
            taskBackend.launchApp(model.cmd)
        }
    }
}
