# Quản lý TV cho điện thoại, máy tính bảng và máy tính

Cùng một ứng dụng cho Android, iPhone, iPad, macOS và Windows. Mã nguồn nằm trong `app/`.
Bản Windows viết bằng Python (`build.bat`) vẫn dùng như cũ và không bị thay đổi.

## Dùng ứng dụng

1. Trên TV: Cài đặt, Giới thiệu, bấm **Bản dựng** 7 lần. Vào Tùy chọn cho nhà phát triển, bật **Gỡ lỗi qua mạng**.
2. Nối điện thoại vào cùng mạng Wi-Fi với TV.
3. Mở ứng dụng, bấm **Tìm TV**. iPhone, iPad và Mac hỏi quyền **mạng cục bộ** ở lần đầu: chọn Cho phép.
   Nếu lỡ từ chối: Cài đặt, Quyền riêng tư và bảo mật, Mạng cục bộ, bật Quản lý TV.
4. Trên TV chọn **Cho phép**, nên đánh dấu Luôn cho phép.

Mỗi thiết bị có khóa riêng, nên mỗi điện thoại phải được TV cho phép một lần.
Kết nối gỡ lỗi không được mã hóa: chỉ dùng trong mạng nhà, và tắt gỡ lỗi trên TV khi không cần nữa.

Tệp tải về nằm ở đâu:

| Thiết bị | Ảnh chụp, video | Tệp và APK sao lưu |
| --- | --- | --- |
| Android | Ứng dụng Ảnh và Download/QuanLyTV | Download/QuanLyTV |
| iPhone, iPad | Ứng dụng Ảnh | Ứng dụng Tệp, mục Quản lý TV |
| macOS, Windows | Thư mục Tải về, mục QuanLyTV | Thư mục Tải về, mục QuanLyTV |

## Build trên GitHub

File `.github/workflows/build.yml` chỉ chạy khi thư mục `QuanLyTV` là **gốc của một kho riêng**, vì GitHub chỉ đọc
`.github` ở gốc kho.

Sau khi đẩy lên GitHub, workflow **Build** tự chạy: kiểm tra mã trước, rồi build bốn nền tảng cùng lúc. Có thể chạy tay
ở tab Actions, Build, Run workflow. Tệp kết quả nằm ở cuối trang của lần chạy, mục Artifacts:

| Tệp | Cài thế nào |
| --- | --- |
| `QuanLyTV-android.apk` | Mở trên điện thoại, cho phép cài từ nguồn này. |
| `QuanLyTV-ios-chua-ky.ipa` | Chưa ký, iPhone không nhận trực tiếp. Dùng Sideloadly hoặc AltStore để ký bằng Apple ID của bạn. Apple ID miễn phí phải ký lại sau 7 ngày. |
| `QuanLyTV-macos.zip` | Giải nén, kéo vào Applications. Lần đầu macOS chặn vì chưa có chữ ký Apple: vào Cài đặt hệ thống, Quyền riêng tư và bảo mật, chọn Vẫn mở. |
| `QuanLyTV-windows.zip` | Giải nén, chạy `QuanLyTV.exe`. SmartScreen có thể cảnh báo vì tệp chưa ký. |

Muốn có bản phát hành: đẩy một tag dạng `v1.0.0`. Workflow gom các tệp vào một bản **nháp** ở mục Releases để bạn xem
rồi tự bấm phát hành.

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

## Giới hạn

- Hình trên TV là ảnh chụp liên tiếp, không phải video, và không có tiếng. Netflix, HDMI và một số ứng dụng chặn chụp.
- TV chỉ nhận chữ không dấu khi gõ từ xa.
- Khi ứng dụng xuống nền quá lâu, iPhone đóng kết nối. Mở lại thì ứng dụng tự nối. Đừng chuyển ứng dụng khi đang cài
  hoặc chép tệp lớn.
- Thư viện 35 giao diện và dock chỉ đổi được khi TV đã cài launcher TV Home.
