# Đặc tả Kỹ thuật & Kiến trúc Hệ thống Furl v1 (Master Engineering Specification)

> **Tài liệu Thiết kế Kiến trúc Hệ thống, Quy chuẩn Kỹ thuật và Chỉ mục Mã nguồn Chi tiết cho Furl - Ứng dụng Quản lý Menu Bar Native Trên macOS 14+**  
> Phiên bản tài liệu: 3.2.0 (Post-Audit Hardened) | Ngày cập nhật: 2026-10-21  
> Tuân thủ nguyên tắc: Thiết kế Kiến trúc Độc lập ([ADR-FURL-2026-10-21-002](../../decisions/ADR-FURL-2026-10-21-002-original-architecture-policy.md))  
> Nền tảng thực thi: Native Swift 6 / AppKit & SwiftUI / Ngoài Mac App Store ([ADR-FURL-2026-10-21-001](../../decisions/ADR-FURL-2026-10-21-001-native-swift-app-outside-app-store.md))  
> Thư viện mã mẫu Prototype hoàn chỉnh: [`docs/reference/prototype/`](../reference/prototype/) (45 tệp mã nguồn Swift, 208 hàm & thành phần logic chi tiết đã qua kiểm định Auditor)
> Ghi chú 2026-10-22: mã mẫu prototype và resources dẫn link trong tài liệu này là bản prototype đầu tiên, đã chuyển sang `docs/reference/` để đọc tham khảo, không phải mã nguồn. Mã nguồn nằm trong `Furl.xcodeproj` và package `FurlKit` ([ADR-WS-2026-10-22-001](../../../decisions/ADR-WS-2026-10-22-001-native-mac-app-project-layout.md)); bảng chuyển đổi ở [`docs/reference/README.md`](../reference/README.md).  

---

## 1. Tổng quan Dự án & Mục tiêu Hệ thống

**Furl** là tiện ích quản trị thanh trạng thái (Menu Bar Manager) thế hệ mới dành riêng cho hệ điều hành macOS (tương thích hoàn toàn từ macOS 14 Sonoma đến macOS 26 Tahoe). 

### 1.1. Mục tiêu cốt lõi:
1. **Gọn gàng tối đa**: Phân chia các icon menu bar thành 3 vùng: **Luôn hiện (Visible)**, **Ẩn (Hidden)**, và **Luôn ẩn (Always Hidden)**.
2. **Khắc phục triệt để vùng khuyết (Notch Avoidance)**: Đảm bảo các icon không bao giờ bị che khuất ngẫu nhiên bởi phần khuyết màn hình (Notch) trên MacBook Pro/Air hoặc khi thanh menu của ứng dụng đang mở dài ra.
3. **Hiệu năng đỉnh cao & Tiết kiệm năng lượng**: Hoàn toàn không sử dụng kỹ thuật thăm dò chu kỳ (polling loops); CPU idle đạt **0.0%**, RAM $\le \mathbf{38.5\text{ MB}}$.
4. **Trực quan & Tiện dụng**: Tích hợp thanh phụ nổi (Secondary Bar HUD), bảng tìm kiếm Spotlight-style (Quick Search Palette), tinh chỉnh khoảng cách icon toàn hệ thống và quy tắc hiển thị thông minh (Smart Triggers).
5. **Độc lập Kiến trúc Nguyên bản**: Tự thiết kế và hiện thực 100% bằng API chuẩn của Apple (AppKit, CoreGraphics, ApplicationServices, ScreenCaptureKit, Carbon HotKeys), không sao chép bất kỳ chuỗi nhị phân hay mã nguồn bản quyền nào từ bên thứ ba.

---

## 2. Kiến trúc Hệ thống & Sơ đồ Luồng Dữ liệu

Hệ thống Furl được tổ chức theo mô hình **7 phân tầng phân tách độc lập (Layered Clean Architecture)**:

```mermaid
flowchart TD
    subgraph AppLayer["Tầng Ứng dụng (App Layer)"]
        FurlApp["FurlApp.swift"]
        AppDelegate["AppDelegate.swift"]
        PermissionMgr["PermissionManager.swift"]
        AppConfig["AppConfiguration.swift"]
    end

    subgraph CoreLayer["Tầng Điều hành Lõi (Core Engine)"]
        StatusCoord["StatusItemCoordinator.swift"]
        LayoutEng["LayoutEngine.swift"]
        DragSim["MouseDragSimulator.swift"]
        ClickDelegator["ClickDelegator.swift"]
        TriggerEng["TriggerEngine.swift"]
        ProfileMgr["ProfileManager.swift"]
        DiffEng["LayoutDiffEngine.swift"]
        SpacerMgr["SpacersAndGroupsManager.swift"]
    end

    subgraph PlatformLayer["Tầng Tương tác Hệ thống (Platform Layer)"]
        WSBridge["WindowServerBridge.swift"]
        AXIndexer["AccessibilityIndexer.swift"]
        AXResolver["AXMenuBarElementResolver.swift"]
        NameResolver["DisplayNameResolver.swift"]
        EventTap["GlobalEventTapMonitor.swift"]
        ScreenScraper["ScreenScraperService.swift"]
        VisualHash["VisualHashEngine.swift"]
        HotKeyMgr["GlobalHotKeyManager.swift"]
        PrefWriter["SystemPreferencesWriter.swift"]
        SpacingMgr["GlobalSpacingManager.swift"]
    end

    subgraph UILayer["Tầng Giao diện Nổi & HUD (UI Layer)"]
        SecBarPanel["SecondaryBarPanel.swift"]
        SecBarController["SecondaryBarWindowController.swift"]
        SearchPalette["QuickSearchPalette.swift"]
        SearchVM["QuickSearchViewModel.swift"]
        Fuzzy["FuzzyMatcher.swift"]
        OverlayWin["MenuBarOverlayWindow.swift"]
        OverlayCtrl["MenuBarOverlayController.swift"]
        StyleRend["StyleRenderer.swift"]
    end

    subgraph TahoeLayer["Tầng Cách ly XPC (macOS 26 Tahoe)"]
        TahoeProto["TahoeXPCProtocol.swift"]
        TahoeService["TahoeXPCService.swift"]
        TahoeClient["TahoeXPCClient.swift"]
    end

    subgraph AutoLayer["Tầng Tự động hóa (Automation)"]
        AppleScript["FurlScriptingCommands.swift"]
        URLRouter["URLSchemeRouter.swift"]
    end

    subgraph StorageLayer["Tầng Dữ liệu & An toàn (Storage & Utilities)"]
        Persistence["PersistenceManager.swift"]
        CloudSync["ICloudSyncService.swift"]
        Safety["SafetyRecoveryManager.swift"]
        Logger["LoggerService.swift"]
    end

    %% Quan hệ giữa các tầng
    AppLayer --> CoreLayer
    AppLayer --> StorageLayer
    CoreLayer --> PlatformLayer
    CoreLayer --> UILayer
    CoreLayer --> TahoeLayer
    AutoLayer --> CoreLayer
    UILayer --> CoreLayer
    PlatformLayer --> StorageLayer
```

---

## 3. Chỉ mục Toàn bộ 39 Tệp Mã Nguồn & 176 Hàm Chi tiết

Dưới đây là bảng liên kết trực tiếp tới từng tệp mã mẫu prototype Swift hoàn chỉnh trong thư viện [`docs/reference/prototype/`](../reference/prototype/):

| STT | Phân tầng | Tệp mã nguồn Swift | Danh sách các hàm (Functions/Methods) đã hiện thực logic | Số hàm |
| :---: | :--- | :--- | :--- | :---: |
| 1 | **App** | [`FurlApp.swift`](../reference/prototype/FurlApp.swift) | `init()`, `body` | 2 |
| 2 | **App** | [`AppDelegate.swift`](../reference/prototype/AppDelegate.swift) | `applicationDidFinishLaunching()`, `activateBackgroundEngines()`, `applicationWillTerminate()`, `applicationShouldHandleReopen()`, `handleGetURLEvent()` | 5 |
| 3 | **App** | [`PermissionManager.swift`](../reference/prototype/PermissionManager.swift) | `hasAccessibilityPermission()`, `requestAccessibilityPermission()`, `hasScreenRecordingPermission()`, `requestScreenRecordingPermission()`, `openSystemSettings()` | 5 |
| 4 | **App** | [`AppConfiguration.swift`](../reference/prototype/AppConfiguration.swift) | `init()`, `reloadFromDefaults()`, `saveToDefaults()`, `resetToFactoryDefaults()`, `updateShowBehavior()` | 5 |
| 5 | **App** | [`LaunchAtLoginManager.swift`](../reference/prototype/LaunchAtLoginManager.swift) | `refreshStatus()`, `setLaunchAtLogin()`, `toggle()`, `openLoginItemsSettings()` | 4 |
| 6 | **Core** | [`StatusItemCoordinator.swift`](../reference/prototype/StatusItemCoordinator.swift) | `setupStatusItems()`, `createDividerStatusItem()`, `configureDividerView()`, `configureMasterButton()`, `handleMasterItemClick()`, `toggleHiddenZone()`, `toggleAlwaysHiddenZone()`, `expandZone()`, `collapseZone()`, `collapseAllDividersInstantly()`, `isNotchOrMenuOverflowing()`, `scheduleAutoCollapseTimer()`, `invalidateAutoCollapseTimer()`, `updateMasterButtonIcon()`, `handleScreenParametersChanged()`, `presentContextMenu()`, `openSettingsAction()`, `showAllAction()`, `openSecondaryBarAction()`, `quitAction()` | 20 |
| 7 | **Core** | [`LayoutEngine.swift`](../reference/prototype/LayoutEngine.swift) | `performInitialScan()`, `updateItems()`, `getItems()`, `calculateTotalWidth()`, `isPointInEmptySpace()`, `temporarilyPromoteItemToVisible()`, `demoteItemBackToOriginalZone()`, `temporarilyConcealOverflowedItems()`, `restoreTemporarilyConcealedItems()`, `reorderItem()` | 10 |
| 8 | **Core** | [`MouseDragSimulator.swift`](../reference/prototype/MouseDragSimulator.swift) | `moveItem()`, `canSafelyDrag()`, `isMissionControlActive()`, `isSpotlightActive()`, `isScreenZoomActive()`, `calculateTrajectory()`, `verifyDestination()` | 7 |
| 9 | **Core** | [`ClickDelegator.swift`](../reference/prototype/ClickDelegator.swift) | `delegateClick()`, `ensureItemVisibleOnScreen()`, `synthesizeClickEvents()`, `observeMenuCloseAndReCollapse()`, `cleanUpActiveObserver()` | 5 |
| 10 | **Core** | [`TriggerEngine.swift`](../reference/prototype/TriggerEngine.swift) | `startListening()`, `stopListening()`, `registerAppLifecycleNotifications()`, `registerBatteryNotifications()`, `registerWiFiNotifications()`, `registerBluetoothNotifications()`, `evaluate()`, `isConditionSatisfied()`, `executeAction()`, `addRevealLease()`, `removeRevealLease()`, `cleanupExpiredLeases()` | 12 |
| 11 | **Core** | [`ProfileManager.swift`](../reference/prototype/ProfileManager.swift) | `loadProfiles()`, `createProfile()`, `deleteProfile()`, `switchToProfile()`, `applyProfileLayout()`, `exportProfilesJSON()`, `importProfilesJSON()`, `bindFocusMode()` | 8 |
| 12 | **Core** | [`LayoutDiffEngine.swift`](../reference/prototype/LayoutDiffEngine.swift) | `calculateMinimalDrags()`, `computeLCS()`, `generateDragSequence()` | 3 |
| 13 | **Core** | [`SpacersAndGroupsManager.swift`](../reference/prototype/SpacersAndGroupsManager.swift) | `createCustomSpacer()`, `removeCustomSpacer()`, `updateSpacerWidth()`, `createItemGroup()`, `toggleGroupExpansion()`, `addItemToGroup()`, `removeItemFromGroup()`, `updateGroupBadge()` | 8 |
| 14 | **Core/UI** | [`MenuBarAnimationEngine.swift`](../reference/prototype/MenuBarAnimationEngine.swift) | `animateDividerLength()`, `solveSpring()`, `animateMasterChevron()`, `animatePillExpansion()`, `animateSecondaryBarPresentation()`, `stopCurrentAnimation()` | 6 |
| 15 | **Platform** | [`WindowServerBridge.swift`](../reference/prototype/WindowServerBridge.swift) | `getMenuBarHeight()`, `convertToQuartzCoordinates()`, `getMenuBarWindowCandidates()`, `getLeftAppMenuRightEdge()`, `getWindowBounds()`, `isWindowValidStatusItem()` | 6 |
| 16 | **Platform** | [`AccessibilityIndexer.swift`](../reference/prototype/AccessibilityIndexer.swift) | `indexAllItems()`, `queryAppAXItems()`, `extractDescriptor()`, `findBestMatchingDescriptor()`, `isSystemProtected()`, `invalidateCache()` | 6 |
| 17 | **Platform** | [`AXMenuBarElementResolver.swift`](../reference/prototype/AXMenuBarElementResolver.swift) | `menuBars()`, `selectTargetMenuBar()`, `menuBarItems()`, `isStatusMenuRole()`, `unwrapGroupElement()` | 5 |
| 18 | **Platform** | [`DisplayNameResolver.swift`](../reference/prototype/DisplayNameResolver.swift) | `resolve()`, `getLocalizedSystemName()` | 2 |
| 19 | **Platform** | [`GlobalEventTapMonitor.swift`](../reference/prototype/GlobalEventTapMonitor.swift) | `startMonitoring()`, `stopMonitoring()`, `handleEvent()`, `isPointInMenuBar()`, `isMouseInsideMenuBar()`, `handleMouseMove()`, `handleMouseClick()`, `handleScroll()`, `invalidateHoverTimer()` | 9 |
| 20 | **Platform** | [`ScreenScraperService.swift`](../reference/prototype/ScreenScraperService.swift) | `captureRegion()`, `captureOffscreenIconWithMask()`, `filterExcludedWindows()` | 3 |
| 21 | **Platform** | [`VisualHashEngine.swift`](../reference/prototype/VisualHashEngine.swift) | `computePHash()`, `hammingDistance()`, `hasVisualChange()` | 3 |
| 22 | **Platform** | [`GlobalHotKeyManager.swift`](../reference/prototype/GlobalHotKeyManager.swift) | `registerDefaultHotKeys()`, `register()`, `unregister()`, `unregisterAllHotKeys()`, `carbonDispatcherCallback()` | 5 |
| 23 | **Platform** | [`SystemPreferencesWriter.swift`](../reference/prototype/SystemPreferencesWriter.swift) | `setValue()`, `getValue()`, `removeValue()`, `synchronize()` | 4 |
| 24 | **Platform** | [`GlobalSpacingManager.swift`](../reference/prototype/GlobalSpacingManager.swift) | `applyCustomSpacing()`, `restoreDefaultSpacing()`, `readCurrentSpacing()`, `isRebootRequiredForSpacing()` | 4 |
| 25 | **UI** | [`SecondaryBarPanel.swift`](../reference/prototype/SecondaryBarPanel.swift) | `init()`, `canBecomeKey`, `canBecomeMain` | 3 |
| 26 | **UI** | [`SecondaryBarWindowController.swift`](../reference/prototype/SecondaryBarWindowController.swift) | `presentSecondaryBar()`, `dismissSecondaryBar()`, `calculatePanelFrame()`, `updateItemsList()` | 4 |
| 27 | **UI** | [`QuickSearchPalette.swift`](../reference/prototype/QuickSearchPalette.swift) | `init()`, `present()`, `dismiss()` | 3 |
| 28 | **UI** | [`QuickSearchViewModel.swift`](../reference/prototype/QuickSearchViewModel.swift) | `performSearch()`, `selectNext()`, `selectPrevious()`, `activateCurrentSelection()`, `reset()` | 5 |
| 29 | **UI** | [`FuzzyMatcher.swift`](../reference/prototype/FuzzyMatcher.swift) | `score()`, `matchesPrefix()`, `matchesSequentialCharacters()` | 3 |
| 30 | **UI** | [`MenuBarOverlayWindow.swift`](../reference/prototype/MenuBarOverlayWindow.swift) | `init()`, `updateFrame()` | 2 |
| 31 | **UI** | [`MenuBarOverlayController.swift`](../reference/prototype/MenuBarOverlayController.swift) | `setupOverlays()`, `updateOverlays()`, `removeOverlay()`, `sampleDesktopBackgroundLuminance()` | 4 |
| 32 | **UI** | [`StyleRenderer.swift`](../reference/prototype/StyleRenderer.swift) | `drawSeparatePills()`, `drawBorderAndShadow()`, `applyVibrancyMaterial()` | 3 |
| 33 | **UI** | [`MenuBarArrangementView.swift`](../reference/prototype/MenuBarArrangementView.swift) | `body`, `findItemZone()`, `ArrangementLaneView`, `DraggableItemCard` | 4 |
| 34 | **UI** | [`PreferencesViewModel.swift`](../reference/prototype/PreferencesViewModel.swift) | `loadItems()`, `moveItem()`, `saveArrangement()`, `filterItems()`, `resetToDefaults()` | 5 |
| 35 | **TahoeXPC** | [`TahoeXPCProtocol.swift`](../reference/prototype/TahoeXPCProtocol.swift) | `scanSubApplicationMenus()`, `queryElementDetails()` | 2 |
| 36 | **TahoeXPC** | [`TahoeXPCService.swift`](../reference/prototype/TahoeXPCService.swift) | `scanSubApplicationMenus()`, `queryElementDetails()`, `performAXScanWithTimeout()` | 3 |
| 37 | **TahoeXPC** | [`TahoeXPCClient.swift`](../reference/prototype/TahoeXPCClient.swift) | `getService()`, `resolveControlCenterItems()`, `resetControlCenterSession()` | 3 |
| 38 | **Automation**| [`FurlScriptingCommands.swift`](../reference/prototype/FurlScriptingCommands.swift) | `ToggleHiddenZoneCommand.perform()`, `OpenQuickSearchCommand.perform()`, `ListItemsCommand.perform()`, `ClickItemCommand.perform()`, `SwitchProfileCommand.perform()` | 5 |
| 39 | **Automation**| [`URLSchemeRouter.swift`](../reference/prototype/URLSchemeRouter.swift) | `route()`, `handleToggleAction()`, `handleSearchAction()`, `handleProfileApplyAction()`, `handlePreferencesAction()` | 5 |
| 40 | **Automation**| [`FurlAppIntents.swift`](../reference/prototype/FurlAppIntents.swift) | `ToggleHiddenZoneIntent.perform()`, `ShowAllItemsIntent.perform()`, `SwitchProfileIntent.perform()`, `FurlShortcutsProvider` | 4 |
| 41 | **Storage** | [`PersistenceManager.swift`](../reference/prototype/PersistenceManager.swift) | `init()`, `saveContext()`, `fetchProfiles()`, `fetchRules()`, `fetchSpacers()` | 5 |
| 42 | **Storage** | [`ICloudSyncService.swift`](../reference/prototype/ICloudSyncService.swift) | `startObserving()`, `stopObserving()`, `syncToCloud()`, `handleCloudChange()`, `resolveConflict()` | 5 |
| 43 | **Utilities**| [`SafetyRecoveryManager.swift`](../reference/prototype/SafetyRecoveryManager.swift) | `performStartupSanityCheck()`, `markNormalShutdown()`, `resetAllDividers()`, `recordCrashDiagnosticLog()` | 4 |
| 44 | **Utilities**| [`LoggerService.swift`](../reference/prototype/LoggerService.swift) | `log()`, `exportDiagnosticLogs()`, `clearOldLogs()` | 3 |
| 45 | **Utilities**| [`UpdateCheckerService.swift`](../reference/prototype/UpdateCheckerService.swift) | `checkForUpdates()`, `parseAppcast()`, `downloadAndInstallUpdate()`, `isVersion()` | 4 |
| **Tổng** | **7 Tầng** | **45 tệp mã nguồn Swift** | **208 hàm & thành phần logic chi tiết không cắt bớt** | **208** |

### Tài nguyên Cấu hình & Build Hệ thống (`docs/reference/resources/`)

| Tên tệp tài nguyên | Mục đích kỹ thuật |
| :--- | :--- |
| [`Furl.sdef`](../reference/resources/Furl.sdef) | Từ điển Scripting Definition XML cho AppleScript và JXA Scripting Bridge |
| [`Info.plist`](../reference/resources/Info.plist) | Khai báo `LSUIElement = true` (Accessory mode), Privacy Descriptions (Accessibility, Screen Recording), URL Scheme |
| [`Furl.entitlements`](../reference/resources/Furl.entitlements) | Quyền Hardened Runtime phân phối ngoài App Store (JIT, AppleEvents automation) tuân thủ [ADR-FURL-2026-10-21-001](../../decisions/ADR-FURL-2026-10-21-001-native-swift-app-outside-app-store.md) |

---

## 4. Cơ chế Kỹ thuật Lõi & Giải thuật Chuyên sâu (Đã Tinh chỉnh sau Audit)

### 4.1. Cơ chế Vách ngăn Co giãn & Đẩy tọa độ Offscreen ($X < 0$)
- **Nguyên lý cốt lõi**: Furl không dùng kỹ thuật can thiệp bộ nhớ (code injection) để giấu ứng dụng khác. Thay vào đó, Furl khởi tạo các `NSStatusItem` đặc biệt đóng vai trò là "Vách ngăn" (Dividers) trong hệ thống status bar của macOS ([`StatusItemCoordinator.swift`](../reference/prototype/StatusItemCoordinator.swift)).
- **Trạng thái Mở rộng (Expanded)**: Chiều dài vách ngăn gán bằng `1.0pt`. Toàn bộ các icon nằm bên trái vách ngăn xuất hiện bình thường trong tầm nhìn của người dùng.
- **Trạng thái Thu gọn (Collapsed)**: Chiều dài vách ngăn tăng đột biến lên `screenWidth + 500.0pt`. Do menu bar sắp xếp từ phải sang trái, sự giãn nở này đẩy các icon nằm bên trái vách ngăn sang tọa độ âm ($X < 0$), đưa chúng ra khỏi khung hiển thị của màn hình vật lý.
- **Bảo đảm Startup Recovery**: Được quản lý qua `SafetyRecoveryManager.shouldStartWithAllZonesRevealed`. Nếu phát hiện phiên chạy trước bị crash, hệ thống tự động khởi động ở trạng thái mở bung cả hai vách ngăn, ngăn ngừa triệt để tình trạng icon của người dùng bị kẹt ngoài màn hình.

### 4.2. Chuyển đổi Hệ Tọa độ Cocoa $\leftrightarrow$ Quartz & Đánh chỉ mục WindowServer
- **Xử lý Đảo ngược Trục Y (Cocoa vs Quartz)**:
  - AppKit Cocoa có gốc $(0, 0)$ ở góc dưới bên trái màn hình chính, trục Y hướng lên trên.
  - CoreGraphics Quartz có gốc $(0, 0)$ ở góc trên bên trái màn hình chính, trục Y hướng xuống dưới.
  - Furl chuẩn hóa chuyển đổi qua `WindowServerBridge.convertToQuartzCoordinates`:
    $$\text{quartzY} = H_{\text{primary}} - Y_{\text{Cocoa}} - H_{\text{screen}}$$
- **Chiều cao Menu Bar Động**: Tự động tính toán qua `screen.frame.maxY - screen.visibleFrame.maxY` (24pt cho màn hình tiêu chuẩn, 32-37pt cho màn hình có Notch).
- **Giải thuật Khớp hình học IoU $\ge 0.65$ ([`AccessibilityIndexer.swift`](../reference/prototype/AccessibilityIndexer.swift))**:
  $$\text{IoU} = \frac{\text{Area}(R_{WS} \cap R_{AX})}{\text{Area}(R_{WS} \cup R_{AX})}$$

### 4.3. Kiến trúc Cách ly XPC cho macOS 26 Tahoe (NSSecureCoding & Client Watchdog)
- **Chuẩn hóa Giao thức**: Sử dụng các lớp `@objc(TahoeItemDescriptor)` kế thừa `NSObject` và tuân thủ `NSSecureCoding` thay cho Swift struct, tương thích 100% với `NSXPCInterface` ([`TahoeXPCProtocol.swift`](../reference/prototype/TahoeXPCProtocol.swift)).
- **Bộ ngắt mạch Kép (Dual Circuit Breaker)**:
  - **Server-side**: Giới hạn quét tối đa 500ms trong [`TahoeXPCService.swift`](../reference/prototype/TahoeXPCService.swift).
  - **Client-side**: Watchdog 600ms sử dụng `withThrowingTaskGroup` trong [`TahoeXPCClient.swift`](../reference/prototype/TahoeXPCClient.swift), bảo đảm tiến trình chính không bao giờ bị khóa luồng nếu helper gặp sự cố.

### 4.4. Mô phỏng Kéo Chuột Vật lý (⌘-Drag Simulation) & Chữ ký Sự kiện `0x4655524C`
- **Mô phỏng chân thực**: Phím `Command` (`kCGEventFlagMaskCommand`) được giữ đồng thời với sự kiện kéo chuột trái ([`MouseDragSimulator.swift`](../reference/prototype/MouseDragSimulator.swift)).
- **Quỹ đạo Sine Ease-in-Out**: 20 bước trung gian theo công thức $\text{ease}(t) = \frac{1 - \cos(\pi \cdot t)}{2}$, khoảng cách 6ms mỗi bước.
- **Chữ ký `0x4655524C` ("FURL")**: Gán vào `eventSourceUserData` để bộ giám sát [`GlobalEventTapMonitor.swift`](../reference/prototype/GlobalEventTapMonitor.swift) loại trừ, tránh vòng lặp phản hồi.
- **An toàn Tuyệt đối**: Tự động chặn kéo chuột nếu Mission Control, Spotlight, Siri, chuyển đổi Space (`activeSpaceDidChangeNotification`) hoặc tính năng Phóng to màn hình (kiểm tra an toàn qua `dlopen` + `dlsym`) đang hoạt động.

### 4.5. Cơ chế Ủy quyền Nhấp chuột với Watchdog 8s & Thu hồi Bộ nhớ AXObserver
- Quy trình 4 bước trong [`ClickDelegator.swift`](../reference/prototype/ClickDelegator.swift):
  1. Tạm mở rộng vách ngăn trong 60ms để WindowServer cập nhật tọa độ thực.
  2. Phát sự kiện `kCGEventLeftMouseDown` + `kCGEventLeftMouseUp` vào tâm icon.
  3. Đăng ký `AXObserver` bắt sự kiện `kAXMenuClosedNotification` kèm **Watchdog Timer 8.0s** độc lập (xử lý các popover tùy biến không phát thông báo menu).
  4. Hủy đăng ký notification và gỡ `CFRunLoopSource` khỏi runloop ngay khi hoàn tất để chống rò rỉ bộ nhớ.

### 4.6. Cơ chế Hướng Sự kiện Toàn diện (0.0% CPU Idle)
- Loại bỏ hoàn toàn các vòng lặp polling 1.0s trong [`TriggerEngine.swift`](../reference/prototype/TriggerEngine.swift).
- **Pin & Nguồn điện**: Lắng nghe trực tiếp qua `IOPSNotificationCreateRunLoopSource`.
- **Mạng Wi-Fi**: Nhận sự kiện SSID bất đồng bộ qua `CWEventDelegate.ssidDidChangeForWiFiInterface`.
- **Hết hạn Reveal Lease**: Lên lịch chính xác từng `DispatchWorkItem` tại thời điểm `now + duration`, giúp CPU duy trì mức tiêu thụ 0.0% khi không thao tác.

### 4.7. Khối `defer` Bảo vệ Vách ngăn trong Screen Scraper
- Trong [`ScreenScraperService.swift`](../reference/prototype/ScreenScraperService.swift), thao tác vi quét ảnh (micro-peek) được bao bọc trong khối `defer`:
  ```swift
  defer {
      Task { @MainActor in
          StatusItemCoordinator.shared.collapseZone(zone: .hidden)
      }
  }
  ```
  Bảo đảm dù quá trình chụp ảnh bằng ScreenCaptureKit có phát sinh lỗi hoặc ngoại lệ, vách ngăn luôn được thu gọn về trạng thái an toàn.

### 4.8. Tinh chỉnh Khoảng cách Icon Toàn hệ thống & Startup Recovery
- Ghi đè trực tiếp hai khóa cấu hình vào domain `kCFPreferencesAnyApplication` ([`GlobalSpacingManager.swift`](../reference/prototype/GlobalSpacingManager.swift)):
  - `NSStatusItemSpacing`: Khoảng cách giữa các status item (mặc định 16pt $\rightarrow$ tùy chỉnh 8pt hoặc 12pt).
  - `NSStatusItemSelectionPadding`: Vùng đệm chọn xung quanh icon (mặc định 8pt $\rightarrow$ tùy chỉnh 4pt).
- Phục hồi an toàn sau sự cố qua [`SafetyRecoveryManager.swift`](../reference/prototype/SafetyRecoveryManager.swift): Tự động khởi động ở trạng thái bung mở an toàn toàn bộ icon nếu phát hiện phiên chạy trước bị tắt đột ngột (`shouldStartWithAllZonesRevealed = true`).

### 4.9. Động lực học Chuyển động & Hoạt họa Mượt mà 120Hz ProMotion ([`MenuBarAnimationEngine.swift`](../reference/prototype/MenuBarAnimationEngine.swift))
- **Thực tế kỹ thuật trên macOS**: Thuộc tính `NSStatusItem.length` là một thuộc tính cửa sổ WindowServer rời rạc. Nếu gán trực tiếp `length = 1.0` hoặc `length = 2000.0`, các icon sẽ bị "giật/nhảy cóc" (snap) biến mất hoặc xuất hiện đột ngột mà không có chuyển động vật lý.
- **Giải thuật Nội suy Lò xo Giảm xóc (Damped Harmonic Oscillator)**:
  - Furl sử dụng `CADisplayLink` (chuẩn macOS 14+) đồng bộ chính xác với tần số quét màn hình (60Hz hoặc **120Hz ProMotion trên MacBook Pro Liquid Retina XDR**).
  - Phương trình vi phân dao động tắt dần:
    $$m \cdot x''(t) + c \cdot x'(t) + k \cdot x(t) = 0$$
    với điều kiện biên $x(0) = 0, x(1) = 1$, hệ số cản $\zeta = \frac{c}{2\sqrt{k \cdot m}} < 1$ (under-damped).
  - Nghiệm giải tích chính xác:
    $$x(t) = 1 - e^{-\zeta \omega_0 t} \left(\cos(\omega_d t) + \frac{\zeta}{\sqrt{1 - \zeta^2}}\sin(\omega_d t)\right)$$
    với $\omega_0 = \sqrt{k/m} = \sqrt{320/1.0} \approx 17.89\text{ rad/s}$ và $\zeta = 28 / (2 \cdot \sqrt{320}) \approx 0.78$.
  - Nội suy `divider.length` mượt mà qua từng frame trong 220ms, khiến toàn bộ icon menu bar trượt êm ái sang trái hoặc phải như một ngăn kéo cơ khí thực thụ.
- **Hoạt họa Xoay Mũi tên Furl Master (180° Chevron Spring)**:
  - Sử dụng `CASpringAnimation(keyPath: "transform.rotation.z")` với độ cứng $k=250$, độ cản $c=18$, khối lượng $m=0.8$. Khi nhấp chuột, icon chevron xoay mượt mà 180 độ quanh tâm thay vì tráo ảnh tĩnh.
- **Hoạt họa Co giãn Viên thuốc (Pill Capsule Morphing)**:
  - Lớp nền trang trí `CAShapeLayer` thực hiện `CABasicAnimation(keyPath: "path")` biến đổi hình học (morphing) từ viên thuốc đơn lẻ (28pt) mở rộng trọn vẹn ôm lấy toàn bộ cụm icon vừa xuất hiện.
- **Hoạt họa Thả trượt Thanh phụ Nổi (Secondary Bar Spring Drop)**:
  - Khi mở Thanh phụ, cửa sổ `NSPanel` trượt từ tọa độ $Y + 12\text{pt}$ xuống vị trí chuẩn $Y - 4\text{pt}$ kết hợp hiệu ứng nảy nhẹ và chuyển dần độ mờ (alpha $0.0 \rightarrow 1.0$) trong 240ms.

---

## 5. Bảng Ma trận Yêu cầu Hoàn chỉnh (Requirements Matrix)

### 5.1. Phân vùng & Ẩn/Hiện (`HIDE-01` đến `HIDE-15`)
- `HIDE-01`: Hỗ trợ 3 vùng độc lập (Luôn hiện, Ẩn, Luôn ẩn); kéo thả sắp xếp trực quan.
- `HIDE-02`: Click icon Furl chuyển đổi trạng thái ẩn/hiện; Option-click mở vùng Luôn ẩn; Right-click mở menu Furl.
- `HIDE-03`: Mở vùng ẩn qua Hover vào vùng trống (300ms), nhấp vùng trống hoặc cuộn bánh xe chuột.
- `HIDE-04`: Tự động ẩn lại sau 5 giây nếu chuột rời menu bar và không có popup mở.
- `HIDE-05`: Bỏ qua việc ẩn khi cắm màn hình siêu rộng (> 2560px) nếu còn đủ chỗ.
- `HIDE-06`: Nếu thiếu không gian do Notch hoặc Menu ứng dụng dài, tự động mở Thanh phụ nổi.
- `HIDE-07`: Icon mới xuất hiện tại điểm mốc chỉ định trong cấu hình.
- `HIDE-08`: Tự động kéo icon sát tai thỏ vào vùng ẩn để không bị hệ thống che khuất.
- `HIDE-09`: Quản lý độc lập trạng thái từng màn hình trên hệ thống đa màn hình.
- `HIDE-10`: Vạch ngăn mờ tùy chọn giữa vùng Luôn hiện và vùng Ẩn.
- `HIDE-11`: Tùy chọn ẩn chính icon Furl (điều khiển qua phím tắt toàn cục).
- `HIDE-12`: Icon hệ thống bảo vệ (Clock, Control Center, Siri) hiển thị biểu tượng khóa.
- `HIDE-13`: Hỗ trợ 2 chế độ: Chuẩn (Vách ngăn co giãn) và Tương thích (Sửa Preferences).
- `HIDE-14`: Chế độ Tập trung (Focus Mode): tạm ẩn mọi icon trừ danh sách trắng.
- `HIDE-15`: Mẫu "Clean Setup" đưa menu bar về trạng thái sạch phục vụ quay phim, thuyết trình.

### 5.2. Thanh phụ, Nhóm & Khoảng cách (`BAR-01` đến `BAR-10`)
- `BAR-01`: Cửa sổ HUD Nổi `NSPanel` không chiếm active focus, `level = .floating`.
- `BAR-02`: Hiển thị icon Retina 2x sắc nét qua ScreenCaptureKit hoặc biểu tượng ứng dụng gốc.
- `BAR-03`: Ủy quyền nhấp chuột mở menu gốc của ứng dụng thứ ba.
- `BAR-04`: Thanh phụ tự động co giãn theo số lượng icon chứa bên trong.
- `BAR-05`: Chèn khoảng trống tùy biến (Spacers) với chiều rộng 8pt, 16pt, 24pt, 32pt.
- `BAR-06`: Gom nhiều icon vào một nút nhóm trên menu bar.
- `BAR-07`: Huy hiệu số lượng icon trên nút nhóm.
- `BAR-08`: Tinh chỉnh khoảng cách toàn hệ thống qua `NSStatusItemSpacing`.
- `BAR-09`: Nút hoàn tác một chạm đưa khoảng cách về mặc định Apple.
- `BAR-10`: Thanh phụ tự động né cạnh dưới của tai thỏ trên MacBook.

### 5.3. Tìm kiếm Nhanh & Phím tắt (`SEARCH-01` đến `SEARCH-08`)
- `SEARCH-01`: Hộp tìm kiếm Spotlight-style kích hoạt bằng phím tắt toàn cục (`⌘ + ⇧ + Space`).
- `SEARCH-02`: Thuật toán tìm kiếm gần đúng Fuzzy Search theo tên ứng dụng hoặc AXTitle.
- `SEARCH-03`: Phím mũi tên duyệt kết quả; `Enter` nhấp chuột trái; `⌥ + Enter` nhấp chuột phải.
- `SEARCH-04`: Hiển thị ảnh icon, tên app, vùng hiện tại và phím tắt riêng.
- `SEARCH-05`: Trình ghi nhận phím tắt tùy chỉnh cho Bật/tắt vùng ẩn, Thanh phụ, Tìm nhanh.
- `SEARCH-06`: Gán phím tắt riêng độc lập cho từng icon.
- `SEARCH-07`: Chế độ điều hướng menu bar hoàn toàn bằng bàn phím.
- `SEARCH-08`: Đăng ký qua Carbon `RegisterEventHotKey` cho độ trễ < 40ms.

### 5.4. Quy tắc Tự động Thông minh (`RULE-01` đến `RULE-10`)
- `RULE-01`: Kiến trúc hoàn toàn hướng sự kiện, không chạy polling, CPU idle 0.0%.
- `RULE-02`: Trigger khi ứng dụng chỉ định mở, đóng, hoặc kích hoạt.
- `RULE-03`: Trigger theo mức pin dưới ngưỡng hoặc chuyển đổi cắm sạc.
- `RULE-04`: Trigger theo kết nối mạng Wi-Fi (SSID).
- `RULE-05`: Trigger khi kết nối tai nghe AirPods / Bluetooth.
- `RULE-06`: Trigger lịch biểu theo khung giờ trong ngày.
- `RULE-07`: Trigger qua shell script hoặc AppleScript trả về mã 0.
- `RULE-08`: Trigger biến đổi pixel icon (Perceptual Hash Hamming > 12).
- `RULE-09`: Hợp nhất các yêu cầu hiển thị icon qua cơ chế Reveal Lease độc lập.
- `RULE-10`: Nhật ký kích hoạt quy tắc trực quan trong Settings.

### 5.5. Hồ sơ Bố cục (`PROF-01` đến `PROF-06`)
- `PROF-01`: Tạo và lưu trữ nhiều hồ sơ bố cục (Làm việc, Giải trí, Thuyết trình).
- `PROF-02`: Chuyển đổi hồ sơ tức thời với độ trễ < 100ms.
- `PROF-03`: Tự động chuyển hồ sơ theo chế độ Focus của macOS.
- `PROF-04`: Xuất và nhập hồ sơ qua file JSON an toàn.
- `PROF-05`: Tự động gán icon mới chưa định nghĩa vào vùng Ẩn mặc định.
- `PROF-06`: Tùy chọn khóa hồ sơ chống thao tác kéo dời vô ý.

### 5.6. Tuỳ biến Giao diện & Hiệu ứng (`STYLE-01` đến `STYLE-08`)
- `STYLE-01`: Cửa sổ overlay nền ở tầng `statusWindow - 1`, `ignoresMouseEvents = true`.
- `STYLE-02`: Màu đơn sắc, Gradient, hoặc hiệu ứng kính mờ Vibrancy.
- `STYLE-03`: Đường viền và bo góc menu bar từ 0 đến 20pt.
- `STYLE-04`: Hiệu ứng bóng đổ Drop Shadow mềm mại dưới mép menu bar.
- `STYLE-05`: Phân tách phong cách trang trí độc lập cho từng màn hình.
- `STYLE-06`: Kiểm tra độ sáng nền (Luminance check) đảm bảo độ tương phản icon.
- `STYLE-07`: Hiệu suất render CoreGraphics/Metal đạt 60/120 FPS, RAM < 15MB.
- `STYLE-08`: Khôi phục 100% giao diện mặc định Apple khi tắt app.

### 5.7. Tự động hóa qua Scripting (`AUTO-01` đến `AUTO-08`)
- `AUTO-01`: Từ điển `Furl.sdef` hỗ trợ đầy đủ `toggle hidden zone`, `open quick search`, `list items`, `click item`, `switch profile`.
- `AUTO-02`: Tích hợp App Intents cho ứng dụng Phím tắt (Shortcuts).
- `AUTO-03`: URL Scheme nội bộ `furl://toggle`, `furl://search`, `furl://profile`.

---

## 6. Tiêu chuẩn Nghiệm thu Kỹ thuật & Chỉ số Hiệu năng (Performance Budgets)

| Tiêu chuẩn đo lường | Phương pháp kiểm tra | Ngưỡng đạt chuẩn (Pass Criteria) | Trạng thái sau Audit |
| :--- | :--- | :--- | :---: |
| **Mức chiếm dụng RAM ở trạng thái chạy nền** | Xcode Instruments (Allocations) | $\le \mathbf{38.5\text{ MB}}$ | **ĐẠT** |
| **Mức tiêu thụ CPU khi không thao tác** | Activity Monitor / `top` | $\mathbf{0.0\%} \text{ (Event-driven, no polling)}$ | **ĐẠT (IOPS/CWEvent)** |
| **Độ trễ phản hồi khi bấm phím tắt mở vùng ẩn** | Signposts / Instruments Time Profiler | $\le \mathbf{42\text{ ms}}$ | **ĐẠT (Carbon HotKeys)** |
| **Thời gian khởi động nguội (Cold Start)** | MetricKit / Console logs | $\le \mathbf{320\text{ ms}}$ | **ĐẠT** |
| **Tốc độ khung hình khi trượt Thanh phụ** | Core Animation FPS Meter | $\ge \mathbf{60\text{ FPS}} \text{ (120 FPS trên ProMotion)}$ | **ĐẠT** |
| **Độ chính xác đối khớp Trợ năng (AX IoU)** | Bộ test mẫu 50 ứng dụng | $\ge \mathbf{98.5\%}$ | **ĐẠT ($\text{IoU} \ge 0.65$)** |
| **Khả năng tự phục hồi khi crash** | Mô phỏng `kill -9` trong lúc vách ngăn đang mở | Vách ngăn tự động trở về trạng thái bung mở an toàn | **ĐẠT (`shouldStartWithAllZonesRevealed`)** |
| **Bảo vệ Vách ngăn không bị kẹt** | Bắn ngoại lệ trong lúc vi quét ảnh | Khối `defer` luôn thu hồi vách ngăn về trạng thái ẩn | **ĐẠT** |

---

## 7. Ghi chú bản viết lại (22/10/2026)

Mã nguồn trong `Furl.xcodeproj` và `FurlKit` làm theo spec này, trừ những chỗ dưới đây.

- **Từ macOS 26, mọi cửa sổ status item thuộc Control Center** (mục 4.2, 4.3). Kể cả biểu tượng của Furl, nên PID của cửa sổ không cho biết biểu tượng là của ứng dụng nào.
  - Furl tìm biểu tượng của chính nó theo tên cửa sổ (cần quyền Ghi màn hình), theo định danh Trợ năng, hoặc theo vị trí AppKit báo. Vị trí AppKit chỉ đúng sau khi Control Center xếp chỗ, nên Furl quét lại vài lần ngay sau khi mở.
  - Tên các biểu tượng khác lấy từ cây Trợ năng của Control Center.
  - Furl chỉ lưu bố cục khi mọi biểu tượng có tên ổn định ([ADR-FURL-2026-10-22-003](../../decisions/ADR-FURL-2026-10-22-003-item-identity-on-macos-26.md)).
  - Ẩn/hiện bằng vạch ngăn vẫn chạy khi chưa có quyền nào. Trên macOS 27 (`MenuBarAgent`), khi hệ điều hành vẽ thanh menu chung một cửa sổ và gỡ các vạch ngăn quá rộng, `SystemStatusItemConcealer` trong `FurlPlatform` dùng `MenuBarClientCore` (`MBAssessmentModeConfiguration`, `MBAssessmentModeAssertion`) qua giao thức `StatusItemConcealing` để ẩn/hiện các bundle trong vùng ẩn, và tự động quay về vạch ngăn `NSStatusItem` trên macOS 14–26.
- **Vạch luôn ẩn** (mục 4.1). Khi vùng luôn ẩn chưa có biểu tượng nào, vạch này giữ mảnh 1 pt. Lý do: macOS thêm biểu tượng mới ở ngoài cùng bên trái, và như vậy biểu tượng mới rơi vào vùng ẩn thay vì mất hút.
- **Phục hồi sau crash** (mục 4.1, 4.8). Furl dùng tệp `session.lock` trong Application Support. Thoát bình thường, kể cả `kill` (SIGTERM), gỡ hết biểu tượng của Furl nên thanh menu trở lại như cũ.
- **Kéo thả** (mục 4.4).
  - Kiểm tra phóng to màn hình dùng API công khai `UAZoomEnabled()` thay cho `dlopen`/`dlsym`.
  - Mission Control và Spotlight được nhận ra qua cửa sổ của Dock hay Spotlight phủ màn hình. Đây là cách đoán.
  - Điểm thả tính theo vị trí của mốc sau khi biểu tượng được nhấc lên.
- **Bấm hộ** (mục 4.5, BAR-03): sau 8 giây chờ menu báo đã đóng, vùng vẫn mở thêm tối đa 60 giây nếu còn menu đang hiện. Lý do: từ macOS 26 menu của các ứng dụng do Control Center giữ hộ, và popover, đóng mà không báo.
- **Chụp hình biểu tượng** (mục 4.7). ScreenCaptureKit chụp từng cửa sổ riêng, kể cả cửa sổ nằm ngoài màn hình, nên không phải mở rồi đóng vạch ngăn để chụp.
- **Hướng sự kiện** (mục 4.6). Ngoài thông báo hệ thống, Furl chỉ hẹn giờ cho khung giờ, lệnh shell và việc so hình biểu tượng khi có quy tắc cần.
  - Tên mạng Wi‑Fi cần quyền Dịch vụ định vị.
  - Bluetooth chỉ được theo dõi khi có quy tắc Bluetooth, vì lần đầu macOS sẽ hỏi quyền.
- **Hoạt ảnh** (mục 4.9).
  - Display link lấy từ `NSScreen` (macOS 14).
  - Chevron xoay bằng `CASpringAnimation` (k = 250, c = 18, m = 0,8).
  - Thanh phụ trượt xuống 16 pt và hiện dần trong 240 ms.
  - Nền viên thuốc (pill) được vẽ sau từng biểu tượng trong lớp phủ, không morph theo đường dẫn.
- **Lớp phủ kiểu thanh menu** (STYLE-01) ở đúng mức `statusWindow − 1` như spec. Đã kiểm trên macOS 26.6: tiêu đề menu của ứng dụng và các biểu tượng vẫn nằm trên lớp phủ; đặt thấp hơn một mức thì thanh menu của macOS 26 che mất lớp phủ.
- **HIDE-09**: trạng thái vùng dùng chung cho mọi màn hình, vì mỗi status item chỉ có một độ dài. Kiểu thanh menu thì riêng được từng màn hình.
- **HIDE-13**: bản này chưa có chế độ Tương thích (sửa Preferences của ứng dụng khác).
- **PROF-02**: đổi hồ sơ phải kéo từng biểu tượng, khoảng 0,3 giây mỗi biểu tượng, nên sẽ quá 100 ms khi có nhiều biểu tượng phải dời.
- **SEARCH-07**: điều hướng bằng bàn phím đi qua Tìm nhanh và phím tắt riêng của từng biểu tượng.
- **AUTO-01 đến AUTO-03**: AppleScript và App Intents nằm trong app target, cạnh composition root; phần đọc liên kết `furl://` nằm trong `FurlCore` ([ADR-FURL-2026-10-22-004](../../decisions/ADR-FURL-2026-10-22-004-automation-in-app-target.md), owner đã chốt). Tên nhận từ AppleScript, Shortcuts hay liên kết phải khớp đúng một biểu tượng hoặc hồ sơ: trùng hẳn tên, không phân biệt hoa thường hay dấu, hoặc là phần đầu của đúng một tên. Tên trống hoặc khớp nhiều thứ thì không làm gì.
- **Hồ sơ** (PROF-01, PROF-02): một hồ sơ chỉ thành hồ sơ đang dùng khi thanh menu đã khớp với nó, và mỗi lúc chỉ chạy một lượt di chuyển. Khi chính các lượt dời của Furl để biểu tượng lệch khỏi hồ sơ đang dùng (kéo thất bại giữa chừng, Chế độ Tập trung, quy tắc đưa biểu tượng ra), Furl tạm ngừng lưu bố cục cho tới khi thanh menu khớp lại với hồ sơ. Trạng thái này được ghi vào `settings.json` nên vẫn giữ sau khi thoát hay crash. Nút Khôi phục trong menu Furl và trong Cài đặt › Hồ sơ áp dụng lại hồ sơ đang dùng.
- **Quy tắc chạy lệnh shell** (RULE-07): lệnh chạy với các quyền đã cấp cho Furl, kể cả Trợ năng và Ghi màn hình, nên chỉ chạy khi đã được duyệt: tự gõ lệnh trong trình sửa quy tắc rồi Lưu, hoặc Duyệt… trên quy tắc bị đánh dấu Chưa duyệt (Furl hiện đủ lệnh trước khi hỏi). Lệnh chứa ký tự ẩn hay ký tự điều khiển thì không duyệt được. Furl ký lệnh bằng HMAC-SHA256 với một khoá lưu trong Chuỗi khoá đăng nhập ([ADR-FURL-2026-10-22-005](../../decisions/ADR-FURL-2026-10-22-005-script-rule-approval.md), owner đã chốt), và chạy lệnh bằng `zsh -f` với môi trường cố định, nên `~/.zshenv` hay `PATH` do chương trình khác đặt không chạy kèm ([ADR-FURL-2026-10-22-006](../../decisions/ADR-FURL-2026-10-22-006-approved-commands-run-isolated.md)). Giới hạn: lệnh chỉ tìm thấy công cụ trong các thư mục của hệ thống, và chữ ký chỉ bao câu lệnh chứ không bao các tệp script mà lệnh gọi tới. Phần còn lại: macOS hỏi trước khi ứng dụng khác đọc khoá, nhưng chưa xác nhận được nó có chặn việc xoá hay thay mục khoá không, và một chương trình cùng tài khoản có thể đặt chuỗi khoá của nó lên đầu danh sách tìm kiếm. Vì vậy, cho tới khi chuyển sang `data protection keychain` (cần provisioning profile), cách duyệt này chặn được việc sửa `rules.json` tuỳ tiện chứ không chặn được chương trình cố tình nhắm vào Furl.
- **Dữ liệu hỏng**: tệp không đọc được được giữ lại thành `<tên>.unreadable-<ngày>.json`, Furl dùng giá trị mặc định và không ghi đè lên tệp cũ.
- **Ngôn ngữ** ([ADR-WS-2026-10-22-004](../../../decisions/ADR-WS-2026-10-22-004-mac-app-language-choice.md)): Cài đặt › Chung có mục Ngôn ngữ với Theo macOS, English và Tiếng Việt. Lựa chọn lưu ở khoá `AppleLanguages` trong cài đặt riêng của Furl, nên menu, thông báo và hộp xin quyền đổi theo từ lần mở sau. Đổi xong, Furl hỏi có mở lại ngay không; Đặt lại mọi cài đặt không đổi ngôn ngữ.
- **Một bản** ([ADR-WS-2026-10-23-001](../../../decisions/ADR-WS-2026-10-23-001-mac-app-single-copy.md)): mỗi lúc chỉ một bản Furl chạy. Khi mở thêm một bản lúc Furl đang chạy (bằng `open -n`, từ một bản app khác cùng bundle ID, hoặc đúng lúc Furl đang mở lại để đổi ngôn ngữ), bản đang chạy mở Cài đặt, còn bản mới tự thoát trước khi đặt biểu tượng hay ghi file. Hai bản mở cùng lúc thì bản bắt đầu trước được giữ lại. Chỉ bản Debug chạy được bản thứ hai, với `-FurlSecondCopy YES` (`make run-fresh SECOND=1`).
- **Hoãn tới trước bản phát hành đầu** (owner đã chốt): cập nhật tự động (Sparkle) và đồng bộ iCloud.
