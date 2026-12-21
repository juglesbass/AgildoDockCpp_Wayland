cmake_minimum_required(VERSION 3.16)
project(agildodock VERSION 2.3.1 LANGUAGES CXX C)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
set(CMAKE_AUTOUIC ON)

# Oculta o aviso de ligação do módulo privado do Qt (necessário pelo Wayland/KWin)
set(QT_NO_PRIVATE_MODULE_WARNING ON)

# Flags rigorosas de aviso (compilador GCC / Clang)
if(CMAKE_CXX_COMPILER_ID STREQUAL "GNU" OR CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    add_compile_options(
        -Wall -Wextra -Wshadow -Wcast-align -Wunused -Wnull-dereference -Wformat=2
        $<$<COMPILE_LANGUAGE:CXX>:-Wnon-virtual-dtor>
        $<$<COMPILE_LANGUAGE:CXX>:-Woverloaded-virtual>
    )
endif()

# Suporte opcional a Sanitizers (-DENABLE_SANITIZERS=ON)
option(ENABLE_SANITIZERS "Habilita AddressSanitizer e UndefinedBehaviorSanitizer" OFF)
if(ENABLE_SANITIZERS)
    if(CMAKE_CXX_COMPILER_ID STREQUAL "GNU" OR CMAKE_CXX_COMPILER_ID MATCHES "Clang")
        message(STATUS "Habilitando AddressSanitizer e UndefinedBehaviorSanitizer")
        add_compile_options(-fsanitize=address,undefined -fno-omit-frame-pointer)
        add_link_options(-fsanitize=address,undefined)
    endif()
else()
    # LTO (IPO) e remoção de código morto em builds Release para binário menor e hot-paths mais rápidos.
    include(CheckIPOSupported)
    check_ipo_supported(RESULT _agildo_ipo_supported OUTPUT _agildo_ipo_error)
    if(_agildo_ipo_supported)
        set(CMAKE_INTERPROCEDURAL_OPTIMIZATION_RELEASE ON)
    endif()
    if(CMAKE_CXX_COMPILER_ID STREQUAL "GNU" OR CMAKE_CXX_COMPILER_ID MATCHES "Clang")
        add_compile_options($<$<CONFIG:Release>:-ffunction-sections> $<$<CONFIG:Release>:-fdata-sections>)
        add_link_options($<$<CONFIG:Release>:-Wl,--gc-sections>)
    endif()
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui GuiPrivate Qml Quick WaylandClient Concurrent DBus Network Sql LinguistTools ShaderTools)
qt_policy(SET QTP0001 NEW)
qt_policy(SET QTP0006 NEW)
find_package(PkgConfig REQUIRED)
pkg_check_modules(PULSEAUDIO REQUIRED IMPORTED_TARGET libpulse libpulse-mainloop-glib)
find_package(KF6Config REQUIRED)
find_package(KF6GuiAddons REQUIRED)
find_package(KF6WindowSystem REQUIRED)
find_package(KF6GlobalAccel REQUIRED)
find_package(KF6Kirigami REQUIRED)
find_package(LayerShellQt REQUIRED)
find_package(KPipeWire REQUIRED)
find_package(Wayland REQUIRED Client)
find_package(PlasmaWaylandProtocols REQUIRED)

set(WAYLAND_PROTOCOLS
    "${PLASMA_WAYLAND_PROTOCOLS_DIR}/plasma-window-management.xml"
    "${PLASMA_WAYLAND_PROTOCOLS_DIR}/zkde-screencast-unstable-v1.xml"
    "${PLASMA_WAYLAND_PROTOCOLS_DIR}/org-kde-plasma-virtual-desktop.xml"
)

add_library(agildodock_core STATIC
    src/core/taskbackend.cpp
    src/core/taskbackend_layershell.cpp
    src/core/taskbackend_windows.cpp
    src/core/taskbackend_thumbnails.cpp
    src/core/taskbackend_apps.cpp
    src/core/taskbackend_badges_trash.cpp
    src/core/taskbackend_launcher_progress.cpp
    src/core/dock_config_manager.cpp
    src/core/dock_app_launcher.cpp
    src/core/dock_process_scanner.cpp
    src/core/dock_global_shortcuts.cpp
    src/core/dock_ipc_server.cpp
    src/core/dock_icon_provider.cpp
    src/wayland/plasma_wayland_manager.cpp
    src/wayland/plasma_wayland_protocols.cpp
    src/wayland/dock_hyprland_helper.cpp
    src/wayland/dock_hyprland_ipc.cpp
    src/wayland/dock_hyprland_capture.cpp
    src/wayland/dock_window_management.cpp
    src/topbar/dock_topbar_backend.cpp
    src/topbar/dock_topbar_window_menu.cpp
    src/topbar/dock_topbar_sni.cpp
    src/topbar/dock_topbar_controls.cpp
    src/topbar/dock_topbar_power_osd.cpp
    src/topbar/dock_topbar_notifications.cpp
    src/topbar/dock_topbar_network.cpp
    src/topbar/dock_topbar_weather_focus.cpp
    src/topbar/dock_topbar_media.cpp
    src/topbar/dock_topbar_actions.cpp
    src/topbar/dock_audio_client.cpp
    src/topbar/dock_hardware_monitor.cpp
    src/media/dock_wallpaper_source.cpp
    src/media/dock_wallpaper_analyzer.cpp
    src/downloads/dock_browser_downloads.cpp
    src/downloads/dock_browser_integration.cpp
    src/downloads/dock_browser_utils.cpp
    src/downloads/dock_unity_launcher.cpp
)

target_include_directories(agildodock_core PUBLIC
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/core"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/wayland"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/topbar"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/media"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/downloads"
    "${CMAKE_CURRENT_BINARY_DIR}"
)

qt6_generate_wayland_protocol_client_sources(agildodock_core FILES ${WAYLAND_PROTOCOLS})
if(CMAKE_CXX_COMPILER_ID STREQUAL "GNU" OR CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    set_source_files_properties(
        "${CMAKE_CURRENT_BINARY_DIR}/qwayland-plasma-window-management.cpp"
        "${CMAKE_CURRENT_BINARY_DIR}/qwayland-zkde-screencast-unstable-v1.cpp"
        "${CMAKE_CURRENT_BINARY_DIR}/qwayland-org-kde-plasma-virtual-desktop.cpp"
        PROPERTIES COMPILE_OPTIONS "-Wno-shadow"
    )
endif()
target_compile_definitions(agildodock_core PRIVATE AGILDO_DOCK_VERSION="${PROJECT_VERSION}")
target_link_libraries(agildodock_core PUBLIC
    Wayland::Client
    Qt6::Core
    Qt6::Gui
    Qt6::GuiPrivate
    Qt6::Qml
    Qt6::Quick
    Qt6::WaylandClient
    Qt6::Concurrent
    Qt6::DBus
    # QLocalServer/QLocalSocket: canal de instancia unica (dock_ipc_server) e
    # sockets IPC/eventos do Hyprland (.socket.sock e .socket2.sock).
    Qt6::Network
    Qt6::Sql
    KF6::ConfigCore
    KF6::GuiAddons
    KF6::WindowSystem
    KF6::GlobalAccel
    KF6::Kirigami
    LayerShellQt::Interface
    K::KPipeWire
    PkgConfig::PULSEAUDIO
)

add_executable(agildodock src/main.cpp)
target_link_libraries(agildodock PRIVATE agildodock_core)
target_compile_definitions(agildodock PRIVATE AGILDO_DOCK_VERSION="${PROJECT_VERSION}")

set(AGILDO_DOCK_QML_FILES
    qml/main.qml
    qml/dock/DockConstants.qml
    qml/dock/DockTheme.qml
    qml/dock/DockAppRules.qml
    qml/dock/DockModelsStore.qml
    qml/dock/DockPersistenceController.qml
    qml/dock/DockPopupsHost.qml
    qml/dock/DockDropHandler.qml
    qml/dock/DockTaskbarRightZone.qml
    qml/dock/DockWindowRegionController.qml
    qml/dock/DockPhysicsState.qml
    qml/dock/DockContainer.qml
    qml/dock/DockBlurBackground.qml
    qml/dock/DockShelf3dBackground.qml
    qml/dock/DockHyprlandNotchBackground.qml
    qml/dock/DockGlassLens.qml
    qml/dock/DockOverlayLayer.qml
    qml/dock/DockIconDelegate.qml
    qml/dock/DockMinimizedItemDelegate.qml
    qml/popups/DockSettingsWindow.qml
    qml/popups/settings/SettingsSectionTitle.qml
    qml/popups/settings/SettingsSectionHint.qml
    qml/popups/settings/SettingsAdvancedBadge.qml
    qml/popups/settings/SettingsDivider.qml
    qml/popups/settings/SettingsCard.qml
    qml/popups/settings/SettingsColorField.qml
    qml/popups/settings/SettingsActionBtn.qml
    qml/popups/settings/SettingsSegmentedButton.qml
    qml/popups/settings/SettingsDelayControl.qml
    qml/popups/settings/SettingsJsonEditor.qml
    qml/popups/settings/DockSettingsBehaviorTab.qml
    qml/popups/settings/DockSettingsAppearanceTab.qml
    qml/popups/settings/DockSettingsTweaksTab.qml
    qml/popups/settings/DockSettingsTopBarTab.qml
    qml/popups/LatteSliderRow.qml
    qml/popups/DockAppMenuWindow.qml
    qml/popups/appmenu/DockAppMenuHeader.qml
    qml/popups/appmenu/DockAppMenuGridView.qml
    qml/popups/appmenu/DockAppMenuListView.qml
    qml/popups/appmenu/DockAppMenuOverlays.qml
    qml/popups/DockIconContextMenu.qml
    qml/popups/DockFolderStackWindow.qml
    qml/popups/DockWindowPreviewWindow.qml
    qml/popups/DockWindowPreviewTooltip.qml
    qml/popups/DockWidgetPickerWindow.qml
    qml/topbar/DockTopBarWindow.qml
    qml/topbar/DockTopBarGlassCapsule.qml
    qml/topbar/DockTopBarNotchBackdrop.qml
    qml/topbar/DockTopBarPopupHost.qml
    qml/topbar/DockTopBarControlCenter.qml
    qml/topbar/DockTopBarCalendarPopup.qml
    qml/topbar/DockTopBarMediaPopup.qml
    qml/topbar/DockTopBarMenuPopup.qml
    qml/topbar/DockTopBarNotificationsPopup.qml
    qml/topbar/DockTopBarNotificationToast.qml
    qml/topbar/DockTopBarHardwarePopup.qml
    qml/topbar/DockTopBarTrayPopup.qml
    qml/topbar/DockTopBarOsdWindow.qml
)

# Mantém todos os tipos no nível raiz do módulo QML (qrc:/qt/qml/AgildoDock/<Arquivo>.qml)
# mesmo com os arquivos organizados em subpastas no repositório.
foreach(_qml_file IN LISTS AGILDO_DOCK_QML_FILES)
    get_filename_component(_qml_alias "${_qml_file}" NAME)
    set_source_files_properties("${_qml_file}" PROPERTIES QT_RESOURCE_ALIAS "${_qml_alias}")
endforeach()
set_source_files_properties(qml/dock/DockConstants.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
set_source_files_properties(qml/dock/DockTheme.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

qt6_add_qml_module(agildodock
    URI AgildoDock
    VERSION 1.0
    QML_FILES ${AGILDO_DOCK_QML_FILES}
)

# Lente de vidro: o shader que refracta o wallpaper no rebordo da doca.
qt6_add_shaders(agildodock "agildodock_shaders"
    PREFIX "/agildodock"
    FILES shaders/glasslens.frag
)

# Ícones embutidos: fallback da doca e ícones nativos "Aplicativos" estilo macOS Tahoe.
set(_agildo_icon_svg "${CMAKE_CURRENT_SOURCE_DIR}/data/icons/hicolor/scalable/apps/org.agildosoft.agildodock.svg")
set(_agildo_tahoe_apps_svg "${CMAKE_CURRENT_SOURCE_DIR}/data/icons/tahoe-apps.svg")
set(_agildo_tahoe_glyph_svg "${CMAKE_CURRENT_SOURCE_DIR}/data/icons/tahoe-apps-glyph.svg")
set_source_files_properties("${_agildo_icon_svg}" PROPERTIES QT_RESOURCE_ALIAS "org.agildosoft.agildodock.svg")
set_source_files_properties("${_agildo_tahoe_apps_svg}" PROPERTIES QT_RESOURCE_ALIAS "tahoe-apps.svg")
set_source_files_properties("${_agildo_tahoe_glyph_svg}" PROPERTIES QT_RESOURCE_ALIAS "tahoe-apps-glyph.svg")
qt_add_resources(agildodock "agildodock_app_icon"
    PREFIX "/icons"
    FILES
        "${_agildo_icon_svg}"
        "${_agildo_tahoe_apps_svg}"
        "${_agildo_tahoe_glyph_svg}"
)

set(AGILDO_DOCK_QML_I18N_SOURCES
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/main.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock/DockAppRules.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock/DockBlurBackground.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock/DockShelf3dBackground.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock/DockHyprlandNotchBackground.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock/DockContainer.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock/DockIconDelegate.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock/DockMinimizedItemDelegate.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock/DockModelsStore.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock/DockPersistenceController.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock/DockPopupsHost.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock/DockDropHandler.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock/DockTaskbarRightZone.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock/DockWindowRegionController.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock/DockOverlayLayer.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock/DockPhysicsState.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock/DockTheme.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/DockAppMenuWindow.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/appmenu/DockAppMenuHeader.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/appmenu/DockAppMenuGridView.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/appmenu/DockAppMenuListView.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/appmenu/DockAppMenuOverlays.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/DockFolderStackWindow.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/DockIconContextMenu.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/DockSettingsWindow.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/settings/SettingsSectionTitle.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/settings/SettingsSectionHint.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/settings/SettingsAdvancedBadge.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/settings/SettingsDivider.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/settings/SettingsCard.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/settings/SettingsColorField.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/settings/SettingsActionBtn.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/settings/SettingsSegmentedButton.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/settings/SettingsDelayControl.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/settings/SettingsJsonEditor.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/settings/DockSettingsBehaviorTab.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/settings/DockSettingsAppearanceTab.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/settings/DockSettingsTweaksTab.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/settings/DockSettingsTopBarTab.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/DockWidgetPickerWindow.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/DockWindowPreviewTooltip.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/DockWindowPreviewWindow.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/popups/LatteSliderRow.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/topbar/DockTopBarWindow.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/topbar/DockTopBarPopupHost.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/topbar/DockTopBarMenuPopup.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/topbar/DockTopBarControlCenter.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/topbar/DockTopBarCalendarPopup.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/topbar/DockTopBarNotificationsPopup.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/topbar/DockTopBarNotificationToast.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/topbar/DockTopBarMediaPopup.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/topbar/DockTopBarHardwarePopup.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/topbar/DockTopBarTrayPopup.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/topbar/DockTopBarOsdWindow.qml"
)

qt_add_translations(agildodock
    TS_FILES
        "${CMAKE_CURRENT_SOURCE_DIR}/i18n/agildodock_en_US.ts"
        "${CMAKE_CURRENT_SOURCE_DIR}/i18n/agildodock_pt_PT.ts"
        "${CMAKE_CURRENT_SOURCE_DIR}/i18n/agildodock_pt_BR.ts"
    SOURCES ${AGILDO_DOCK_QML_I18N_SOURCES}
    RESOURCE_PREFIX "/i18n"
    LUPDATE_OPTIONS -locations relative -no-obsolete
)

# --- Instalação (make install / pacotes) ---
include(GNUInstallDirs)
install(TARGETS agildodock
    RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})

install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/data/org.agildosoft.agildodock.desktop"
    DESTINATION "${CMAKE_INSTALL_DATAROOTDIR}/applications")

install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/data/agildodock.service"
    DESTINATION "${CMAKE_INSTALL_LIBDIR}/systemd/user")

install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/data/icons/hicolor/scalable/apps/org.agildosoft.agildodock.svg"
    DESTINATION "${CMAKE_INSTALL_DATAROOTDIR}/icons/hicolor/scalable/apps")

set(_agildo_icon_png_sizes 16 22 24 32 48 64 128 256)
find_program(_rsvg_convert rsvg-convert)
if(_rsvg_convert)
    set(_agildo_icon_png_root "${CMAKE_CURRENT_BINARY_DIR}/generated-icons/hicolor")
    set(_agildo_icon_svg_src "${CMAKE_CURRENT_SOURCE_DIR}/data/icons/hicolor/scalable/apps/org.agildosoft.agildodock.svg")
    set(_agildo_icon_png_outputs "")
    foreach(_sz IN LISTS _agildo_icon_png_sizes)
        set(_png_out "${_agildo_icon_png_root}/${_sz}x${_sz}/apps/org.agildosoft.agildodock.png")
        add_custom_command(
            OUTPUT "${_png_out}"
            COMMAND ${CMAKE_COMMAND} -E make_directory "${_agildo_icon_png_root}/${_sz}x${_sz}/apps"
            COMMAND "${_rsvg_convert}" -w "${_sz}" -h "${_sz}" -o "${_png_out}" "${_agildo_icon_svg_src}"
            DEPENDS "${_agildo_icon_svg_src}"
            COMMENT "Gerando ícone PNG ${_sz}x${_sz}"
        )
        list(APPEND _agildo_icon_png_outputs "${_png_out}")
    endforeach()
    add_custom_target(agildodock_icons ALL DEPENDS ${_agildo_icon_png_outputs})
    add_dependencies(agildodock agildodock_icons)
else()
    set(_agildo_icon_png_root "${CMAKE_CURRENT_SOURCE_DIR}/data/icons/hicolor")
endif()

foreach(_sz IN LISTS _agildo_icon_png_sizes)
    install(FILES
        "${_agildo_icon_png_root}/${_sz}x${_sz}/apps/org.agildosoft.agildodock.png"
        DESTINATION "${CMAKE_INSTALL_DATAROOTDIR}/icons/hicolor/${_sz}x${_sz}/apps")
endforeach()

install(FILES
    "${_agildo_icon_png_root}/48x48/apps/org.agildosoft.agildodock.png"
    DESTINATION "${CMAKE_INSTALL_DATADIR}/pixmaps"
    RENAME org.agildosoft.agildodock.png)

install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/data/metainfo/org.agildosoft.agildodock.metainfo.xml"
    DESTINATION "${CMAKE_INSTALL_DATAROOTDIR}/metainfo")

install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/LICENSE"
    DESTINATION "${CMAKE_INSTALL_DATAROOTDIR}/licenses/${PROJECT_NAME}")

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/plasmoid/agildodock-preview/metadata.json")
    install(DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/plasmoid/agildodock-preview/"
        DESTINATION "${CMAKE_INSTALL_DATAROOTDIR}/plasma/plasmoids/org.agildosoft.agildodock.preview")
endif()

include(CTest)
option(ENABLE_KWIN_TESTS "Habilita testes de integração em kwin_wayland --virtual no CTest" OFF)
if(BUILD_TESTING)
    find_package(Qt6 REQUIRED COMPONENTS Test QuickTest)

    add_test(NAME agildodock_version COMMAND $<TARGET_FILE:agildodock> --version)
    set_tests_properties(agildodock_version PROPERTIES
        PASS_REGULAR_EXPRESSION "AgildoDock ${PROJECT_VERSION}")

    add_executable(test_dock_browser_utils
        tests/test_dock_browser_utils.cpp
    )
    target_include_directories(test_dock_browser_utils PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
    target_link_libraries(test_dock_browser_utils PRIVATE agildodock_core Qt6::Test)
    add_test(NAME dock_browser_utils COMMAND test_dock_browser_utils)

    add_executable(test_taskbackend
        tests/test_taskbackend.cpp
    )
    target_include_directories(test_taskbackend PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
    target_link_libraries(test_taskbackend PRIVATE agildodock_core Qt6::Test)
    add_test(NAME taskbackend COMMAND test_taskbackend)

    add_executable(test_qml_components
        tests/tst_qml_main.cpp
    )
    target_include_directories(test_qml_components PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
    target_link_libraries(test_qml_components PRIVATE agildodock_core Qt6::Test Qt6::QuickTest Qt6::Quick)
    add_test(NAME qml_components COMMAND test_qml_components -input "${CMAKE_CURRENT_SOURCE_DIR}/tests" -import "${CMAKE_CURRENT_SOURCE_DIR}/qml/dock")

    add_executable(test_wayland_integration
        tests/test_kwin_integration.cpp
    )
    target_include_directories(test_wayland_integration PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
    target_link_libraries(test_wayland_integration PRIVATE agildodock_core Qt6::Test Qt6::Quick KF6::WindowSystem LayerShellQt::Interface)

    if(ENABLE_KWIN_TESTS)
        find_program(_kwin_wayland_exe kwin_wayland)
        find_program(_dbus_run_session_exe dbus-run-session)
        if(_kwin_wayland_exe AND _dbus_run_session_exe)
            add_test(NAME kwin_integration
                COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/tests/run-with-kwin.sh" $<TARGET_FILE:test_wayland_integration>)
            set_tests_properties(kwin_integration PROPERTIES
                LABELS "kwin"
                TIMEOUT 120
                SKIP_REGULAR_EXPRESSION "Requer sessão Wayland|SKIP:"
            )
        endif()
    endif()

    set_tests_properties(dock_browser_utils taskbackend qml_components PROPERTIES
        ENVIRONMENT "QT_QPA_PLATFORM=offscreen"
    )
endif()
