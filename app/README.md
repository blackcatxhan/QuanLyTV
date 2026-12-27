# Quản lý TV

Ứng dụng Flutter điều khiển Android TV qua gỡ lỗi mạng, cho Android, iPhone, iPad, macOS và Windows.

```sh
flutter pub get
flutter analyze
flutter test
flutter run                          # trên thiết bị hoặc máy tính đang nối
flutter run -t tool/demo.dart        # với một TV giả, không cần TV thật
```

- `lib/adb/`: giao thức ADB viết bằng Dart. Khóa RSA được tạo trên thiết bị và không rời khỏi đó.
- `lib/tv/`: các việc làm trên TV, và danh sách những gì không bao giờ được tắt hay gỡ (`guard.dart`).
- `lib/session.dart`: trạng thái kết nối và hàng đợi việc dài.
- `lib/ui/`: giao diện, theo `DESIGN.md`.
- `tool/shots_test.dart` vẽ mọi màn hình ra ảnh PNG; `tool/icon.py` vẽ biểu tượng ứng dụng.

Hướng dẫn cài đặt và ký ứng dụng: `../HUONG_DAN_DI_DONG.md`.
