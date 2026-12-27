# Quản lý TV di động: kế hoạch triển khai

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Ứng dụng Flutter ngang chức năng `QuanLyTV.exe` cho Android, iOS, iPadOS, build được cả Windows và macOS.

**Architecture:** Lõi ADB thuần Dart (`lib/adb`), thao tác TV không phụ thuộc giao diện (`lib/tv`), một `Session`
(ChangeNotifier) giữ trạng thái, giao diện đọc từ đó (`lib/ui`). Thao tác nhận giao diện `Tv` nên kiểm thử bằng TV giả.

**Tech Stack:** Flutter 3.50.4, pointycastle, path_provider, file_picker, share_plus, gal, wakelock không dùng.

**Spec:** `docs/superpowers/specs/2026-12-27-ung-dung-di-dong-design.md`

## Global Constraints

- Mã ở `QuanLyTV/app`; không sửa `QuanLyTV/src`. Theme dùng chung từ `QuanLyTV/themes` qua gói đường dẫn `tv_themes`.
- Launcher được bảo vệ: `com.gathin.tvhome`. Chỉ gỡ, tắt, xóa dữ liệu gói trong `pm list packages -3` trừ launcher và Home.
- Đường dẫn chỉ trong `/sdcard`; được bảo vệ: `/sdcard`, `/sdcard/Android`, `/sdcard/Android/data`, `/sdcard/Android/obb`.
- Địa chỉ TV phải là IP riêng (10/8, 172.16/12, 192.168/16), cổng 5555.
- Chữ gõ lên TV: ASCII 32 đến 126, tối đa 500 ký tự. Dock tối đa 8. `config.json` tối đa 65536 byte.
- Không commit, không đẩy lên GitHub khi người dùng chưa yêu cầu.

## Review Focus

1. Mất Wi-Fi giữa chừng: lệnh đang chờ phải báo "Mất kết nối", không treo. (Task 1)
2. TV trả gói tin cắt vụn hoặc dính nhau: vẫn ghép đúng. (Task 1)
3. Tên tệp có dấu cách, nháy đơn, tiếng Việt: không thoát khỏi trích dẫn. (Task 2)
4. Mở lại ứng dụng sau khi xuống nền: tự nối lại, không hiện lỗi giả. (Task 3)
5. Chữ hệ thống phóng to và màn hình 320 điểm: không tràn. (Task 4)

### Task 1: Lõi ADB

**Files:** `lib/adb/protocol.dart`, `lib/adb/keys.dart`, `lib/adb/client.dart`; test `test/adb_test.dart`, `test/fake_adbd.dart`

**Produces:** `AdbKey.generate()`, `AdbKey.fromJson/toJson`, `AdbKey.sign(Uint8List token)`, `AdbKey.publicKeyLine`;
`AdbClient.connect(host, {port, key, onWaiting})`, `.shell(cmd)`, `.exec(cmd)`, `.push(Stream, size, path, onProgress)`,
`.pull(path, sink, onProgress)`, `.close()`, `.done`

- [ ] Kiểm thử với adbd giả qua socket thật: bắt tay có ký, lần đầu gửi khóa công khai, shell nhiều gói, hai shell song song,
  push rồi pull ra đúng byte, `FAIL` thành lỗi, đứt kết nối làm lệnh chờ báo lỗi, gói cắt từng byte.
- [ ] Đối chiếu khóa công khai và chữ ký với `adb_shell` của bản Python.

### Task 2: Thao tác trên TV

**Files:** `lib/tv/tv.dart`, `guard.dart`, `ops.dart`, `extras.dart`, `discovery.dart`; test `test/tv_test.dart`

**Produces:** `abstract class Tv { shell, exec, push, pushFile, pull }`, `Refused`, `Failed`, và hàm cùng tên với bản Python.

- [ ] Chuyển từng trường hợp trong `tests/test_app.py`, `tests/test_remote.py` thành kiểm thử Dart, thêm hẹn giờ ngủ.

### Task 3: Session

**Files:** `lib/session.dart`, `lib/storage.dart`; test `test/session_test.dart`

- [ ] Kết nối, nối lại theo sê-ri, vòng cập nhật 3 giây, hàng đợi việc dài, xuống nền và trở lại.

### Task 4: Giao diện

**Files:** `DESIGN.md`, `lib/ui/theme.dart`, `lib/ui/parts/`, `lib/ui/shell.dart`, `lib/ui/pages/`; test `test/ui_test.dart`

- [ ] Từng trang dựng được ở 320x568, 402x874, 834x1194, 1194x834, sáng và tối, chữ phóng 1,3 lần, không tràn.

### Task 5: Cấu hình nền tảng và GitHub Actions

**Files:** `app/ios`, `app/android`, `app/macos`, `app/windows`, `.github/workflows/build.yml`, `HUONG_DAN_DI_DONG.md`

- [ ] Quyền mạng cục bộ iOS, quyền mạng Android và macOS, không sao lưu khóa, ký theo bí mật.
- [ ] `flutter analyze` không lỗi, `flutter test` đạt, `tool/shots_test.dart` vẽ được mọi màn hình.
