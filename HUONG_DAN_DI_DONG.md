# Build, phát hành và ký ứng dụng

Dành cho người giữ kho này. Cách cài và dùng trên từng thiết bị nằm ở [README](README.md).

## Build trên GitHub

File `.github/workflows/build.yml` chỉ chạy khi thư mục `QuanLyTV` là **gốc của một kho riêng**, vì GitHub chỉ đọc
`.github` ở gốc kho.

Sau khi đẩy lên GitHub, workflow **Build** tự chạy: kiểm tra mã trước, rồi build bốn nền tảng cùng lúc. Có thể chạy tay
ở tab Actions, Build, Run workflow. Tệp kết quả nằm ở cuối trang của lần chạy, mục Artifacts:

`QuanLyTV-android.apk`, `QuanLyTV-ios-chua-ky.ipa`, `QuanLyTV-macos.zip` và `QuanLyTV-windows.zip`.

Muốn có bản phát hành: đẩy một tag dạng `v1.0.0`. Workflow gom các tệp vào một bản **nháp** ở mục Releases để bạn xem
rồi tự bấm phát hành.

Trước khi gắn tag, sửa số phiên bản ở cả `app/pubspec.yaml` và `app/lib/version.dart`; kiểm thử và workflow sẽ báo lỗi nếu lệch.

Kho riêng tư dùng phút miễn phí của GitHub Actions, và phút của máy macOS được tính cao hơn máy Linux. Kho công khai
không tốn phút.

## Ký ứng dụng (không bắt buộc)

Thêm ở Settings, Secrets and variables, Actions của kho. Không bao giờ đưa các tệp này vào mã nguồn.

### Android

Không có khóa riêng thì APK được ký bằng khóa tạm của máy build. Khóa này đổi sau mỗi lần build, nên phải gỡ bản cũ
trước khi cài bản mới. Tạo khóa một lần, rồi cất kỹ: mất khóa thì không cập nhật được ứng dụng đã cài.

```powershell
keytool -genkeypair -v -keystore release.jks -keyalg RSA -keysize 4096 -validity 10000 -alias quanlytv
```

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("release.jks")) | Set-Clipboard
```

| Secret | Nội dung |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Nội dung vừa chép |
| `ANDROID_KEYSTORE_PASSWORD` | Mật khẩu kho khóa |
| `ANDROID_KEY_ALIAS` | `quanlytv` |
| `ANDROID_KEY_PASSWORD` | Mật khẩu khóa, thường giống mật khẩu kho khóa |

Kho này đã có khóa từ sau bản 1.1.0. Workflow so vân tay của khóa với giá trị `CERTIFICATE` trong `build.yml` và dừng lại nếu khác,
vì điện thoại từ chối bản cập nhật ký bằng khóa khác. Tự làm kho riêng thì thay giá trị này bằng vân tay của bạn.

Có khóa thì workflow build thêm `QuanLyTV-android.aab` cho Google Play.

### iPhone và iPad

Cần tài khoản Apple Developer trả phí. Tạo App ID, chứng chỉ phân phối và hồ sơ cấp phép (Ad Hoc để cài thẳng lên các máy
đã đăng ký, hoặc App Store để đưa lên TestFlight). Ứng dụng tự lấy mã nhận dạng từ hồ sơ cấp phép.

| Secret | Nội dung |
| --- | --- |
| `IOS_CERTIFICATE_BASE64` | Tệp `.p12` xuất từ Keychain Access, kèm khóa riêng, đổi sang base64 |
| `IOS_CERTIFICATE_PASSWORD` | Mật khẩu của tệp `.p12` |
| `IOS_PROFILE_BASE64` | Tệp `.mobileprovision` đổi sang base64 |

Bản macOS và Windows chưa có bước ký.

## Tự cập nhật

Ứng dụng đọc bản phát hành mới nhất qua API công khai của GitHub, nên bản nháp và bản thử không bao giờ tới tay người dùng. Phần trước
dòng `---` đầu tiên trong ghi chú phát hành được hiện trong ứng dụng ở mục Có gì mới.

**Đừng đổi:** tên các tệp `QuanLyTV-android.apk`, `QuanLyTV-windows.zip`, `QuanLyTV-macos.zip`; dạng tag `v1.2.3`; và lệnh
`QuanLyTV.exe --replace <thư mục>`. Các bản đã cài trên máy người dùng dựa vào chúng.

Trên Windows, bản mới được giải nén vào thư mục tạm và tự chép đè lên bản cũ khi bản cũ đã đóng; có lỗi thì bản cũ được trả lại.

## Ảnh trong README

Vẽ lại sau khi đổi giao diện, chạy trong thư mục `app` (cần Python với Pillow):

```powershell
flutter test tool/readme_test.dart --dart-define=OUT=build/readme --dart-define=FONTS=<flutter>/bin/cache/artifacts/material_fonts
```

```powershell
python tool/readme_images.py build/readme <flutter>/bin/cache/artifacts/material_fonts
```

## Hình TV trong ứng dụng

- **iPhone, iPad:** mục Điều khiển, mục Màn hình và chế độ toàn màn hình phát video trực tiếp. TV dùng lệnh có sẵn
  `screenrecord` để gửi H.264 (ngang 848 điểm), ứng dụng không chép gì lên TV. Android tự dừng lệnh này sau ba phút, ứng dụng
  mở lại ngay. Các mục còn lại dùng ảnh chụp.
- **Android, Windows, macOS:** ảnh chụp liên tiếp, nén nhẹ để TV đỡ phải tính toán.
- TV không phát được video, hoặc không có `gzip`, thì ứng dụng tự lùi về ảnh nén nhẹ, rồi ảnh PNG.
- Mã: `app/lib/tv/live.dart` (nhận và ghép hình), `app/ios/Runner/TvVideo.swift` (giải mã, có kiểm thử trong `RunnerTests`).

## Phím bấm trên TV cũ

Trước Android 11, lệnh `input` của TV khởi động cả một chương trình Java cho mỗi phím (đo được khoảng 0,8 giây). Trên các TV đó ứng dụng
giữ sẵn `keys.dex` trong lúc kết nối, mỗi phím còn khoảng 0,02 giây. Nó không cài gì và tự tắt khi ngắt kết nối; không chạy được thì
ứng dụng dùng lại `input`. Mã nguồn: `app/helper/Keys.java`, biên dịch như `info.dex` (xem `HUONG_DAN.md`) với `--min-api 21`.

## Tối ưu TV

Mục **Thêm > Tối ưu TV** tắt những gói thừa, theo các danh sách đã thử của dự án cleanyourtv.

- TV có tên mẫu, thêm một tên khác (thiết bị, sản phẩm hoặc bản phần mềm) và phiên bản Android khớp với một danh sách thì dùng danh sách đó.
- TV khác chỉ được gợi ý những gói mà ít nhất 8 danh sách đã tắt và không danh sách nào cảnh báo.
- Ứng dụng chỉ tắt, không gỡ. Trước khi tắt, nó ghi lại các gói để nút **Hoàn tác** bật lại được. Bản ghi nằm trên máy đang dùng, nên hãy hoàn tác bằng chính máy đó; hoặc bật lại từng gói ở mục **Ứng dụng > Đang tắt**.
- Màn hình chính, bàn phím, cổng HDMI, Cài đặt, Wi-Fi và các gói lõi của Android luôn được giữ lại, kể cả khi danh sách có chúng.

Khi dự án cleanyourtv có danh sách mới, tạo lại dữ liệu từ thư mục `app`:

```
python tool/tv_lists.py <thư mục cleanyourtv>
```
