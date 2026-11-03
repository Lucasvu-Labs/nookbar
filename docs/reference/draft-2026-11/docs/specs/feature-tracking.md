# Furl Feature & Module Tracking Matrix

**Updated:** 2026-11-03  
**Scope:** Toàn bộ 6 module (`Furl`, `FurlScanner`, `FurlScannerInterface`, `FurlStorage`, `FurlCore`, `FurlPlatform`, `FurlUI`) và 11 màn hình Settings (`General`, `Menu Bar`, `Secondary Bar`, `Rules`, `Profiles`, `Appearance`, `Shortcuts`, `Widgets`, `Advanced`, `Permissions`, `About`).

---

## 1. Tổng quan trạng thái theo Module

| Module | Đường dẫn chính | Trách nhiệm | Trạng thái | Kiểm thử / Xác minh |
|---|---|---|---|---|
| **`Furl` (App Host)** | [`Furl/AppDelegate.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/Furl/AppDelegate.swift), [`Furl/FurlRuntime.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/Furl/FurlRuntime.swift), [`Furl/FurlScripting.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/Furl/FurlScripting.swift), [`Furl/FurlIntents.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/Furl/FurlIntents.swift) | Khởi chạy đơn bản (`SingleCopyLaunch`), gắn `MainMenu`, xử lý URL `furl://`, AppleScript (`Furl.sdef`), AppIntents / Focus Filter | **WORKING (100%)** | `SingleCopyTests`, `MainMenuTests`, `BehaviourTests.commands`, `make build` |
| **`FurlScanner` & `FurlScannerInterface`** | [`FurlScanner/main.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/FurlScanner/main.swift), [`FurlKit/Sources/FurlScannerInterface/FurlScannerProtocol.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/FurlKit/Sources/FurlScannerInterface/FurlScannerProtocol.swift) | Dịch vụ XPC (`com.lucasvu-labs.furl.scanner`) đọc cửa sổ status bar (`CGWindowListCopyWindowInfo` layer 24/25) và thuộc tính Accessibility (`AXExtrasMenuBar`) | **WORKING (100%)** | `ScannerServiceClientTests` |
| **`FurlStorage`** | [`FurlKit/Sources/FurlStorage/FurlFiles.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/FurlKit/Sources/FurlStorage/FurlFiles.swift) | Lưu trữ nguyên tử (`AtomicJSONFile`, quyền `0700`/`0600`) cho `settings.json`, `profiles.json`, `rules.json`, `layout.json`, `rule-log.json` | **WORKING (100%)** | `FurlFilesTests` |
| **`FurlCore`** | [`FurlKit/Sources/FurlCore/`](file:///Users/VanAnh/WorkSpace/Personal/furl/FurlKit/Sources/FurlCore) (`Settings.swift`, `Profiles.swift`, `Rules.swift`, `Appearance.swift`, `Arrangement.swift`, `FurlCommand.swift`, `FuzzySearch.swift`, `Zones.swift`) | Mô hình miền, bộ lập kế hoạch sắp xếp (`ArrangementPlanner`), đánh giá quy tắc (`RuleEvaluator`), tìm kiếm mờ (`FuzzySearch`), phân tích URL `furl://` | **WORKING (100%)** | `BehaviourTests`, `ZonesAndArrangementTests`, `InterfaceLanguagesTests` |
| **`FurlPlatform`** | [`FurlKit/Sources/FurlPlatform/`](file:///Users/VanAnh/WorkSpace/Personal/furl/FurlKit/Sources/FurlPlatform) (`MenuBarReader.swift`, `IconCapture.swift`, `PointerEvents.swift`, `SystemServices.swift`, `CommandApprovals.swift`) | Quét thanh menu (`SystemMenuBarReader`, hỗ trợ macOS 26 Control Center & macOS 27 `MenuBarAgent`), kéo thả `CGEvent` (`CGEventsItemDragger`), chụp ảnh (`ScreenCaptureIcons`), phím tắt Carbon (`GlobalHotKeys`), quyền hệ thống (`SystemPermissions`) | **WORKING (100%)** | `ScannerServiceClientTests`, `CommandApprovalsTests`, `InterfaceLanguageTests` |
| **`FurlUI`** | [`FurlKit/Sources/FurlUI/`](file:///Users/VanAnh/WorkSpace/Personal/furl/FurlKit/Sources/FurlUI) (`FurlModel.swift`, `MenuBarController.swift`, `Panels.swift`, `RulesController.swift`, `StyleOverlay.swift`, `SettingsWindow.swift`, `SettingsPanes.swift`) | Điều phối trạng thái (`FurlModel`), thanh ngăn `NSStatusItem` & widget (`MenuBarController`), `SecondaryBarView`, `QuickSearchView`, `StyleOverlayController`, 11 màn hình Settings | **WORKING (100%)** | `FurlModelTests`, `MainMenuTests`, `LanguageModelTests` |

---

## 2. Nhật ký các điểm `PARTIAL` / `DEAD_CONFIG` phát hiện qua Subagent Audit & Đã khắc phục

| Mã | Màn hình / Module | Phát hiện từ Subagent Audit | Trạng thái sau sửa | Giải pháp đã triển khai |
|---|---|---|---|---|
| **FIX-01** | `Rules` › `AutomationURLsSection` & [`FurlCommand.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/FurlKit/Sources/FurlCore/FurlCommand.swift#L45-L64) | 2 nút **Run** (`furl://quick-search` và `furl://focus-mode`) không chạy vì `FurlCommand.init?(url:)` chỉ nhận `"search"` và `"focus"`. | **FIXED & VERIFIED** | Mở rộng `FurlCommand.init?(url:)` nhận cả `"search"`, `"quick-search"` và `"focus"`, `"focus-mode"`. Thêm test trong `BehaviourTests.commands`. |
| **FIX-02** | `Advanced` › `Spacing` & `Reset All Settings…` ([`SettingsWindow.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/FurlKit/Sources/FurlUI/SettingsWindow.swift#L664-L680), [`FurlModel.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/FurlKit/Sources/FurlUI/FurlModel.swift#L848-L869)) | `settings.itemSpacing` và `settings.selectionPadding` được ghi xuống file nhưng không đọc lại; bấm `Reset All Settings…` không khôi phục spacing mặc định trên hệ thống. | **FIXED & VERIFIED** | Bổ sung `FurlModel.resetAllSettings()` gọi `services.spacing.apply(spacing: nil, padding: nil)`, đọc fallback từ `settings.itemSpacing`/`selectionPadding` trong `AdvancedPane.onAppear`, kèm unit test `resetSettingsRestoresSpacing`. |
| **FIX-03** | `Rules` › `RuleEditor` ([`SettingsPanes.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/FurlKit/Sources/FurlUI/SettingsPanes.swift#L848-L875)) | `TimeWindow.weekdays` có trong model và bộ đánh giá rule nhưng `RuleEditor` chưa có bộ chọn ngày trong tuần và luôn ghi đè `weekdays = []`. | **FIXED & VERIFIED** | Thêm bộ chọn 7 ngày trong tuần (`Su Mo Tu We Th Fr Sa`) vào `RuleEditor`, giữ nguyên và lưu `weekdays` vào `TimeWindow`. |
| **FIX-04** | `Appearance` › `Separate Pills` ([`StyleOverlay.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/FurlKit/Sources/FurlUI/StyleOverlay.swift#L82-L90)) | Khi bật `A pill behind each item instead of one bar` (`separatePills = true`), viền (`borderWidth`/`borderColor`) và bóng đổ (`shadow`) bị bỏ qua. | **FIXED & VERIFIED** | Áp dụng `.overlay(shape.strokeBorder(...))` và `.shadow(...)` cho từng pill khi `separatePills == true`. |
| **FIX-05** | `Shortcuts` & `Profiles` ([`Texts.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/FurlKit/Sources/FurlUI/Texts.swift#L110-L123), [`SettingsPanes.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/FurlKit/Sources/FurlUI/SettingsPanes.swift#L1151-L1178)) | `Texts.name(of: .switchProfile(id))` trả về chuỗi UUID thay vì tên Profile; `ProfileRow` hiển thị icon `profile.symbol` nhưng chưa cho đổi icon. | **FIXED & VERIFIED** | Truyền `profiles` vào `Texts.name(of:items:profiles:)` để lấy tên Profile và thêm menu chọn biểu tượng SF Symbol ngay trên `ProfileRow`. |
| **FIX-06** | `MenuBarController`, `SystemServices` & `MenuBarReader` trên macOS 27 ([`MenuBarController.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/FurlKit/Sources/FurlUI/MenuBarController.swift#L41-L176), [`SystemServices.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/FurlKit/Sources/FurlPlatform/SystemServices.swift#L345-L472), [`MenuBarReader.swift`](file:///Users/VanAnh/WorkSpace/Personal/furl/FurlKit/Sources/FurlPlatform/MenuBarReader.swift#L19-L176)) | Trên macOS 27 (`MenuBarAgent`), việc tăng `hiddenDivider.length = 3060` bị `MenuBarAgent` gỡ bỏ (`0 uninstall status item`) thay vì đẩy icon sang trái; đồng thời `FurlScanner.xpc` trả về `[]` khi chưa có quyền Accessibility riêng làm `MenuBarReader` không fallback sang quét in-process. | **FIXED & VERIFIED** | Tích hợp `SystemStatusItemConcealer` trong `FurlPlatform` (`MenuBarClientCore` — `MBAssessmentModeConfiguration` & `MBAssessmentModeAssertion`) qua giao thức `StatusItemConcealing` và `ConcealedBundlesPlanner` trong `FurlCore` để ẩn/hiện thực tế các bundle trong vùng `Hidden` / `Always Hidden` trên macOS 27; bổ sung fallback quét in-process + phát hiện các app `.accessory` đang chạy trên menu bar và giữ nguyên danh sách item đang ẩn qua các lần quét. |

---

## 3. Bảng kiểm tra chi tiết từng màn hình & điều khiển (11 Settings Panes + Menu Bar Panels)

### 3.1. Thanh Menu Hệ thống & Các Panel Nổi (`MenuBarController.swift`, `Panels.swift`)
- [x] **Click trái vào icon Furl trên thanh menu**: Mở/đóng vùng `Hidden` (hoặc mở `Secondary Bar` khi thanh menu chật).
- [x] **Click phải vào icon Furl (`FurlMenu`)**:
  - [x] `Show/Hide Hidden Items` (`runMenuItem(_:)` — đã sửa xung đột selector Objective-C).
  - [x] `Show/Hide Always-Hidden Items`.
  - [x] `Secondary Bar`.
  - [x] `Quick Search…`.
  - [x] `Focus Mode`.
  - [x] Danh sách chuyển nhanh `Profiles`.
  - [x] Dòng thông báo quyền `Accessibility` (bấm vào mở thẳng tab `Settings › Permissions`).
  - [x] `Settings…` (`⌘,`).
  - [x] `Quit Furl` (`⌘Q`).
- [x] **Secondary Bar Panel (`SecondaryBarView`)**:
  - [x] Hiển thị các item trong vùng `Hidden` (và `Always Hidden` khi bật).
  - [x] Lọc theo nhóm (`ItemGroup` chips).
  - [x] Click trái / Click phải vào từng item (kể cả item `windowID == 0` trên macOS 27 `MenuBarAgent` nhờ quét lại tọa độ thực).
- [x] **Quick Search Panel (`QuickSearchView`)**:
  - [x] Tìm kiếm mờ (`FuzzySearch`) theo tên hiển thị và tên ứng dụng.
  - [x] Điều hướng bàn phím (`↑`, `↓`, `↩` để click trái, `⇧↩` để click phải, `⎋` để đóng).

### 3.2. Tab 1 — `General` (`GeneralPane`)
- [x] **Behavior**:
  - [x] `Click the Furl icon to show or hide items` (`settings.showsOnClick`).
  - [x] `Move the pointer to the menu bar to show hidden items` (`settings.showsOnHover`) + thanh trượt `Hold for ... s` (`settings.hoverDelay`).
  - [x] `Scroll on the menu bar to show or hide items` (`settings.showsOnScroll`).
  - [x] `Hide again when the pointer leaves the menu bar` (`settings.autoCollapses`) + thanh trượt `After ... s` (`settings.autoCollapseDelay`).
  - [x] `Keep all items visible on wide displays` (`settings.keepsAllShownOnWideDisplays`).
  - [x] `Use the secondary bar when the menu bar is crowded` (`settings.usesSecondaryBarWhenCrowded`).
  - [x] `Move hidden items past the camera housing when showing them` (`settings.movesItemsAwayFromNotch`).
  - [x] `Put new menu bar items in` (`settings.newItemZone`: `Visible` / `Hidden` / `Always Hidden`).
- [x] **Startup & Dividers**:
  - [x] `Start Furl when you log in` (`SMAppService.mainApp`).
  - [x] `Show divider marks between zones in the menu bar` (`settings.showsDividerLines`).
  - [x] `Hide the Furl icon in the menu bar` (`settings.hidesFurlIcon`).
  - [x] `Menu Bar Icon` picker (`Chevron`, `Ellipsis`, `Lines`, `Sparkles`, `Dots`).
- [x] **Permissions Quick Section**:
  - [x] `Screen Recording` (`Allowed` / nút `Allow…`).
  - [x] `Accessibility` (`Allowed` / nút `Allow…`).
- [x] **Language**:
  - [x] Bộ chọn 14 ngôn ngữ giao diện (`Follow macOS`, `Tiếng Việt`, `English`, v.v.) kèm tự khởi động lại khi xác nhận.

### 3.3. Tab 2 — `Menu Bar` (`MenuBarPane`)
- [x] Banner cấp quyền nhanh `Accessibility` khi chưa bật.
- [x] Bộ chọn `Profile` đang hoạt động ngay đầu màn hình.
- [x] Kéo thả item giữa 3 vùng `Visible`, `Hidden`, `Always Hidden` + huy hiệu `"New Items here"`.
- [x] Menu chuột phải trên từng item: `Move to Visible / Hidden / Always Hidden`, `Click in Menu Bar`, `Right-Click in Menu Bar`, `Keep Visible in Focus Mode`, `Shortcut…`.
- [x] Nút `Apply Layout`, `Focus Mode`, `Read Again`.
- [x] **Spacers**: Thêm/xóa spacer (`+ Add Spacer`), chỉnh độ rộng `8–80 pt`.
- [x] **Groups in the Secondary Bar**: Tạo nhóm, đổi tên nhóm tự lưu, chọn item thuộc nhóm, nút mở xem thử nhóm trên `Secondary Bar`, xóa nhóm.

### 3.4. Tab 3 — `Secondary Bar` (`SecondaryBarPane`)
- [x] Khung xem trước trực tiếp (`Preview`) hiển thị `SecondaryBarView` ngay trong Settings.
- [x] Nút `Secondary Bar` (mở panel nổi) và `Read Again`.
- [x] Các tùy chọn `Use the secondary bar when the menu bar is crowded`, `Show pictures of hidden items`, `Hide again when the pointer leaves the menu bar` + thời gian trễ.

### 3.5. Tab 4 — `Rules` (`RulesPane` & `RuleEditor`)
- [x] Danh sách Rule, bật/tắt từng Rule, sửa/xóa Rule, tạo Rule mới (`+ New Rule…`).
- [x] Đầy đủ 10 loại điều kiện (`appLaunched`, `appQuit`, `appActivated`, `batteryBelow`, `powerAdapter`, `wifiNetwork`, `bluetoothConnected`, `timeWindow` kèm chọn thứ trong tuần `Su–Sa`, `script` kèm phê duyệt HMAC-SHA256 trong Keychain, `iconChanged`).
- [x] Đầy đủ 3 loại hành động (`revealItem`, `showZone`, `switchProfile`).
- [x] Khối **Focus** (`Open Focus Settings`) và **Automation URLs** (`Run` và `Copy` hoạt động cho cả 5 URL `furl://`).
- [x] Nhật ký thực thi quy tắc (`Recent activity`) kèm nút `Clear`.

### 3.6. Tab 5 — `Profiles` (`ProfilesPane`)
- [x] Danh sách Profile: chọn biểu tượng SF Symbol, đổi tên trực tiếp, khóa bố cục (`Locked`), nút `Apply` / `Restore`, xóa Profile.
- [x] Lưu bố cục hiện tại thành Profile mới (`Save`).
- [x] Nút `Clean Setup` (ẩn toàn bộ các mục có thể di chuyển để quay màn hình/thuyết trình).
- [x] `Import…` và `Export…` danh sách Profile ra file JSON.

### 3.7. Tab 6 — `Appearance` (`AppearancePane`)
- [x] Chế độ dùng chung hoặc riêng cho từng màn hình (`A different style for each display`).
- [x] Kiểu nền (`None`, `Color`, `Gradient`, `Frosted glass`), bán kính bo góc (`Corner radius`), độ dày và màu viền (`Border`), bóng đổ (`Shadow`), tách viên thuốc từng mục (`Separate pills` — hỗ trợ đầy đủ cả viền và bóng đổ).
- [x] Cảnh báo độ tương phản thấp (`hasPoorContrast`) và nút khôi phục `Use the macOS Look`.

### 3.8. Tab 7 — `Shortcuts` (`ShortcutsPane`)
- [x] 6 phím tắt toàn cục (`Show or hide hidden items`, `Show or hide always-hidden items`, `Open the secondary bar`, `Quick Search`, `Show or hide the Furl icon`, `Focus Mode`).
- [x] Phím tắt chuyển nhanh cho từng `Profile`.
- [x] Phím tắt click riêng từng item trên thanh menu (`+ Add Item Shortcut…` hoặc menu chuột phải ở tab `Menu Bar`).
- [x] Cảnh báo phím tắt bị ứng dụng khác chiếm (`failedHotKeys`).

### 3.9. Tab 8 — `Widgets` (`WidgetsPane`)
- [x] Tạo nút công cụ tùy chỉnh (`NSStatusItem`) trên thanh menu với biểu tượng SF Symbol, tên, huy hiệu (`badgeText`) và hành động (`Quick Search`, `Secondary Bar`, `Show or hide hidden items`, `Focus Mode`, `Settings…`).
- [x] Menu `Templates` tạo nhanh 1 chạm, bật/tắt từng widget, nút `Run` chạy thử ngay và nút xóa widget.

### 3.10. Tab 9 — `Advanced` (`AdvancedPane`)
- [x] **Spacing**: Chỉnh `Space between items` và `Click area around items`, nút `Apply Spacing` và `Restore Apple's Spacing`.
- [x] **Icons**: Bật chụp ảnh icon ẩn và chu kỳ kiểm tra thay đổi icon (`10–600 s`).
- [x] **Runtime**: Hiển thị trạng thái `Scanner service`, trạng thái `Accessibility` + nút `Allow…`, số lượng `Discovered Items` và `Hidden Items`.
- [x] **Troubleshooting**: Nút `Read Again` và `Reveal All Zones`.
- [x] **Configuration**: `Export…`, `Import…`, `Reset All Settings…` (khôi phục cả spacing hệ thống) và `Quit Furl`.

### 3.11. Tab 10 — `Permissions` (`PermissionsPane`)
- [x] Trạng thái thực tế và nút `Allow…` / `Open System Settings` cho cả 4 quyền: `Accessibility`, `Screen Recording`, `Location Services`, `Bluetooth`.

### 3.12. Tab 11 — `About` (`AboutPane`)
- [x] Biểu tượng ứng dụng Furl, số phiên bản, trạng thái `Scanner service` và `Accessibility`.
- [x] Đường dẫn thư mục dữ liệu kèm nút `Open in Finder`.
- [x] Nút `Copy Diagnostics` (sao chép thông tin chẩn đoán vào clipboard) và `Quit Furl`.
